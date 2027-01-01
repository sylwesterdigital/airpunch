import Foundation
import CoreVideo

/// A rectified iris/pupil-region measurement from the actual camera pixels.
/// Offsets are in eye-corner-span units, positive right/down in the image.
/// This is a visible-light estimate, not a retinal or infrared gaze sensor.
struct GazeEyeMeasurement {
    let offset:Point
    let confidence:Double
    let widthPixels:Double
}

enum GazeEyeImage {
    private struct Sample {
        let x:Double
        let y:Double
        let light:Double
    }
    private static func clamp(_ v:Double)->Double {max(0,min(1,v))}

    /// Match a dark disk against the visible part of an eye contour. The disk
    /// can extend beyond a lid: a clipped iris is not simply treated as a
    /// smaller dark blob. Compare to the surrounding sclera and reject flat,
    /// tiny or low-contrast eyes. Use the corner axis, not an unstable box center.
    static func locate(contour:[Point],luminance:(Int,Int)->Double?)->GazeEyeMeasurement? {
        guard contour.count>=4,contour.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else{return nil}
        var a=contour[0],b=contour[1],span=0.0
        for i in contour.indices {
            for j in contour.indices where j>i {
                let d=hypot(contour[i].x-contour[j].x,contour[i].y-contour[j].y)
                if d>span {span=d;a=contour[i];b=contour[j]}
            }
        }
        // No sub-pixel claims from an under-resolved eye.
        guard span>=22,span<=600 else{return nil}
        if a.x>b.x {swap(&a,&b)}
        let axis=MotionVector(x:(b.x-a.x)/span,y:(b.y-a.y)/span)
        let mid=MotionVector(x:(a.x+b.x)*0.5,y:(a.y+b.y)*0.5)
        let normal=MotionVector(x:-axis.y,y:axis.x)
        guard axis.x>0.55 else{return nil}
        let polygon=contour.map { p -> Point in
            let v=MotionVector(x:p.x-mid.x,y:p.y-mid.y)
            return Point(x:v.dot(axis)/span,y:v.dot(normal)/span)
        }
        guard let lo=polygon.map({$0.y}).min(),let hi=polygon.map({$0.y}).max(),hi-lo>=0.12 else{return nil}
        // Never upsample beyond the native pixels. Limit work for closeups.
        let step=1.0/Double(max(22,min(54,Int(span))))
        var samples:[Sample]=[]
        let columns=Int(0.44/step)
        for ix in (-columns)...columns {
            let x=Double(ix)*step
            var crossings:[Double]=[]
            for i in polygon.indices {
                let p=polygon[i],q=polygon[(i+1)%polygon.count]
                if (p.x<=x && q.x>x) || (q.x<=x && p.x>x) {
                    crossings.append(p.y+(q.y-p.y)*(x-p.x)/(q.x-p.x))
                }
            }
            guard let top=crossings.min(),let bottom=crossings.max(),bottom-top>=step*2 else{continue}
            let inset=(bottom-top)*0.10
            let lower=Int(ceil((top+inset)/step)),upper=Int(floor((bottom-inset)/step))
            guard lower<=upper else{continue}
            for iy in lower...upper {
                let y=Double(iy)*step
                let pixel=mid+axis*(x*span)+normal*(y*span)
                if let light=luminance(Int(pixel.x.rounded()),Int(pixel.y.rounded())),light.isFinite {
                    samples.append(Sample(x:x,y:y,light:light))
                }
            }
        }
        guard samples.count>=55 else{return nil}
        let sorted=samples.map{$0.light}.sorted()
        let dark=sorted[Int(Double(sorted.count-1)*0.12)]
        let bright=sorted[Int(Double(sorted.count-1)*0.85)]
        let range=bright-dark
        guard range>=0.095 else{return nil}
        let weights=samples.map{clamp((bright-$0.light)/range)}
        let n=Double(samples.count)
        let total=weights.reduce(0,+)
        let mean=total/n
        let variance=weights.reduce(0.0){sum,v in let d=v-mean;return sum+d*d}/n
        guard variance>=0.014 else{return nil}
        var bestScore = -Double.infinity,bestSeparation=0.0
        var best=Point(x:0,y:0)
        // Bounded search in rectified coordinates. Test several iris radii
        // because eye aperture and visible iris size vary across people.
        func search(_ center:Point,steps:Int,spacing:Double,radii:[Double]) {
            for iy in (-steps)...steps {
                let cy=center.y+Double(iy)*spacing
                if abs(cy)>0.19{continue}
                for ix in (-steps)...steps {
                    let cx=center.x+Double(ix)*spacing
                    if abs(cx)>0.37{continue}
                    for r in radii {
                        let rr=r*r
                        var inside=0.0,sum=0.0
                        for i in samples.indices {
                            let dx=samples[i].x-cx,dy=samples[i].y-cy
                            if dx*dx+dy*dy<=rr {inside+=1;sum+=weights[i]}
                        }
                        let fraction=inside/n
                        if fraction<0.09 || fraction>0.73 || inside<7 {continue}
                        let contrast=sum/inside-(total-sum)/(n-inside)
                        if contrast<0.22{continue}
                        // Correlation with a dark disk. A small center prior
                        // suppresses ambiguous corner shadows, not eye motion.
                        let separation=contrast*sqrt(fraction*(1-fraction)/variance)
                        let score=separation-0.025*abs(cx)-0.035*abs(cy)
                        if score>bestScore {
                            bestScore=score;bestSeparation=separation;best=Point(x:cx,y:cy)
                        }
                    }
                }
            }
        }
        search(Point(x:0,y:0),steps:6,spacing:0.06,radii:[0.11,0.15,0.19,0.23])
        guard bestScore.isFinite else{return nil}
        let coarse=best
        search(coarse,steps:2,spacing:0.015,radii:[0.10,0.13,0.16,0.19,0.22])
        guard bestSeparation>=0.48 else{return nil}
        let contrastQuality=clamp(range/0.29)
        let resolution=clamp((span-18)/22)
        let confidence=clamp(bestSeparation*0.70+contrastQuality*0.20+resolution*0.10)
        guard confidence>=0.48 else{return nil}
        return GazeEyeMeasurement(offset:best,confidence:confidence,widthPixels:span)
    }

    /// BGRA is the existing capture format. Read only the bounded eye pixels
    /// on the pose worker, and never retain the camera image in a study.
    static func measure(_ buffer:CVPixelBuffer,left:[Point],right:[Point])->(GazeEyeMeasurement?,GazeEyeMeasurement?) {
        guard CVPixelBufferGetPixelFormatType(buffer)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer,.readOnly)==kCVReturnSuccess else{return(nil,nil)}
        defer{CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
        guard let base=CVPixelBufferGetBaseAddress(buffer) else{return(nil,nil)}
        let w=CVPixelBufferGetWidth(buffer),h=CVPixelBufferGetHeight(buffer),stride=CVPixelBufferGetBytesPerRow(buffer)
        guard w>0,h>0,stride>=w*4 else{return(nil,nil)}
        let data=base.assumingMemoryBound(to:UInt8.self)
        func eye(_ contour:[Point])->GazeEyeMeasurement? {
            let width:Double=Double(w)
            let height:Double=Double(h)
            let pixels:[Point]=contour.map { (p:Point) -> Point in
                let x:Double=p.x*width
                let y:Double=p.y*height
                return Point(x:x,y:y)
            }
            let sample:(Int,Int)->Double? = { (x:Int,y:Int) -> Double? in
                guard x>=0,y>=0,x<w,y<h else{return nil}
                let i:Int=y*stride+x*4
                let blue:Double=Double(data[i])
                let green:Double=Double(data[i+1])
                let red:Double=Double(data[i+2])
                let b:Double=0.0722*blue
                let g:Double=0.7152*green
                let r:Double=0.2126*red
                let sum:Double=b+g+r
                return sum/255.0
            }
            return locate(contour:pixels,luminance:sample)
        }
        return (eye(left),eye(right))
    }
}

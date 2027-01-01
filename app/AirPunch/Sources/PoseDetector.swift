import Vision
import CoreVideo
import CoreGraphics
import Foundation

/// Optional, throttled second Vision pipeline. Body & face work never blocks
/// the serial hand detector queue. All geometry uses top-left image coordinates.
final class PoseDetector {
    private let body = VNDetectHumanBodyPoseRequest()
    private let face = VNDetectFaceLandmarksRequest()
    func detect(_ buffer:CVPixelBuffer,includeBody:Bool=true,includeGaze:Bool=false) -> MotionPose {
        var result=MotionPose()
        result.bodyUpdated=includeBody
        result.gazeImageEnabled=includeGaze
        result.sourceAspect=Double(CVPixelBufferGetWidth(buffer))/max(1,Double(CVPixelBufferGetHeight(buffer)))
        let handler=VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up,options:[:])
        do {try handler.perform(includeBody ? [body,face] : [face])} catch {return result}
        if includeBody,let observation=body.results?.first {
            typealias J=VNHumanBodyPoseObservation.JointName
            let edges:[(J,J)]=[
                (.nose,.neck),(.nose,.leftEye),(.nose,.rightEye),(.leftEye,.leftEar),(.rightEye,.rightEar),
                (.neck,.leftShoulder),(.neck,.rightShoulder),(.leftShoulder,.leftElbow),(.leftElbow,.leftWrist),
                (.rightShoulder,.rightElbow),(.rightElbow,.rightWrist),(.neck,.root),
                (.root,.leftHip),(.root,.rightHip),(.leftHip,.leftKnee),(.leftKnee,.leftAnkle),
                (.rightHip,.rightKnee),(.rightKnee,.rightAnkle)
            ]
            func point(_ j:J)->Point? {
                guard let p=try? observation.recognizedPoint(j),p.confidence>=0.35 else{return nil}
                return Point(x:Double(p.location.x),y:1-Double(p.location.y))
            }
            for (a,b) in edges {
                if let p=point(a),let q=point(b) {result.body.append([p,q])}
            }
        }
        guard let observation=face.results?.max(by:{$0.boundingBox.width*$0.boundingBox.height < $1.boundingBox.width*$1.boundingBox.height}),
              let landmarks=observation.landmarks else{return result}
        let box=observation.boundingBox
        func path(_ region:VNFaceLandmarkRegion2D?,closed:Bool)->[Point] {
            guard let region=region,region.pointCount>0 else{return []}
            var points=region.normalizedPoints.map { p in
                Point(x:Double(box.minX+p.x*box.width),y:1-Double(box.minY+p.y*box.height))
            }
            if closed,let first=points.first{points.append(first)}
            return points
        }
        result.faceCenter=Point(x:Double(box.midX),y:1-Double(box.midY))
        result.faceRadiusX=Double(box.width)/2;result.faceRadiusY=Double(box.height)/2
        result.yaw=observation.yaw?.doubleValue;result.pitch=observation.pitch?.doubleValue;result.roll=observation.roll?.doubleValue
        result.faceContour=path(landmarks.faceContour,closed:false)
        result.leftPupil=path(landmarks.leftPupil,closed:false).first
        result.rightPupil=path(landmarks.rightPupil,closed:false).first
        let left=path(landmarks.leftEye,closed:true)
        let right=path(landmarks.rightEye,closed:true)
        let inner=path(landmarks.innerLips,closed:true)
        result.face=[result.faceContour,left,right,inner,path(landmarks.outerLips,closed:true),
                     path(landmarks.leftEyebrow,closed:false),path(landmarks.rightEyebrow,closed:false),
                     path(landmarks.nose,closed:false),path(landmarks.noseCrest,closed:false)].filter{$0.count>1}
        let aspect=Double(CVPixelBufferGetWidth(buffer))/max(1,Double(CVPixelBufferGetHeight(buffer)))
        func ratio(_ points:[Point])->Double? {
            // Remove the local contour's rotation using its most widely
            // separated pair as an approximation to the horizontal axis.
            guard points.count>=4 else{return nil}
            var span=0.0, ax=1.0, ay=0.0
            for i in points.indices {
                for j in points.indices where j>i {
                    let dx=(points[j].x-points[i].x)*aspect,dy=points[j].y-points[i].y
                    let dist=hypot(dx,dy)
                    if dist>span {span=dist;ax=dx/dist;ay=dy/dist}
                }
            }
            guard span>0.001 else{return nil}
            let projected=points.map { -$0.x*aspect*ay+$0.y*ax }
            guard let lo=projected.min(),let hi=projected.max() else{return nil}
            return (hi-lo)/span
        }
        func bounds(_ points:[Point])->(Point,Double,Double)? {
            let xs=points.map{$0.x},ys=points.map{$0.y}
            guard let x0=xs.min(),let x1=xs.max(),let y0=ys.min(),let y1=ys.max() else{return nil}
            return (Point(x:(x0+x1)/2,y:(y0+y1)/2),(x1-x0)/2,(y1-y0)/2)
        }
        result.leftEyeCenter=bounds(left)?.0;result.rightEyeCenter=bounds(right)?.0
        func eyeWidth(_ points:[Point])->Double{
            var width=0.0
            for a in points {for b in points {width=max(width,a.distance(to:b,aspect:aspect))}}
            return width
        }
        result.leftEyeWidth=eyeWidth(left);result.rightEyeWidth=eyeWidth(right)
        result.noseCenter=bounds(path(landmarks.nose,closed:false))?.0
        if let mouth=bounds(inner) {
            result.mouthCenter=mouth.0;result.mouthRadiusX=mouth.1;result.mouthRadiusY=mouth.2
        }
        if let a=result.leftEyeCenter,let b=result.rightEyeCenter {
            result.faceScale=a.distance(to:b,aspect:aspect)
        }
        result.leftEye=ratio(left);result.rightEye=ratio(right);result.mouth=ratio(inner)
        if includeGaze {
            let eyes=GazeEyeImage.measure(buffer,left:left,right:right)
            result.leftImageEye=eyes.0;result.rightImageEye=eyes.1
        }
        return result
    }
}

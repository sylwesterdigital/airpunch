import Foundation
import CoreGraphics

/// All display geometry is in Quartz's top-left global desktop coordinates.
/// Images and replay positions use normalized coordinates inside each display.
struct GazeDisplay: Codable, Equatable {
    let id:UInt32
    let name:String
    let x:Double
    let y:Double
    let width:Double
    let height:Double
    var rect:CGRect {CGRect(x:x,y:y,width:width,height:height)}
    var filename:String {"display-\(id).png"}
    func global(_ p:Point)->Point {Point(x:x+p.x*width,y:y+p.y*height)}
    func local(_ p:Point)->Point {Point(x:(p.x-x)/width,y:(p.y-y)/height)}
}
struct GazeDesktop: Codable {
    let x:Double
    let y:Double
    let width:Double
    let height:Double
    init(_ displays:[GazeDisplay]){
        x=displays.map{$0.x}.min() ?? 0;y=displays.map{$0.y}.min() ?? 0
        width=max(1,(displays.map{$0.x+$0.width}.max() ?? 1)-x)
        height=max(1,(displays.map{$0.y+$0.height}.max() ?? 1)-y)
    }
    func normalized(_ p:Point)->Point {Point(x:(p.x-x)/width,y:(p.y-y)/height)}
    func global(_ p:Point)->Point {Point(x:x+p.x*width,y:y+p.y*height)}
}
enum GazeState:String,Codable,CaseIterable {
    case screen,keyboard,left,right,above,below,gap,blink,lost,uncalibrated
    var title:String {
        switch self {
        case .screen:return "ON SCREEN"
        case .keyboard:return "KEYBOARD ESTIMATE"
        case .left:return "OFFSCREEN LEFT"
        case .right:return "OFFSCREEN RIGHT"
        case .above:return "OFFSCREEN ABOVE"
        case .below:return "OFFSCREEN BELOW"
        case .gap:return "BETWEEN DISPLAYS"
        case .blink:return "EYES CLOSED"
        case .lost:return "FACE LOST"
        case .uncalibrated:return "UNCALIBRATED"
        }
    }
}
enum GazeQuality:String,Codable {case pupils,headOnly,none}

/// Webcam-derived measurements, not retinal images or medical eye tracking.
/// Keep raw head/eye features for the research timeline; no video is saved.
struct GazeObservation:Codable {
    var yaw:Double?
    var pitch:Double?
    var roll:Double?
    var headX:Double?
    var headY:Double?
    var faceScale:Double?
    var pupilX:Double?
    var pupilY:Double?
    var leftPupilX:Double?
    var leftPupilY:Double?
    var rightPupilX:Double?
    var rightPupilY:Double?
    var leftEye:Double?
    var rightEye:Double?
    var blink:Bool=false
    var head:[Double]? {
        guard let yaw=yaw,let pitch=pitch,let roll=roll,let x=headX,let y=headY,let scale=faceScale,scale>0 else{return nil}
        let v=[yaw,pitch,roll,x,y,log(scale)]
        return v.allSatisfy{$0.isFinite} ? v:nil
    }
    var full:[Double]? {
        guard let head=head,let x=pupilX,let y=pupilY,x.isFinite,y.isFinite,!blink else{return nil}
        return head+[x,y]
    }
    static func from(_ p:MotionPose,aspect:Double)->GazeObservation {
        var o=GazeObservation()
        guard let center=p.faceCenter,p.faceRadiusX>0,p.faceRadiusY>0,aspect>0 else{return o}
        let roll=GazeGeometry.roll(p,aspect:aspect)
        var yaw=0.0,pitch=0.0
        if let a=p.leftEyeCenter,let b=p.rightEyeCenter,let nose=p.noseCenter {
            let av=MotionVector(a,aspect:aspect),bv=MotionVector(b,aspect:aspect),mid=(av+bv)*0.5
            let n=(MotionVector(nose,aspect:aspect)-mid).rotated(-roll)
            yaw=max(-0.8,min(0.8,n.x/max(0.025,(av-bv).length)*1.7))
            if let mouth=p.mouthCenter {
                let m=(MotionVector(mouth,aspect:aspect)-mid).rotated(-roll)
                if m.y>0.025 {pitch=max(-0.6,min(0.6,(n.y/m.y-0.5)*1.6))}
            }
        }
        o.yaw=p.yaw ?? yaw;o.pitch=p.pitch ?? pitch;o.roll=roll
        o.headX=center.x;o.headY=center.y;o.faceScale=p.faceRadiusX*2*MotionVector.size(aspect).x
        o.leftEye=p.leftEye;o.rightEye=p.rightEye
        let ratios=[p.leftEye,p.rightEye].compactMap{$0}
        o.blink=ratios.count==2 && ratios.allSatisfy{$0<0.13}
        func pupil(_ eye:Point?,_ pupil:Point?,_ width:Double,_ ratio:Double?)->MotionVector? {
            guard let eye=eye,let ratio=ratio,ratio>=0.15,
                  let sample=GazeGeometry.eyeSample(center:eye,pupil:pupil,width:width,roll:roll,aspect:aspect) else{return nil}
            return sample.offset/width
        }
        let l=pupil(p.leftEyeCenter,p.leftPupil,p.leftEyeWidth,p.leftEye)
        let r=pupil(p.rightEyeCenter,p.rightPupil,p.rightEyeWidth,p.rightEye)
        o.leftPupilX=l?.x;o.leftPupilY=l?.y;o.rightPupilX=r?.x;o.rightPupilY=r?.y
        let values=[l,r].compactMap{$0}
        if !values.isEmpty {
            let mean=values.reduce(MotionVector.zero,+)/Double(values.count)
            o.pupilX=mean.x;o.pupilY=mean.y
        }
        return o
    }
}
struct GazeCalibrationPoint:Codable {
    let target:Point // normalized desktop
    let head:[Double]
    let full:[Double]?
    static func median(_ vectors:[[Double]])->[Double]? {
        guard let first=vectors.first,!first.isEmpty,vectors.allSatisfy({$0.count==first.count && $0.allSatisfy{$0.isFinite}}) else{return nil}
        return first.indices.map { i in
            let values=vectors.map{$0[i]}.sorted(),m=values.count/2
            return values.count%2==0 ? (values[m-1]+values[m])*0.5:values[m]
        }
    }
    static func make(target:Point,observations:[GazeObservation])->Self? {
        let head=observations.filter{!$0.blink}.compactMap{$0.head}
        let full=observations.compactMap{$0.full}
        guard head.count>=6,let h=median(head) else{return nil}
        return Self(target:target,head:h,full:full.count>=5 ? median(full):nil)
    }
}

/// Regularized, standardized least squares with an unpenalized centered
/// intercept. Separate full and head-only models prevent missing pupils from
/// masquerading as centered eyes.
struct GazeRegression:Codable {
    let mean:[Double]
    let scale:[Double]
    let xWeights:[Double]
    let yWeights:[Double]
    let bias:Point
    func predict(_ vector:[Double])->Point? {
        guard vector.count==mean.count,mean.count==scale.count,mean.count==xWeights.count,mean.count==yWeights.count else{return nil}
        var x=bias.x,y=bias.y
        for i in vector.indices {
            guard scale[i]>0 else{return nil}
            let z=(vector[i]-mean[i])/scale[i]
            x+=z*xWeights[i];y+=z*yWeights[i]
        }
        return x.isFinite && y.isFinite ? Point(x:x,y:y):nil
    }
    func distance(_ a:[Double],_ b:[Double])->Double {
        guard a.count==scale.count,b.count==scale.count,!scale.isEmpty else{return .infinity}
        var sum=0.0
        for i in scale.indices {let d=(a[i]-b[i])/max(0.001,scale[i]);sum+=d*d}
        return sqrt(sum/Double(scale.count))
    }
    static func fit(_ rows:[([Double],Point)])->Self? {
        guard rows.count>=5,let d=rows.first?.0.count,d>0,d<=12,
              rows.allSatisfy({$0.0.count==d && $0.0.allSatisfy{$0.isFinite} && $0.1.x.isFinite && $0.1.y.isFinite}) else{return nil}
        let n=Double(rows.count)
        let mean=(0..<d).map { i in rows.reduce(0.0){$0+$1.0[i]}/n }
        let scales=(0..<d).map {i -> Double in
            let variance=rows.reduce(0.0){sum,row in let v=row.0[i]-mean[i];return sum+v*v}/n
            return max(i==5 ? 0.06:0.025,sqrt(variance))
        }
        let bias=Point(x:rows.reduce(0.0){$0+$1.1.x}/n,y:rows.reduce(0.0){$0+$1.1.y}/n)
        var a=Array(repeating:Array(repeating:0.0,count:d+2),count:d)
        for (v,p) in rows {
            let z=(0..<d).map{(v[$0]-mean[$0])/scales[$0]}
            for i in 0..<d {
                for j in 0..<d {a[i][j]+=z[i]*z[j]}
                a[i][d]+=z[i]*(p.x-bias.x);a[i][d+1]+=z[i]*(p.y-bias.y)
            }
        }
        for i in 0..<d {a[i][i]+=0.28}
        for i in 0..<d {
            guard let pivot=(i..<d).max(by:{abs(a[$0][i])<abs(a[$1][i])}),abs(a[pivot][i])>1e-10 else{return nil}
            if pivot != i {a.swapAt(i,pivot)}
            let divisor=a[i][i]
            for j in i..<(d+2) {a[i][j]/=divisor}
            for k in 0..<d where k != i {
                let q=a[k][i]
                for j in i..<(d+2) {a[k][j]-=q*a[i][j]}
            }
        }
        return Self(mean:mean,scale:scales,xWeights:a.map{$0[d]},yWeights:a.map{$0[d+1]},bias:bias)
    }
}
struct GazeCalibration:Codable {
    let displays:[GazeDisplay]
    let points:[GazeCalibrationPoint]
    let headModel:GazeRegression
    let fullModel:GazeRegression?
    let crossCheckPoints:Double
    var keyboard:[Double]?
    var desktop:GazeDesktop {GazeDesktop(displays)}
    static func fit(displays:[GazeDisplay],points:[GazeCalibrationPoint])->Self? {
        guard !displays.isEmpty,points.count>=9 else{return nil}
        let heads=points.map{($0.head,$0.target)}
        let full=points.compactMap { point -> ([Double],Point)? in point.full.map{($0,point.target)} }
        guard let h=GazeRegression.fit(heads) else{return nil}
        let f=full.count>=8 ? GazeRegression.fit(full):nil
        let rows=f != nil ? full:heads
        let desk=GazeDesktop(displays)
        var errors:[Double]=[]
        // Leave one whole target out, not individual frames of the same target.
        for i in rows.indices {
            let train=rows.enumerated().filter{$0.offset != i}.map{$0.element}
            if let m=GazeRegression.fit(train),let p=m.predict(rows[i].0) {
                errors.append(hypot((p.x-rows[i].1.x)*desk.width,(p.y-rows[i].1.y)*desk.height))
            }
        }
        let error=errors.isEmpty ? max(desk.width,desk.height):errors.reduce(0,+)/Double(errors.count)
        return Self(displays:displays,points:points,headModel:h,fullModel:f,crossCheckPoints:error,keyboard:nil)
    }
    func classify(_ p:Point)->(GazeState,GazeDisplay?,Point?) {
        let g=desktop.global(p)
        for d in displays {
            let q=d.local(g)
            if (0...1).contains(q.x),(0...1).contains(q.y) {return (.screen,d,q)}
        }
        if p.y>1{return (.below,nil,nil)}
        if p.y<0{return (.above,nil,nil)}
        if p.x<0{return (.left,nil,nil)}
        if p.x>1{return (.right,nil,nil)}
        return (.gap,nil,nil)
    }
    func estimate(_ o:GazeObservation?,time:Double)->GazeSample {
        guard let o=o,let head=o.head else{return GazeSample(t:time,state:.lost,quality:.none,observation:o)}
        let full=o.full.flatMap{fullModel?.predict($0)}
        let quality:GazeQuality=full != nil ? .pupils:.headOnly
        guard let p=full ?? headModel.predict(head) else{return GazeSample(t:time,state:.uncalibrated,quality:.none,observation:o)}
        // Only call it keyboard when the user has explicitly supplied a
        // keyboard reference distinctly closer than any screen target.
        if let keyboard=keyboard {
            let kd=headModel.distance(head,keyboard)
            let sd=points.map{headModel.distance(head,$0.head)}.min() ?? .infinity
            if kd<1.65,kd+0.18<sd*0.78 {
                return GazeSample(t:time,state:.keyboard,quality:quality,desktop:p,observation:o)
            }
        }
        if o.blink{return GazeSample(t:time,state:.blink,quality:.none,observation:o)}
        let (state,d,local)=classify(p)
        return GazeSample(t:time,state:state,quality:quality,desktop:p,displayID:d?.id,local:local,observation:o)
    }
}
struct GazeSample:Codable {
    let t:Double
    let state:GazeState
    let quality:GazeQuality
    var desktop:Point?
    var displayID:UInt32?
    var local:Point?
    var observation:GazeObservation?
}
struct EyeStudy:Codable {
    let schema:Int
    let created:Date
    let displays:[GazeDisplay]
    let calibration:GazeCalibration?
    var samples:[GazeSample]
    var duration:Double
    init(displays:[GazeDisplay],calibration:GazeCalibration?){
        schema=1;created=Date();self.displays=displays;self.calibration=calibration;samples=[];duration=0
    }
    func sample(at time:Double)->GazeSample? {
        guard !samples.isEmpty else{return nil}
        var lo=0,hi=samples.count
        while lo<hi {let m=(lo+hi)/2;if samples[m].t<=time{lo=m+1}else{hi=m}}
        return samples[max(0,lo-1)]
    }
    func valid()->Bool {
        guard schema==1,(1...8).contains(displays.count),
              Set(displays.map{$0.id}).count==displays.count,
              displays.allSatisfy({$0.width.isFinite && $0.height.isFinite && $0.x.isFinite && $0.y.isFinite && $0.width>0 && $0.height>0 && $0.width<20000 && $0.height<20000 && abs($0.x)<100000 && abs($0.y)<100000}),
              samples.count<=72000,duration.isFinite,duration>=0,duration<=3601 else{return false}
        let ids=Set(displays.map{$0.id});var last = -1.0
        for s in samples {
            guard s.t.isFinite,s.t>=0,s.t>=last,s.t<=duration+0.1 else{return false}
            if let d=s.displayID,!ids.contains(d){return false}
            if let p=s.desktop,(!p.x.isFinite || !p.y.isFinite || abs(p.x)>1000 || abs(p.y)>1000){return false}
            if let q=s.local,(!q.x.isFinite || !q.y.isFinite || !(0...1).contains(q.x) || !(0...1).contains(q.y)){return false}
            if s.state == .screen && (s.local==nil || s.displayID==nil){return false}
            last=s.t
        }
        return true
    }
    func csv()->String {
        func n(_ x:Double?)->String{x.map{String(format:"%.6f",locale:Locale(identifier:"en_US_POSIX"),$0)} ?? ""}
        var lines=["time_s,state,quality,display_id,desktop_x,desktop_y,display_u,display_v,head_yaw_rad,head_pitch_rad,head_roll_rad,head_x,head_y,face_scale,pupil_x,pupil_y,left_pupil_x,left_pupil_y,right_pupil_x,right_pupil_y,left_eye,right_eye"]
        for s in samples {
            let o=s.observation
            let coordinates=[n(s.desktop?.x),n(s.desktop?.y),n(s.local?.x),n(s.local?.y)]
            let head=[n(o?.yaw),n(o?.pitch),n(o?.roll),n(o?.headX),n(o?.headY),n(o?.faceScale)]
            let eye=[n(o?.pupilX),n(o?.pupilY),n(o?.leftPupilX),n(o?.leftPupilY),n(o?.rightPupilX),n(o?.rightPupilY),n(o?.leftEye),n(o?.rightEye)]
            lines.append(([n(s.t),s.state.rawValue,s.quality.rawValue,s.displayID.map{String($0)} ?? ""]+coordinates+head+eye).joined(separator:","))
        }
        return lines.joined(separator:"\n")+"\n"
    }
}

struct GazeHeatGrid {
    static let columns=48,rows=32
    var bins:[Double]=Array(repeating:0,count:GazeHeatGrid.columns*GazeHeatGrid.rows)
    mutating func add(_ p:Point,seconds:Double){
        let x=Int(max(0,min(1,p.x))*Double(Self.columns-1))
        let y=Int(max(0,min(1,p.y))*Double(Self.rows-1))
        for j in max(0,y-3)...min(Self.rows-1,y+3) {
            for i in max(0,x-3)...min(Self.columns-1,x+3) {
                let d=Double((i-x)*(i-x)+(j-y)*(j-y))
                bins[j*Self.columns+i]+=seconds*exp(-d/5.0)
            }
        }
    }
    static func build(_ study:EyeStudy,includeHead:Bool)->[UInt32:GazeHeatGrid] {
        var grids=Dictionary(uniqueKeysWithValues:study.displays.map{($0.id,GazeHeatGrid())})
        for i in study.samples.indices {
            let s=study.samples[i]
            guard s.state == .screen,(s.quality == .pupils || (includeHead && s.quality == .headOnly)),let id=s.displayID,let p=s.local else{continue}
            let next=i+1<study.samples.count ? study.samples[i+1].t:study.duration
            let dwell=max(0,min(0.12,next-s.t))
            if var g=grids[id] {g.add(p,seconds:dwell);grids[id]=g}
        }
        return grids
    }
}

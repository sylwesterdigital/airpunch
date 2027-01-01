import Foundation
import CoreGraphics

enum PlayMode: Int, CaseIterable {
    case pads, string, hybrid, bubble, frame, mouthCatch, blinkLaser, gazeLaser, mouthLoop, headBounce
    var title: String {
        switch self {
        case .pads:return "Pads"
        case .string:return "Air String"
        case .hybrid:return "Hybrid"
        case .bubble:return "Soap Bubble"
        case .frame:return "Air Frame"
        case .mouthCatch:return "Bubble Mouth Catch"
        case .blinkLaser:return "Bubble Blink Laser"
        case .gazeLaser:return "3D Gaze Laser"
        case .mouthLoop:return "Bubble Mouth Loop"
        case .headBounce:return "Bubble Head Bounce"
        }
    }
    var usesPads: Bool { self == .pads || self == .hybrid }
    var usesString: Bool { self == .string || self == .hybrid }
    var usesReach: Bool { usesString || self == .frame }
    var usesContact: Bool { usesReach || usesFingerBubble }
    var usesBubble:Bool { usesFingerBubble || self == .mouthLoop || self == .headBounce }
    var usesFingerBubble:Bool { self == .bubble || self == .mouthCatch || self == .blinkLaser || self == .gazeLaser }
    var usesFaceGame:Bool { usesBubble && self != .bubble }
    var usesLaser:Bool { self == .blinkLaser || self == .gazeLaser }
}
enum StringTone: Int, CaseIterable {
    case sine, fm, bass, triangle
    var title: String {
        switch self {
        case .sine:return "Sine"
        case .fm:return "FM glass"
        case .bass:return "Dark bass"
        case .triangle:return "Triangle"
        }
    }
}

/// Isotropic units: 1 = short edge of the video. Physics never depends on
/// window resolution, letterboxing, a stretched x axis, or camera mirroring.
struct MotionVector: Equatable {
    var x:Double
    var y:Double
    static let zero=MotionVector(x:0,y:0)
    static func + (a:MotionVector,b:MotionVector)->MotionVector {MotionVector(x:a.x+b.x,y:a.y+b.y)}
    static func - (a:MotionVector,b:MotionVector)->MotionVector {MotionVector(x:a.x-b.x,y:a.y-b.y)}
    static func * (a:MotionVector,b:Double)->MotionVector {MotionVector(x:a.x*b,y:a.y*b)}
    static func / (a:MotionVector,b:Double)->MotionVector {MotionVector(x:a.x/b,y:a.y/b)}
    var length:Double {hypot(x,y)}
    func rotated(_ angle:Double)->MotionVector {MotionVector(x:x*cos(angle)-y*sin(angle),y:x*sin(angle)+y*cos(angle))}
    func dot(_ b:MotionVector)->Double {x*b.x+y*b.y}
    func unit(or fallback:MotionVector)->MotionVector {length>1e-8 ? self/length:fallback}
    func limited(_ limit:Double)->MotionVector {length>limit ? self*(limit/length):self}
    static func size(_ aspect:Double)->MotionVector {MotionVector(x:max(aspect,1),y:max(1/aspect,1))}
    init(x:Double,y:Double){self.x=x;self.y=y}
    init(_ point:Point,aspect:Double) {let s=Self.size(aspect);x=point.x*s.x;y=point.y*s.y}
    func point(aspect:Double)->Point {let s=Self.size(aspect);return Point(x:x/s.x,y:y/s.y)}
}
struct TipDisk {
    let center:MotionVector
    let radius:Double
}
enum FingerContact {
    /// Vision estimates a landmark rather than a skin boundary. Extend along
    /// the distal bone by a bounded amount and give the contact a visible
    /// radius. The raw joint remains available for skeleton and pad tracking.
    static func disk(_ stick:Stick,aspect:Double,tolerance:Double)->TipDisk {
        let tip=MotionVector(stick.tip,aspect:aspect)
        let bone=tip-MotionVector(stick.base,aspect:aspect)
        let extensionLength=min(0.025,bone.length*0.28)
        let center=tip+bone.unit(or:.zero)*extensionLength
        let r=max(0.008,min(0.072,tolerance*0.5+min(0.012,bone.length*0.12)))
        return TipDisk(center:center,radius:r)
    }
    static func touching(_ a:TipDisk,_ b:TipDisk)->Bool {
        (a.center-b.center).length<=a.radius+b.radius
    }
    /// Earliest time of intersection of a swept relative point and a disk.
    /// Also handles already-overlapping points without dividing by zero.
    static func timeOfImpact(start:MotionVector,delta:MotionVector,radius:Double)->Double? {
        let c=start.dot(start)-radius*radius
        if c<=0{return 0}
        let a=delta.dot(delta),b=start.dot(delta)
        guard a>1e-12,b<0 else{return nil}
        let discriminant=b*b-a*c
        guard discriminant>=0 else{return nil}
        let t=(-b-sqrt(discriminant))/a
        return (0...1).contains(t) ? t:nil
    }
    static func swept(_ oldA:TipDisk,_ oldB:TipDisk,_ a:TipDisk,_ b:TipDisk)->Bool {
        let start=oldA.center-oldB.center
        let end=a.center-b.center
        let radius=max(oldA.radius+oldB.radius,a.radius+b.radius)
        return timeOfImpact(start:start,delta:end-start,radius:radius) != nil
    }
    static func pitch(distance:Double,contact:Double,reach:Double)->Double {
        let t=max(0,min(1,(distance-contact)/max(0.01,reach-contact)))
        return 440*pow(2.0,-3*t)
    }
}
struct StringLink {
    let a: Point
    let b: Point
    let distance: Double
    let frequency: Double
}
final class StringGesture {
    private var pair:[StickID]=[]
    private var previous:[TipDisk]=[]
    private var previousIDs:[StickID]=[]
    private var previousTime:Double=0
    private var lastGood:Double=0
    private(set) var link:StringLink?
    var reach:Double=0.625 {didSet{reset()}}
    var tolerance:Double=0.08 {didSet{reset()}}
    func reset(){pair=[];previous=[];previousIDs=[];previousTime=0;lastGood=0;link=nil}
    static func indexes(_ sticks:[Stick])->[Stick] {
        let sorted=sticks.filter{$0.id.finger == .index && $0.tip.x.isFinite && $0.tip.y.isFinite && $0.base.x.isFinite && $0.base.y.isFinite}.sorted{$0.id.hand < $1.id.hand}
        guard let first=sorted.first,let second=sorted.first(where:{$0.id.hand != first.id.hand}) else{return []}
        return [first,second]
    }
    static func distance(_ sticks:[Stick],aspect:Double)->Double? {
        let tips=indexes(sticks)
        guard tips.count==2,aspect.isFinite,aspect>0 else{return nil}
        return tips[0].tip.distance(to:tips[1].tip,aspect:aspect)
    }
    func update(_ sticks:[Stick],aspect:Double,time:Double=0,scale:Double=1)->StringLink? {
        let tips=Self.indexes(sticks)
        guard aspect.isFinite,aspect>0,reach.isFinite,reach>0.01 else{reset();return nil}
        guard tips.count==2 else {
            previous=[];previousIDs=[]
            if link != nil,time>lastGood,time-lastGood<=0.18{return link}
            reset();return nil
        }
        let ids=tips.map{$0.id}
        let factor=PerspectiveScale.bounded(scale)
        let effectiveReach=reach*factor
        let disks=tips.map{FingerContact.disk($0,aspect:aspect,tolerance:tolerance*factor)}
        let d=(disks[0].center-disks[1].center).length
        let touching=FingerContact.touching(disks[0],disks[1])
        let swept=previous.count==2 && previousIDs==ids && time>previousTime && time-previousTime<=0.20 &&
            FingerContact.swept(previous[0],previous[1],disks[0],disks[1])
        previous=disks;previousIDs=ids;previousTime=time
        if !pair.isEmpty && ids != pair {reset();return nil}
        if d>effectiveReach {reset();return nil}
        if pair.isEmpty {
            guard touching || swept else{return nil}
            pair=ids
        }
        lastGood=time
        let frequency=FingerContact.pitch(distance:d,contact:disks[0].radius+disks[1].radius,reach:effectiveReach)
        let state=StringLink(a:disks[0].center.point(aspect:aspect),b:disks[1].center.point(aspect:aspect),
                             distance:d/factor,frequency:frequency)
        link=state
        return state
    }
}
struct FrameLink {
    let vertices:[Point]
    let frequencies:[Double] // top, right, bottom, left
    let span:Double
    var pans:[Double] {
        guard vertices.count==4 else{return [0,0,0,0]}
        return (0..<4).map { i in
            let midpoint=(vertices[i].x+vertices[(i+1)%4].x)/2
            return StereoPosition.pan(midpoint)
        }
    }
}
final class FrameGesture {
    private var ids:[StickID]=[]
    private var lastGood:Double=0
    private(set) var link:FrameLink?
    private(set) var popped=false
    var reach:Double=0.84 {didSet{reset()}}
    var tolerance:Double=0.08 {didSet{reset()}}
    func reset(){ids=[];lastGood=0;link=nil;popped=false}
    static func corners(_ sticks:[Stick])->[Stick] {
        let indexes=StringGesture.indexes(sticks)
        guard indexes.count==2,
              let a=sticks.first(where:{$0.id.hand==indexes[0].id.hand && $0.id.finger == .thumb}),
              let b=sticks.first(where:{$0.id.hand==indexes[1].id.hand && $0.id.finger == .thumb}) else{return []}
        return [indexes[0],indexes[1],b,a]
    }
    func update(_ sticks:[Stick],aspect:Double,time:Double=0,scale:Double=1)->FrameLink? {
        popped=false
        var corners=Self.corners(sticks)
        guard aspect.isFinite,aspect>0,reach.isFinite,reach>0.01 else{reset();return nil}
        guard corners.count==4 else {
            if link != nil,time>lastGood,time-lastGood<=0.18{return link}
            reset();return nil
        }
        // At creation, order the sides by their visible hand bases; preserve
        // those voice identities throughout the gesture even if hands cross.
        if ids.isEmpty {
            let left=corners[0].base.x+corners[3].base.x
            let right=corners[1].base.x+corners[2].base.x
            if left>right {corners=[corners[1],corners[0],corners[3],corners[2]]}
        } else {
            let ordered=ids.compactMap { id in corners.first(where:{$0.id==id}) }
            guard ordered.count==4 else{reset();return nil}
            corners=ordered
        }
        let currentIDs=corners.map{$0.id}
        let factor=PerspectiveScale.bounded(scale)
        let effectiveReach=reach*factor
        let disks=corners.map{FingerContact.disk($0,aspect:aspect,tolerance:tolerance*factor)}
        let positions=disks.map{$0.center}
        var span=0.0
        for i in 0..<4 {for j in (i+1)..<4 {span=max(span,(positions[i]-positions[j]).length)}}
        if span>effectiveReach {
            let wasLinked=link != nil
            reset();popped=wasLinked;return nil
        }
        if ids.isEmpty {
            guard FingerContact.touching(disks[0],disks[1]),FingerContact.touching(disks[2],disks[3]) else{return nil}
            ids=currentIDs
        }
        lastGood=time
        var frequencies:[Double]=[]
        for i in 0..<4 {
            let j=(i+1)%4
            let d=(positions[i]-positions[j]).length
            frequencies.append(FingerContact.pitch(distance:d,contact:disks[i].radius+disks[j].radius,reach:effectiveReach))
        }
        let state=FrameLink(vertices:positions.map{$0.point(aspect:aspect)},frequencies:frequencies,span:span/factor)
        link=state;return state
    }
}

struct BubbleBounce {
    let finger:Bool
    let strength:Double
    var head=false
}
/// A tracked fingertip acts like a kinematic infinite-mass moving
/// collider. Reflect the bubble's relative velocity about the normal and
/// restore the collider's velocity. Swept relative contact prevents tunneling.
final class BubblePhysics {
    private struct Track {
        var from:MotionVector
        var to:MotionVector
        var velocity:MotionVector
        var radius:Double
        var time:Double
    }
    private var tracks:[StickID:Track]=[:]
    private struct HeadTrack {
        var from:MotionVector
        var to:MotionVector
        var velocity:MotionVector
        var oval:HeadOval
        var time:Double
    }
    private var headTrack:HeadTrack?
    var headOval:HeadOval? {headTrack?.oval}
    private struct Collision {
        let a:MotionVector
        let b:MotionVector
        let velocity:MotionVector
        let rx:Double
        let ry:Double
        let angle:Double
        let head:Bool
        func local(_ v:MotionVector)->MotionVector {
            let q=v.rotated(-angle)
            return MotionVector(x:q.x/rx,y:q.y/ry)
        }
        func surface(_ v:MotionVector, fallback:MotionVector)->(MotionVector,MotionVector) {
            let unit=local(v).unit(or:local(fallback).unit(or:MotionVector(x:1,y:0)))
            let point=MotionVector(x:unit.x*rx,y:unit.y*ry).rotated(angle)
            let normal=MotionVector(x:unit.x/rx,y:unit.y/ry).rotated(angle).unit(or:MotionVector(x:1,y:0))
            return (point,normal)
        }
    }
    private(set) var aspect=1.0
    private(set) var position=MotionVector(x:0.5,y:0.46)
    private(set) var velocity=MotionVector(x:0.38,y:0.27)
    let radius=0.055
    var tolerance=0.08
    func reset(aspect:Double,position:Point=Point(x:0.50,y:0.46),velocity:MotionVector=MotionVector(x:0.38,y:0.27)) {
        self.aspect=aspect.isFinite && aspect>0 ? aspect:1
        self.position=MotionVector(position,aspect:self.aspect)
        self.velocity=velocity;tracks=[:];headTrack=nil
    }
    func clearFingers(){tracks=[:]}
    func clearHead(){headTrack=nil}
    func updateHead(_ oval:HeadOval?,aspect:Double,time:Double){
        guard let oval=oval else{clearHead();return}
        if abs(self.aspect-aspect)>0.001 {reset(aspect:aspect)}
        let old=headTrack,dt=time-(old?.time ?? time)
        let valid=old != nil && dt>0.002 && dt<=0.25
        let start=valid ? (old?.from ?? oval.center):oval.center
        let speed=valid ? ((oval.center-(old?.to ?? oval.center))/dt).limited(2.8):.zero
        headTrack=HeadTrack(from:start,to:oval.center,velocity:speed,oval:oval,time:time)
    }
    func updateFingers(_ sticks:[Stick],aspect:Double,time:Double) {
        if abs(self.aspect-aspect)>0.001 {reset(aspect:aspect)}
        var next:[StickID:Track]=[:]
        for stick in sticks where stick.id.finger == .index {
            let disk=FingerContact.disk(stick,aspect:self.aspect,tolerance:tolerance)
            let old=tracks[stick.id]
            let dt=time-(old?.time ?? time)
            let valid=old != nil && dt>0.002 && dt<=0.25
            let start=valid ? (old?.from ?? disk.center):disk.center
            let speed=valid ? ((disk.center-(old?.to ?? disk.center))/dt).limited(3.0):.zero
            next[stick.id]=Track(from:start,to:disk.center,velocity:speed,radius:disk.radius,time:time)
        }
        tracks=next
    }
    var center:Point {position.point(aspect:aspect)}
    func step(dt:Double,aspect:Double,time:Double,holdSamples:Bool=false)->[BubbleBounce] {
        guard dt.isFinite,dt>0,aspect.isFinite,aspect>0 else{return []}
        if abs(self.aspect-aspect)>0.001 {reset(aspect:aspect)}
        if !holdSamples {tracks=tracks.filter{time-$0.value.time<=0.20}}
        if let head=headTrack,time-head.time>0.25 {headTrack=nil}
        let size=MotionVector.size(aspect)
        let count=4
        let h=min(dt,0.075)/Double(count)
        var events:[BubbleBounce]=[]
        for substep in 0..<count {
            let u0=Double(substep)/Double(count),u1=Double(substep+1)/Double(count)
            let start=position
            let travel=velocity*h
            var earliest=2.0
            var hit:Collision?
            func consider(_ obstacle:Collision) {
                let relativeDelta=travel-(obstacle.b-obstacle.a)
                if let t=FingerContact.timeOfImpact(start:obstacle.local(start-obstacle.a),delta:obstacle.local(relativeDelta),radius:1),t<earliest {
                    earliest=t;hit=obstacle
                }
            }
            for track in tracks.values {
                let movement=track.to-track.from
                let a=track.from+movement*u0,b=track.from+movement*u1,r=radius+track.radius
                consider(Collision(a:a,b:b,velocity:track.velocity,rx:r,ry:r,angle:0,head:false))
            }
            if let track=headTrack {
                let movement=track.to-track.from
                consider(Collision(a:track.from+movement*u0,b:track.from+movement*u1,velocity:track.velocity,
                                   rx:track.oval.rx+radius,ry:track.oval.ry+radius,angle:track.oval.angle,head:true))
            }
            if let obstacle=hit {
                let contact=obstacle.a+(obstacle.b-obstacle.a)*earliest
                let ballAtContact=start+travel*earliest
                let relative=velocity-obstacle.velocity
                let (surface,normal)=obstacle.surface(ballAtContact-contact,fallback:MotionVector.zero-relative)
                let closing=relative.dot(normal)
                if closing < -0.001 {
                    velocity=(velocity-normal*(1.92*closing)).limited(2.5)
                    events.append(BubbleBounce(finger:!obstacle.head,strength:min(1,max(0.15,-closing/1.8)),head:obstacle.head))
                }
                position=contact+surface+normal*0.001+velocity*(h*(1-earliest))
                let overlap=position-obstacle.b
                if obstacle.local(overlap).length<1 {
                    let (boundary,n)=obstacle.surface(overlap,fallback:normal)
                    position=obstacle.b+boundary+n*0.001
                }
            } else {position=start+travel}
            var wall=false
            if position.x<radius {position.x=radius;if velocity.x<0{velocity.x = -velocity.x;wall=true}}
            if position.x>size.x-radius {position.x=size.x-radius;if velocity.x>0{velocity.x = -velocity.x;wall=true}}
            if position.y<radius {position.y=radius;if velocity.y<0{velocity.y = -velocity.y;wall=true}}
            if position.y>size.y-radius {position.y=size.y-radius;if velocity.y>0{velocity.y = -velocity.y;wall=true}}
            if wall {events.append(BubbleBounce(finger:false,strength:min(1,max(0.12,velocity.length/2.0))))}
            if velocity.length<0.16 {velocity=velocity.unit(or:MotionVector(x:0.8,y:0.6))*0.16}
        }
        // A camera displacement is consumed once, not replayed every UI tick.
        for id in Array(tracks.keys) {
            if var track=tracks[id] {track.from=track.to;track.velocity = .zero;tracks[id]=track}
        }
        if var track=headTrack {track.from=track.to;track.velocity = .zero;headTrack=track}
        return events
    }
}
struct MotionPose {
    var body: [[Point]] = []
    var face: [[Point]] = []
    var leftEye: Double?
    var rightEye: Double?
    var mouth: Double?
    var leftEyeCenter:Point?
    var rightEyeCenter:Point?
    var noseCenter:Point?
    var mouthCenter:Point?
    var mouthRadiusX:Double=0
    var mouthRadiusY:Double=0
    var faceScale:Double?
    var faceCenter:Point?
    var faceRadiusX:Double=0
    var faceRadiusY:Double=0
    var faceContour:[Point]=[]
    var yaw:Double?
    var pitch:Double?
    var roll:Double?
    var leftPupil:Point?
    var rightPupil:Point?
    var leftEyeWidth:Double=0
    var rightEyeWidth:Double=0
    var gazeImageEnabled=false
    var leftImageEye:GazeEyeMeasurement?
    var rightImageEye:GazeEyeMeasurement?
    var sourceAspect:Double?
    var bodyUpdated=false
    var summary: String {
        func eye(_ value:Double?) -> String {
            guard let value=value else{return "—"}
            return value<0.16 ? "CLOSED" : "OPEN"
        }
        let m=mouth.map{$0>0.21 ? "OPEN":"CLOSED"} ?? "—"
        return "EYE L \(eye(leftEye))  R \(eye(rightEye))   MOUTH \(m)"
    }
    func mirrored() -> MotionPose {
        var result=self
        func flip(_ paths:[[Point]]) -> [[Point]] {
            paths.map{$0.map{Point(x:1-$0.x,y:$0.y)}}
        }
        result.body=flip(body);result.face=flip(face)
        func flipPoint(_ p:Point?)->Point? {p.map{Point(x:1-$0.x,y:$0.y)}}
        result.leftEyeCenter=flipPoint(leftEyeCenter);result.rightEyeCenter=flipPoint(rightEyeCenter)
        result.noseCenter=flipPoint(noseCenter);result.mouthCenter=flipPoint(mouthCenter)
        result.faceCenter=flipPoint(faceCenter);result.faceContour=faceContour.map{Point(x:1-$0.x,y:$0.y)}
        result.leftPupil=flipPoint(leftPupil);result.rightPupil=flipPoint(rightPupil)
        result.yaw=yaw.map{-$0};result.roll=roll.map{-$0}
        return result
    }
}

enum StereoPosition {
    static func pan(_ x:Double)->Double {x.isFinite ? max(-1,min(1,2*x-1)):0}
}

/// Relative projection estimate, not a depth sensor. A palm reference is
/// preferred; a face reference is learned at the same relative scale and used
/// if hands are briefly unavailable. Do not change the reference as users move.
final class PerspectiveScale {
    private var handReference:Double?
    private var faceReference:Double?
    private var hand:Double?
    private var face:Double?
    private var handTime = -Double.infinity
    private var faceTime = -Double.infinity
    private(set) var factor=1.0
    private(set) var source="WAIT"
    static func bounded(_ value:Double)->Double {value.isFinite ? max(0.40,min(3.5,value)):1}
    func reset(){
        handReference=nil;faceReference=nil;hand=nil;face=nil
        handTime = -Double.infinity;faceTime = -Double.infinity;factor=1;source="WAIT"
    }
    func observeHand(_ size:Double?,time:Double){
        guard let size=size,size.isFinite,size>0.015,size<1.8 else{return}
        if handReference==nil {handReference=size/factor}
        hand=size;handTime=time
    }
    func observeFace(_ size:Double?,time:Double){
        guard let size=size,size.isFinite,size>0.015,size<1.8 else{return}
        if faceReference==nil {faceReference=size/factor}
        face=size;faceTime=time
    }
    @discardableResult func update(time:Double)->Double {
        var h:Double?=nil,f:Double?=nil
        if time-handTime<=0.28,let current=hand,let reference=handReference {h=Self.bounded(current/reference)}
        if time-faceTime<=0.45,let current=face,let reference=faceReference {f=Self.bounded(current/reference)}
        let target:Double
        if let h=h {
            if let f=f,abs(h-f)/max(h,f)<0.23 {target=h*0.84+f*0.16;source="HAND+FACE"}
            else{target=h;source="HAND"}
        }else if let f=f {target=f;source="FACE"}
        else {source=handReference==nil && faceReference==nil ? "WAIT":"HOLD";return factor}
        // Faster expansion protects an existing string when approaching the
        // camera. Slow downward response reduces false pops from foreshortening.
        factor += (target-factor)*(target>factor ? 1.0:0.40)
        factor=Self.bounded(factor)
        return factor
    }
}

struct EyeBeam {
    let start:Point
    var end:Point
    var hit=false
    var time:Double=0
    var projected3D=false
}
/// Blink on the open-to-closed edge, not on every closed frame. Each eye
/// learns a comfortable open aperture; disappearance clears the armed state.
struct BlinkGate {
    private var baseline:Double?
    private var armed=false
    private var lastShot = -Double.infinity
    mutating func reset(){baseline=nil;armed=false;lastShot = -Double.infinity}
    mutating func observe(_ ratio:Double?,time:Double)->Bool {
        guard let ratio=ratio,ratio.isFinite,ratio>=0,ratio<1 else{armed=false;return false}
        if baseline==nil {
            if ratio>=0.16 {baseline=ratio;armed=true}
            return false
        }
        let open=baseline ?? 0.24
        if ratio>=max(0.14,open*0.76) {
            baseline=open*0.93+ratio*0.07
            armed=true;return false
        }
        if ratio<=max(0.055,min(0.17,open*0.60)),armed {
            armed=false
            if time-lastShot>=0.22 {lastShot=time;return true}
        }
        return false
    }
}

final class FaceArcade {
    private var left=BlinkGate(),right=BlinkGate()
    private(set) var pose:MotionPose?
    private(set) var mouthOpen=false
    private(set) var score=0
    private(set) var preview:[EyeBeam]=[]
    private(set) var shots:[EyeBeam]=[]
    private(set) var lastFace = -Double.infinity
    private var lastScore = -Double.infinity
    func reset(){clearTracking();score=0;shots=[];lastScore = -Double.infinity}
    func clearTracking(){pose=nil;mouthOpen=false;preview=[];left.reset();right.reset();lastFace = -Double.infinity}
    func expire(time:Double){
        if time-lastFace>0.30{clearTracking()}
        shots=shots.filter{time-$0.time<0.24}
    }
    static func aim(_ pose:MotionPose,aspect:Double)->[EyeBeam] {
        guard let a=pose.leftEyeCenter,let b=pose.rightEyeCenter,let nose=pose.noseCenter else{return []}
        let av=MotionVector(a,aspect:aspect),bv=MotionVector(b,aspect:aspect)
        let mid=(av+bv)*0.5
        // From nose toward the eye midpoint: a visible head-directed ray.
        // This is a 2D head/tilt control, not an assertion of eye gaze.
        let direction=(mid-MotionVector(nose,aspect:aspect)).unit(or:MotionVector(x:0,y:-1))
        let size=MotionVector.size(aspect)
        return [a,b].map { p in
            let v=MotionVector(p,aspect:aspect)
            var t=4.0*max(size.x,size.y)
            if direction.x>1e-6{t=min(t,(size.x-v.x)/direction.x)}
            if direction.x < -1e-6{t=min(t,-v.x/direction.x)}
            if direction.y>1e-6{t=min(t,(size.y-v.y)/direction.y)}
            if direction.y < -1e-6{t=min(t,-v.y/direction.y)}
            return EyeBeam(start:p,end:(v+direction*max(0,t)).point(aspect:aspect))
        }
    }
    /// Returns shot count and whether this bubble was popped. Both eyes may
    /// shoot, but one frame can score at most one point.
    func observe(_ pose:MotionPose,aspect:Double,time:Double,bubble:Point?,radius:Double,laser:Bool)->(Int,Bool){
        guard pose.mouthCenter != nil || (pose.leftEyeCenter != nil && pose.rightEyeCenter != nil) else{clearTracking();return (0,false)}
        if time-lastFace>0.30{left.reset();right.reset();mouthOpen=false}
        self.pose=pose;lastFace=time
        if let value=pose.mouth,pose.mouthCenter != nil {
            if value>=0.19 {mouthOpen=true}
            else if value<=0.125 {mouthOpen=false}
        }else{mouthOpen=false}
        preview=laser ? Self.aim(pose,aspect:aspect):[]
        guard laser,preview.count==2 else{left.reset();right.reset();return (0,false)}
        let fires=[left.observe(pose.leftEye,time:time),right.observe(pose.rightEye,time:time)]
        var count=0,popped=false
        for i in 0..<2 where fires[i] {
            var beam=preview[i];beam.time=time;count+=1
            if let bubble=bubble,!popped,time-lastScore>0.2 {
                let origin=MotionVector(beam.start,aspect:aspect)
                let end=MotionVector(beam.end,aspect:aspect)
                let delta=end-origin
                if let t=FingerContact.timeOfImpact(start:origin-MotionVector(bubble,aspect:aspect),delta:delta,radius:radius){
                    beam.end=(origin+delta*t).point(aspect:aspect);beam.hit=true;popped=true
                    score+=1;lastScore=time
                }
            }
            shots.append(beam)
        }
        shots=Array(shots.suffix(8))
        return (count,popped)
    }
    func catchBubble(from:Point,to:Point,radius:Double,aspect:Double,time:Double)->Bool {
        guard mouthOpen,time-lastFace<=0.30,time-lastScore>0.35,let pose=pose,let center=pose.mouthCenter,
              pose.mouthRadiusX>0,pose.mouthRadiusY>0 else{return false}
        let size=MotionVector.size(aspect)
        // The mouth contour's projected bounding ellipse is expanded by the
        // bubble radius. A sweep covers movement between physics ticks.
        let rx=max(0.004,pose.mouthRadiusX*size.x)+radius
        let ry=max(0.004,pose.mouthRadiusY*size.y)+radius
        func relative(_ p:Point)->MotionVector {MotionVector(x:(p.x-center.x)*size.x/rx,y:(p.y-center.y)*size.y/ry)}
        let a=relative(from),b=relative(to)
        guard FingerContact.timeOfImpact(start:a,delta:b-a,radius:1) != nil else{return false}
        lastScore=time;score+=1;return true
    }
    static func respawn(awayFrom p:Point)->(Point,MotionVector) {
        let x=p.x<0.5 ? 0.82:0.18
        let y=p.y<0.5 ? 0.80:0.20
        return (Point(x:x,y:y),MotionVector(x:x>0.5 ? -0.40:0.40,y:y>0.5 ? -0.28:0.28))
    }
}

/// A rotated ellipse fitted to Vision's face box and cheek/chin contour.
/// The upper arc is an estimate of the forehead, not hair segmentation.
struct HeadOval {
    let center:MotionVector
    let rx:Double
    let ry:Double
    let angle:Double
    static func from(_ pose:MotionPose,aspect:Double)->HeadOval? {
        guard let center=pose.faceCenter,pose.faceRadiusX>0.035,pose.faceRadiusY>0.035 else{return nil}
        let size=MotionVector.size(aspect)
        let origin=MotionVector(center,aspect:aspect)
        let tilt=GazeGeometry.roll(pose,aspect:aspect)
        let angle=max(-Double.pi/2,min(Double.pi/2,tilt))
        let local=pose.faceContour.map{(MotionVector($0,aspect:aspect)-origin).rotated(-angle)}
        let boxX=pose.faceRadiusX*size.x,boxY=pose.faceRadiusY*size.y
        let xMin=local.map{$0.x}.min() ?? -boxX,xMax=local.map{$0.x}.max() ?? boxX
        let bottom=local.map{$0.y}.max() ?? boxY
        let width=max(boxX*0.68,min(boxX*1.12,(xMax-xMin)*0.56))
        let top = -boxY*0.90
        let chin=max(boxY*0.70,min(boxY*1.10,bottom))
        let middle=MotionVector(x:(xMin+xMax)*0.5,y:(top+chin)*0.5).limited(boxY*0.36)
        return HeadOval(center:origin+middle.rotated(angle),rx:width,ry:max(boxY*0.65,(chin-top)*0.5),angle:angle)
    }
    func outline(aspect:Double)->[Point] {
        (0...64).map { i in
            let t=2*Double.pi*Double(i)/64
            return (center+MotionVector(x:rx*cos(t),y:ry*sin(t)).rotated(angle)).point(aspect:aspect)
        }
    }
}

/// Camera-space coordinates, +x right, +y down, +z away from the camera.
/// Depth is virtual and derived from apparent face size, not measured by Vision.
struct CameraPoint3 {
    var x:Double
    var y:Double
    var z:Double
    static func + (a:Self,b:Self)->Self {Self(x:a.x+b.x,y:a.y+b.y,z:a.z+b.z)}
    static func - (a:Self,b:Self)->Self {Self(x:a.x-b.x,y:a.y-b.y,z:a.z-b.z)}
    static func * (a:Self,b:Double)->Self {Self(x:a.x*b,y:a.y*b,z:a.z*b)}
    func dot(_ b:Self)->Double {x*b.x+y*b.y+z*b.z}
    var length:Double {sqrt(dot(self))}
    func unit()->Self {let d=length;return d>1e-8 ? self*(1/d):Self(x:0,y:0,z:-1)}
}
struct VirtualCamera {
    let aspect:Double
    let focal=0.85 // focal length in short-edge image units
    func unproject(_ p:Point,depth:Double)->CameraPoint3 {
        let s=MotionVector.size(aspect)
        return CameraPoint3(x:(p.x-0.5)*s.x*depth/focal,y:(p.y-0.5)*s.y*depth/focal,z:depth)
    }
    func project(_ p:CameraPoint3)->Point {
        let s=MotionVector.size(aspect),z=max(0.025,p.z)
        return Point(x:0.5+p.x*focal/(z*s.x),y:0.5+p.y*focal/(z*s.y))
    }
    func depth(_ pose:MotionPose)->Double {
        let width=max(0.035,pose.faceRadiusX*2*MotionVector.size(aspect).x)
        // Normalized virtual head width; the distance is explicitly approximate.
        return max(0.24,min(4,0.16*focal/width))
    }
}
struct GazeRay {
    let origin:CameraPoint3
    let direction:CameraPoint3
    let targetDepth:Double
    let camera:VirtualCamera
    var length:Double {min(origin.z*6,max(0,(origin.z-targetDepth)/max(0.06,-direction.z)))}
    var end:CameraPoint3 {origin+direction*length}
    var beam:EyeBeam {EyeBeam(start:camera.project(origin),end:camera.project(end),projected3D:true)}
    /// A genuine virtual 3D ray/sphere intersection, in front of the eyes.
    func hit(_ center:Point,radius:Double)->Point? {
        let sphere=camera.unproject(center,depth:targetDepth)
        let r=radius*targetDepth/camera.focal
        let relative=origin-sphere
        let b=relative.dot(direction),c=relative.dot(relative)-r*r
        let disc=b*b-c
        guard disc>=0 else{return nil}
        let near = -b-sqrt(disc),far = -b+sqrt(disc)
        let t=near>=0 ? near:far
        guard t>=0,t<=length+r, (origin+direction*t).z>0.025 else{return nil}
        return camera.project(origin+direction*t)
    }
}
struct EyeAimSample {
    var offset:MotionVector
    var yaw:Double
    var pitch:Double
    static let centered=EyeAimSample(offset:.zero,yaw:0,pitch:0)
}
enum GazeGeometry {
    static func roll(_ pose:MotionPose,aspect:Double)->Double {
        if let r=pose.roll,r.isFinite{return -r}
        guard let a=pose.leftEyeCenter,let b=pose.rightEyeCenter else{return 0}
        let d=MotionVector(b,aspect:aspect)-MotionVector(a,aspect:aspect)
        let v=d.x>=0 ? d:MotionVector.zero-d
        return atan2(v.y,v.x)
    }
    static func eyeSample(center:Point,pupil:Point?,width:Double,roll:Double,aspect:Double)->EyeAimSample? {
        guard let pupil=pupil,width>0.007 else{return nil}
        let offset=MotionVector(pupil,aspect:aspect)-MotionVector(center,aspect:aspect)
        let local=offset.rotated(-roll)
        // Reject displaced/occluded pupil estimates instead of throwing the beam.
        guard abs(local.x)<width*0.53,abs(local.y)<width*0.38 else{return nil}
        return EyeAimSample(offset:local,yaw:max(-0.42,min(0.42,local.x/width*1.5)),
                            pitch:max(-0.31,min(0.31,local.y/width*1.7)))
    }
    static func ray(_ pose:MotionPose,center:Point,eye:EyeAimSample,aspect:Double)->GazeRay {
        let camera=VirtualCamera(aspect:aspect),depth=camera.depth(pose)
        let r=roll(pose,aspect:aspect)
        let eyeVector=MotionVector(center,aspect:aspect)+eye.offset.rotated(r)
        // Compose eye rotation, local head roll, pitch and yaw. The forward
        // vector points out of the face, toward the virtual foreground plane.
        var estimatedYaw=0.0,estimatedPitch=0.0
        if let a=pose.leftEyeCenter,let b=pose.rightEyeCenter,let nose=pose.noseCenter {
            let av=MotionVector(a,aspect:aspect),bv=MotionVector(b,aspect:aspect)
            let mid=(av+bv)*0.5
            let localNose=(MotionVector(nose,aspect:aspect)-mid).rotated(-r)
            estimatedYaw=max(-0.60,min(0.60,localNose.x/max(0.03,(av-bv).length)*1.7))
            if let mouth=pose.mouthCenter {
                let localMouth=(MotionVector(mouth,aspect:aspect)-mid).rotated(-r)
                if localMouth.y>0.03 {estimatedPitch=max(-0.45,min(0.45,(localNose.y/localMouth.y-0.5)*1.6))}
            }
        }
        let yaw=max(-1.17,min(1.17,pose.yaw ?? estimatedYaw))
        let pitch=max(-1.05,min(1.05,pose.pitch ?? estimatedPitch))
        let local=CameraPoint3(x:sin(eye.yaw)*cos(eye.pitch),y:sin(eye.pitch),z:-cos(eye.yaw)*cos(eye.pitch))
        let rolled=MotionVector(x:local.x,y:local.y).rotated(r)
        let pitched=CameraPoint3(x:rolled.x,y:rolled.y*cos(pitch)-local.z*sin(pitch),z:rolled.y*sin(pitch)+local.z*cos(pitch))
        let turned=CameraPoint3(x:pitched.x*cos(yaw)-pitched.z*sin(yaw),y:pitched.y,z:pitched.x*sin(yaw)+pitched.z*cos(yaw))
        let direction=CameraPoint3(x:turned.x,y:turned.y,z:min(-0.06,turned.z)).unit()
        return GazeRay(origin:camera.unproject(eyeVector.point(aspect:aspect),depth:depth),
                       direction:direction,targetDepth:depth*0.48,camera:camera)
    }
}

/// Cache each eye's last reliable open-eye pupil offset. Vision's pupil
/// observation is often inaccurate during the blink that triggers the shot.
final class GazeArcade {
    private var gates=[BlinkGate(),BlinkGate()]
    private var cached:[EyeAimSample?]=[nil,nil]
    private var cachedAt=[-Double.infinity,-Double.infinity]
    private var lastFace = -Double.infinity
    private var lastScore = -Double.infinity
    private(set) var preview:[EyeBeam]=[]
    private(set) var shots:[EyeBeam]=[]
    private(set) var score=0
    private(set) var usesPupils=false
    func clearTracking(){
        gates=[BlinkGate(),BlinkGate()];cached=[nil,nil];cachedAt=[-Double.infinity,-Double.infinity]
        preview=[];usesPupils=false;lastFace = -Double.infinity
    }
    func reset(){clearTracking();shots=[];score=0;lastScore = -Double.infinity}
    func expire(time:Double){
        if time-lastFace>0.30{clearTracking()}
        shots=shots.filter{time-$0.time<0.25}
    }
    func observe(_ pose:MotionPose,aspect:Double,time:Double,bubble:Point,radius:Double)->(Int,Bool){
        guard let left=pose.leftEyeCenter,let right=pose.rightEyeCenter,pose.faceCenter != nil else{clearTracking();return(0,false)}
        if time-lastFace>0.30{clearTracking()}
        lastFace=time
        let centers=[left,right],pupils=[pose.leftPupil,pose.rightPupil]
        let widths=[pose.leftEyeWidth,pose.rightEyeWidth],ratios=[pose.leftEye,pose.rightEye]
        let r=GazeGeometry.roll(pose,aspect:aspect)
        var rays:[GazeRay]=[]
        var firing:[Bool]=[]
        usesPupils=false
        for i in 0..<2 {
            if let ratio=ratios[i],ratio>=0.16,let sample=GazeGeometry.eyeSample(center:centers[i],pupil:pupils[i],width:widths[i],roll:r,aspect:aspect){
                cached[i]=sample;cachedAt[i]=time
            }
            let sample=time-cachedAt[i]<=0.30 ? cached[i]:nil
            if sample != nil {usesPupils=true}
            rays.append(GazeGeometry.ray(pose,center:centers[i],eye:sample ?? .centered,aspect:aspect))
            firing.append(gates[i].observe(ratios[i],time:time))
        }
        preview=rays.map{$0.beam}
        var count=0,popped=false
        for i in 0..<2 where firing[i]{
            var beam=preview[i];beam.time=time;count+=1
            if !popped,time-lastScore>0.2,let point=rays[i].hit(bubble,radius:radius){
                beam.end=point;beam.hit=true;popped=true;score+=1;lastScore=time
            }
            shots.append(beam)
        }
        shots=Array(shots.suffix(8))
        return(count,popped)
    }
}

/// The exact same virtual bubble alternates between held and flying. It can
/// only be released on a newly opened mouth, and cannot catch itself at birth.
final class MouthBubbleCycle {
    private(set) var held=true
    private(set) var score=0
    private(set) var mouthOpen=false
    private(set) var pose:MotionPose?
    private(set) var armed=false
    private var closedSinceRelease=false
    private var departed=false
    private var lastFace = -Double.infinity
    private var launchedAt = -Double.infinity
    private var mouthFrom:Point?
    func reset(){held=true;score=0;closedSinceRelease=false;departed=false;launchedAt = -Double.infinity;clearTracking()}
    func clearTracking(){pose=nil;mouthOpen=false;armed=false;lastFace = -Double.infinity;closedSinceRelease=false;mouthFrom=nil}
    func expire(time:Double){if time-lastFace>0.30 {clearTracking()}}
    func observe(_ next:MotionPose,aspect:Double,time:Double)->(Point,MotionVector)? {
        guard let center=next.mouthCenter,let ratio=next.mouth else{clearTracking();return nil}
        if time-lastFace>0.30{clearTracking()}
        if mouthFrom==nil {mouthFrom=pose?.mouthCenter ?? center}
        pose=next;lastFace=time
        if ratio<=0.125 {
            mouthOpen=false
            if held {armed=true}else{closedSinceRelease=true}
        }else if ratio>=0.19{mouthOpen=true}
        guard held,armed,mouthOpen else{return nil}
        held=false;armed=false;closedSinceRelease=false;departed=false;launchedAt=time;mouthFrom=center
        // Default launch goes gently upward. Turning the head steers release.
        let side=sin(next.yaw ?? 0)*0.80
        let up = -0.52+sin(next.pitch ?? 0)*0.60
        let vector=MotionVector(x:side,y:up).unit(or:MotionVector(x:0,y:-1))*0.57
        return(center,vector)
    }
    func catchBubble(from:Point,to:Point,radius:Double,aspect:Double,time:Double)->Bool {
        guard !held,time-lastFace<=0.30,let pose=pose,let center=pose.mouthCenter else{return false}
        let size=MotionVector.size(aspect)
        let rx=max(0.008,pose.mouthRadiusX*size.x)+radius,ry=max(0.008,pose.mouthRadiusY*size.y)+radius
        func relative(_ p:Point,to mouth:Point)->MotionVector{
            MotionVector(x:(p.x-mouth.x)*size.x/rx,y:(p.y-mouth.y)*size.y/ry)
        }
        let a=relative(from,to:mouthFrom ?? center),b=relative(to,to:center)
        mouthFrom=center
        if !departed {
            if b.length>1.18{departed=true}
            return false
        }
        guard closedSinceRelease,mouthOpen,time-launchedAt>0.38,
              FingerContact.timeOfImpact(start:a,delta:b-a,radius:1) != nil else{return false}
        held=true;armed=false;closedSinceRelease=false;departed=false;score+=1
        return true
    }
}

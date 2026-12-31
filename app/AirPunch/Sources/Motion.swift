import Foundation
import CoreGraphics

enum PlayMode: Int, CaseIterable {
    case pads, string, hybrid, bubble, frame
    var title: String {
        switch self {
        case .pads:return "Pads"
        case .string:return "Air String"
        case .hybrid:return "Hybrid"
        case .bubble:return "Soap Bubble"
        case .frame:return "Air Frame"
        }
    }
    var usesPads: Bool { self == .pads || self == .hybrid }
    var usesString: Bool { self == .string || self == .hybrid }
    var usesReach: Bool { usesString || self == .frame }
    var usesContact: Bool { usesReach || self == .bubble }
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
    func update(_ sticks:[Stick],aspect:Double,time:Double=0)->StringLink? {
        let tips=Self.indexes(sticks)
        guard aspect.isFinite,aspect>0,reach.isFinite,reach>0.01 else{reset();return nil}
        guard tips.count==2 else {
            previous=[];previousIDs=[]
            if link != nil,time>lastGood,time-lastGood<=0.18{return link}
            reset();return nil
        }
        let ids=tips.map{$0.id}
        let disks=tips.map{FingerContact.disk($0,aspect:aspect,tolerance:tolerance)}
        let d=(disks[0].center-disks[1].center).length
        let touching=FingerContact.touching(disks[0],disks[1])
        let swept=previous.count==2 && previousIDs==ids && time>previousTime && time-previousTime<=0.20 &&
            FingerContact.swept(previous[0],previous[1],disks[0],disks[1])
        previous=disks;previousIDs=ids;previousTime=time
        if !pair.isEmpty && ids != pair {reset();return nil}
        if d>reach {reset();return nil}
        if pair.isEmpty {
            guard touching || swept else{return nil}
            pair=ids
        }
        lastGood=time
        let frequency=FingerContact.pitch(distance:d,contact:disks[0].radius+disks[1].radius,reach:reach)
        let state=StringLink(a:disks[0].center.point(aspect:aspect),b:disks[1].center.point(aspect:aspect),
                             distance:d,frequency:frequency)
        link=state
        return state
    }
}
struct FrameLink {
    let vertices:[Point]
    let frequencies:[Double] // top, right, bottom, left
    let span:Double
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
    func update(_ sticks:[Stick],aspect:Double,time:Double=0)->FrameLink? {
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
        let disks=corners.map{FingerContact.disk($0,aspect:aspect,tolerance:tolerance)}
        let positions=disks.map{$0.center}
        var span=0.0
        for i in 0..<4 {for j in (i+1)..<4 {span=max(span,(positions[i]-positions[j]).length)}}
        if span>reach {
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
            frequencies.append(FingerContact.pitch(distance:d,contact:disks[i].radius+disks[j].radius,reach:reach))
        }
        let state=FrameLink(vertices:positions.map{$0.point(aspect:aspect)},frequencies:frequencies,span:span)
        link=state;return state
    }
}

struct BubbleBounce {
    let finger:Bool
    let strength:Double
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
    private(set) var aspect=1.0
    private(set) var position=MotionVector(x:0.5,y:0.46)
    private(set) var velocity=MotionVector(x:0.38,y:0.27)
    let radius=0.055
    var tolerance=0.08
    func reset(aspect:Double,position:Point=Point(x:0.50,y:0.46),velocity:MotionVector=MotionVector(x:0.38,y:0.27)) {
        self.aspect=aspect.isFinite && aspect>0 ? aspect:1
        self.position=MotionVector(position,aspect:self.aspect)
        self.velocity=velocity;tracks=[:]
    }
    func clearFingers(){tracks=[:]}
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
        let size=MotionVector.size(aspect)
        let count=4
        let h=min(dt,0.075)/Double(count)
        var events:[BubbleBounce]=[]
        for substep in 0..<count {
            let u0=Double(substep)/Double(count),u1=Double(substep+1)/Double(count)
            let start=position
            let travel=velocity*h
            var earliest=2.0
            var hit:(Track,MotionVector,MotionVector,Double)?
            for track in tracks.values {
                let movement=track.to-track.from
                let a=track.from+movement*u0,b=track.from+movement*u1
                let relativeDelta=travel-(b-a)
                let r=radius+track.radius
                if let t=FingerContact.timeOfImpact(start:start-a,delta:relativeDelta,radius:r),t<earliest {
                    earliest=t;hit=(track,a,b,r)
                }
            }
            if let (track,a,b,r)=hit {
                let contact=a+(b-a)*earliest
                let ballAtContact=start+travel*earliest
                let relative=velocity-track.velocity
                let normal=(ballAtContact-contact).unit(or:(MotionVector.zero-relative).unit(or:MotionVector(x:1,y:0)))
                let closing=relative.dot(normal)
                if closing < -0.001 {
                    velocity=(velocity-normal*(1.92*closing)).limited(2.5)
                    events.append(BubbleBounce(finger:true,strength:min(1,max(0.15,-closing/1.8))))
                }
                // Continue for the remaining substep and remove penetration
                // against the moving fingertip's end position.
                position=contact+normal*(r+0.001)+velocity*(h*(1-earliest))
                let overlap=position-b
                if overlap.length<r {position=b+overlap.unit(or:normal)*(r+0.001)}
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
        return events
    }
}
struct MotionPose {
    var body: [[Point]] = []
    var face: [[Point]] = []
    var leftEye: Double?
    var rightEye: Double?
    var mouth: Double?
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
        return result
    }
}

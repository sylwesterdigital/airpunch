import Foundation
import CoreGraphics

enum PlayMode: Int, CaseIterable {
    case pads, string, hybrid
    var title: String {
        switch self { case .pads: return "Pads"; case .string: return "Air String"; case .hybrid: return "Hybrid" }
    }
    var usesPads: Bool { self != .string }
    var usesString: Bool { self != .pads }
}
enum StringTone: Int, CaseIterable {
    case sine, fm, bass
    var title: String {
        switch self { case .sine: return "Sine"; case .fm: return "FM glass"; case .bass: return "Dark bass" }
    }
}
struct StringLink {
    let a: Point
    let b: Point
    let distance: Double
    let frequency: Double
}
/// A pair of distinct tracked index fingers must come close before a string
/// can form. Once latched it stretches until the break limit or tracking loss.
final class StringGesture {
    private var pair: [StickID] = []
    private(set) var link: StringLink?
    var reach: Double = 0.25 { didSet { reset() } }
    var contact: Double { max(0.008,min(0.028,reach*0.16)) }
    func reset() { pair=[];link=nil }
    static func indexes(_ sticks:[Stick]) -> [Stick] {
        let sorted=sticks.filter{$0.id.finger == .index && $0.tip.x.isFinite && $0.tip.y.isFinite}.sorted{$0.id.hand < $1.id.hand}
        guard let first=sorted.first,let second=sorted.first(where:{$0.id.hand != first.id.hand}) else{return []}
        return [first,second]
    }
    static func distance(_ sticks:[Stick],aspect:Double) -> Double? {
        let tips=indexes(sticks)
        guard tips.count==2,aspect.isFinite,aspect>0 else{return nil}
        return tips[0].tip.distance(to:tips[1].tip,aspect:aspect)
    }
    func update(_ sticks:[Stick],aspect:Double) -> StringLink? {
        let tips=Self.indexes(sticks)
        guard tips.count==2,let d=Self.distance(tips,aspect:aspect),d.isFinite,reach.isFinite,reach>contact else{reset();return nil}
        let ids=tips.map{$0.id}
        if !pair.isEmpty && ids != pair { reset();return nil }
        if pair.isEmpty {
            guard d<=contact else{return nil}
            pair=ids
        }
        guard d<=reach else{reset();return nil}
        // Tight string = higher pitch. Stretching lowers it by three octaves.
        let t=max(0,min(1,(d-contact)/(reach-contact)))
        let frequency=440.0*pow(2.0,-3.0*t)
        let state=StringLink(a:tips[0].tip,b:tips[1].tip,distance:d,frequency:frequency)
        link=state
        return state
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

import Foundation
import CoreGraphics

enum Finger: String, CaseIterable, Codable {
    case index, middle, thumb, ring, little
    var title: String { rawValue.capitalized }
}
enum Voice: String, CaseIterable, Codable {
    case kick, click, bell, zap, wood, snare, reese, fmBass, acid, metallic
    // Voice names are stable serialized identifiers.
    var title: String {
        switch self {
        case .reese:return "Reese bass"
        case .fmBass:return "FM bass"
        case .acid:return "Acid stab"
        case .metallic:return "Metallic hit"
        default:return rawValue.capitalized
        }
    }
}
struct Point: Codable, Equatable {
    var x: Double; var y: Double
    var cg: CGPoint { CGPoint(x: x, y: y) }
    func distance(to b: Point, aspect: Double) -> Double {
        let sx = max(aspect, 1), sy = max(1/aspect, 1)
        return hypot((x-b.x)*sx, (y-b.y)*sy)
    }
}
struct Pad: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var center: Point
    var radius: Double = 0.09 // fraction of short edge, not of width
    var voice: Voice
    var finger: Finger? = .index // nil = any finger
    var color: Int
    static var defaults: [Pad] {
        [Pad(name: "KICK", center: Point(x: 0.23,y: 0.68), voice: .kick,color: 0),
         Pad(name: "CLICK", center: Point(x: 0.40,y: 0.38), voice: .click,color: 1),
         Pad(name: "BELL", center: Point(x: 0.60,y: 0.38), voice: .bell,color: 2),
         Pad(name: "ZAP", center: Point(x: 0.77,y: 0.68), voice: .zap,color: 3)]
    }
}
struct StickID: Hashable, Codable { var hand: Int; var finger: Finger }
struct Stick: Codable {
    var id: StickID
    var tip: Point
    var base: Point
}
struct Hit { var pad: UUID; var velocity: Double; var time: Double; var finger: StickID? = nil }

/// All coordinates match the displayed image, with y increasing downwards.
/// Distances and pad radii are expressed in image-short-edge units.
final class HitEngine {
    private struct Sample { var p: Point; var t: Double }
    private struct Contact: Hashable { var stick: StickID; var pad: UUID }
    private var last: [StickID: Sample] = [:]
    private var disarmed: Set<Contact> = []
    private var lastHit: [Contact: Double] = [:]
    var cooldown = 0.095
    var minimumSpeed = 0.12
    func reset() { last.removeAll(); disarmed.removeAll(); lastHit.removeAll() }
    static func intersects(_ a: Point, _ b: Point, center: Point, radius: Double, aspect: Double) -> Bool {
        let sx = max(aspect, 1), sy = max(1/aspect, 1)
        let ax = (a.x-center.x)*sx, ay = (a.y-center.y)*sy
        let dx = (b.x-a.x)*sx, dy = (b.y-a.y)*sy
        let length = dx*dx+dy*dy
        let u = length > 0 ? max(0,min(1,-(ax*dx+ay*dy)/length)) : 0
        return hypot(ax+u*dx,ay+u*dy) <= radius
    }
    func update(sticks: [Stick], pads: [Pad], time: Double, aspect: Double) -> [Hit] {
        guard aspect.isFinite, aspect > 0, time.isFinite else { reset(); return [] }
        let ids = Set(sticks.map { $0.id }), padIDs = Set(pads.map { $0.id })
        last = last.filter { ids.contains($0.key) }
        disarmed = Set(disarmed.filter { ids.contains($0.stick) && padIDs.contains($0.pad) })
        lastHit = lastHit.filter { ids.contains($0.key.stick) && padIDs.contains($0.key.pad) }
        var hits: [Hit] = []
        for stick in sticks {
            let previous = last[stick.id]
            last[stick.id] = Sample(p: stick.tip,t: time)
            for pad in pads where pad.finger == nil || pad.finger == stick.id.finger {
                let key = Contact(stick: stick.id,pad: pad.id)
                let distance = stick.tip.distance(to: pad.center,aspect: aspect)
                guard let prev = previous, time > prev.t, time-prev.t <= 0.20 else {
                    if distance <= pad.radius+0.025 { disarmed.insert(key) } else { disarmed.remove(key) }
                    continue // never strike from a newly detected or reacquired fingertip
                }
                if disarmed.contains(key) {
                    if distance > pad.radius+0.025 { disarmed.remove(key) }
                    continue
                }
                let speed = prev.p.distance(to: stick.tip,aspect: aspect)/(time-prev.t)
                // Avoid retriggering while resting or if a slow entry doesn't qualify.
                let startedOutside = prev.p.distance(to: pad.center,aspect: aspect) > pad.radius
                if startedOutside && Self.intersects(prev.p,stick.tip,center: pad.center,radius: pad.radius,aspect: aspect) {
                    if speed >= minimumSpeed && time-(lastHit[key] ?? -.infinity) >= cooldown {
                        hits.append(Hit(pad: pad.id,velocity: max(0.18,min(1,speed/3.0)),time: time,finger: stick.id))
                        lastHit[key] = time
                    }
                    disarmed.insert(key)
                } else if distance <= pad.radius { disarmed.insert(key) }
            }
        }
        return hits
    }
}

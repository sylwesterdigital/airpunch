import AppKit
import QuartzCore

let padColors: [NSColor] = [
    NSColor(srgbRed:0.32,green:0.89,blue:0.78,alpha:1),
    NSColor(srgbRed:0.95,green:0.79,blue:0.32,alpha:1),
    NSColor(srgbRed:0.61,green:0.67,blue:1,alpha:1),
    NSColor(srgbRed:1,green:0.40,blue:0.55,alpha:1),
    NSColor(srgbRed:0.56,green:0.91,blue:0.39,alpha:1),
    NSColor(srgbRed:0.37,green:0.70,blue:1,alpha:1)]
func padColor(_ pad: Pad) -> NSColor { padColors[(pad.color % padColors.count + padColors.count) % padColors.count] }

final class Stage: NSView {
    var pads: [Pad] = [] { didSet { needsDisplay=true } }
    var sticks: [Stick] = [] { didSet { needsDisplay=true } }
    var mode:PlayMode = .pads {didSet{needsDisplay=true}}
    var link:StringLink? {didSet{needsDisplay=true}}
    var pose:MotionPose? {didSet{needsDisplay=true}}
    var handBones:[[Point]]=[] {didSet{needsDisplay=true}}
    var aspect = 16.0/9.0 { didSet { needsDisplay=true } }
    var hasVideo = false { didSet { needsDisplay=true } }
    var selected: UUID? { didSet { needsDisplay=true } }
    var editing = false { didSet { needsDisplay=true } }
    var demo = false { didSet { needsDisplay=true } }
    var flashes: [UUID:Double] = [:]
    var onSelect: ((UUID)->Void)?
    var onMove: ((UUID,Point)->Void)?
    var onMouse: ((Point?)->Void)?
    private var dragging: UUID?
    private var offset = Point(x:0,y:0)
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    var imageRect: CGRect { videoRect(in:bounds,aspect:aspect) }
    func viewPoint(_ p: Point) -> CGPoint {
        let r=imageRect; return CGPoint(x:r.minX+p.x*r.width,y:r.minY+p.y*r.height)
    }
    func mapped(_ p: CGPoint) -> Point? {
        let r=imageRect
        guard r.width>0,r.height>0,r.contains(p) else { return nil }
        return Point(x:(p.x-r.minX)/r.width,y:(p.y-r.minY)/r.height)
    }
    func radius(_ pad: Pad) -> CGFloat { min(imageRect.width,imageRect.height)*pad.radius }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking=tracking { removeTrackingArea(tracking) }
        let t=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(t); tracking=t
    }
    private func text(_ value:String,at point:CGPoint,color:NSColor,size:CGFloat=11,weight:NSFont.Weight = .semibold,center:Bool=false) {
        let str=NSAttributedString(string:value,attributes:[.foregroundColor:color,.font:NSFont.monospacedSystemFont(ofSize:size,weight:weight)])
        let s=str.size(); str.draw(at:CGPoint(x:point.x-(center ? s.width/2 : 0),y:point.y))
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let rect=imageRect
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:rect).addClip()
        if !hasVideo {
            NSColor(srgbRed:0.045,green:0.072,blue:0.09,alpha:1).setFill(); NSBezierPath(rect:rect).fill()
            NSColor.white.withAlphaComponent(0.055).setStroke()
            let grid=NSBezierPath(); grid.lineWidth=1
            for i in 1..<12 { let x=rect.minX+rect.width*CGFloat(i)/12; grid.move(to:CGPoint(x:x,y:rect.minY)); grid.line(to:CGPoint(x:x,y:rect.maxY)) }
            for i in 1..<8 { let y=rect.minY+rect.height*CGFloat(i)/8; grid.move(to:CGPoint(x:rect.minX,y:y)); grid.line(to:CGPoint(x:rect.maxX,y:y)) }
            grid.stroke()
            text("CHOOSE A VIDEO SOURCE",at:CGPoint(x:rect.midX,y:rect.minY+24),color:.white.withAlphaComponent(0.64),size:12,center:true)
            text("or enable Mouse demo to play",at:CGPoint(x:rect.midX,y:rect.minY+45),color:.white.withAlphaComponent(0.43),center:true)
        }
        func drawBones(_ paths:[[Point]],color:NSColor,width:CGFloat,joints:Bool) {
            color.withAlphaComponent(0.85).setStroke()
            for points in paths where points.count>1 {
                let path=NSBezierPath();path.lineWidth=width;path.lineCapStyle = .round
                path.move(to:viewPoint(points[0]))
                for p in points.dropFirst(){path.line(to:viewPoint(p))}
                path.stroke()
                if joints {
                    color.setFill()
                    for p in points {
                        let v=viewPoint(p)
                        NSBezierPath(ovalIn:CGRect(x:v.x-2.5,y:v.y-2.5,width:5,height:5)).fill()
                    }
                }
            }
        }
        if let pose=pose {
            drawBones(pose.body,color:NSColor(srgbRed:0.35,green:0.88,blue:1,alpha:1),width:2.4,joints:true)
            drawBones(pose.face,color:NSColor.systemPink,width:1.6,joints:false)
            if !pose.face.isEmpty {
                let top=CGPoint(x:rect.minX+12,y:rect.minY+12)
                let badgeRect=CGRect(x:top.x-5,y:top.y-4,width:min(rect.width-14,335),height:24)
                NSColor.black.withAlphaComponent(0.75).setFill();NSBezierPath(roundedRect:badgeRect,xRadius:5,yRadius:5).fill()
                text(pose.summary,at:top,color:.white,size:10)
            }
        }
        drawBones(handBones,color:NSColor(srgbRed:0.28,green:0.94,blue:0.75,alpha:1),width:1.8,joints:true)
        let now=CACurrentMediaTime()
        for pad in pads where mode.usesPads {
            let p=viewPoint(pad.center),r=radius(pad),c=padColor(pad)
            let energy=max(0,1-(now-(flashes[pad.id] ?? -100))/0.28)
            let ring=NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
            c.withAlphaComponent(0.13+energy*0.42).setFill(); ring.fill()
            if energy>0 {
                let a=r*(1+0.55*(1-energy))
                c.withAlphaComponent(energy*0.65).setStroke()
                let halo=NSBezierPath(ovalIn:CGRect(x:p.x-a,y:p.y-a,width:a*2,height:a*2)); halo.lineWidth=3; halo.stroke()
            }
            NSColor.black.withAlphaComponent(0.65).setStroke(); ring.lineWidth=5; ring.stroke()
            c.withAlphaComponent(0.85).setStroke(); ring.lineWidth=editing && selected==pad.id ? 4 : 2.5; ring.stroke()
            let inner=NSBezierPath(ovalIn:CGRect(x:p.x-r*0.72,y:p.y-r*0.72,width:r*1.44,height:r*1.44))
            c.withAlphaComponent(0.43).setStroke();inner.lineWidth=1;inner.stroke()
            c.setFill();NSBezierPath(ovalIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)).fill()
            let label=pad.name+" · "+(pad.finger?.title.uppercased() ?? "ANY")
            text(label,at:CGPoint(x:p.x,y:p.y+r+7),color:c,size:11,center:true)
        }
        let mappedFingers=Set(pads.compactMap{$0.finger}),any=pads.contains{$0.finger==nil}
        for stick in sticks where (mode.usesPads && (any || mappedFingers.contains(stick.id.finger))) || (mode.usesString && stick.id.finger == .index) || demo {
            let a=viewPoint(stick.base),tip=viewPoint(stick.tip)
            let color=stick.id.hand%2==0 ? NSColor(srgbRed:0.33,green:0.92,blue:1,alpha:1) : NSColor(srgbRed:1,green:0.79,blue:0.43,alpha:1)
            let path=NSBezierPath();path.lineCapStyle = .round;path.move(to:a);path.line(to:tip)
            NSColor.black.withAlphaComponent(0.72).setStroke();path.lineWidth=11;path.stroke()
            color.setStroke();path.lineWidth=6;path.stroke()
            NSColor.white.setFill();NSBezierPath(ovalIn:CGRect(x:tip.x-4,y:tip.y-4,width:8,height:8)).fill()
        }
        if mode.usesString {
            let c=NSColor(srgbRed:0.78,green:1,blue:0.22,alpha:1)
            let tips=StringGesture.indexes(sticks)
            for tip in tips {
                let p=viewPoint(tip.tip)
                c.withAlphaComponent(0.9).setStroke()
                let ring=NSBezierPath(ovalIn:CGRect(x:p.x-11,y:p.y-11,width:22,height:22))
                ring.lineWidth=2;ring.stroke()
            }
            if let link=link {
                let a=viewPoint(link.a),b=viewPoint(link.b)
                let dx=b.x-a.x,dy=b.y-a.y,length=hypot(dx,dy)
                let nx=length>1 ? -dy/length:0,ny=length>1 ? dx/length:1
                let wave=NSBezierPath();wave.move(to:a);wave.lineCapStyle = .round
                let amplitude=min(13.0,length*0.20)
                for i in 1...40 {
                    let u=CGFloat(i)/40
                    let oscillation=sin(u*CGFloat.pi*6+CGFloat(now*12))*sin(u*CGFloat.pi)*amplitude
                    wave.line(to:CGPoint(x:a.x+dx*u+nx*oscillation,y:a.y+dy*u+ny*oscillation))
                }
                for (width,alpha) in [(CGFloat(15),CGFloat(0.12)),(CGFloat(7),CGFloat(0.32)),(CGFloat(2.8),CGFloat(1))] {
                    c.withAlphaComponent(alpha).setStroke();wave.lineWidth=width;wave.stroke()
                }
                let labelPoint=CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2-29)
                text(String(format:"%.0f HZ",link.frequency),at:labelPoint,color:c,size:13,weight:.bold,center:true)
            } else if demo && tips.isEmpty {
                let p=viewPoint(Point(x:0.5,y:0.5))
                c.setStroke();let marker=NSBezierPath(ovalIn:CGRect(x:p.x-11,y:p.y-11,width:22,height:22))
                marker.lineWidth=2;marker.stroke()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    override func mouseDown(with event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil)
        guard let norm=mapped(p) else { return }
        if editing,let pad=pads.reversed().first(where:{ norm.distance(to:$0.center,aspect:aspect)<=$0.radius }) {
            dragging=pad.id;offset=Point(x:norm.x-pad.center.x,y:norm.y-pad.center.y);onSelect?(pad.id)
        } else if demo { onMouse?(norm) }
    }
    override func mouseDragged(with event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil),r=imageRect
        guard r.width>0,r.height>0 else { return }
        if editing,let id=dragging,let pad=pads.first(where:{$0.id==id}) {
            let rx=pad.radius/max(aspect,1),ry=pad.radius/max(1/aspect,1)
            onMove?(id,Point(x:max(rx,min(1-rx,(p.x-r.minX)/r.width-offset.x)),y:max(ry,min(1-ry,(p.y-r.minY)/r.height-offset.y))))
        } else if demo { onMouse?(mapped(p)) }
    }
    override func mouseUp(with event:NSEvent) { dragging=nil }
    override func mouseMoved(with event:NSEvent) { if demo && !editing { onMouse?(mapped(convert(event.locationInWindow,from:nil))) } }
    override func mouseExited(with event:NSEvent) { if demo { onMouse?(nil) } }
}

/// Five-second hit activity strip: each strike is one colored velocity stem.
final class HitTimeline: NSView {
    var hits:[Hit]=[]
    var colors:[UUID:NSColor]=[:]
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        let rect=bounds.insetBy(dx:3,dy:3)
        guard rect.width>0,rect.height>0 else{return}
        NSColor.black.withAlphaComponent(0.23).setFill()
        NSBezierPath(roundedRect:bounds,xRadius:5,yRadius:5).fill()
        let axis=NSBezierPath()
        for i in 0...5 {
            let x=rect.minX+rect.width*CGFloat(i)/5
            axis.move(to:CGPoint(x:x,y:rect.minY));axis.line(to:CGPoint(x:x,y:rect.maxY))
        }
        NSColor.white.withAlphaComponent(0.09).setStroke();axis.lineWidth=1;axis.stroke()
        let now=CACurrentMediaTime()
        for hit in hits {
            let age=now-hit.time
            guard age>=0,age<=5 else{continue}
            let x=rect.maxX-rect.width*age/5
            let h=4+(rect.height-5)*hit.velocity
            let line=NSBezierPath();line.move(to:CGPoint(x:x,y:rect.maxY));line.line(to:CGPoint(x:x,y:rect.maxY-h))
            (colors[hit.pad] ?? NSColor.white).withAlphaComponent(0.85).setStroke()
            line.lineCapStyle = .round;line.lineWidth=3;line.stroke()
        }
    }
}

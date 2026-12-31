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
    var frameLink:FrameLink? {didSet{needsDisplay=true}}
    var frameBurst:(FrameLink,Double)?
    var contactTolerance=0.08 {didSet{needsDisplay=true}}
    var bubbleCenter:Point? {didSet{needsDisplay=true}}
    var bubbleVelocity=MotionVector.zero
    var bubbleRadius=0.055
    var bubbleFlash=0.0
    var arcadePose:MotionPose? {didSet{needsDisplay=true}}
    var mouthOpen=false
    var eyePreview:[EyeBeam]=[]
    var eyeShots:[EyeBeam]=[]
    var arcadeScore=0
    var headOval:HeadOval?
    var heldBubble:Point?
    var arcadeBurst:(Point,Double)?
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
            text(mode.usesFaceGame ? "face tracking needs a camera or video":"or enable Mouse demo to play",at:CGPoint(x:rect.midX,y:rect.minY+45),color:.white.withAlphaComponent(0.43),center:true)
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
        for stick in sticks where (mode.usesPads && (any || mappedFingers.contains(stick.id.finger))) || (mode.usesContact && (stick.id.finger == .index || (mode == .frame && stick.id.finger == .thumb))) || demo {
            let a=viewPoint(stick.base),tip=viewPoint(stick.tip)
            let color=stick.id.hand%2==0 ? NSColor(srgbRed:0.33,green:0.92,blue:1,alpha:1) : NSColor(srgbRed:1,green:0.79,blue:0.43,alpha:1)
            let path=NSBezierPath();path.lineCapStyle = .round;path.move(to:a);path.line(to:tip)
            NSColor.black.withAlphaComponent(0.72).setStroke();path.lineWidth=11;path.stroke()
            color.setStroke();path.lineWidth=6;path.stroke()
            NSColor.white.setFill();NSBezierPath(ovalIn:CGRect(x:tip.x-4,y:tip.y-4,width:8,height:8)).fill()
        }
        let lime=NSColor(srgbRed:0.78,green:1,blue:0.22,alpha:1)
        let edgeColors:[NSColor]=[lime,padColors[0],padColors[3],padColors[2]]
        let shortEdge=min(rect.width,rect.height)
        if mode.usesContact {
            // These are the actual hit disks, not decorative point markers.
            let contacts=sticks.filter{$0.id.finger == .index || (mode == .frame && $0.id.finger == .thumb)}
            for stick in contacts {
                let disk=FingerContact.disk(stick,aspect:aspect,tolerance:contactTolerance)
                let p=viewPoint(disk.center.point(aspect:aspect)),r=CGFloat(disk.radius)*shortEdge
                let c=stick.id.finger == .thumb ? padColors[2]:lime
                let ring=NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
                c.withAlphaComponent(0.095).setFill();ring.fill()
                c.withAlphaComponent(0.72).setStroke();ring.lineWidth=1.5;ring.stroke()
            }
        }
        func wave(_ a:CGPoint,_ b:CGPoint,frequency:Double,color:NSColor,caption:String="") {
            let dx=b.x-a.x,dy=b.y-a.y,length=hypot(dx,dy)
            guard length>1 else{return}
            let nx = -dy/length,ny=dx/length
            let path=NSBezierPath();path.move(to:a);path.lineCapStyle = .round
            let amplitude=min(12.0,length*0.15)
            let speed=CGFloat(8+frequency/30)
            for i in 1...40 {
                let u=CGFloat(i)/40
                let oscillation=sin(u*CGFloat.pi*6+CGFloat(now)*speed)*sin(u*CGFloat.pi)*amplitude
                path.line(to:CGPoint(x:a.x+dx*u+nx*oscillation,y:a.y+dy*u+ny*oscillation))
            }
            for (width,alpha) in [(CGFloat(13),CGFloat(0.13)),(CGFloat(6),CGFloat(0.33)),(CGFloat(2.7),CGFloat(1))] {
                color.withAlphaComponent(alpha).setStroke();path.lineWidth=width;path.stroke()
            }
            if length>40 {
                let labelPoint=CGPoint(x:(a.x+b.x)/2+nx*18,y:(a.y+b.y)/2+ny*18-6)
                text(caption+String(format:"%.0f HZ",frequency),at:labelPoint,color:color,size:11,weight:.bold,center:true)
            }
        }
        if mode.usesString {
            if let link=link {
                wave(viewPoint(link.a),viewPoint(link.b),frequency:link.frequency,color:lime)
            } else if demo && sticks.isEmpty {
                let p=viewPoint(Point(x:0.5,y:0.5))
                lime.setStroke();let marker=NSBezierPath(ovalIn:CGRect(x:p.x-11,y:p.y-11,width:22,height:22))
                marker.lineWidth=2;marker.stroke()
            }
        }
        if mode == .frame {
            if let frame=frameLink,frame.vertices.count==4,frame.frequencies.count==4 {
                let points=frame.vertices.map{viewPoint($0)}
                let shape=NSBezierPath();shape.move(to:points[0])
                for p in points.dropFirst(){shape.line(to:p)}
                shape.close()
                NSColor.white.withAlphaComponent(0.05).setFill();shape.fill()
                let captions=["SIN ","FM ","BASS ","TRI "]
                for i in 0..<4 {
                    let pan=frame.pans[i]
                    let position=abs(pan)<0.04 ? "C " : String(format:"%d%@ ",Int(abs(pan)*100),pan<0 ? "L":"R")
                    wave(points[i],points[(i+1)%4],frequency:frame.frequencies[i],color:edgeColors[i],caption:captions[i]+position)
                }
            }
            if let (burst,stamp)=frameBurst,burst.vertices.count==4,now-stamp<0.45 {
                let t=max(0,min(1,(now-stamp)/0.45))
                let points=burst.vertices.map{viewPoint($0)}
                let center=CGPoint(x:points.reduce(CGFloat(0)){$0+$1.x}/4,y:points.reduce(CGFloat(0)){$0+$1.y}/4)
                for i in 0..<4 {
                    let a=points[i],b=points[(i+1)%4]
                    let shift=CGPoint(x:((a.x+b.x)/2-center.x)*CGFloat(t),y:((a.y+b.y)/2-center.y)*CGFloat(t))
                    let path=NSBezierPath();path.move(to:CGPoint(x:a.x+shift.x,y:a.y+shift.y))
                    path.line(to:CGPoint(x:b.x+shift.x,y:b.y+shift.y))
                    edgeColors[i].withAlphaComponent(1-t).setStroke();path.lineWidth=3;path.stroke()
                }
            }
        }
        if mode == .headBounce,let oval=headOval {
            let points=oval.outline(aspect:aspect).map{viewPoint($0)}
            let outline=NSBezierPath()
            if let first=points.first {
                outline.move(to:first)
                for point in points.dropFirst(){outline.line(to:point)}
                outline.close()
                let c=padColors[0]
                c.withAlphaComponent(0.08).setFill();outline.fill()
                c.withAlphaComponent(0.18).setStroke();outline.lineWidth=10;outline.stroke()
                c.withAlphaComponent(0.92).setStroke();outline.lineWidth=2.8;outline.stroke()
            }
        }
        if mode.usesBubble,let center=bubbleCenter ?? (mode == .mouthLoop ? heldBubble:nil) {
            let isHeld=mode == .mouthLoop && heldBubble != nil && bubbleCenter==nil
            let p=viewPoint(center),r=CGFloat(bubbleRadius)*(isHeld ? 0.42:1.0)*shortEdge
            let oval=NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
            let blue=NSColor(srgbRed:0.24,green:0.88,blue:1,alpha:1)
            let pink=NSColor(srgbRed:1,green:0.45,blue:0.88,alpha:1)
            NSColor.white.withAlphaComponent(0.07).setFill();oval.fill()
            if let gradient=NSGradient(colors:[NSColor.white.withAlphaComponent(0.04),blue.withAlphaComponent(0.08),pink.withAlphaComponent(0.48)]) {
                gradient.draw(in:oval,relativeCenterPosition:NSPoint(x:-0.25,y:-0.25))
            }
            blue.withAlphaComponent(0.95).setStroke();oval.lineWidth=2.5;oval.stroke()
            let inner=NSBezierPath(ovalIn:CGRect(x:p.x-r*0.90,y:p.y-r*0.90,width:r*1.8,height:r*1.8))
            pink.withAlphaComponent(0.5).setStroke();inner.lineWidth=1.4;inner.stroke()
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn:CGRect(x:p.x-r*0.55,y:p.y-r*0.62,width:r*0.39,height:r*0.16)).fill()
            NSColor.white.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn:CGRect(x:p.x+r*0.4,y:p.y+r*0.43,width:r*0.15,height:r*0.08)).fill()
            let v=bubbleVelocity.unit(or:.zero)
            let tail=NSBezierPath();tail.move(to:CGPoint(x:p.x-CGFloat(v.x)*r*1.2,y:p.y-CGFloat(v.y)*r*1.2))
            tail.line(to:CGPoint(x:p.x-CGFloat(v.x)*r*2.1,y:p.y-CGFloat(v.y)*r*2.1))
            if !isHeld {blue.withAlphaComponent(0.38).setStroke();tail.lineWidth=2;tail.lineCapStyle = .round;tail.stroke()}
            if isHeld {
                lime.withAlphaComponent(0.8).setStroke()
                let heldRing=NSBezierPath(ovalIn:CGRect(x:p.x-r*1.16,y:p.y-r*1.16,width:r*2.32,height:r*2.32))
                heldRing.lineWidth=2;heldRing.stroke()
            }
            let flash=max(0,1-(now-bubbleFlash)/0.25)
            if flash>0 {
                let rr=r*(1+CGFloat(1-flash)*0.65)
                blue.withAlphaComponent(flash*0.85).setStroke()
                let glow=NSBezierPath(ovalIn:CGRect(x:p.x-rr,y:p.y-rr,width:rr*2,height:rr*2));glow.lineWidth=3;glow.stroke()
            }
        }
        if mode.usesFaceGame {
            let badge=CGRect(x:rect.maxX-151,y:rect.minY+10,width:139,height:39)
            NSColor.black.withAlphaComponent(0.78).setFill();NSBezierPath(roundedRect:badge,xRadius:7,yRadius:7).fill()
            text(mode == .headBounce ? "HEAD HITS":((mode == .mouthCatch || mode == .mouthLoop) ? "CAUGHT":"POPPED"),at:CGPoint(x:badge.minX+12,y:badge.minY+6),color:lime,size:10)
            text(String(format:"%03d",arcadeScore),at:CGPoint(x:badge.minX+12,y:badge.minY+18),color:.white,size:14,weight:.bold)
            if (mode == .mouthCatch || mode == .mouthLoop),let pose=arcadePose,let center=pose.mouthCenter {
                let p=viewPoint(center),rx=max(5,pose.mouthRadiusX*rect.width),ry=max(3,pose.mouthRadiusY*rect.height)
                let ring=NSBezierPath(ovalIn:CGRect(x:p.x-rx,y:p.y-ry,width:rx*2,height:ry*2))
                let color=mouthOpen ? lime:NSColor.systemPink
                color.withAlphaComponent(0.19).setFill();ring.fill()
                color.setStroke();ring.lineWidth=2.8;ring.stroke()
                text(mode == .mouthLoop && heldBubble != nil ? (mouthOpen ? "CLOSE TO ARM":"OPEN TO RELEASE"):(mouthOpen ? "CATCH":"OPEN"),at:CGPoint(x:p.x,y:p.y+ry+6),color:color,size:11,center:true)
            }
            if mode.usesLaser {
                func drawRay(_ beam:EyeBeam,color:NSColor,width:CGFloat,alpha:CGFloat){
                    let a=viewPoint(beam.start),b=viewPoint(beam.end)
                    let ray=NSBezierPath();ray.move(to:a);ray.line(to:b);ray.lineWidth=width;ray.lineCapStyle = .round
                    if beam.projected3D,width>=3 {
                        let dx=b.x-a.x,dy=b.y-a.y,length=hypot(dx,dy)
                        if length>0.1 {
                            let nx = -dy/length,ny=dx/length
                            let taper=NSBezierPath()
                            let w0=width*0.24,w1=width*0.66
                            taper.move(to:CGPoint(x:a.x+nx*w0,y:a.y+ny*w0))
                            taper.line(to:CGPoint(x:b.x+nx*w1,y:b.y+ny*w1))
                            taper.line(to:CGPoint(x:b.x-nx*w1,y:b.y-ny*w1))
                            taper.line(to:CGPoint(x:a.x-nx*w0,y:a.y-ny*w0));taper.close()
                            color.withAlphaComponent(alpha).setFill();taper.fill()
                        }else{
                            color.withAlphaComponent(alpha).setFill()
                            NSBezierPath(ovalIn:CGRect(x:b.x-width/2,y:b.y-width/2,width:width,height:width)).fill()
                        }
                    }else{
                        color.withAlphaComponent(alpha).setStroke();ray.stroke()
                    }
                }
                for beam in eyePreview {
                    drawRay(beam,color:lime,width:1.4,alpha:0.48)
                    let p=viewPoint(beam.start)
                    let eye=NSBezierPath(ovalIn:CGRect(x:p.x-5,y:p.y-5,width:10,height:10))
                    lime.withAlphaComponent(0.86).setStroke();eye.lineWidth=2;eye.stroke()
                    if beam.projected3D {
                        let target=viewPoint(beam.end)
                        if rect.contains(target){
                            let aim=NSBezierPath(ovalIn:CGRect(x:target.x-8,y:target.y-8,width:16,height:16))
                            aim.move(to:CGPoint(x:target.x-12,y:target.y));aim.line(to:CGPoint(x:target.x+12,y:target.y))
                            aim.move(to:CGPoint(x:target.x,y:target.y-12));aim.line(to:CGPoint(x:target.x,y:target.y+12))
                            lime.withAlphaComponent(0.64).setStroke();aim.lineWidth=1.2;aim.stroke()
                        }
                    }
                }
                for beam in eyeShots {
                    let fade=CGFloat(max(0,1-(now-beam.time)/0.24))
                    let color=beam.hit ? lime:NSColor.systemPink
                    drawRay(beam,color:color,width:16,alpha:fade*0.18)
                    drawRay(beam,color:color,width:6,alpha:fade*0.82)
                    drawRay(beam,color:.white,width:2,alpha:fade)
                }
            }
            if let (center,time)=arcadeBurst,now-time<0.45 {
                let t=CGFloat(max(0,min(1,(now-time)/0.45))),p=viewPoint(center)
                for i in 0..<3 {
                    let r=CGFloat(bubbleRadius)*shortEdge*(0.6+t*(1.5+CGFloat(i)*0.45))
                    let burst=NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
                    [lime,padColors[0],padColors[3]][i].withAlphaComponent((1-t)*0.85).setStroke()
                    burst.lineWidth=2.5;burst.stroke()
                }
                text("+1",at:CGPoint(x:p.x,y:p.y-30-t*23),color:lime.withAlphaComponent(1-t),size:20,weight:.bold,center:true)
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

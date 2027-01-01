import AppKit
import CoreGraphics

private func gazeText(_ string:String,_ p:CGPoint,_ color:NSColor=ink,_ size:CGFloat=12,_ weight:NSFont.Weight = .medium,center:Bool=false) {
    let text=NSAttributedString(string:string,attributes:[.font:NSFont.monospacedSystemFont(ofSize:size,weight:weight),.foregroundColor:color])
    let w=text.size().width
    text.draw(at:CGPoint(x:p.x-(center ? w/2:0),y:p.y))
}
func gazeStateColor(_ state:GazeState)->NSColor {
    switch state {
    case .screen:return accent
    case .keyboard:return .systemOrange
    case .left,.right,.above,.below,.gap:return NSColor(srgbRed:0.74,green:0.55,blue:1,alpha:1)
    case .blink:return .systemYellow
    case .lost,.uncalibrated:return muted
    }
}
final class GazeCanvas:NSView {
    var displays:[GazeDisplay]=[] {didSet{needsDisplay=true}}
    var images:[UInt32:NSImage]=[:] {didSet{needsDisplay=true}}
    var heat:[UInt32:NSImage]=[:] {didSet{needsDisplay=true}}
    var showHeat=true {didSet{needsDisplay=true}}
    var showTrail=true {didSet{needsDisplay=true}}
    var showVerification=false {didSet{needsDisplay=true}}
    var verification:[GazeValidationTarget]=[] {didSet{needsDisplay=true}}
    var current:GazeSample? {didSet{needsDisplay=true}}
    var trail:[GazeSample]=[] {didSet{needsDisplay=true}}
    override var isFlipped:Bool {true}
    var desktopRect:CGRect {
        let d=GazeDesktop(displays),content=bounds.insetBy(dx:20,dy:28)
        let scale=max(0.001,min(content.width/d.width,content.height/d.height))
        let w=d.width*scale,h=d.height*scale
        return CGRect(x:content.midX-w/2,y:content.midY-h/2,width:w,height:h)
    }
    func point(_ p:Point)->CGPoint {
        let r=desktopRect
        return CGPoint(x:r.minX+p.x*r.width,y:r.minY+p.y*r.height)
    }
    func screenRect(_ d:GazeDisplay)->CGRect {
        let desk=GazeDesktop(displays),r=desktopRect
        return CGRect(x:r.minX+(d.x-desk.x)/desk.width*r.width,y:r.minY+(d.y-desk.y)/desk.height*r.height,
                      width:d.width/desk.width*r.width,height:d.height/desk.height*r.height)
    }
    static func heatImages(_ grids:[UInt32:GazeHeatGrid])->[UInt32:NSImage] {
        let peak=grids.values.compactMap{$0.bins.max()}.max() ?? 0
        guard peak>0 else{return [:]}
        var result:[UInt32:NSImage]=[:]
        let w=GazeHeatGrid.columns,h=GazeHeatGrid.rows
        for (id,grid) in grids {
            guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,
                    hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bitmapFormat:.alphaNonpremultiplied,bytesPerRow:w*4,bitsPerPixel:32),
                  let data=bitmap.bitmapData else{continue}
            for i in 0..<grid.bins.count {
                let v=pow(max(0,min(1,grid.bins[i]/peak)),0.62)
                let red=min(1,v*2.0),green=v<0.5 ? 0.72+v*0.48:max(0.13,1-(v-0.5)*1.7)
                let blue=max(0,0.85-v*1.7)
                data[i*4]=UInt8(red*255);data[i*4+1]=UInt8(min(1,green)*255);data[i*4+2]=UInt8(blue*255)
                data[i*4+3]=UInt8(v<0.025 ? 0:min(0.78,v*0.88)*255)
            }
            let image=NSImage(size:NSSize(width:CGFloat(w),height:CGFloat(h)));image.addRepresentation(bitmap);result[id]=image
        }
        return result
    }
    override func draw(_ dirtyRect:NSRect) {
        background.setFill();NSBezierPath(rect:bounds).fill()
        guard !displays.isEmpty else{
            gazeText("CAPTURE OR IMPORT THE INTERFACE TO STUDY",CGPoint(x:bounds.midX,y:bounds.midY-10),muted,13,.semibold,center:true)
            return
        }
        for d in displays {
            let r=screenRect(d)
            NSColor(srgbRed:0.085,green:0.117,blue:0.15,alpha:1).setFill();NSBezierPath(rect:r).fill()
            if let image=images[d.id]{image.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)}
            if showHeat,let image=heat[d.id] {image.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)}
            accent.withAlphaComponent(0.55).setStroke()
            let border=NSBezierPath(rect:r);border.lineWidth=1.5;border.stroke()
            gazeText(d.name,CGPoint(x:r.minX+3,y:max(0,r.minY-19)),muted,10)
        }
        if showVerification,!verification.isEmpty {
            for v in verification {
                let target=point(v.target)
                if let measured=v.predicted {
                    // This is only a visualization of the independent check;
                    // an out-of-screen estimate is never turned into heat.
                    let edge=Point(x:max(0,min(1,measured.x)),y:max(0,min(1,measured.y)))
                    let result=point(edge)
                    let line=NSBezierPath();line.move(to:target);line.line(to:result)
                    NSColor.systemOrange.withAlphaComponent(0.8).setStroke();line.lineWidth=1.5;line.stroke()
                    NSColor.systemOrange.setFill();NSBezierPath(ovalIn:CGRect(x:result.x-4,y:result.y-4,width:8,height:8)).fill()
                }
                NSColor.white.setStroke()
                let ring=NSBezierPath(ovalIn:CGRect(x:target.x-7,y:target.y-7,width:14,height:14))
                ring.lineWidth=1.7;ring.stroke()
            }
            gazeText("ACCURACY CHECK  ·  WHITE TARGET / ORANGE ESTIMATE",CGPoint(x:12,y:bounds.maxY-18),ink,10,.semibold)
        }
        if showTrail,!trail.isEmpty {
            let path=NSBezierPath();path.lineWidth=2
            var previous:GazeSample?
            for s in trail {
                if s.state == .screen,let p=s.desktop {
                    if let old=previous,old.state == .screen,old.displayID==s.displayID,s.t-old.t<0.25 {path.line(to:point(p))}
                    else{path.move(to:point(p))}
                    previous=s
                }else{previous=nil}
            }
            NSColor.systemYellow.withAlphaComponent(0.62).setStroke();path.stroke()
        }
        if let s=current {
            let c=gazeStateColor(s.state)
            let detail=s.quality == .headOnly ? " · HEAD ONLY":(s.quality == .pupils ? (s.observation?.imageRefined==true ? " · IMAGE EYES":" · LANDMARK EYES"):"")
            let stateText=s.state.title+detail
            let badge=NSRect(x:8,y:6,width:min(bounds.width-16,390),height:27)
            NSColor.black.withAlphaComponent(0.83).setFill();NSBezierPath(roundedRect:badge,xRadius:5,yRadius:5).fill()
            gazeText(stateText,CGPoint(x:badge.minX+8,y:badge.minY+6),c,11,.bold)
            if s.state == .screen,let q=s.desktop {
                let p=point(q),r:CGFloat=s.quality == .headOnly ? 16:12
                let ring=NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
                NSColor.black.withAlphaComponent(0.75).setStroke();ring.lineWidth=6;ring.stroke()
                (s.quality == .headOnly ? NSColor.systemOrange:NSColor.systemYellow).setStroke();ring.lineWidth=2.5;ring.stroke()
                let cross=NSBezierPath();cross.move(to:CGPoint(x:p.x-r-6,y:p.y));cross.line(to:CGPoint(x:p.x+r+6,y:p.y))
                cross.move(to:CGPoint(x:p.x,y:p.y-r-6));cross.line(to:CGPoint(x:p.x,y:p.y+r+6));cross.lineWidth=1.1;cross.stroke()
            }else if s.quality != .none,let q=s.desktop {
                // The prediction is intentionally not clamped into a screen.
                // This small edge indicator is only a visualization, not a hit.
                let p=point(Point(x:max(0,min(1,q.x)),y:max(0,min(1,q.y))))
                c.setStroke();let ring=NSBezierPath(ovalIn:CGRect(x:p.x-9,y:p.y-9,width:18,height:18));ring.lineWidth=3;ring.stroke()
            }
        }
    }
}

final class GazeTimeline:NSView {
    var study:EyeStudy? {didSet{needsDisplay=true}}
    var cursor=0.0 {didSet{needsDisplay=true}}
    var onSeek:((Double)->Void)?
    override var isFlipped:Bool{true}
    private var plot:CGRect {bounds.insetBy(dx:13,dy:7)}
    override func draw(_ dirtyRect:NSRect) {
        NSColor(srgbRed:0.075,green:0.105,blue:0.133,alpha:1).setFill();NSBezierPath(roundedRect:bounds,xRadius:7,yRadius:7).fill()
        guard let d=study,d.duration>0,!d.samples.isEmpty else{
            gazeText("RECORD A STUDY TO VIEW GAZE, HEAD ROTATION AND OFFSCREEN EVENTS",CGPoint(x:plot.minX,y:plot.midY-7),muted,10)
            return
        }
        let p=plot,x0=p.minX+83,w=max(1,p.width-83)
        let top=p.minY+4,trackH=(p.height-37)/3
        func x(_ t:Double)->CGFloat{x0+w*max(0,min(1,t/d.duration))}
        func graph(_ y0:CGFloat,_ height:CGFloat,_ color:NSColor,_ value:(GazeSample)->Double?){
            let path=NSBezierPath()
            let strideBy=max(1,d.samples.count/2200)
            var connected=false,lastState:GazeState?
            var i=0
            while i<d.samples.count {
                let s=d.samples[i]
                if let v=value(s),v.isFinite {
                    let q=CGPoint(x:x(s.t),y:y0+height*(1-max(0,min(1,v))))
                    if connected,lastState==s.state {path.line(to:q)}else{path.move(to:q)}
                    connected=true
                }else{connected=false}
                lastState=s.state;i+=strideBy
            }
            color.setStroke();path.lineWidth=1.4;path.stroke()
        }
        let grid=NSBezierPath()
        for i in 0...5 {
            let xx=x(d.duration*Double(i)/5)
            grid.move(to:CGPoint(x:xx,y:top));grid.line(to:CGPoint(x:xx,y:p.maxY-18))
            gazeText(String(format:"%.1fs",d.duration*Double(i)/5),CGPoint(x:xx-(i==5 ? 30:0),y:p.maxY-14),muted,9,center:i != 0 && i != 5)
        }
        for i in 1...2 {
            let y=top+trackH*CGFloat(i)
            grid.move(to:CGPoint(x:x0,y:y));grid.line(to:CGPoint(x:x0+w,y:y))
        }
        NSColor.white.withAlphaComponent(0.12).setStroke();grid.lineWidth=1;grid.stroke()
        gazeText("GAZE X/Y",CGPoint(x:p.minX,y:top+2),ink,10,.semibold)
        gazeText("PUPIL X/Y",CGPoint(x:p.minX,y:top+trackH+5),ink,10,.semibold)
        gazeText("HEAD Y/P",CGPoint(x:p.minX,y:top+2*trackH+5),ink,10,.semibold)
        gazeText("STATE",CGPoint(x:p.minX,y:p.maxY-29),muted,10,.semibold)
        graph(top,trackH-3,accent){$0.desktop?.x}
        graph(top,trackH-3,.systemYellow){$0.desktop?.y}
        graph(top+trackH+3,trackH-5,NSColor.systemBlue){s in s.observation.flatMap{$0.pupilX}.map{0.5+$0}}
        graph(top+trackH+3,trackH-5,NSColor.systemGreen){s in s.observation.flatMap{$0.pupilY}.map{0.5+$0}}
        graph(top+trackH*2+4,trackH-5,NSColor.systemPink){s in s.observation.flatMap{$0.yaw}.map{0.5+$0/Double.pi}}
        graph(top+trackH*2+4,trackH-5,NSColor.systemPurple){s in s.observation.flatMap{$0.pitch}.map{0.5+$0/Double.pi}}
        var i=0
        while i<d.samples.count {
            let state=d.samples[i].state,start=d.samples[i].t
            var j=i+1
            while j<d.samples.count && d.samples[j].state==state {j+=1}
            let end=j<d.samples.count ? d.samples[j].t:d.duration
            gazeStateColor(state).withAlphaComponent(0.75).setFill()
            NSBezierPath(rect:NSRect(x:x(start),y:p.maxY-29,width:max(1,x(end)-x(start)),height:10)).fill()
            i=j
        }
        let line=NSBezierPath();line.move(to:CGPoint(x:x(cursor),y:top));line.line(to:CGPoint(x:x(cursor),y:p.maxY-18))
        NSColor.white.setStroke();line.lineWidth=1.8;line.stroke()
    }
    private func seek(_ event:NSEvent){
        guard let d=study else{return}
        let p=convert(event.locationInWindow,from:nil),x0=plot.minX+83
        onSeek?(max(0,min(1,(p.x-x0)/max(1,plot.width-83)))*d.duration)
    }
    override func mouseDown(with event:NSEvent){seek(event)}
    override func mouseDragged(with event:NSEvent){seek(event)}
}

final class GazeTargetWindow:NSWindow {
    var onCancel:(()->Void)?
    override var canBecomeKey:Bool{true}
    override var canBecomeMain:Bool{false}
    override func keyDown(with event:NSEvent){if event.keyCode==53 {onCancel?()}else{super.keyDown(with:event)}}
}
final class GazeTargetView:NSView {
    var target=Point(x:0.5,y:0.5) {didSet{needsDisplay=true}}
    var title="LOOK AT THE DOT" {didSet{needsDisplay=true}}
    var detail="Hold a natural posture · Esc to cancel" {didSet{needsDisplay=true}}
    var progress=0.0 {didSet{needsDisplay=true}}
    var valid=false {didSet{needsDisplay=true}}
    override var isFlipped:Bool{true}
    override func draw(_ dirtyRect:NSRect) {
        NSColor(srgbRed:0.035,green:0.05,blue:0.065,alpha:1).setFill();NSBezierPath(rect:bounds).fill()
        // Put instructions on the opposite edge so they never collide with a
        // top/bottom calibration point. The only moving cue is the target ring.
        let y=target.y<0.45 ? max(12,bounds.height-99):14
        gazeText(title,CGPoint(x:bounds.midX,y:y),ink,20,.bold,center:true)
        gazeText(detail,CGPoint(x:bounds.midX,y:y+29),valid ? accent:.systemOrange,15,.medium,center:true)
        gazeText("Esc to cancel · no clicking needed",CGPoint(x:bounds.midX,y:y+55),muted,12,.medium,center:true)
        let p=CGPoint(x:target.x*bounds.width,y:target.y*bounds.height)
        let c=valid ? accent:NSColor.systemOrange
        c.withAlphaComponent(0.12).setFill();NSBezierPath(ovalIn:CGRect(x:p.x-34,y:p.y-34,width:68,height:68)).fill()
        c.withAlphaComponent(0.35).setStroke();let outer=NSBezierPath(ovalIn:CGRect(x:p.x-26,y:p.y-26,width:52,height:52));outer.lineWidth=2;outer.stroke()
        c.setStroke()
        let filled=Int(max(0,min(1,progress))*32)
        for i in 0..<filled {
            let a=Double(i)*2*Double.pi/32-Double.pi/2
            let b=a+0.12
            let segment=NSBezierPath()
            segment.move(to:CGPoint(x:p.x+CGFloat(26*cos(a)),y:p.y+CGFloat(26*sin(a))))
            segment.line(to:CGPoint(x:p.x+CGFloat(26*cos(b)),y:p.y+CGFloat(26*sin(b))))
            segment.lineWidth=4;segment.lineCapStyle = .round;segment.stroke()
        }
        NSColor.white.setFill();NSBezierPath(ovalIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12)).fill()
    }
}

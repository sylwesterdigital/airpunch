import AppKit

/// Read-only event lanes with a clickable playhead. The raw and quantized event
/// positions are both visible when quantization preview is enabled.
final class SessionTimeline: NSView {
    weak var studio: SessionStudio?
    var zoomSeconds: Double = 0
    override var isFlipped: Bool { true }
    private let margin: CGFloat=114
    private let ruler: CGFloat=28
    private let lane: CGFloat=26
    // NSRectFill is not imported in Swift with the macOS 15.2 SDK.
    // Use the same native AppKit path fill as the live Stage overlay.
    private func fillRect(_ rect: CGRect) {
        NSBezierPath(rect:rect).fill()
    }
    private func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ color:NSColor,_ size:CGFloat=11) {
        NSAttributedString(string:s,attributes:[.foregroundColor:color,.font:NSFont.monospacedSystemFont(ofSize:size,weight:.medium)]).draw(at:CGPoint(x:x,y:y))
    }
    private func viewport() -> (Double,Double) {
        guard let studio=studio else{return (0,10)}
        let duration=max(1,studio.displayDuration)
        let span=zoomSeconds>0 ? min(duration,zoomSeconds):duration
        let start=zoomSeconds>0 ? max(0,min(duration-span,studio.position-span*0.35)):0
        return (start,span)
    }
    private func x(_ time:Double,_ start:Double,_ span:Double)->CGFloat {
        margin+(bounds.width-margin-8)*(time-start)/span
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(srgbRed:0.047,green:0.069,blue:0.083,alpha:1).setFill();fillRect(bounds)
        guard let studio=studio,let data=studio.data,bounds.width>margin+20 else {
            text("Record or open a performance to see its timeline.",14,14,muted);return
        }
        let (start,span)=viewport(),end=start+span
        let lanes=data.pads.count+2
        let grid=data.timing.grid
        let stride=max(1,Int(ceil(span/grid/180)))
        let first=max(0,Int(floor(start/grid)))
        let last=max(first,Int(ceil(end/grid)))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:CGRect(x:margin,y:0,width:bounds.width-margin,height:bounds.height)).addClip()
        for i in Swift.stride(from:first,through:last,by:stride) {
            let time=Double(i)*grid,px=x(time,start,span)
            let major=i%data.timing.division==0
            let line=NSBezierPath();line.move(to:CGPoint(x:px,y:0));line.line(to:CGPoint(x:px,y:ruler+CGFloat(lanes)*lane))
            NSColor.white.withAlphaComponent(major ? 0.18:0.06).setStroke();line.lineWidth=1;line.stroke()
            if major && span<240 {text(String(format:"%.1fs",time),px+3,8,muted,10)}
        }
        for row in 0..<lanes {
            let y=ruler+CGFloat(row)*lane
            NSColor.white.withAlphaComponent(row%2==0 ? 0.035:0.015).setFill()
            fillRect(CGRect(x:margin,y:y,width:bounds.width-margin,height:lane-1))
        }
        if let video=data.video {
            let a=max(start,video.start),b=min(end,video.start+video.duration)
            if b>a {
                NSColor(srgbRed:0.33,green:0.52,blue:0.65,alpha:0.7).setFill()
                NSBezierPath(roundedRect:CGRect(x:x(a,start,span),y:ruler+4,width:max(2,x(b,start,span)-x(a,start,span)),height:lane-8),xRadius:3,yRadius:3).fill()
            }
        } else if studio.isRecording,studio.recordingVideo {
            NSColor.systemRed.withAlphaComponent(0.42).setFill()
            fillRect(CGRect(x:x(start,start,span),y:ruler+4,width:max(1,x(min(end,studio.position),start,span)-x(start,start,span)),height:lane-8))
        }
        if let first=data.hands.first,let last=data.hands.last,last.time>=start,first.time<=end {
            accent.withAlphaComponent(0.35).setFill()
            let a=max(start,first.time),b=min(end,last.time)
            NSBezierPath(roundedRect:CGRect(x:x(a,start,span),y:ruler+lane+4,width:max(2,x(b,start,span)-x(a,start,span)),height:lane-8),xRadius:3,yRadius:3).fill()
        }
        let rowIndex=Dictionary(uniqueKeysWithValues:data.pads.enumerated().map{($0.element.id,$0.offset)})
        let colors=Dictionary(uniqueKeysWithValues:data.pads.map{($0.id,padColor($0))})
        for e in data.events {
            if e.time < start-data.timing.grid || e.time > end+data.timing.grid {continue}
            guard let row=rowIndex[e.pad],let color=colors[e.pad] else{continue}
            let y=ruler+CGFloat(row+2)*lane,raw=x(e.time,start,span)
            if data.timing.quantized {
                color.withAlphaComponent(0.30).setFill()
                fillRect(CGRect(x:raw-1,y:y+3,width:2,height:lane-6))
            }
            let actual=data.timing.playbackTime(e.time,duration:studio.displayDuration)
            let px=x(actual,start,span),h=max(4,(lane-6)*e.velocity)
            color.setFill()
            fillRect(CGRect(x:px-1.5,y:y+lane-3-h,width:3,height:h))
        }
        let px=x(studio.position,start,span)
        let line=NSBezierPath();line.move(to:CGPoint(x:px,y:0));line.line(to:CGPoint(x:px,y:bounds.height))
        NSColor.systemRed.setStroke();line.lineWidth=1.5;line.stroke()
        NSGraphicsContext.restoreGraphicsState()
        text("SECONDS",8,8,muted,10)
        text("VIDEO",8,ruler+6,muted)
        text("HANDS",8,ruler+lane+6,muted)
        for (i,p) in data.pads.enumerated() {text(p.name,8,ruler+CGFloat(i+2)*lane+6,padColor(p))}
    }
    override func mouseDown(with event:NSEvent) {seek(event)}
    override func mouseDragged(with event:NSEvent) {seek(event)}
    private func seek(_ event:NSEvent) {
        guard let studio=studio,let data=studio.data,!studio.isRecording else{return}
        let p=convert(event.locationInWindow,from:nil)
        guard p.x>=margin,bounds.width>margin+8 else{return}
        let (start,span)=viewport(),t=max(0,min(data.duration,start+(p.x-margin)/(bounds.width-margin-8)*span))
        let row=Int(floor((p.y-ruler)/lane))-2
        var nearest:PerformanceEvent?
        if data.pads.indices.contains(row) {
            let id=data.pads[row].id
            nearest=data.events.filter{$0.pad==id}.min{
                abs(data.timing.playbackTime($0.time,duration:data.duration)-t)<abs(data.timing.playbackTime($1.time,duration:data.duration)-t)
            }
            if let e=nearest,abs(data.timing.playbackTime(e.time,duration:data.duration)-t)>span*0.025 {nearest=nil}
        }
        studio.seek(t,event:nearest)
    }
    func fitHeight() {
        let count=studio?.data?.pads.count ?? 4
        setFrameSize(NSSize(width:frame.width,height:max(160,ruler+CGFloat(count+2)*lane+6)))
    }
}

import Foundation
import AppKit
import Metal
import AVFoundation
import CoreVideo

private struct CheckFailure: Error { let message: String }
private func check(_ condition: @autoclosure ()->Bool,_ message:String) throws {
    if !condition() { throw CheckFailure(message:message) }
}
func runSelfTest() throws {
    let p=Pad(name:"TEST",center:Point(x:0.5,y:0.5),radius:0.10,voice:.click,color:0)
    let id=StickID(hand:0,finger:.index)
    func stick(_ x:Double,_ y:Double=0.5,_ finger:Finger = .index)->Stick {
        Stick(id:StickID(hand:id.hand,finger:finger),tip:Point(x:x,y:y),base:Point(x:x,y:y+0.05))
    }
    let engine=HitEngine()
    func update(_ x:Double,_ time:Double,_ finger:Finger = .index)->[Hit] {
        engine.update(sticks:[stick(x,0.5,finger)],pads:[p],time:time,aspect:1)
    }
    try check(update(0.2,0).isEmpty,"First sample must not hit")
    try check(update(0.5,0.05).count==1,"Entering pad must trigger once")
    try check(update(0.51,0.10).isEmpty,"Holding must not retrigger")
    try check(update(0.8,0.15).isEmpty,"Exiting must not trigger")
    try check(update(0.5,0.25).count==1,"Second entry after exit must trigger")
    engine.reset()
    try check(update(0.2,1).isEmpty,"Reset must suppress first sample")
    try check(update(0.8,1.04).count==1,"Swept fast strike must trigger")
    _=engine.update(sticks:[],pads:[p],time:1.05,aspect:1)
    try check(update(0.5,1.07).isEmpty,"Reacquisition inside must not hit")
    engine.reset()
    _=update(0.2,2,.middle)
    try check(update(0.5,2.05,.middle).isEmpty,"Unmapped finger must not hit")
    try check(!HitEngine.intersects(Point(x:0.56,y:0.2),Point(x:0.56,y:0.8),center:p.center,radius:p.radius,aspect:2),"Aspect-correct circle")
    try check(HitEngine.intersects(Point(x:0.54,y:0.2),Point(x:0.54,y:0.8),center:p.center,radius:p.radius,aspect:2),"Aspect-correct inside")
    let fmt=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
    for voice in Voice.allCases {
        let buffer=Synth.make(voice,format:fmt),data=buffer.floatChannelData![0]
        var peak:Float=0
        for i in 0..<Int(buffer.frameLength) { try check(data[i].isFinite && abs(data[i])<=1,"Invalid synthesized sample");peak=max(peak,abs(data[i])) }
        try check(peak>0.01 && abs(data[0])<0.0001 && abs(data[Int(buffer.frameLength)-1])<0.01,"Voice must be audible and enveloped")
    }
    guard let device=MTLCreateSystemDefaultDevice() else {throw CheckFailure(message:"No Metal device")}
    _=NSApplication.shared
    let renderer=try VideoRenderer(device:device)
    var buffer: CVPixelBuffer?
    let attrs=[kCVPixelBufferMetalCompatibilityKey as String:true,
               kCVPixelBufferIOSurfacePropertiesKey as String:[:]] as [String:Any]
    try check(CVPixelBufferCreate(kCFAllocatorDefault,64,32,kCVPixelFormatType_32BGRA,attrs as CFDictionary,&buffer)==kCVReturnSuccess,"Pixel buffer")
    renderer.setImage(buffer)
    try check(renderer.aspect==2,"Renderer aspect")
    let rect=videoRect(in:CGRect(x:0,y:0,width:100,height:100),aspect:2)
    try check(rect==CGRect(x:0,y:25,width:100,height:50),"Letterboxing")
    try motionChecks(format:fmt)
    guard let icon=Bundle.main.url(forResource:"AirPunch",withExtension:"icns"),NSImage(contentsOf:icon) != nil else {
        throw CheckFailure(message:"Native Dock icon is missing or unreadable")
    }
    try sessionChecks()
    print("Collision, swept strike, re-arm, dropout, mapping, procedural voices, Metal pipeline, geometry, session round-trip, quantization, cursor, video encoding, Air String gestures, oscillator buffers and Dock icon checks passed")
}


private func sessionChecks() throws {
    let pad=Pad.defaults[0]
    var d=SessionData(source:"Mock camera",mirrored:true,aspect:16.0/9.0,pads:[pad])
    d.duration=1.2
    let first=PerformanceEvent(time:0.071,pad:pad.id,voice:.kick,velocity:0.72,finger:StickID(hand:0,finger:.index))
    let second=PerformanceEvent(time:0.249,pad:pad.id,voice:.kick,velocity:0.45,finger:nil)
    d.events=[first,second]
    d.hands=[HandFrame(time:0.1,sticks:[Stick(id:StickID(hand:0,finger:.index),tip:Point(x:0.2,y:0.3),base:Point(x:0.2,y:0.4))])]
    d.timing.quantized=true;d.timing.bpm=120;d.timing.division=16;d.timing.strength=1
    d.playbackVoices[pad.id] = .reese
    let schedule=d.playback
    try check(schedule.count==2 && abs(schedule[0].time-0.125)<1e-9 && abs(schedule[1].time-0.25)<1e-9,"Quantized playback grid")
    try check(d.events[0].time==0.071 && d.events[0].voice == .kick && schedule[0].voice == .reese,"Original events must stay intact")
    // Two events snapped to the same grid location retain their captured order.
    var simultaneous=d
    simultaneous.events=[first,PerformanceEvent(time:0.090,pad:pad.id,voice:.kick,velocity:0.68,finger:nil)]
    let tied=simultaneous.playback
    try check(tied.count==2 && tied[0].time==tied[1].time && tied[0].event.id==first.id &&
        tied[1].event.id==simultaneous.events[1].id,"Quantized simultaneous hit ordering")
    var cursor=EventCursor()
    try check(cursor.due(through:0.12,in:schedule).isEmpty,"No early events")
    try check(cursor.due(through:0.125,in:schedule).count==1,"One first event")
    try check(cursor.due(through:0.13,in:schedule).isEmpty,"No duplicate events")
    try check(cursor.due(through:0.9,in:schedule).count==1,"Late tick emits missed event exactly once")
    cursor.seek(0.2,in:schedule)
    try check(cursor.due(through:0.9,in:schedule).first?.event.id==second.id,"Seek resumes at correct event")
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("AirPunch-self-test-"+UUID().uuidString,isDirectory:true)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
    defer{try? FileManager.default.removeItem(at:root)}
    let eventPackage=root.appendingPathComponent("Drums.airpunch",isDirectory:true)
    try SessionPackage.save(d,video:nil,to:eventPackage)
    let (loaded,video)=try SessionPackage.load(eventPackage)
    try check(loaded.events==d.events && loaded.playbackVoices==d.playbackVoices && loaded.timing==d.timing && video==nil,"Event session round-trip")
    do {try SessionPackage.save(d,video:nil,to:eventPackage);throw CheckFailure(message:"Existing package overwritten")}
    catch SessionError.exists {}
    var invalid=d;invalid.events[0].velocity=1.3
    do {_=try invalid.validated();throw CheckFailure(message:"Invalid velocity accepted")}
    catch SessionError.invalid(_) {}

    // Synthetic writable BGRA frames exercise the same MOV writer as the source.
    let recorder=SessionVideoRecorder(url:root.appendingPathComponent("camera.mov"))
    let attrs=[kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any](),
               kCVPixelBufferMetalCompatibilityKey as String:true] as [String:Any]
    for i in 0..<8 {
        var pixel:CVPixelBuffer?
        try check(CVPixelBufferCreate(kCFAllocatorDefault,320,240,kCVPixelFormatType_32BGRA,attrs as CFDictionary,&pixel)==kCVReturnSuccess,"Recording buffer")
        guard let pixel=pixel else{throw CheckFailure(message:"No pixel buffer")}
        CVPixelBufferLockBaseAddress(pixel,[])
        if let base=CVPixelBufferGetBaseAddress(pixel) {memset(base,Int32(16+i*16),CVPixelBufferGetDataSize(pixel))}
        CVPixelBufferUnlockBaseAddress(pixel,[])
        recorder.accept(pixel,at:0.2+Double(i)/30)
        Thread.sleep(forTimeInterval:0.035)
    }
    let finished=DispatchSemaphore(value:0)
    var result:Result<SessionVideo,Error>?
    recorder.finish{value in result=value;finished.signal()}
    try check(finished.wait(timeout:.now()+20) == .success,"Video writer timeout")
    guard let result=result else{throw CheckFailure(message:"No video writer result")}
    let info=try result.get()
    try check(info.frames>0 && info.start>=0.2 && info.duration>0,"Video writer metadata")
    d.video=info
    let fullPackage=root.appendingPathComponent("Performance.airpunch",isDirectory:true)
    try SessionPackage.save(d,video:recorder.url,to:fullPackage)
    let (full,fullVideo)=try SessionPackage.load(fullPackage)
    try check(full.video==info && fullVideo != nil,"Video package round-trip")
}

private func motionChecks(format:AVAudioFormat) throws {
    let gesture=StringGesture()
    gesture.reach=0.25
    func tip(_ hand:Int,_ x:Double,_ finger:Finger = .index)->Stick {
        Stick(id:StickID(hand:hand,finger:finger),tip:Point(x:x,y:0.5),base:Point(x:x,y:0.55))
    }
    func pair(_ x:Double)->[Stick] {[tip(1,0.5),tip(2,x)]}
    try check(gesture.update(pair(0.65),aspect:1)==nil,"Separated fingertips must not create a string")
    try check(gesture.update([tip(1,0.5),tip(1,0.51,.middle)],aspect:1)==nil,"Require two distinct index fingers")
    guard let near=gesture.update(pair(0.51),aspect:1) else{throw CheckFailure(message:"Index contact must create a string")}
    try check(near.frequency>=439.9,"Contact pitch")
    guard let far=gesture.update(Array(pair(0.65).reversed()),aspect:1) else{throw CheckFailure(message:"String latch persists when fingers separate")}
    try check(far.frequency<near.frequency && far.frequency>55,"Stretch lowers pitch without dropping link")
    try check(gesture.update(pair(0.76),aspect:1)==nil,"Exceeding reach breaks the string")
    try check(gesture.update(pair(0.65),aspect:1)==nil,"Broken string must not automatically reattach at distance")
    try check(gesture.update(pair(0.51),aspect:1) != nil,"Retouch recreates string")
    try check(gesture.update([tip(1,0.5)],aspect:1)==nil,"Occlusion releases string")
    try check(gesture.update(pair(0.65),aspect:1)==nil,"Reacquisition at distance stays silent")
    try check(gesture.update(pair(0.52),aspect:2)==nil,"Contact needs aspect-correct distance")
    try check(gesture.update(pair(0.51),aspect:2) != nil,"Aspect-correct contact")
    try check(gesture.update([tip(1,0.5),tip(3,0.51)],aspect:2)==nil,"Hand identity change releases link")
    gesture.reset()
    try check(gesture.update(pair(0.51),aspect:1) != nil,"Reset allows a new touch")
    gesture.reach=0.20
    try check(gesture.link==nil,"Recalibration releases link")
    for tone in StringTone.allCases {
        let b=Synth.makeString(tone,format:format)
        let samples=b.floatChannelData![0]
        var peak:Float=0
        for i in 0..<Int(b.frameLength) {
            try check(samples[i].isFinite && abs(samples[i])<=0.71,"Invalid sustained waveform")
            peak=max(peak,abs(samples[i]))
        }
        try check(peak>0.1 && abs(samples[0])<0.001 && abs(samples[Int(b.frameLength)-1])<0.1,"Periodic oscillator loop")
    }
    var pose=MotionPose()
    pose.body=[[Point(x:0.2,y:0.3),Point(x:0.4,y:0.5)]]
    pose.leftEye=0.1;pose.rightEye=0.3;pose.mouth=0.5
    let mirrored=pose.mirrored()
    try check(abs(mirrored.body[0][0].x-0.8)<1e-9 && mirrored.leftEye==pose.leftEye,"Mirror geometry without renaming eyes")
    try check(pose.summary.contains("L CLOSED") && pose.summary.contains("R OPEN") && pose.summary.contains("MOUTH OPEN"),"Face-state summary")
}

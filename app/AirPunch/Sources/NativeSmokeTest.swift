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
    try eyeImageChecks()
    try refinedGazeChecks()
    try eyeStudyChecks()
    guard let icon=Bundle.main.url(forResource:"AirPunch",withExtension:"icns"),NSImage(contentsOf:icon) != nil else {
        throw CheckFailure(message:"Native Dock icon is missing or unreadable")
    }
    try sessionChecks()
    print("Collision, swept strike, re-arm, dropout, mapping, procedural voices, Metal pipeline, geometry, session round-trip, quantization, cursor, video encoding, Air String gestures, oscillator buffers, adaptive reach, stereo coordinates, facial gestures, virtual 3D gaze, mouth bubble cycle, head oval collisions, gaze pixel measurements, independent verification, adaptive gaze filtering, gaze study calibration, heatmap and package checks, and Dock icon checks passed")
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
    gesture.tolerance=0.025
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
    try physicsChecks()
    try spatialAndFaceChecks()
    try facePlaygroundChecks()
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

private func physicsChecks() throws {
    func finger(_ hand:Int,_ kind:Finger,_ x:Double,_ y:Double,_ direction:Double=1)->Stick {
        Stick(id:StickID(hand:hand,finger:kind),tip:Point(x:x,y:y),base:Point(x:x-direction*0.04,y:y))
    }
    let left=finger(1,.index,0.46,0.5),right=finger(2,.index,0.54,0.5,-1)
    let gesture=StringGesture()
    try check(abs(gesture.reach-0.625)<1e-9,"Default reach is 2.5 times the old default")
    try check(gesture.update([left,right],aspect:1,time:1) != nil,"Screenshot-sized gap must latch with padded contact")
    try check(gesture.update([left],aspect:1,time:1.10) != nil,"Brief landmark loss keeps linked string")
    try check(gesture.update([left],aspect:1,time:1.20)==nil,"Longer landmark loss releases string")
    let toi=FingerContact.timeOfImpact(start:MotionVector(x:-0.5,y:0),delta:MotionVector(x:1,y:0),radius:0.1)
    try check(abs((toi ?? -1)-0.4)<1e-8,"Swept circle first contact")
    try check(FingerContact.timeOfImpact(start:MotionVector(x:-0.5,y:0.3),delta:MotionVector(x:1,y:0),radius:0.1)==nil,"Swept near miss")
    gesture.reset()
    let before=[finger(1,.index,0.25,0.5),finger(2,.index,0.75,0.5,-1)]
    let after=[finger(1,.index,0.73,0.5),finger(2,.index,0.27,0.5,-1)]
    try check(gesture.update(before,aspect:1,time:2)==nil,"Separated samples do not latch")
    try check(gesture.update(after,aspect:1,time:2.04) != nil,"Fast crossed fingertips latch via sweep")

    let frame=FrameGesture()
    let closed=[finger(1,.index,0.48,0.40),finger(2,.index,0.52,0.40,-1),
                finger(2,.thumb,0.52,0.60,-1),finger(1,.thumb,0.48,0.60)]
    var farThumbs=closed
    farThumbs[2]=finger(2,.thumb,0.82,0.60,-1)
    try check(frame.update(farThumbs,aspect:1,time:3)==nil,"Both thumb and index pairs must touch")
    try check(frame.update(closed,aspect:1,time:3.03)?.frequencies.count==4,"Four oscillators activate")
    let open=[finger(1,.index,0.25,0.30),finger(2,.index,0.73,0.38,-1),
              finger(2,.thumb,0.67,0.72,-1),finger(1,.thumb,0.35,0.65)]
    guard let link=frame.update(open,aspect:1,time:3.10) else{throw CheckFailure(message:"Stretched frame must stay linked")}
    try check(link.vertices.count==4 && link.frequencies.allSatisfy{(55...440).contains($0)},"Four bounded edge pitches")
    try check(abs(link.frequencies[0]-link.frequencies[1])>1,"Different edge lengths control separate frequencies")
    let over=[finger(1,.index,0.01,0.1),finger(2,.index,0.99,0.1,-1),
              finger(2,.thumb,0.99,0.9,-1),finger(1,.thumb,0.01,0.9)]
    try check(frame.update(over,aspect:1,time:3.2)==nil && frame.popped,"Overextended frame pops")
    try check(frame.update(open,aspect:1,time:3.3)==nil,"Popped frame requires retouch")
    try check(frame.update(closed,aspect:1,time:3.4) != nil,"Frame recreates after retouch")
    try check(frame.update([],aspect:1,time:3.5) != nil,"Brief frame occlusion grace")
    try check(frame.update([],aspect:1,time:3.7)==nil,"Sustained occlusion releases all four voices")

    let bubble=BubblePhysics()
    bubble.reset(aspect:1,position:Point(x:0.94,y:0.50),velocity:MotionVector(x:0.60,y:0))
    let wall=bubble.step(dt:0.06,aspect:1,time:4)
    try check(wall.contains{!$0.finger} && bubble.velocity.x<0 && bubble.position.x<=1-bubble.radius,"Bubble reflects at right wall")
    bubble.reset(aspect:1,position:Point(x:0.50,y:0.06),velocity:MotionVector(x:0,y:-0.6))
    try check(bubble.step(dt:0.05,aspect:1,time:4.1).contains{!$0.finger} && bubble.velocity.y>0,"Bubble reflects at top wall")
    bubble.reset(aspect:1,position:Point(x:0.46,y:0.5),velocity:MotionVector(x:-0.5,y:0))
    bubble.updateFingers([finger(1,.index,0.34,0.5)],aspect:1,time:5)
    let stationary=bubble.step(dt:0.06,aspect:1,time:5.03)
    try check(stationary.contains{$0.finger} && bubble.velocity.x>0,"Stationary finger reflects relative motion")
    bubble.reset(aspect:1,position:Point(x:0.50,y:0.5),velocity:MotionVector(x:0.2,y:0))
    bubble.updateFingers([finger(1,.index,0.28,0.5)],aspect:1,time:6)
    bubble.updateFingers([finger(1,.index,0.49,0.5)],aspect:1,time:6.10)
    let moving=bubble.step(dt:0.033,aspect:1,time:6.10)
    try check(moving.contains{$0.finger} && bubble.velocity.x>0.5 && bubble.velocity.length<=2.50001,"Moving index adds directional impulse with speed limit")
    for i in 1...200 {
        _=bubble.step(dt:0.033,aspect:2,time:7+Double(i)*0.033)
        try check(bubble.position.x>=bubble.radius && bubble.position.x<=2-bubble.radius &&
            bubble.position.y>=bubble.radius && bubble.position.y<=1-bubble.radius,"Bubble remains within aspect-correct video bounds")
    }
}

private func spatialAndFaceChecks() throws {
    let vertices=[Point(x:0.2,y:0.3),Point(x:0.8,y:0.3),Point(x:0.8,y:0.7),Point(x:0.2,y:0.7)]
    let link=FrameLink(vertices:vertices,frequencies:[110,150,220,330],span:0.72)
    try check(abs(link.pans[0])<1e-9 && link.pans[1]>0.59 && abs(link.pans[2])<1e-9 && link.pans[3] < -0.59,"Four edge midpoints pan independently")
    let mirror=FrameLink(vertices:vertices.map{Point(x:1-$0.x,y:$0.y)},frequencies:link.frequencies,span:link.span)
    try check(zip(link.pans,mirror.pans).allSatisfy{abs($0.0+$0.1)<1e-9},"Mirror reverses stereo positions")
    let scale=PerspectiveScale()
    scale.observeHand(0.10,time:1);scale.observeFace(0.12,time:1)
    try check(abs(scale.update(time:1)-1)<1e-9,"Reference depth is one")
    scale.observeHand(0.20,time:2);scale.observeFace(0.24,time:2)
    try check(abs(scale.update(time:2)-2)<1e-6,"Doubling projected palm and face size doubles reach")
    scale.observeFace(0.24,time:2.4)
    try check(abs(scale.update(time:2.4)-2)<1e-6 && scale.source=="FACE","Face fallback preserves reference")
    try check(abs(scale.update(time:3.1)-2)<1e-6 && scale.source=="HOLD","Dropout holds last scale")
    scale.reset()
    try check(scale.factor==1,"Reset forgets calibration")
    let string=StringGesture();string.reach=0.25
    func pair(_ a:Double,_ b:Double)->[Stick] {
        [Stick(id:StickID(hand:1,finger:.index),tip:Point(x:a,y:0.5),base:Point(x:a,y:0.55)),
         Stick(id:StickID(hand:2,finger:.index),tip:Point(x:b,y:0.5),base:Point(x:b,y:0.55))]
    }
    try check(string.update(pair(0.49,0.51),aspect:1,time:1,scale:1) != nil,"Touch at reference scale")
    try check(string.update(pair(0.30,0.70),aspect:1,time:1.05,scale:2) != nil,"Closer camera must not pop an unchanged string")
    try check(string.update(pair(0.30,0.70),aspect:1,time:1.10,scale:1)==nil,"Physical extension beyond reach still breaks")
    let frame=FrameGesture();frame.reach=0.50
    func corners(_ a:Double,_ b:Double,_ top:Double,_ bottom:Double)->[Stick] {
        let samples:[(Int,Finger,Double,Double)]=[(1,.index,a,top),(2,.index,b,top),(2,.thumb,b,bottom),(1,.thumb,a,bottom)]
        return samples.map{(hand,finger,x,y) in Stick(id:StickID(hand:hand,finger:finger),tip:Point(x:x,y:y),base:Point(x:x,y:y+0.025))}
    }
    try check(frame.update(corners(0.48,0.52,0.40,0.60),aspect:1,time:1,scale:1) != nil,"Frame latches at reference")
    try check(frame.update(corners(0.17,0.83,0.28,0.72),aspect:1,time:1.1,scale:2) != nil,"Adaptive frame keeps physical span")
    try check(frame.update(corners(0.17,0.83,0.28,0.72),aspect:1,time:1.2,scale:1)==nil && frame.popped,"Uncompensated large span pops")
    var blink=BlinkGate()
    try check(!blink.observe(0.08,time:1),"Initially closed eye cannot shoot")
    try check(!blink.observe(0.30,time:1.1),"Opening arms")
    try check(blink.observe(0.08,time:1.2),"Closing fires once")
    try check(!blink.observe(0.08,time:1.3),"Held blink must not repeat")
    try check(!blink.observe(0.30,time:1.45) && blink.observe(0.08,time:1.46),"Reopened eye can shoot again")
    let arcade=FaceArcade()
    var pose=MotionPose()
    pose.leftEyeCenter=Point(x:0.4,y:0.4);pose.rightEyeCenter=Point(x:0.6,y:0.4);pose.noseCenter=Point(x:0.5,y:0.5)
    pose.leftEye=0.30;pose.rightEye=0.30
    pose.mouthCenter=Point(x:0.5,y:0.6);pose.mouthRadiusX=0.05;pose.mouthRadiusY=0.02;pose.mouth=0.08
    let target=Point(x:0.4,y:0.2)
    _=arcade.observe(pose,aspect:1,time:2,bubble:target,radius:0.055,laser:true)
    try check(arcade.preview.count==2,"Both eye aim guides are available")
    pose.leftEye=0.08
    let shot=arcade.observe(pose,aspect:1,time:2.05,bubble:target,radius:0.055,laser:true)
    try check(shot.0==1 && shot.1 && arcade.score==1 && arcade.shots.last?.hit==true,"Wink ray hits the bubble exactly once")
    let held=arcade.observe(pose,aspect:1,time:2.08,bubble:target,radius:0.055,laser:true)
    try check(held.0==0 && arcade.score==1,"Held eye cannot score again")
    arcade.reset()
    _=arcade.observe(pose,aspect:1,time:3,bubble:nil,radius:0.055,laser:false)
    let above=Point(x:0.5,y:0.48),below=Point(x:0.5,y:0.72)
    try check(!arcade.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:3.01),"Closed mouth cannot catch")
    pose.mouth=0.28
    _=arcade.observe(pose,aspect:1,time:3.1,bubble:nil,radius:0.055,laser:false)
    try check(arcade.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:3.11) && arcade.score==1,"Open mouth catches a swept bubble")
    try check(!arcade.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:3.12),"Catch cooldown prevents duplicate score")
    arcade.expire(time:3.5)
    try check(!arcade.mouthOpen && !arcade.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:3.6),"Stale face cannot catch")
    let reflected=pose.mirrored()
    try check(abs((reflected.leftEyeCenter?.x ?? 0)-0.6)<1e-9 && reflected.leftEye==pose.leftEye,"Mirrored aim preserves anatomical eye state")
}

private func facePlaygroundChecks() throws {
    var pose=MotionPose()
    pose.faceCenter=Point(x:0.5,y:0.50);pose.faceRadiusX=0.18;pose.faceRadiusY=0.24
    pose.faceContour=[Point(x:0.33,y:0.47),Point(x:0.36,y:0.62),Point(x:0.5,y:0.72),Point(x:0.64,y:0.62),Point(x:0.67,y:0.47)]
    pose.leftEyeCenter=Point(x:0.42,y:0.43);pose.rightEyeCenter=Point(x:0.58,y:0.43)
    pose.leftEyeWidth=0.075;pose.rightEyeWidth=0.075
    pose.leftEye=0.30;pose.rightEye=0.30
    pose.noseCenter=Point(x:0.5,y:0.50);pose.mouthCenter=Point(x:0.5,y:0.60)
    pose.mouthRadiusX=0.045;pose.mouthRadiusY=0.025;pose.mouth=0.08
    pose.yaw=0;pose.pitch=0;pose.roll=0
    let eye=Point(x:0.42,y:0.43)
    let base=GazeGeometry.ray(pose,center:eye,eye:.centered,aspect:1)
    try check(abs(base.beam.start.x-eye.x)<1e-9 && abs(base.beam.start.y-eye.y)<1e-9,"Projected 3D ray starts at the eye")
    try check(base.direction.z < -0.99 && abs(base.direction.x)<1e-9 && abs(base.direction.y)<1e-9,"Frontal head looks out of face, not up the screen")
    try check(base.end.z < base.origin.z && abs(base.end.z-base.targetDepth)<1e-8,"Beam reaches virtual foreground plane")
    try check(base.hit(base.beam.end,radius:0.05) != nil,"Virtual ray intersects sphere at projected aim point")
    try check(base.hit(Point(x:0.95,y:0.95),radius:0.03)==nil,"Virtual ray misses a distant sphere")
    pose.yaw=0.32
    let turned=GazeGeometry.ray(pose,center:eye,eye:.centered,aspect:1)
    try check(turned.direction.x>0.2 && turned.beam.end.x>base.beam.end.x,"Head yaw steers beam horizontally")
    pose.pitch=0.24
    let tilted=GazeGeometry.ray(pose,center:eye,eye:.centered,aspect:1)
    try check(tilted.direction.y>0.15 && tilted.beam.end.y>turned.beam.end.y,"Head pitch steers beam vertically")
    let mirrored=pose.mirrored()
    let mirrorRay=GazeGeometry.ray(mirrored,center:Point(x:1-eye.x,y:eye.y),eye:.centered,aspect:1)
    try check(abs(mirrorRay.beam.end.x-(1-tilted.beam.end.x))<1e-8 && abs(mirrorRay.beam.end.y-tilted.beam.end.y)<1e-8,"3D mirror reverses horizontal aim")
    pose.yaw=0;pose.pitch=0
    pose.leftPupil=Point(x:0.435,y:0.43);pose.rightPupil=Point(x:0.58,y:0.43)
    guard let pupil=GazeGeometry.eyeSample(center:eye,pupil:pose.leftPupil,width:pose.leftEyeWidth,roll:0,aspect:1) else{throw CheckFailure(message:"Pupil sample")}
    let gaze=GazeGeometry.ray(pose,center:eye,eye:pupil,aspect:1)
    try check(gaze.beam.end.x>base.beam.end.x && abs(gaze.beam.start.x-0.435)<1e-8,"Pupil offset moves origin and gaze direction")
    pose.roll=0.4
    let rolled=GazeGeometry.ray(pose,center:eye,eye:pupil,aspect:1)
    try check(abs(rolled.direction.y-gaze.direction.y)>0.03,"Head roll rotates eye-local gaze offset")
    pose.roll=0
    let game=GazeArcade(),target=gaze.beam.end
    _=game.observe(pose,aspect:1,time:1,bubble:target,radius:0.055)
    try check(game.usesPupils && game.preview.count==2,"Independent pupil-aware aim guides")
    pose.leftEye=0.07;pose.leftPupil=Point(x:0.1,y:0.1)
    let fired=game.observe(pose,aspect:1,time:1.05,bubble:target,radius:0.055)
    try check(fired.0==1 && fired.1 && game.score==1,"Blink fires cached open-eye 3D gaze and scores")
    try check(game.observe(pose,aspect:1,time:1.10,bubble:target,radius:0.055).0==0,"Held blink cannot repeat")
    game.expire(time:1.5)
    try check(game.preview.isEmpty,"Stale gaze guides expire")

    let loop=MouthBubbleCycle(),center=Point(x:0.5,y:0.60)
    try check(loop.held && loop.score==0,"Single bubble starts held")
    pose.mouth=0.30
    try check(loop.observe(pose,aspect:1,time:2)==nil && loop.held,"An initially open mouth is not armed")
    pose.mouth=0.08;_=loop.observe(pose,aspect:1,time:2.05)
    try check(loop.armed,"Closing arms held bubble")
    pose.mouth=0.28
    guard let launch=loop.observe(pose,aspect:1,time:2.1) else{throw CheckFailure(message:"Opening releases one bubble")}
    try check(!loop.held && launch.0==center && launch.1.length>0.5,"Release begins at the mouth with velocity")
    try check(!loop.catchBubble(from:center,to:center,radius:0.055,aspect:1,time:2.11),"No immediate self-catch")
    let above=Point(x:0.5,y:0.42),below=Point(x:0.5,y:0.78)
    _=loop.catchBubble(from:center,to:above,radius:0.055,aspect:1,time:2.2)
    _=loop.observe(pose,aspect:1,time:2.35)
    try check(!loop.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:2.36),"Must close and reopen to catch")
    pose.mouth=0.08;_=loop.observe(pose,aspect:1,time:2.40)
    pose.mouth=0.28;_=loop.observe(pose,aspect:1,time:2.53)
    try check(loop.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:2.55) && loop.held && loop.score==1,"Catch returns the same bubble to held state")
    try check(loop.observe(pose,aspect:1,time:2.57)==nil && loop.held,"Holding open cannot create a second bubble")
    pose.mouth=0.08;_=loop.observe(pose,aspect:1,time:2.6)
    pose.mouth=0.28
    try check(loop.observe(pose,aspect:1,time:2.7) != nil && !loop.held && loop.score==1,"Caught bubble can be released again")
    loop.expire(time:3.1)
    try check(!loop.catchBubble(from:above,to:below,radius:0.055,aspect:1,time:3.11),"Lost face cannot catch")

    guard let fit=HeadOval.from(pose,aspect:1) else{throw CheckFailure(message:"Face contour oval fit")}
    try check(fit.rx>0.1 && fit.ry>0.15 && fit.outline(aspect:1).count==65,"Face oval describes a closed collision boundary")
    let ball=BubblePhysics()
    ball.reset(aspect:1,position:Point(x:0.66,y:0.5),velocity:MotionVector(x:-0.5,y:0))
    let head=HeadOval(center:MotionVector(x:0.45,y:0.5),rx:0.14,ry:0.22,angle:0)
    ball.updateHead(head,aspect:1,time:4)
    let stationary=ball.step(dt:0.06,aspect:1,time:4.01)
    try check(stationary.contains{$0.head && !$0.finger} && ball.velocity.x>0,"Stationary face oval reflects incoming bubble")
    ball.reset(aspect:1,position:Point(x:0.65,y:0.5),velocity:MotionVector(x:0.15,y:0))
    ball.updateHead(HeadOval(center:MotionVector(x:0.30,y:0.5),rx:0.12,ry:0.22,angle:0.2),aspect:1,time:5)
    ball.updateHead(HeadOval(center:MotionVector(x:0.50,y:0.5),rx:0.12,ry:0.22,angle:0.2),aspect:1,time:5.1)
    let moved=ball.step(dt:0.04,aspect:1,time:5.1)
    try check(moved.contains{$0.head} && ball.velocity.x>0.5,"Moving tilted head transfers directional impulse")
    _=ball.step(dt:0.033,aspect:1,time:5.5)
    try check(ball.headOval==nil,"Stale head collider cannot produce phantom bounces")
}

// Keep all fixture arithmetic explicitly Double. Nested mixed-literal
// hypot/ternary expressions inside the image closure exceeded the x86_64
// Swift type-checker's budget in the optimized universal build.
private func irisFixtureRadiusSquared(px:Int,py:Int,centerX:Double,centerY:Double)->Double {
    let dx:Double=Double(px)-centerX
    let dy:Double=Double(py)-centerY
    let xx:Double=dx*dx
    let yy:Double=dy*dy
    return xx+yy
}

private func eyeImageChecks() throws {
    // A synthetic eye with an iris whose center moves independently of the
    // eyelids. This exercises the real Swift pixel kernel, not Vision.
    let contour:[Point]=[Point(x:20,y:40),Point(x:36,y:29),Point(x:60,y:26),Point(x:84,y:29),
                         Point(x:100,y:40),Point(x:84,y:51),Point(x:60,y:54),Point(x:36,y:51)]
    func eye(_ x:Double,_ y:Double)->GazeEyeMeasurement? {
        let offsetX:Double=x*80.0
        let offsetY:Double=y*80.0
        let centerX:Double=60.0+offsetX
        let centerY:Double=40.0+offsetY
        let sample:(Int,Int)->Double? = { (px:Int,py:Int) -> Double? in
            let radiusSquared:Double=irisFixtureRadiusSquared(px:px,py:py,centerX:centerX,centerY:centerY)
            if radiusSquared<121.0{return 0.12}
            if radiusSquared<196.0{return 0.36}
            return 0.78
        }
        return GazeEyeImage.locate(contour:contour,luminance:sample)
    }
    let leftResult:GazeEyeMeasurement?=eye(-0.19,0.035)
    let rightResult:GazeEyeMeasurement?=eye(0.19,-0.035)
    let downResult:GazeEyeMeasurement?=eye(0.05,0.08)
    let upResult:GazeEyeMeasurement?=eye(0.05,-0.08)
    guard let left=leftResult,let right=rightResult,let down=downResult,let up=upResult else{
        throw CheckFailure(message:"Visible eye disk extraction")
    }
    try check(left.offset.x < -0.13 && right.offset.x>0.13,"Image detector follows horizontal movement within fixed lids")
    try check(down.offset.y>0.025 && up.offset.y < -0.025,"Image detector follows vertical movement within fixed lids")
    try check(left.confidence>=0.48 && right.widthPixels>70,"Eye measurement confidence and native resolution")
    let flat:(Int,Int)->Double? = { (_:Int,_:Int) -> Double? in return 0.5 }
    let flatResult:GazeEyeMeasurement?=GazeEyeImage.locate(contour:contour,luminance:flat)
    try check(flatResult==nil,"Flat/low contrast eye is rejected")
    let tiny:[Point]=contour.map { (p:Point) -> Point in
        let x:Double=p.x/8.0
        let y:Double=p.y/8.0
        return Point(x:x,y:y)
    }
    let tinyResult:GazeEyeMeasurement?=GazeEyeImage.locate(contour:tiny,luminance:flat)
    try check(tinyResult==nil,"Under-resolved eye is rejected")
    var raw:CVPixelBuffer?
    let w=250,h=80
    try check(CVPixelBufferCreate(kCFAllocatorDefault,w,h,kCVPixelFormatType_32BGRA,nil,&raw)==kCVReturnSuccess,"Synthetic BGRA eye frame")
    guard let buffer=raw else{throw CheckFailure(message:"Synthetic eye buffer")}
    try check(CVPixelBufferLockBaseAddress(buffer,[])==kCVReturnSuccess,"Lock eye fixture")
    if let base=CVPixelBufferGetBaseAddress(buffer) {
        let data=base.assumingMemoryBound(to:UInt8.self),row=CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<h {
            for x in 0..<w {
                let leftRadius:Double=irisFixtureRadiusSquared(px:x,py:y,centerX:44.8,centerY:42.8)
                let rightRadius:Double=irisFixtureRadiusSquared(px:x,py:y,centerX:205.2,centerY:37.2)
                let radiusSquared:Double=Swift.min(leftRadius,rightRadius)
                let value:UInt8
                if radiusSquared<121.0{value=31}
                else if radiusSquared<196.0{value=92}
                else{value=199}
                let i:Int=y*row+x*4
                data[i]=value;data[i+1]=value;data[i+2]=value;data[i+3]=255
            }
        }
    }else{CVPixelBufferUnlockBaseAddress(buffer,[]);throw CheckFailure(message:"Eye fixture base address")}
    CVPixelBufferUnlockBaseAddress(buffer,[])
    let frameWidth:Double=Double(w)
    let frameHeight:Double=Double(h)
    var lhs:[Point]=[]
    var rhs:[Point]=[]
    for p in contour {
        let leftX:Double=p.x/frameWidth
        let rightPixelX:Double=p.x+130.0
        let rightX:Double=rightPixelX/frameWidth
        let normY:Double=p.y/frameHeight
        lhs.append(Point(x:leftX,y:normY))
        rhs.append(Point(x:rightX,y:normY))
    }
    let measured=GazeEyeImage.measure(buffer,left:lhs,right:rhs)
    let measuredLeftX:Double=measured.0?.offset.x ?? 0
    let measuredRightX:Double=measured.1?.offset.x ?? 0
    try check(measuredLeftX < -0.13 && measuredRightX>0.13,"BGRA stride and top-left eye crop geometry")
    var pose=MotionPose()
    pose.gazeImageEnabled=true;pose.faceCenter=Point(x:0.5,y:0.5)
    pose.faceRadiusX=0.12;pose.faceRadiusY=0.18;pose.leftEye=0.25;pose.rightEye=0.25
    pose.leftImageEye=left;pose.rightImageEye=left
    let both=GazeObservation.from(pose,aspect:16.0/9.0)
    try check(both.full != nil && both.imageRefined==true && (both.pupilX ?? 0)<0,"Binocular image signal is used")
    pose.rightImageEye=nil
    let one=GazeObservation.from(pose,aspect:16.0/9.0)
    try check(one.full==nil && one.head != nil,"Missing eye cannot silently substitute a landmark")
}

private func refinedGazeChecks() throws {
    let display=GazeDisplay(id:1,name:"Screen",x:0,y:0,width:1440,height:900)
    let desk=GazeDesktop([display])
    func obs(_ p:Point)->GazeObservation {
        var o=GazeObservation()
        // Deliberately fixed head. Only the image-measured pupil moves.
        o.yaw=0;o.pitch=0;o.roll=0;o.headX=0.5;o.headY=0.5;o.faceScale=0.30
        o.pupilX=(p.x-0.5)*0.40;o.pupilY=(p.y-0.5)*0.22
        o.imageRefined=true;o.eyeConfidence=0.85;o.leftEyePixels=60;o.rightEyePixels=62
        return o
    }
    let center=Point(x:0.5,y:0.5)
    var frames=Array(repeating:obs(center),count:9)
    frames[0].pupilX=0.30
    try check(GazeCalibrationPoint.make(target:center,observations:frames,requireImage:true) != nil,"Stable median tolerates one bad frame")
    var unstable:[GazeObservation]=[]
    for i in 0..<9 {
        var o=obs(center);o.pupilX=Double(i-4)*0.045;unstable.append(o)
    }
    try check(GazeCalibrationPoint.make(target:center,observations:unstable,requireImage:true)==nil,"Unstable fixation is rejected")
    var points:[GazeCalibrationPoint]=[]
    for y in [0.08,0.36,0.64,0.92] {
        for x in [0.08,0.36,0.64,0.92] {
            let q=Point(x:x,y:y)
            if let row=GazeCalibrationPoint.make(target:q,observations:Array(repeating:obs(q),count:9),requireImage:true){points.append(row)}
        }
    }
    guard let row=GazeCalibrationPoint.make(target:center,observations:Array(repeating:obs(center),count:9),requireImage:true) else{
        throw CheckFailure(message:"Center fixation")
    }
    points.append(row)
    guard var model=GazeCalibration.fit(displays:[display],points:points,imageCalibrated:true) else{
        throw CheckFailure(message:"Image-first regression")
    }
    let targets=[Point(x:0.23,y:0.25),Point(x:0.77,y:0.73),Point(x:0.76,y:0.23),Point(x:0.24,y:0.76),Point(x:0.5,y:0.66)]
    let diagonal=hypot(display.width,display.height)
    var checks:[GazeValidationTarget]=[]
    for q in targets {
        let observation:GazeObservation=obs(q)
        let prediction:Point?
        if let vector=observation.full {prediction=model.predictFull(vector)}
        else{prediction=nil}
        let item=GazeValidationTarget(target:q,predicted:prediction,displayDiagonal:diagonal,displayID:display.id)
        checks.append(item)
    }
    let verification=GazeValidation.measure(checks,desktop:desk)
    try check(verification.passed && verification.meanPoints<25,"Unseen synthetic targets measured with head fixed")
    model.validation=verification
    var misses:[GazeValidationTarget]=[]
    for (i,c) in checks.enumerated() {
        let predicted:Point?
        if i<2{predicted=nil}
        else{predicted=Point(x:c.target.x+0.2,y:c.target.y)}
        let item=GazeValidationTarget(target:c.target,predicted:predicted,displayDiagonal:diagonal,displayID:display.id)
        misses.append(item)
    }
    try check(!GazeValidation.measure(misses,desktop:desk).passed,"Low coverage and wrong gaze cannot pass verification")
    var allDisplays:[GazeValidationTarget]=checks
    for c in checks {
        allDisplays.append(GazeValidationTarget(target:c.target,predicted:nil,displayDiagonal:diagonal,displayID:2))
    }
    let multiVerification=GazeValidation.measure(allDisplays,desktop:desk)
    try check(!multiVerification.passed,"A missing monitor cannot be masked by a good monitor")
    var weak=obs(center);weak.eyeConfidence=0.2
    try check(model.estimate(weak,time:0).quality == .headOnly,"Low image confidence excludes measured gaze")
    var old=obs(center);old.imageRefined=false
    try check(model.estimate(old,time:0).quality == .headOnly,"A refined calibration never uses legacy pupil data")
    var shifted=obs(center);shifted.headX=0.8
    try check(model.estimate(shifted,time:0).state == .uncalibrated,"Large seating change requires recalibration")
    var filter=GazeMotionFilter()
    let first=model.estimate(obs(center),time:0)
    let jitter=model.estimate(obs(Point(x:0.515,y:0.5)),time:0.05)
    _=filter.apply(first,measurementTime:1,calibration:model)
    let damped=filter.apply(jitter,measurementTime:1.05,calibration:model)
    try check((damped.desktop?.x ?? 1)<(jitter.desktop?.x ?? 0) && damped.rawDesktop==jitter.desktop,"Small fresh jitter is smoothed; raw prediction is retained")
    var csvStudy=EyeStudy(displays:[display],calibration:model)
    csvStudy.samples=[damped];csvStudy.duration=0.05
    let csvLines=csvStudy.csv().split(separator:"\n").map{String($0)}
    try check(csvLines.count==2,"CSV header and gaze sample")
    let csvHeader=csvLines[0].components(separatedBy:",")
    let csvRow=csvLines[1].components(separatedBy:",")
    try check(csvHeader.count==28 && csvRow.count==28,"CSV preserves all 28 columns")
    try check(csvHeader[22]=="raw_desktop_x" && csvHeader[27]=="image_refined","Raw and image metadata column order")
    let exportedRaw=Double(csvRow[22]) ?? -1
    try check(abs(exportedRaw-(jitter.desktop?.x ?? 0))<0.000002,"CSV retains original gaze estimate")
    try check(csvRow[24]=="0.850000" && csvRow[25]=="60.000000" && csvRow[26]=="62.000000" && csvRow[27]=="1","CSV preserves confidence, pixel widths and refined state")

    let duplicate=filter.apply(jitter,measurementTime:1.05,calibration:model)
    try check(duplicate.desktop==damped.desktop,"Repeated camera frame does not advance filter")
    var closed=obs(center);closed.blink=true
    let blink=filter.apply(model.estimate(closed,time:0.10),measurementTime:1.10,calibration:model)
    try check(blink.state == .blink && blink.desktop==nil,"Blink clears the filter")
    let moved=model.estimate(obs(Point(x:0.8,y:0.2)),time:0.15)
    let reacquired=filter.apply(moved,measurementTime:1.15,calibration:model)
    try check(reacquired.desktop==moved.desktop,"No interpolation across tracking loss")
    let data=try JSONEncoder().encode(model)
    let decoded=try JSONDecoder().decode(GazeCalibration.self,from:data)
    try check(decoded.validation?.passed==true && decoded.validation?.targets.count==5 && decoded.featureMode==model.featureMode,"Calibration and validation roundtrip")
    // Old packages had no image metadata, feature-mode or verification keys.
    var oldModel=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    oldModel.removeValue(forKey:"featureMode");oldModel.removeValue(forKey:"validation");oldModel.removeValue(forKey:"imageCalibrated")
    let legacy=try JSONSerialization.data(withJSONObject:oldModel)
    let decodedLegacy=try JSONDecoder().decode(GazeCalibration.self,from:legacy)
    try check(decodedLegacy.validation==nil && decodedLegacy.imageCalibrated==nil,"Old study calibration metadata remains readable")
}

private func eyeStudyChecks() throws {
    // Two dissimilar displays, including a negative Quartz desktop origin.
    let displays=[GazeDisplay(id:1,name:"Left",x:-1000,y:0,width:1000,height:800),
                  GazeDisplay(id:2,name:"Primary",x:0,y:0,width:1200,height:900)]
    let desk=GazeDesktop(displays)
    func observation(_ target:Point)->GazeObservation {
        var o=GazeObservation()
        o.yaw=(target.x-0.5)*0.8;o.pitch=(target.y-0.5)*0.7;o.roll=0
        o.headX=0.5;o.headY=0.5;o.faceScale=0.3
        o.pupilX=(target.x-0.5)*0.4;o.pupilY=(target.y-0.5)*0.4;o.leftEye=0.25;o.rightEye=0.25
        return o
    }
    var points:[GazeCalibrationPoint]=[]
    for display in displays {
        for y in [0.08,0.5,0.92] {for x in [0.08,0.5,0.92] {
            let target=desk.normalized(display.global(Point(x:x,y:y)))
            let frames=Array(repeating:observation(target),count:10)
            guard let p=GazeCalibrationPoint.make(target:target,observations:frames) else{throw CheckFailure(message:"Target aggregation")}
            points.append(p)
        }}
    }
    guard var model=GazeCalibration.fit(displays:displays,points:points) else{throw CheckFailure(message:"Multi-display calibration")}
    try check(model.fullModel != nil && model.crossCheckPoints<150,"Held-out synthetic calibration fit")
    let target=desk.normalized(displays[0].global(Point(x:0.5,y:0.5)))
    let good=model.estimate(observation(target),time:0)
    try check(good.state == .screen && good.displayID==1 && good.quality == .pupils && abs((good.local?.x ?? 0)-0.5)<0.10,"Negative origins and local screen mapping")
    let target2=desk.normalized(displays[1].global(Point(x:0.5,y:0.5)))
    let second=model.estimate(observation(target2),time:0.05)
    try check(second.displayID==2 && second.state == .screen,"Independent second-display mapping")
    var headOnly=observation(target);headOnly.pupilX=nil;headOnly.pupilY=nil
    let fallback=model.estimate(headOnly,time:0.10)
    try check(fallback.quality == .headOnly,"Missing pupils have separate head-only quality")
    var blink=headOnly;blink.blink=true
    try check(model.estimate(blink,time:0.15).state == .blink && model.estimate(nil,time:0.20).state == .lost,"Blink and tracking dropout are not screen hits")
    try check(model.classify(Point(x:1.2,y:0.5)).0 == .right && model.classify(Point(x:0.5,y:1.2)).0 == .below,"Offscreen predictions are not clamped onto monitors")
    try check(model.classify(desk.normalized(Point(x:-400,y:850))).0 == .gap,"Desktop gap outside shorter display")
    var keyboard=observation(target2);keyboard.pitch=1.1;keyboard.headY=0.7
    model.keyboard=keyboard.head
    let typed=model.estimate(keyboard,time:0.25)
    try check(typed.state == .keyboard && typed.displayID==nil,"Explicit keyboard posture classification")
    var study=EyeStudy(displays:displays,calibration:model)
    study.samples=[good,second,fallback,model.estimate(blink,time:0.15),model.estimate(nil,time:0.20),typed]
    study.duration=0.3
    try check(study.valid(),"Valid monotonic gaze study")
    try check(study.sample(at:0.16)?.state == .blink && study.sample(at:0.29)?.state == .keyboard,"Replay cursor seeks time and offscreen event")
    let heat=GazeHeatGrid.build(study,includeHead:false)
    let withHead=GazeHeatGrid.build(study,includeHead:true)
    let sum=heat[1]?.bins.reduce(0,+) ?? 0
    try check(sum>0 && (withHead[1]?.bins.reduce(0,+) ?? 0)>sum,"Dwell heat excludes head-only unless explicitly enabled")
    try check(study.csv().contains("desktop_x") && study.csv().contains("keyboard"),"CSV includes time, head, eye and offscreen state")
    let legacyCSV=study.csv().split(separator:"\n").map{String($0)}
    for line in legacyCSV.dropFirst() {
        let columns=line.components(separatedBy:",")
        try check(columns.count==28 && columns.suffix(6).allSatisfy{$0.isEmpty},"Legacy CSV preserves empty refined metadata columns")
    }
    let data=try JSONEncoder().encode(study)
    let decoded=try JSONDecoder().decode(EyeStudy.self,from:data)
    try check(decoded.valid() && decoded.samples.count==study.samples.count,"Study JSON roundtrip")
    guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:16,pixelsHigh:16,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bitmapFormat:.alphaNonpremultiplied,bytesPerRow:64,bitsPerPixel:32),
          let png=bitmap.representation(using:.png,properties:[:]) else {throw CheckFailure(message:"Gaze test screenshot")}
    let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("AirPunchGaze-"+UUID().uuidString+".airpunchgaze")
    defer{try? FileManager.default.removeItem(at:tmp)}
    try GazeStudyPackage.save(study,images:[1:png,2:png],to:tmp)
    let (loaded,images)=try GazeStudyPackage.load(tmp)
    try check(loaded.samples.count==6 && images.count==2 && images[1]==png,"Study package saves/reopens screenshot and gaze data")
    var overwrite=false
    do {try GazeStudyPackage.save(study,images:[1:png,2:png],to:tmp);overwrite=true}catch{}
    try check(!overwrite,"Study package never overwrites an existing recording")
}

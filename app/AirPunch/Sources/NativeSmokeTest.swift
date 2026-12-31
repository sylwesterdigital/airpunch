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
    print("Collision, swept strike, re-arm, dropout, mapping, procedural voices, Metal pipeline and geometry passed")
}

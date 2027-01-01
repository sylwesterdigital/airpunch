import AppKit
import AVFoundation
import Vision
import CoreVideo
import QuartzCore

private final class HandDetector {
    let request = VNDetectHumanHandPoseRequest()
    private var wrists: [Int:(point:Point,time:Double)] = [:]
    private var nextID = 0
    init() { request.maximumHandCount = 2 }
    private func point(_ observation: VNHumanHandPoseObservation,_ joint: VNHumanHandPoseObservation.JointName) -> Point? {
        guard let p = try? observation.recognizedPoint(joint),p.confidence >= 0.45 else { return nil }
        return Point(x:Double(p.location.x),y:1-Double(p.location.y))
    }
    func detect(_ buffer: CVPixelBuffer, skeleton: Bool) -> ([Stick],[[Point]],Double?) {
        do { try VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up,options:[:]).perform([request]) }
        catch { wrists = [:]; return ([],[],nil) }
        let hands = (request.results ?? []).compactMap { observation -> (VNHumanHandPoseObservation,Point)? in
            guard let wrist = point(observation,.wrist) else { return nil }; return (observation,wrist)
        }
        let now=CACurrentMediaTime()
        wrists=wrists.filter{now-$0.value.time<0.25}
        var assigned: [Int:Int] = [:], used = Set<Int>()
        // Nearest wrist association rather than trusting Vision result ordering.
        var pairs: [(Int,Int,Double)] = []
        for (i,hand) in hands.enumerated() {
            for (id,wrist) in wrists { pairs.append((i,id,hand.1.distance(to:wrist.point,aspect:1))) }
        }
        for (i,id,d) in pairs.sorted(by: { $0.2 < $1.2 }) where d < 0.30 {
            if assigned[i] == nil && !used.contains(id) { assigned[i]=id; used.insert(id) }
        }
        for i in hands.indices where assigned[i] == nil {
            let id=nextID; nextID+=1
            assigned[i]=id;used.insert(id)
        }
        var nextWrists=wrists
        var result:[Stick]=[]
        var bones:[[Point]]=[]
        var palmSizes:[Double]=[]
        let aspect=Double(CVPixelBufferGetWidth(buffer))/max(1,Double(CVPixelBufferGetHeight(buffer)))
        typealias J=VNHumanHandPoseObservation.JointName
        let joints:[(Finger,J,J,J)]=[
            (.index,.indexTip,.indexDIP,.indexPIP),(.middle,.middleTip,.middleDIP,.middlePIP),(.thumb,.thumbTip,.thumbIP,.thumbMP),
            (.ring,.ringTip,.ringDIP,.ringPIP),(.little,.littleTip,.littleDIP,.littlePIP)]
        for (i,hand) in hands.enumerated() {
            guard let id = assigned[i] else { continue }
            nextWrists[id] = (hand.1,now)
            if let middle=point(hand.0,.middleMCP),let index=point(hand.0,.indexMCP),let little=point(hand.0,.littleMCP) {
                let length=hand.1.distance(to:middle,aspect:aspect),width=index.distance(to:little,aspect:aspect)
                palmSizes.append(hypot(length,width))
            }
            if skeleton {
                typealias J=VNHumanHandPoseObservation.JointName
                let chains:[[J]]=[
                    [.wrist,.thumbCMC,.thumbMP,.thumbIP,.thumbTip],
                    [.wrist,.indexMCP,.indexPIP,.indexDIP,.indexTip],
                    [.wrist,.middleMCP,.middlePIP,.middleDIP,.middleTip],
                    [.wrist,.ringMCP,.ringPIP,.ringDIP,.ringTip],
                    [.wrist,.littleMCP,.littlePIP,.littleDIP,.littleTip]
                ]
                for chain in chains {
                    for k in 1..<chain.count {
                        if let a=point(hand.0,chain[k-1]),let b=point(hand.0,chain[k]){bones.append([a,b])}
                    }
                }
            }
            for (finger,tipJoint,baseJoint,fallback) in joints {
                if let tip = point(hand.0,tipJoint), let base = point(hand.0,baseJoint) ?? point(hand.0,fallback) {
                    result.append(Stick(id: StickID(hand:id,finger:finger),tip:tip,base:base))
                }
            }
        }
        wrists=nextWrists; return (result,bones,palmSizes.isEmpty ? nil:palmSizes.reduce(0,+)/Double(palmSizes.count))
    }
}

/// Delegate callbacks run on the capture queue. Only one Vision job is allowed
/// in flight; the renderer gets new frames independently, never a Vision backlog.
private final class FrameSink: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let visionQueue = DispatchQueue(label:"airpunch.vision",qos:.userInitiated)
    let gate = DispatchSemaphore(value:1)
    let detector = HandDetector()
    private let poseDetector = PoseDetector()
    private let poseQueue = DispatchQueue(label:"airpunch.pose",qos:.userInitiated)
    private let poseGate = DispatchSemaphore(value:1)
    private let poseLock = NSLock()
    private var poseEnabled:Bool
    private var faceEnabled:Bool
    private var fastFace:Bool
    private var handEnabled:Bool
    private var preciseGaze:Bool
    private var lastPoseSchedule=0.0
    private var lastBodySchedule=0.0
    func setTracking(skeleton:Bool,face:Bool,fast:Bool,hands:Bool,gaze:Bool) {
        poseLock.lock();poseEnabled=skeleton;faceEnabled=face;fastFace=fast;handEnabled=hands;preciseGaze=gaze;poseLock.unlock()
    }
    let frame: (CVPixelBuffer,Double)->Void
    let hands: ([Stick],[[Point]],Double?,Double)->Void
    let pose: (MotionPose,Double)->Void
    init(poseEnabled:Bool,faceEnabled:Bool,fastFace:Bool,handEnabled:Bool,preciseGaze:Bool,frame:@escaping(CVPixelBuffer,Double)->Void,hands:@escaping([Stick],[[Point]],Double?,Double)->Void,pose:@escaping(MotionPose,Double)->Void) {
        self.poseEnabled=poseEnabled;self.faceEnabled=faceEnabled;self.fastFace=fastFace;self.handEnabled=handEnabled;self.preciseGaze=preciseGaze;self.frame=frame;self.hands=hands;self.pose=pose
    }
    func captureOutput(_ output: AVCaptureOutput,didOutput sampleBuffer: CMSampleBuffer,from connection: AVCaptureConnection) {
        if let buffer=CMSampleBufferGetImageBuffer(sampleBuffer) { accept(buffer) }
    }
    func accept(_ buffer: CVPixelBuffer) {
        let time = CACurrentMediaTime()
        frame(buffer,time)
        poseLock.lock()
        let enabled=poseEnabled
        let wantsGaze=preciseGaze
        let wantsHands=handEnabled || enabled
        let schedulePose=(enabled || faceEnabled) && time-lastPoseSchedule >= (fastFace ? 0.025:0.13)
        let includeBody=enabled && time-lastBodySchedule>=0.13
        if schedulePose {lastPoseSchedule=time}
        poseLock.unlock()
        if wantsHands && gate.wait(timeout:.now()) == .success {
            visionQueue.async { [self] in
                defer { gate.signal() }
                let (sticks,bones,scale)=detector.detect(buffer,skeleton:enabled)
                hands(sticks,bones,scale,time)
            }
        }
        if schedulePose && poseGate.wait(timeout:.now()) == .success {
            if includeBody {lastBodySchedule=time}
            poseQueue.async { [self] in
                defer {poseGate.signal()}
                pose(poseDetector.detect(buffer,includeBody:includeBody,includeGaze:wantsGaze),time)
            }
        }
    }
}

/// Main-thread source coordinator. Generation tokens suppress callbacks from
/// previously selected sources; the session itself starts/stops off the UI thread.
final class VideoSource {
    var onFrame: ((CVPixelBuffer,Double)->Void)?
    var onHands: (([Stick],[[Point]],Double?,Double)->Void)?
    var onPose: ((MotionPose,Double)->Void)?
    var poseEnabled=false {didSet{syncTracking()}}
    var faceEnabled=false {didSet{syncTracking()}}
    var fastFace=false {didSet{syncTracking()}}
    var handEnabled=true {didSet{syncTracking()}}
    var preciseGaze=false {didSet{syncTracking()}}
    private func syncTracking(){sink?.setTracking(skeleton:poseEnabled,face:faceEnabled,fast:fastFace,hands:handEnabled,gaze:preciseGaze)}
    var onStatus: ((String)->Void)?
    private let cameraQueue = DispatchQueue(label:"airpunch.camera",qos:.userInitiated)
    private var generation = UUID()
    private var session: AVCaptureSession?
    private var sink: FrameSink?
    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private var timer: Timer?
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?
    /// Capture or local source playback is active; update checks are deferred.
    private var sourceRequested=false
    private var cameraRequested=false
    var isLiveCamera:Bool {cameraRequested && session?.isRunning == true}
    var isActive: Bool { sourceRequested || session != nil || player != nil }
    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.devices(for:.video)
    }
    func stop() {
        generation=UUID(); sourceRequested=false;cameraRequested=false;timer?.invalidate(); timer=nil
        if let o=endObserver { NotificationCenter.default.removeObserver(o) }; endObserver=nil
        if let o=failureObserver { NotificationCenter.default.removeObserver(o) }; failureObserver=nil
        player?.pause(); player=nil; output=nil
        if let s=session { cameraQueue.async { s.stopRunning() } }; session=nil; sink=nil
    }
    private func makeSink(_ token: UUID) -> FrameSink {
        FrameSink(poseEnabled:poseEnabled,faceEnabled:faceEnabled,fastFace:fastFace,handEnabled:handEnabled,preciseGaze:preciseGaze,frame: { [weak self] buffer,time in
            DispatchQueue.main.async { [weak self] in
                guard let self=self,self.generation==token else { return }; self.onFrame?(buffer,time)
            }
        },hands: { [weak self] sticks,bones,scale,time in
            DispatchQueue.main.async { [weak self] in
                guard let self=self,self.generation==token,(self.handEnabled || self.poseEnabled) else { return }; self.onHands?(sticks,bones,scale,time)
            }
        },pose: { [weak self] pose,time in
            DispatchQueue.main.async { [weak self] in
                guard let self=self,self.generation==token,(self.poseEnabled || self.faceEnabled) else{return}
                self.onPose?(pose,time)
            }
        })
    }
    func camera(_ device: AVCaptureDevice) {
        stop();sourceRequested=true;cameraRequested=true;let token=generation
        onStatus?("Requesting camera access…")
        AVCaptureDevice.requestAccess(for:.video) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self=self,self.generation==token else { return }
                guard allowed else { self.onStatus?("Camera denied · enable in System Settings → Privacy & Security → Camera");return }
                let session=AVCaptureSession(),sink=self.makeSink(token)
                self.session=session; self.sink=sink
                self.cameraQueue.async {
                    do {
                        session.beginConfiguration()
                        do {
                        defer { session.commitConfiguration() }
                        let input=try AVCaptureDeviceInput(device:device)
                        guard session.canAddInput(input) else { throw NSError(domain:"Camera input unavailable",code:1) }
                        session.addInput(input)
                        // Prefer real eye pixels rather than upsampling a 720p
                        // image. The camera may offer only the smaller preset.
                        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
                        else if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                        let out=AVCaptureVideoDataOutput()
                        out.videoSettings=[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
                                           kCVPixelBufferMetalCompatibilityKey as String:true,
                                           kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()]
                        out.alwaysDiscardsLateVideoFrames=true
                        out.setSampleBufferDelegate(sink,queue:self.cameraQueue)
                        guard session.canAddOutput(out) else { throw NSError(domain:"Camera output unavailable",code:2) }
                        session.addOutput(out)
                        }
                        session.startRunning()
                        DispatchQueue.main.async {
                            guard self.generation==token else { self.cameraQueue.async { session.stopRunning() }; return }
                            self.onStatus?(session.isRunning ? "LIVE · "+device.localizedName : "Camera could not start")
                        }
                    } catch {
                        DispatchQueue.main.async { if self.generation==token { self.onStatus?("Camera unavailable · "+error.localizedDescription) } }
                    }
                }
            }
        }
    }
    func movie(_ url: URL) {
        stop();sourceRequested=true;let token=generation
        let item=AVPlayerItem(url:url)
        let out=AVPlayerItemVideoOutput(pixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String:true,
                                           kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()])
        item.add(out)
        let player=AVPlayer(playerItem:item),sink=makeSink(token)
        player.isMuted=true; self.player=player; output=out; self.sink=sink
        onStatus?("FILE · "+url.lastPathComponent)
        endObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self,weak player] _ in
            guard let self=self,self.generation==token else { return }
            self.onHands?([],[],nil,CACurrentMediaTime());self.onPose?(MotionPose(),CACurrentMediaTime()); player?.seek(to:.zero); player?.play()
        }
        failureObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemFailedToPlayToEndTime,object:item,queue:.main) { [weak self] _ in
            guard let self=self,self.generation==token else { return }; self.onStatus?("Video could not play")
        }
        let t=Timer(timeInterval:1.0/60,repeats:true) { [weak self,weak out] _ in
            guard let self=self,self.generation==token,let out=out else { return }
            if item.status == .failed { self.onStatus?("Video unavailable · "+(item.error?.localizedDescription ?? "unknown error"));return }
            let time=out.itemTime(forHostTime:CACurrentMediaTime())
            if out.hasNewPixelBuffer(forItemTime:time),let buffer=out.copyPixelBuffer(forItemTime:time,itemTimeForDisplay:nil) {
                sink.accept(buffer)
            }
        }
        timer=t; RunLoop.main.add(t,forMode:.common); player.play()
    }
}

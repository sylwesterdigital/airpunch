import AppKit
import Metal
import AVFoundation
import QuartzCore
import UniformTypeIdentifiers
#if AIRPUNCH_SPARKLE
import Sparkle
#endif

let background = NSColor(srgbRed:0.045,green:0.065,blue:0.083,alpha:1)
let ink=NSColor(srgbRed:0.89,green:0.94,blue:0.96,alpha:1)
let muted=NSColor(srgbRed:0.53,green:0.64,blue:0.70,alpha:1)
let accent=NSColor(srgbRed:0.32,green:0.89,blue:0.78,alpha:1)
func label(_ string:String,size:CGFloat=12,color:NSColor=ink,weight:NSFont.Weight = .regular,mono:Bool=false) -> NSTextField {
    let l=NSTextField(labelWithString:string)
    l.font=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:weight) : NSFont.systemFont(ofSize:size,weight:weight)
    l.textColor=color; l.lineBreakMode = .byTruncatingTail
    return l
}
func stack(_ axis:NSUserInterfaceLayoutOrientation,_ views:[NSView],spacing:CGFloat=8) -> NSStackView {
    let v=NSStackView(views:views);v.orientation=axis;v.spacing=spacing
    v.alignment=axis == .vertical ? .leading : .centerY
    return v
}
func spacer() -> NSView { let v=NSView();v.setContentHuggingPriority(.defaultLow,for:.horizontal);return v }
func separator() -> NSBox { let b=NSBox();b.boxType = .separator;return b }

final class AirPunch: NSObject, NSApplicationDelegate {
    var window:NSWindow!
    let stage=Stage()
    let source=VideoSource()
    let synth=Synth()
    let hitEngine=HitEngine()
    let stringGesture=StringGesture()
    let frameGesture=FrameGesture()
    let bubble=BubblePhysics()
    let perspective=PerspectiveScale()
    let arcade=FaceArcade()
    let gazeArcade=GazeArcade()
    let mouthLoop=MouthBubbleCycle()
    var headHits=0
    var lastHeadHit = -Double.infinity
    var lastMotionTick=0.0
    var lastBubbleSound=0.0
    var playMode:PlayMode = .pads
    var stringTone:StringTone = .sine
    var calibrationDeadline:Double?
    var lastPose=0.0
    let modePopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let tonePopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let reachSlider=NSSlider(value:0.625,minValue:0.10,maxValue:2.0,target:nil,action:nil)
    let reachLabel=label("63%",color:muted,mono:true)
    let contactSlider=NSSlider(value:0.08,minValue:0.025,maxValue:0.14,target:nil,action:nil)
    let contactLabel=label("8%",color:muted,mono:true)
    let motionLabel=label("",color:accent,weight:.semibold,mono:true)
    let adaptiveButton=NSButton(checkboxWithTitle:"Adaptive depth",target:nil,action:nil)
    let skeletonButton=NSButton(checkboxWithTitle:"Skeleton + face",target:nil,action:nil)
    var calibrateButton:NSButton!
    let studio=SessionStudio()
    let eyeStudy=EyeTrackingStudio()
    var eyeMainWasVisible=false
    let sessionBadge=label("STUDIO",color:muted,weight:.semibold,mono:true)
    var captureControls:[NSControl]=[]
    var pendingSession:URL?
    var renderer: VideoRenderer!
    var pads=Pad.defaults
    var selected: UUID?
    var counts:[UUID:Int]=[:], levels:[UUID:Double]=[:], hitCount=0
    var history:[Hit]=[]
    var started=CACurrentMediaTime(),lastTracking=0.0
    var rawSticks:[Stick]=[]
    var currentDevices:[AVCaptureDevice]=[]
    var edit=false,demo=false,mirror=true
    var timer:Timer?
    var mousePrevious:Point?
    var audioStatus=""
    let sourcePopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let selectPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let voicePopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let fingerPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    let sizeSlider=NSSlider(value:0.09,minValue:0.035,maxValue:0.20,target:nil,action:nil)
    let volumeSlider=NSSlider(value:0.65,minValue:0,maxValue:1,target:nil,action:nil)
    let countLabel=label("0000",size:36,color:accent,weight:.bold,mono:true)
    let timeLabel=label("00:00",size:24,color:ink,weight:.medium,mono:true)
    let trackLabel=label("0 HANDS",color:muted,weight:.semibold,mono:true)
    let statusLabel=label("NO SOURCE",color:muted,weight:.medium)
    let editorLabel=label("PAD MAPPING",color:muted,weight:.semibold,mono:true)
    let padList=NSStackView(frame:.zero)
    let hitTimeline=HitTimeline()
    let historyLabel=label("No hits yet",color:muted,mono:true)
    let hint=label("Move a fingertip across a ring to trigger its sound.",color:muted)
    let editButton=NSButton(checkboxWithTitle:"Edit pads",target:nil,action:nil)
    let demoButton=NSButton(checkboxWithTitle:"Mouse demo",target:nil,action:nil)
    let mirrorButton=NSButton(checkboxWithTitle:"Mirror",target:nil,action:nil)
    var previewButton:NSButton!
    var removeButton:NSButton!
#if AIRPUNCH_SPARKLE
    private var updaterController: SPUStandardUpdaterController?
    private var updateWaitTimer: Timer?
    private var pendingUpdateInstall: (() -> Void)?
    fileprivate var updateBusy: Bool {
        // Do not interrupt a camera performance, capture, playback, session
        // save/load/finalization, pending Finder open, or unsaved session.
        studio.busy || studio.isPlaying || studio.dirty || eyeStudy.active || eyeStudy.busy || eyeStudy.dirty || source.isActive || demo || edit || pendingSession != nil
    }
    @objc private func resumePendingUpdate(_ timer: Timer) {
        guard !updateBusy else{return}
        timer.invalidate();updateWaitTimer=nil
        let install=pendingUpdateInstall;pendingUpdateInstall=nil;install?()
    }
    @objc private func toggleAutomaticUpdateChecks(_ sender:NSMenuItem) {
        guard let updater=updaterController?.updater else{return}
        updater.automaticallyChecksForUpdates = !updater.automaticallyChecksForUpdates
        sender.state=updater.automaticallyChecksForUpdates ? .on:.off
    }
#endif
    private func installMenu() {
        let menu=NSMenu()
        let appItem=NSMenuItem()
        menu.addItem(appItem)
        let appMenu=NSMenu(title:"AirPunch")
        appItem.submenu=appMenu
        let about=NSMenuItem(title:"About AirPunch",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        about.target=NSApp;appMenu.addItem(about)
#if AIRPUNCH_SPARKLE
        if let controller=updaterController {
            let check=NSMenuItem(title:"Check for Updates…",action:#selector(SPUStandardUpdaterController.checkForUpdates(_:)),keyEquivalent:"")
            check.target=controller;appMenu.addItem(check)
            let automatic=NSMenuItem(title:"Automatically Check for Updates",action:#selector(toggleAutomaticUpdateChecks(_:)),keyEquivalent:"")
            automatic.target=self;automatic.state=controller.updater.automaticallyChecksForUpdates ? .on:.off
            appMenu.addItem(automatic)
        }
#endif
        appMenu.addItem(.separator())
        let studioItem=NSMenuItem(title:"Session Studio",action:#selector(showStudio),keyEquivalent:"")
        studioItem.target=self;appMenu.addItem(studioItem)
        let eyeItem=NSMenuItem(title:"Eye Tracking Pro…",action:#selector(showEyeStudy),keyEquivalent:"")
        eyeItem.target=self;appMenu.addItem(eyeItem)
        let stopEye=NSMenuItem(title:"Stop Eye Tracking Recording",action:#selector(stopEyeStudy),keyEquivalent:"")
        stopEye.target=self;appMenu.addItem(stopEye)
        appMenu.addItem(.separator())
        let quit=NSMenuItem(title:"Quit AirPunch",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        quit.target=NSApp;appMenu.addItem(quit);NSApp.mainMenu=menu
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.appearance=NSAppearance(named:.darkAqua)
        guard let device=MTLCreateSystemDefaultDevice(),let r=try? VideoRenderer(device:device) else {
            let a=NSAlert();a.messageText="AirPunch requires a working Metal device";a.runModal();NSApp.terminate(nil);return
        }
        renderer=r
        if let data=UserDefaults.standard.data(forKey:"airpunch.pads.v1"),
           let saved=try? JSONDecoder().decode([Pad].self,from:data),!saved.isEmpty,saved.count<=12,
           Set(saved.map{$0.id}).count==saved.count,
           saved.allSatisfy({$0.radius.isFinite && $0.radius>=0.035 && $0.radius<=0.20 && (0...1).contains($0.center.x) && (0...1).contains($0.center.y)}) { pads=saved }
        selected=pads.first?.id
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:1280,height:840),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="AirPunch — Motion Instrument";window.minSize=NSSize(width:1060,height:810)
        window.backgroundColor=background;window.center()
        buildUI()
        eyeStudy.cameraAvailable={ [weak self] in self?.source.isLiveCamera ?? false }
        eyeStudy.onActivity={ [weak self] in
            guard let self=self else{return}
            self.hitEngine.reset();self.resetString()
            self.synth.stopAll();self.refreshModeControls()
        }
        eyeStudy.onRecordingVisibility={ [weak self] recording in
            guard let self=self else{return}
            if recording {self.eyeMainWasVisible=self.window.isVisible;self.window.orderOut(nil)}
            else if self.eyeMainWasVisible {self.window.orderFront(nil)}
        }
        source.onFrame={ [weak self] buffer,time in
            guard let self=self else{return}; self.renderer.setImage(buffer)
            if abs(self.stage.aspect-self.renderer.aspect)>0.001 { self.hitEngine.reset();self.resetString();self.perspective.reset();self.resetFaceGames();self.stage.aspect=self.renderer.aspect;self.resetBubbleForMode() }
            self.stage.aspect=self.renderer.aspect; self.stage.hasVideo=true
            self.studio.recordFrame(buffer,time:time)
        }
        source.onHands={ [weak self] sticks,bones,scale,time in self?.receive(sticks,bones:bones,palmScale:scale,time:time) }
        source.onPose={ [weak self] pose,time in
            guard let self=self else{return}
            if self.eyeStudy.active {
                if CACurrentMediaTime()-time<0.30 {self.eyeStudy.receive(pose,aspect:pose.sourceAspect ?? self.stage.aspect,time:time)}
                return
            }
            guard !self.demo,CACurrentMediaTime()-time<(self.playMode.usesFaceGame ? 0.30:0.8) else{return}
            self.receivePose(pose,time:time)
        }
        source.onStatus={ [weak self] s in self?.setStatus(s) }
        stage.onSelect={ [weak self] id in self?.select(id) }
        stage.onMove={ [weak self] id,p in
            guard let self=self,!self.studio.locked,let i=self.pads.firstIndex(where:{$0.id==id}) else{return}
            self.pads[i].center=p;self.updateStage();self.save()
        }
        stage.onMouse={ [weak self] p in self?.mouse(p) }
        studio.onCapture={ [weak self] in
            guard let self=self else {return SessionData(source:"No source",mirrored:false,aspect:16.0/9.0,pads:Pad.defaults)}
            guard !self.eyeStudy.active else {
                let alert=NSAlert();alert.messageText="Close Eye Tracking Pro before recording a performance.";alert.runModal();return nil
            }
            guard self.playMode == .pads else {
                let alert=NSAlert();alert.messageText="This performance mode is live-only"
                alert.informativeText="Choose Pads in Play mode to record. Continuous oscillator and physics automation is not yet stored in Studio sessions."
                alert.runModal();return nil
            }
            self.editButton.state = .off;self.toggleEdit();self.hitEngine.reset()
            return SessionData(source:self.statusLabel.stringValue,mirrored:self.mirror,aspect:self.stage.aspect,pads:self.pads)
        }
        studio.onReplay={ [weak self] voice,velocity in self?.synth.trigger(voice,velocity:velocity) }
        studio.onStopAudio={ [weak self] in self?.synth.stopAll() }
        studio.onMetronome={ [weak self] accent in self?.synth.trigger(accent ? .wood : .click,velocity:0.55) }
        studio.onState={ [weak self] text,locked,playing in
            guard let self=self else{return}
            self.sessionBadge.stringValue=locked ? "● REC" : (playing ? "▶ REPLAY" : "STUDIO")
            self.sessionBadge.textColor=locked ? .systemRed : (playing ? accent:muted)
            self.sessionBadge.toolTip=text
            for control in self.captureControls {control.isEnabled = !locked}
            self.removeButton.isEnabled = !locked && self.pads.count>1
            self.hitEngine.reset();self.resetString();self.calibrationDeadline=nil;self.clearFaceTracking();self.refreshModeControls()
        }
        do { try synth.start() } catch { audioStatus=" · Audio unavailable";setStatus("NO SOURCE") }
        refreshDevices();refreshMapping();updateStage();refreshTelemetry()
        timer=Timer(timeInterval:1.0/30,repeats:true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!,forMode:.common)
#if AIRPUNCH_SPARKLE
        updaterController=SPUStandardUpdaterController(startingUpdater:false,updaterDelegate:self,userDriverDelegate:nil)
#endif
        installMenu()
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        if let url=pendingSession {pendingSession=nil;_ = openDocument(url)}
#if AIRPUNCH_SPARKLE
        updaterController?.startUpdater()
#endif
    }
    func application(_ sender:NSApplication,openFiles filenames:[String]) {
        guard let path=filenames.first else{sender.reply(toOpenOrPrint:.failure);return}
        let url=URL(fileURLWithPath:path)
        if window==nil {pendingSession=url;sender.reply(toOpenOrPrint:.success)}
        else {sender.reply(toOpenOrPrint:openDocument(url) ? .success:.cancel)}
    }
    func openDocument(_ url:URL)->Bool {
        if url.pathExtension.lowercased()=="airpunchgaze" {
            guard !studio.locked,!studio.isPlaying,!studio.busy else{return false}
            demo=false;demoButton.state = .off;stage.demo=false;edit=false;editButton.state = .off;stage.editing=false
            return eyeStudy.openFromFinder(url)
        }
        guard !eyeStudy.active else{return false}
        return studio.openFromFinder(url)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {(studio.allowQuit() && eyeStudy.allowQuit()) ? .terminateNow:.terminateCancel}
    func applicationWillTerminate(_ notification:Notification) {
#if AIRPUNCH_SPARKLE
        updateWaitTimer?.invalidate()
#endif
        eyeStudy.shutdown();studio.shutdown();source.stop();timer?.invalidate();synth.engine.stop();save()
    }
    @objc func showStudio(){guard !eyeStudy.active else{return};studio.show()}
    @objc func showEyeStudy(){
        guard !studio.locked,!studio.isPlaying,!studio.busy else{let a=NSAlert();a.messageText="Stop the performance session first.";a.runModal();return}
        demo=false;demoButton.state = .off;stage.demo=false;edit=false;editButton.state = .off;stage.editing=false
        hitEngine.reset();resetString();synth.stopAll()
        eyeStudy.show();refreshModeControls()
    }
    @objc func stopEyeStudy(){eyeStudy.stopRecordingAction()}
    func button(_ title:String,_ action:Selector)->NSButton { NSButton(title:title,target:self,action:action) }
    func buildUI() {
        let root=NSView();root.wantsLayer=true;root.layer?.backgroundColor=background.cgColor;window.contentView=root
        let title=label("AIRPUNCH",size:27,color:ink,weight:.heavy)
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.2.12"
        let header=stack(.horizontal,[title,label("MOTION INSTRUMENT  /  "+version,color:muted,weight:.medium,mono:true),spacer(),trackLabel,sessionBadge,button("Eye Tracking…",#selector(showEyeStudy)),button("Session…",#selector(showStudio))],spacing:14)
        let cameraRefresh=button("Refresh",#selector(refreshDevicesAction))
        sourcePopup.target=self;sourcePopup.action=#selector(sourceChanged)
        sourcePopup.setContentHuggingPriority(.defaultLow,for:.horizontal)
        mirrorButton.target=self;mirrorButton.action=#selector(toggleMirror);mirrorButton.state = .on
        demoButton.target=self;demoButton.action=#selector(toggleDemo)
        editButton.target=self;editButton.action=#selector(toggleEdit)
        adaptiveButton.target=self;adaptiveButton.action=#selector(toggleAdaptive);adaptiveButton.state = .on
        adaptiveButton.toolTip="Estimate relative playing distance from palm size and eye spacing. Calibrate 15 cm for approximate physical reach."
        let toolbar=stack(.horizontal,[label("INPUT",color:muted,weight:.semibold,mono:true),sourcePopup,cameraRefresh,spacer(),adaptiveButton,mirrorButton,demoButton,editButton],spacing:12)
        modePopup.addItems(withTitles:PlayMode.allCases.map{$0.title});modePopup.target=self;modePopup.action=#selector(modeChanged)
        tonePopup.addItems(withTitles:StringTone.allCases.map{$0.title});tonePopup.target=self;tonePopup.action=#selector(toneChanged)
        reachSlider.target=self;reachSlider.action=#selector(reachChanged);reachSlider.isContinuous=true
        reachSlider.widthAnchor.constraint(equalToConstant:85).isActive=true
        reachLabel.widthAnchor.constraint(equalToConstant:42).isActive=true
        contactSlider.target=self;contactSlider.action=#selector(contactChanged);contactSlider.isContinuous=true
        contactSlider.widthAnchor.constraint(equalToConstant:78).isActive=true
        contactLabel.widthAnchor.constraint(equalToConstant:34).isActive=true
        contactSlider.toolTip="Adjust the radius of the fingertip contact zones. Increase for missed touches."
        calibrateButton=button("Calibrate 15 cm",#selector(calibrateReach))
        calibrateButton.toolTip="Hold indexes 15 cm apart at playing depth. String breaks near 37.5 cm; Air Frame near 50 cm after calibration."
        skeletonButton.target=self;skeletonButton.action=#selector(toggleSkeleton)
        let motionBar=stack(.horizontal,[label("PLAY MODE",color:muted,weight:.semibold,mono:true),modePopup,
            label("Tone",color:muted),tonePopup,label("Reach",color:muted),reachSlider,reachLabel,calibrateButton,label("Touch",color:muted),contactSlider,contactLabel,spacer(),skeletonButton],spacing:8)
        let stageBox=NSView();stageBox.wantsLayer=true;stageBox.layer?.backgroundColor=NSColor.black.cgColor
        stageBox.layer?.cornerRadius=9;stageBox.layer?.masksToBounds=true
        for v in [renderer.view as NSView,stage as NSView] {
            stageBox.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo:stageBox.leadingAnchor),v.trailingAnchor.constraint(equalTo:stageBox.trailingAnchor),
                v.topAnchor.constraint(equalTo:stageBox.topAnchor),v.bottomAnchor.constraint(equalTo:stageBox.bottomAnchor)])
        }
        let stageInfo=stack(.horizontal,[statusLabel,spacer(),motionLabel,label("METAL / VISION",color:accent,weight:.medium,mono:true)])
        let side=NSView();side.wantsLayer=true;side.layer?.cornerRadius=9
        side.layer?.backgroundColor=NSColor(srgbRed:0.072,green:0.101,blue:0.128,alpha:1).cgColor
        let stats=stack(.horizontal,[stack(.vertical,[label("TOTAL HITS",color:muted,weight:.medium,mono:true),countLabel],spacing:3),spacer(),
                                     stack(.vertical,[label("ELAPSED",color:muted,weight:.medium,mono:true),timeLabel],spacing:3)],spacing:10)
        let sideTitle=stack(.horizontal,[label("PERFORMANCE",size:13,color:ink,weight:.bold,mono:true),spacer(),button("Reset",#selector(resetStats))])
        padList.orientation = .vertical;padList.alignment = .leading;padList.spacing=5
        let scroll=NSScrollView();scroll.hasVerticalScroller=true;scroll.drawsBackground=false
        let doc=NSView();scroll.documentView=doc;doc.translatesAutoresizingMaskIntoConstraints=false
        doc.addSubview(padList);padList.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([doc.widthAnchor.constraint(equalTo:scroll.contentView.widthAnchor),
            doc.leadingAnchor.constraint(equalTo:scroll.contentView.leadingAnchor),doc.topAnchor.constraint(equalTo:scroll.contentView.topAnchor),
            padList.leadingAnchor.constraint(equalTo:doc.leadingAnchor),padList.trailingAnchor.constraint(equalTo:doc.trailingAnchor),
            padList.topAnchor.constraint(equalTo:doc.topAnchor),padList.bottomAnchor.constraint(equalTo:doc.bottomAnchor)])
        scroll.heightAnchor.constraint(equalToConstant:142).isActive=true
        selectPopup.target=self;selectPopup.action=#selector(selectedChanged)
        voicePopup.addItems(withTitles:Voice.allCases.map{$0.title});voicePopup.target=self;voicePopup.action=#selector(mappingChanged)
        fingerPopup.addItems(withTitles:["Any fingertip"]+Finger.allCases.map{$0.title});fingerPopup.target=self;fingerPopup.action=#selector(mappingChanged)
        sizeSlider.target=self;sizeSlider.action=#selector(mappingChanged);sizeSlider.isContinuous=true
        volumeSlider.target=self;volumeSlider.action=#selector(volumeChanged)
        previewButton=button("Audition",#selector(audition));removeButton=button("− Remove",#selector(removePad))
        let addButton=button("+ Add",#selector(addPad))
        captureControls=[sourcePopup,cameraRefresh,mirrorButton,demoButton,editButton,selectPopup,voicePopup,fingerPopup,sizeSlider,addButton,removeButton,modePopup,tonePopup,reachSlider,contactSlider,calibrateButton,skeletonButton,adaptiveButton]
        let controls=[stack(.horizontal,[label("Pad",color:muted),spacer(),selectPopup]),stack(.horizontal,[label("Sound",color:muted),spacer(),voicePopup]),
                      stack(.horizontal,[label("Finger",color:muted),spacer(),fingerPopup]),
                      stack(.horizontal,[label("Radius",color:muted),sizeSlider]),
                      stack(.horizontal,[addButton,removeButton,spacer(),previewButton]),
                      stack(.horizontal,[label("Output",color:muted),volumeSlider])]
        hitTimeline.heightAnchor.constraint(equalToConstant:48).isActive=true
        let sideStack=stack(.vertical,[sideTitle,stats,hitTimeline,separator(),label("PADS  /  HIT COUNT",color:muted,weight:.semibold,mono:true),scroll,
                                      historyLabel,separator(),editorLabel]+controls,spacing:8)
        side.addSubview(sideStack);sideStack.translatesAutoresizingMaskIntoConstraints=false
        for v in sideStack.arrangedSubviews { v.widthAnchor.constraint(equalTo:sideStack.widthAnchor).isActive=true }
        for v in [selectPopup,voicePopup,fingerPopup] { v.widthAnchor.constraint(greaterThanOrEqualToConstant:135).isActive=true }
        NSLayoutConstraint.activate([sideStack.leadingAnchor.constraint(equalTo:side.leadingAnchor,constant:16),
            sideStack.trailingAnchor.constraint(equalTo:side.trailingAnchor,constant:-16),sideStack.topAnchor.constraint(equalTo:side.topAnchor,constant:16),
            sideStack.bottomAnchor.constraint(lessThanOrEqualTo:side.bottomAnchor,constant:-12)])
        for v in [header,toolbar,motionBar,stageBox,stageInfo,side,hint] {root.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:22),header.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-22),header.topAnchor.constraint(equalTo:root.topAnchor,constant:16),
            toolbar.leadingAnchor.constraint(equalTo:header.leadingAnchor),toolbar.trailingAnchor.constraint(equalTo:header.trailingAnchor),toolbar.topAnchor.constraint(equalTo:header.bottomAnchor,constant:15),
            motionBar.leadingAnchor.constraint(equalTo:header.leadingAnchor),motionBar.trailingAnchor.constraint(equalTo:header.trailingAnchor),motionBar.topAnchor.constraint(equalTo:toolbar.bottomAnchor,constant:8),
            stageBox.leadingAnchor.constraint(equalTo:header.leadingAnchor),stageBox.topAnchor.constraint(equalTo:motionBar.bottomAnchor,constant:12),
            side.leadingAnchor.constraint(equalTo:stageBox.trailingAnchor,constant:14),side.trailingAnchor.constraint(equalTo:header.trailingAnchor),side.topAnchor.constraint(equalTo:stageBox.topAnchor),
            side.widthAnchor.constraint(equalToConstant:322),
            stageInfo.topAnchor.constraint(equalTo:stageBox.bottomAnchor,constant:8),stageInfo.leadingAnchor.constraint(equalTo:stageBox.leadingAnchor),stageInfo.trailingAnchor.constraint(equalTo:stageBox.trailingAnchor),
            hint.leadingAnchor.constraint(equalTo:header.leadingAnchor),hint.topAnchor.constraint(equalTo:stageInfo.bottomAnchor,constant:9),hint.trailingAnchor.constraint(equalTo:stageInfo.trailingAnchor),
            hint.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-18),side.bottomAnchor.constraint(equalTo:hint.bottomAnchor)])
        sourcePopup.widthAnchor.constraint(greaterThanOrEqualToConstant:200).isActive=true
        statusLabel.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        motionLabel.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        refreshModeControls()
    }
    func refreshModeControls() {
        let available = !studio.locked && !eyeStudy.active
        tonePopup.isEnabled=available && playMode.usesString
        reachSlider.isEnabled=available && playMode.usesReach
        contactSlider.isEnabled=available && playMode.usesContact
        calibrateButton?.isEnabled=available && playMode.usesReach && !demo && !studio.isPlaying
        editButton.isEnabled=available && playMode.usesPads
        demoButton.isEnabled=available && !playMode.usesFaceGame
        adaptiveButton.isEnabled=available && playMode.usesReach && !demo
        source.poseEnabled=skeletonButton.state == .on && !eyeStudy.active
        source.faceEnabled=eyeStudy.active ? eyeStudy.needsFace:(playMode.usesFaceGame || (playMode.usesReach && adaptiveButton.state == .on && !demo))
        source.fastFace=eyeStudy.active ? eyeStudy.needsFace:playMode.usesFaceGame
        source.preciseGaze=eyeStudy.active && eyeStudy.needsFace
        source.handEnabled = !eyeStudy.active && playMode != .mouthLoop && playMode != .headBounce
        skeletonButton.isEnabled=available
        sourcePopup.isEnabled = !studio.locked && !eyeStudy.busy
        if !source.handEnabled && !source.poseEnabled {rawSticks=[];stage.sticks=[];stage.handBones=[];lastTracking=0}
        if !playMode.usesContact {motionLabel.stringValue=""}
        updateHint()
    }
    func updateHint() {
        if edit {hint.stringValue="Drag circles to position them. Disable Edit pads to play."}
        else if playMode.usesString {
            hint.stringValue=demo ? "Mouse demo: touch the center point, then pull away to stretch or break the string." :
                "Touch index tips to link. Stretch to lower pitch. Increase Touch if contact is missed."
        } else if playMode == .mouthCatch {
            hint.stringValue="Open your mouth to catch the bubble. Move your head or bounce it with an index finger."
        } else if playMode == .blinkLaser {
            hint.stringValue="Tilt your head to aim the eye guides. Blink or wink to shoot and pop the bubble."
        } else if playMode == .gazeLaser {
            hint.stringValue="Turn your head and look toward the bubble. The projected eye rays show aim; blink or wink to fire."
        } else if playMode == .mouthLoop {
            hint.stringValue="Close then open your mouth to release. Close, reopen and catch the same bubble to hold it again."
        } else if playMode == .headBounce {
            hint.stringValue="Move your head to bounce the bubble with the outlined face oval. No fingers needed."
        } else if playMode == .bubble {
            hint.stringValue=demo ? "Mouse demo: move the pointer through the bubble to bounce it." :
                "Bounce the soap bubble with either moving index finger. It reflects from the video edges."
        } else if playMode == .frame {
            hint.stringValue=demo ? "Mouse demo: hover at center, then pull to stretch the four-edge instrument." :
                "Touch both index fingertips AND both thumb tips, then stretch. Each side has its own oscillator and stereo position."
        } else {hint.stringValue="Move a fingertip across a ring to trigger its sound."}
    }
    func resetString() {
        stringGesture.reset();frameGesture.reset();stage.link=nil;stage.frameLink=nil
        synth.setString(nil,tone:stringTone);synth.setFrame(nil)
        bubble.clearFingers()
        if playMode.usesString {motionLabel.stringValue="TOUCH TO LINK"}
        else if playMode == .frame {motionLabel.stringValue="TOUCH INDEX + THUMB"}
        else if playMode.usesBubble {motionLabel.stringValue=playMode.usesFaceGame ? "SHOW FACE":"BOUNCE"}
        else {motionLabel.stringValue=""}
    }
    func syncReach() {
        let value=playMode == .frame ? frameGesture.reach:stringGesture.reach
        reachSlider.doubleValue=value;reachLabel.stringValue=String(format:"%.0f%%",value*100)
    }
    @objc func modeChanged() {
        guard !studio.locked,let mode=PlayMode(rawValue:modePopup.indexOfSelectedItem) else{return}
        playMode=mode;stage.mode=mode;calibrationDeadline=nil
        if mode.usesFaceGame {demo=false;demoButton.state = .off;stage.demo=false}
        resetFaceGames()
        if !mode.usesPads {edit=false;editButton.state = .off;stage.editing=false}
        hitEngine.reset();resetString();mousePrevious=nil;stage.sticks=[];stage.frameBurst=nil
        resetBubbleForMode()
        stage.bubbleCenter=mode.usesBubble && mode != .mouthLoop ? bubble.center:nil
        stage.bubbleFlash=0;lastBubbleSound=0;stage.bubbleVelocity=bubble.velocity
        syncReach();refreshModeControls()
    }
    @objc func toneChanged() {
        guard !studio.locked,let tone=StringTone(rawValue:tonePopup.indexOfSelectedItem) else{return}
        stringTone=tone;synth.setString(stage.link?.frequency,tone:tone,pan:stage.link.map{StereoPosition.pan(($0.a.x+$0.b.x)/2)} ?? 0)
    }
    @objc func reachChanged() {
        guard !studio.locked,playMode.usesReach else{return}
        calibrationDeadline=nil
        if playMode == .frame {frameGesture.reach=reachSlider.doubleValue}
        else {stringGesture.reach=reachSlider.doubleValue}
        syncReach();resetString()
    }
    @objc func contactChanged(){
        guard !studio.locked else{return}
        let value=contactSlider.doubleValue
        stringGesture.tolerance=value;frameGesture.tolerance=value;bubble.tolerance=value
        stage.contactTolerance=value*currentScale(time:CACurrentMediaTime());contactLabel.stringValue=String(format:"%.0f%%",value*100)
        resetString()
    }
    @objc func calibrateReach() {
        guard playMode.usesReach,!demo,!studio.locked,!studio.isPlaying else{return}
        perspective.reset();resetString();calibrationDeadline=CACurrentMediaTime()+3
        hint.stringValue="Hold both indexes 15 cm apart at the intended playing depth."
    }
    @objc func toggleSkeleton() {
        source.poseEnabled=skeletonButton.state == .on
        stage.pose=nil;stage.handBones=[];lastPose=0
        if !source.handEnabled && !source.poseEnabled {rawSticks=[];stage.sticks=[];lastTracking=0}
    }
    @objc func toggleAdaptive(){
        guard !studio.locked else{return}
        perspective.reset();resetString();refreshModeControls()
    }
    func currentScale(time:Double)->Double {
        guard playMode.usesReach,adaptiveButton.state == .on,!demo else{return 1}
        return perspective.update(time:time)
    }
    func resetBubbleForMode(){
        if playMode == .headBounce {
            bubble.reset(aspect:stage.aspect,position:Point(x:0.15,y:0.18),velocity:MotionVector(x:0.50,y:0.32))
        }else{bubble.reset(aspect:stage.aspect)}
        stage.bubbleCenter=playMode.usesBubble && playMode != .mouthLoop ? bubble.center:nil
    }
    func clearFaceTracking(){
        arcade.clearTracking();gazeArcade.clearTracking();mouthLoop.clearTracking();bubble.clearHead()
        syncArcade()
    }
    func resetFaceGames(){
        arcade.reset();gazeArcade.reset();mouthLoop.reset();bubble.clearHead()
        headHits=0;lastHeadHit = -Double.infinity;stage.arcadeBurst=nil;syncArcade()
    }
    func syncArcade(){
        stage.arcadePose=playMode == .mouthLoop ? mouthLoop.pose:arcade.pose
        stage.mouthOpen=playMode == .mouthLoop ? mouthLoop.mouthOpen:arcade.mouthOpen
        stage.eyePreview=playMode == .gazeLaser ? gazeArcade.preview:arcade.preview
        stage.eyeShots=playMode == .gazeLaser ? gazeArcade.shots:arcade.shots
        stage.heldBubble=playMode == .mouthLoop && mouthLoop.held ? mouthLoop.pose?.mouthCenter:nil
        if playMode == .mouthLoop && mouthLoop.held {stage.bubbleCenter=nil}
        stage.headOval=playMode == .headBounce ? bubble.headOval:nil
        switch playMode {
        case .gazeLaser:stage.arcadeScore=gazeArcade.score
        case .mouthLoop:stage.arcadeScore=mouthLoop.score
        case .headBounce:stage.arcadeScore=headHits
        default:stage.arcadeScore=arcade.score
        }
    }
    func receivePose(_ pose:MotionPose,time:Double){
        if playMode.usesReach && adaptiveButton.state == .on {perspective.observeFace(pose.faceScale,time:time)}
        var display=mirror ? pose.mirrored():pose
        if source.poseEnabled {
            if !display.bodyUpdated {display.body=stage.pose?.body ?? []}
            stage.pose=display;lastPose=time
        }
        guard playMode.usesFaceGame,!studio.isPlaying,!studio.locked else{return}
        switch playMode {
        case .gazeLaser:
            let (shots,popped)=gazeArcade.observe(display,aspect:stage.aspect,time:time,bubble:bubble.center,radius:bubble.radius)
            if shots>0{synth.trigger(.zap,velocity:0.35)}
            if popped {popBubble(time:CACurrentMediaTime())}
        case .mouthLoop:
            if let (origin,velocity)=mouthLoop.observe(display,aspect:stage.aspect,time:time){
                bubble.reset(aspect:stage.aspect,position:origin,velocity:velocity)
                stage.bubbleCenter=bubble.center;stage.bubbleVelocity=bubble.velocity;stage.bubbleFlash=CACurrentMediaTime()
                synth.trigger(.wood,velocity:0.65)
            }
        case .headBounce:
            bubble.updateHead(HeadOval.from(display,aspect:stage.aspect),aspect:stage.aspect,time:time)
        default:
            let (shots,popped)=arcade.observe(display,aspect:stage.aspect,time:time,bubble:bubble.center,radius:bubble.radius,laser:playMode == .blinkLaser)
            if shots>0{synth.trigger(.zap,velocity:0.30)}
            if popped {popBubble(time:CACurrentMediaTime())}
        }
        syncArcade()
    }
    func popBubble(time:Double){
        let center=bubble.center
        stage.arcadeBurst=(center,time)
        let (position,velocity)=FaceArcade.respawn(awayFrom:center)
        bubble.reset(aspect:stage.aspect,position:position,velocity:velocity)
        stage.bubbleCenter=bubble.center;stage.bubbleVelocity=bubble.velocity
        synth.trigger(.bell,velocity:0.80);lastBubbleSound=time
    }
    func updateMotion(_ sticks:[Stick],time:Double) {
        guard !eyeStudy.active,!edit,!studio.isPlaying,!studio.locked else{return}
        guard calibrationDeadline==nil else{return}
        let scale=currentScale(time:time)
        stage.contactTolerance=contactSlider.doubleValue*scale
        let depth=playMode.usesReach && adaptiveButton.state == .on && !demo ? String(format:" · %.2f× %@",scale,perspective.source):""
        if playMode.usesString {
            let link=stringGesture.update(sticks,aspect:stage.aspect,time:time,scale:scale)
            stage.link=link;synth.setString(link?.frequency,tone:stringTone,pan:link.map{StereoPosition.pan(($0.a.x+$0.b.x)/2)} ?? 0)
            if let link=link {motionLabel.stringValue=String(format:"LINKED · %.0f HZ",link.frequency)+depth}
            else {
                let distance=StringGesture.distance(sticks,aspect:stage.aspect)
                motionLabel.stringValue=(distance.map{String(format:"GAP %.1f%% · TOUCH TO LINK",$0*100/scale)} ?? "TOUCH TO LINK")+depth
            }
        } else if playMode == .frame {
            let previous=stage.frameLink
            let link=frameGesture.update(sticks,aspect:stage.aspect,time:time,scale:scale)
            stage.frameLink=link;synth.setFrame(link?.frequencies,pans:link?.pans)
            if frameGesture.popped,let previous=previous {
                stage.frameBurst=(previous,CACurrentMediaTime())
                synth.trigger(.zap,velocity:0.45)
            }
            if let link=link {motionLabel.stringValue=String(format:"4 OSC · SPAN %.0f%%",link.span*100)+depth}
            else if let burst=stage.frameBurst,CACurrentMediaTime()-burst.1<0.45{motionLabel.stringValue="POP"}
            else{motionLabel.stringValue="TOUCH INDEX + THUMB"+depth}
        } else if playMode.usesFingerBubble {
            bubble.updateFingers(sticks,aspect:stage.aspect,time:time)
        }
    }
    func setStatus(_ value:String) { statusLabel.stringValue=value+audioStatus;eyeStudy.cameraStateChanged() }
    func refreshDevices() {
        currentDevices=VideoSource.devices()
        sourcePopup.removeAllItems();sourcePopup.addItem(withTitle:"No source")
        for (i,device) in currentDevices.enumerated() { sourcePopup.addItem(withTitle:"\(i+1) · "+device.localizedName+"  [Camera]") }
        sourcePopup.addItem(withTitle:"Open video file…");sourcePopup.selectItem(at:0)
    }
    @objc func refreshDevicesAction() { guard !studio.locked,!eyeStudy.busy else{return};clearSource();source.stop();refreshDevices();setStatus("NO SOURCE") }
    func clearSource() {
        eyeStudy.sourceChanged()
        renderer.setImage(nil);stage.hasVideo=false;stage.aspect=renderer.aspect;rawSticks=[];stage.sticks=[];lastTracking=0;hitEngine.reset()
        stage.pose=nil;stage.handBones=[];lastPose=0;calibrationDeadline=nil;resetString();perspective.reset();resetFaceGames();resetBubbleForMode();stage.frameBurst=nil
    }
    @objc func sourceChanged() {
        guard !studio.locked,!eyeStudy.busy else{return}
        let index=sourcePopup.indexOfSelectedItem
        if index==sourcePopup.numberOfItems-1 {
            let panel=NSOpenPanel();panel.allowedContentTypes=[.movie,.video];panel.canChooseDirectories=false
            if panel.runModal() == .OK,let url=panel.url { clearSource();setMirror(false);source.movie(url) }
            else { source.stop();clearSource();sourcePopup.selectItem(at:0);setStatus("NO SOURCE") }
        } else if index>0 && index<=currentDevices.count {
            clearSource();setMirror(true);source.camera(currentDevices[index-1])
        } else { source.stop();clearSource();setStatus("NO SOURCE") }
    }
    func setMirror(_ value:Bool) {
        mirror=value;mirrorButton.state=value ? .on : .off
        renderer.mirrored=value;renderer.view.needsDisplay=true
        hitEngine.reset();stage.sticks=[];rawSticks=[];stage.pose=nil;stage.handBones=[];lastPose=0
        calibrationDeadline=nil;resetString();resetFaceGames();resetBubbleForMode();stage.frameBurst=nil
    }
    @objc func toggleMirror() { guard !studio.locked else{return};setMirror(mirrorButton.state == .on) }
    @objc func toggleEdit() {
        guard !studio.locked else{return}
        edit=playMode.usesPads && editButton.state == .on;editButton.state=edit ? .on:.off
        stage.editing=edit;hitEngine.reset();mousePrevious=nil;resetString();updateHint()
    }
    @objc func toggleDemo() {
        guard !studio.locked else{return}
        demo=demoButton.state == .on && !playMode.usesFaceGame;stage.demo=demo;stage.sticks=[];mousePrevious=nil;hitEngine.reset()
        stage.pose=nil;stage.handBones=[];lastPose=0;calibrationDeadline=nil;perspective.reset();resetString();refreshModeControls()
    }
    func receive(_ sticks:[Stick],bones:[[Point]],palmScale:Double?,time:Double) {
        guard !eyeStudy.active else{return}
        guard CACurrentMediaTime()-time<0.45 else{return}
        rawSticks=sticks;lastTracking=time
        if demo { return }
        if playMode.usesReach && adaptiveButton.state == .on {perspective.observeHand(palmScale,time:time)}
        let display=sticks.map { s -> Stick in
            if !mirror { return s }
            return Stick(id:s.id,tip:Point(x:1-s.tip.x,y:s.tip.y),base:Point(x:1-s.base.x,y:s.base.y))
        }
        stage.sticks=display
        stage.handBones=source.poseEnabled ? (mirror ? bones.map{$0.map{Point(x:1-$0.x,y:$0.y)}}:bones):[]
        studio.recordHands(display,time:time)
        updateMotion(display,time:time)
        if playMode.usesPads && !edit && !studio.isPlaying { strike(hitEngine.update(sticks:display,pads:pads,time:time,aspect:stage.aspect)) }
    }
    func mouse(_ point:Point?) {
        guard demo,!edit else{return}
        let now=CACurrentMediaTime()
        guard let p=point else{stage.sticks=[];hitEngine.reset();mousePrevious=nil;resetString();studio.recordHands([],time:now);return}
        let old=mousePrevious ?? Point(x:p.x,y:p.y+0.06);mousePrevious=p
        let stick=Stick(id:StickID(hand:99,finger:.index),tip:p,base:old)
        let anchor=Point(x:0.5,y:0.5)
        let fixed=Stick(id:StickID(hand:98,finger:.index),tip:anchor,base:Point(x:anchor.x,y:anchor.y+0.05))
        if playMode == .frame {
            func corner(_ hand:Int,_ finger:Finger,_ x:Double,_ y:Double,_ direction:Double)->Stick {
                Stick(id:StickID(hand:hand,finger:finger),tip:Point(x:x,y:y),base:Point(x:x+direction*0.025,y:y))
            }
            stage.sticks=[corner(98,.index,0.5,0.43,-1),corner(98,.thumb,0.5,0.57,-1),
                          corner(99,.index,p.x,p.y-0.07,1),corner(99,.thumb,p.x,p.y+0.07,1)]
        } else {stage.sticks=playMode.usesString ? [fixed,stick]:[stick]}
        studio.recordHands([stick],time:now)
        updateMotion(stage.sticks,time:now)
        guard playMode.usesPads,!studio.isPlaying else{return}
        let all=pads.map{ pad -> Pad in var p=pad;p.finger=nil;return p }
        strike(hitEngine.update(sticks:[stick],pads:all,time:now,aspect:stage.aspect))
    }
    func strike(_ hits:[Hit]) {
        guard !eyeStudy.active,!studio.isPlaying else{return}
        for h in hits {
            guard let p=pads.first(where:{$0.id==h.pad}) else{continue}
            counts[p.id,default:0]+=1;hitCount+=1;levels[p.id]=h.velocity
            let now=CACurrentMediaTime()
            stage.flashes[p.id]=now;synth.trigger(p.voice,velocity:h.velocity)
            studio.recordHit(h,pad:p,now:now)
            history.append(Hit(pad:h.pad,velocity:h.velocity,time:CACurrentMediaTime()));if history.count>96 {history.removeFirst()}
            historyLabel.stringValue="LAST  "+p.name+"  ·  "+String(Int(h.velocity*127))
        }
        if !hits.isEmpty { refreshTelemetry() }
    }
    func tick() {
        let now=CACurrentMediaTime()
        eyeStudy.tick(now:now)
        if eyeStudy.active {synth.tickString();return}
        if !demo && lastTracking>0 && now-lastTracking>0.45 {
            stage.sticks=[];rawSticks=[];lastTracking=0;hitEngine.reset();stage.handBones=[];resetString()
            studio.recordHands([],time:now)
        }
        if lastPose>0 && now-lastPose>0.9 {stage.pose=nil;lastPose=0}
        if !demo && playMode.usesReach && lastTracking>0 && now-lastTracking>0.22 {
            if stage.link != nil || stage.frameLink != nil {resetString()}
        }
        if let deadline=calibrationDeadline {
            if now<deadline {
                motionLabel.stringValue="HOLD 15 CM · "+String(Int(ceil(deadline-now)))
            } else {
                calibrationDeadline=nil
                if lastTracking>0 && now-lastTracking<0.3,
                   let d=StringGesture.distance(rawSticks,aspect:stage.aspect),d>=0.025 {
                    let multiplier=playMode == .frame ? 50.0/15.0:2.5
                    let requested=d*multiplier/currentScale(time:now)
                    let value=max(reachSlider.minValue,min(reachSlider.maxValue,requested))
                    if playMode == .frame {frameGesture.reach=value}
                    else {stringGesture.reach=value}
                    syncReach();resetString()
                    let target=playMode == .frame ? "50 cm":"37.5 cm"
                    hint.stringValue=abs(value-requested)>0.001 ? "Calibration clamped to slider range. Adjust reach manually." :
                        "Calibrated approximate "+target+" break distance. Adaptive depth compensates for apparent size changes."
                } else {resetString();hint.stringValue="Calibration failed: show both index fingertips, held 15 cm apart."}
            }
        }
        let dt=lastMotionTick>0 ? now-lastMotionTick:1.0/30
        lastMotionTick=now
        if playMode.usesFaceGame {
            arcade.expire(time:now);gazeArcade.expire(time:now);mouthLoop.expire(time:now);syncArcade()
            if let burst=stage.arcadeBurst,now-burst.1>0.45{stage.arcadeBurst=nil}
        }
        if playMode.usesBubble && (source.isActive || demo) && !studio.isPlaying && !studio.locked {
            let oldCenter=bubble.center
            let isHeld=playMode == .mouthLoop && mouthLoop.held
            let bounces=isHeld ? []:bubble.step(dt:dt,aspect:stage.aspect,time:now,holdSamples:demo)
            if playMode == .mouthCatch,arcade.catchBubble(from:oldCenter,to:bubble.center,radius:bubble.radius,aspect:stage.aspect,time:now) {
                popBubble(time:now);syncArcade()
            }
            if playMode == .mouthLoop,!isHeld,mouthLoop.catchBubble(from:oldCenter,to:bubble.center,radius:bubble.radius,aspect:stage.aspect,time:now) {
                stage.arcadeBurst=(bubble.center,now);synth.trigger(.bell,velocity:0.80);lastBubbleSound=now
            }
            if playMode == .headBounce,bounces.contains(where:{$0.head}),now-lastHeadHit>0.14 {
                headHits+=1;lastHeadHit=now;stage.arcadeBurst=(bubble.center,now)
            }
            stage.bubbleCenter=playMode == .mouthLoop && mouthLoop.held ? nil:bubble.center
            stage.bubbleVelocity=bubble.velocity;stage.bubbleRadius=bubble.radius
            if !bounces.isEmpty {
                stage.bubbleFlash=now
                if now-lastBubbleSound>0.07 {
                    let hit=bounces.first(where:{$0.finger || $0.head}) ?? bounces[0]
                    synth.trigger(hit.head ? .kick:(hit.finger ? .wood:.bell),velocity:hit.strength*0.5)
                    lastBubbleSound=now
                }
            }
            if playMode == .mouthCatch {motionLabel.stringValue=arcade.pose==nil ? "SHOW FACE":(arcade.mouthOpen ? "MOUTH OPEN · CATCH":"OPEN MOUTH")}
            else if playMode == .blinkLaser {motionLabel.stringValue=arcade.preview.isEmpty ? "SHOW BOTH EYES":"BLINK OR WINK TO FIRE"}
            else if playMode == .gazeLaser {motionLabel.stringValue=gazeArcade.preview.isEmpty ? "SHOW BOTH EYES":(gazeArcade.usesPupils ? "3D · HEAD + PUPILS":"3D · HEAD AIM")}
            else if playMode == .mouthLoop {
                motionLabel.stringValue=mouthLoop.pose==nil ? "SHOW MOUTH":(mouthLoop.held ? (mouthLoop.armed ? "OPEN TO RELEASE":"CLOSE TO ARM"):(mouthLoop.mouthOpen ? "FLYING · CATCH":"FLYING · REOPEN TO CATCH"))
            }
            else if playMode == .headBounce {motionLabel.stringValue=bubble.headOval==nil ? "SHOW FACE":"HEAD BOUNCE · "+String(headHits)}
            else {motionLabel.stringValue=String(format:"BUBBLE · %.2f / S",bubble.velocity.length)}
            if playMode.usesFaceGame {syncArcade()}
        }
        synth.tickString()
        if stage.link != nil || stage.frameLink != nil {stage.needsDisplay=true}
        if let burst=stage.frameBurst {
            if now-burst.1>=0.45 {stage.frameBurst=nil}
            stage.needsDisplay=true
        }
        let elapsed=max(0,Int(CACurrentMediaTime()-started))
        timeLabel.stringValue=String(format:"%02d:%02d",elapsed/60,elapsed%60)
        trackLabel.stringValue=demo ? "MOUSE DEMO" : "\(Set(rawSticks.map{$0.id.hand}).count) HANDS  ·  \(rawSticks.count) TIPS"
        hitTimeline.hits=history;hitTimeline.needsDisplay=true
        if stage.flashes.values.contains(where:{CACurrentMediaTime()-$0<0.34}) {stage.needsDisplay=true}
    }
    func updateStage() {hitTimeline.colors=Dictionary(uniqueKeysWithValues:pads.map{($0.id,padColor($0))});stage.pads=pads;stage.selected=selected;stage.needsDisplay=true}
    func save() { if let data=try? JSONEncoder().encode(pads) {UserDefaults.standard.set(data,forKey:"airpunch.pads.v1")} }
    func select(_ id:UUID) {selected=id;refreshMapping();updateStage()}
    @objc func selectedChanged() { let i=selectPopup.indexOfSelectedItem;if pads.indices.contains(i){select(pads[i].id)} }
    func refreshMapping() {
        selectPopup.removeAllItems();selectPopup.addItems(withTitles:pads.map{$0.name})
        if let i=pads.firstIndex(where:{$0.id==selected}) {
            let p=pads[i];selectPopup.selectItem(at:i)
            voicePopup.selectItem(at:Voice.allCases.firstIndex(of:p.voice) ?? 0)
            fingerPopup.selectItem(at:p.finger.flatMap{Finger.allCases.firstIndex(of:$0)}.map{$0+1} ?? 0)
            sizeSlider.doubleValue=p.radius
        }
        removeButton.isEnabled = !studio.locked && pads.count>1
        refreshTelemetry()
    }
    @objc func mappingChanged() {
        guard !studio.locked else{return}
        guard let i=pads.firstIndex(where:{$0.id==selected}) else{return}
        let voiceIndex=voicePopup.indexOfSelectedItem,fingerIndex=fingerPopup.indexOfSelectedItem
        if Voice.allCases.indices.contains(voiceIndex){pads[i].voice=Voice.allCases[voiceIndex]}
        pads[i].finger=fingerIndex>0 && Finger.allCases.indices.contains(fingerIndex-1) ? Finger.allCases[fingerIndex-1]:nil
        pads[i].radius=sizeSlider.doubleValue
        let a=stage.aspect,r=pads[i].radius,rx=r/max(a,1),ry=r/max(1/a,1)
        pads[i].center.x=max(rx,min(1-rx,pads[i].center.x));pads[i].center.y=max(ry,min(1-ry,pads[i].center.y))
        hitEngine.reset();updateStage();save();refreshTelemetry()
    }
    @objc func addPad() {
        guard playMode.usesPads,!studio.locked,pads.count<12 else{return}
        let number=(1...99).first{n in !pads.contains{$0.name=="PAD \(n)"}} ?? 99
        let p=Pad(name:"PAD \(number)",center:Point(x:0.5,y:0.72),radius:0.075,voice:Voice.allCases[pads.count%Voice.allCases.count],color:pads.count)
        pads.append(p);selected=p.id;editButton.state = .on;toggleEdit();refreshMapping();updateStage();save()
    }
    @objc func removePad() {
        guard !studio.locked,pads.count>1,let id=selected else{return};pads.removeAll{$0.id==id};selected=pads.first?.id
        counts[id]=nil;levels[id]=nil;stage.flashes[id]=nil;hitEngine.reset();refreshMapping();updateStage();save()
    }
    @objc func audition() {
        if let p=pads.first(where:{$0.id==selected}){strike([Hit(pad:p.id,velocity:0.8,time:CACurrentMediaTime())])}
    }
    @objc func volumeChanged(){synth.volume=volumeSlider.floatValue}
    @objc func resetStats() {resetFaceGames();if playMode.usesBubble {resetBubbleForMode()};counts=[:];levels=[:];history=[];hitCount=0;started=CACurrentMediaTime();stage.flashes=[:];historyLabel.stringValue="No hits yet";refreshTelemetry()}
    func refreshTelemetry() {
        countLabel.stringValue=String(format:"%04d",hitCount)
        for v in padList.arrangedSubviews {padList.removeArrangedSubview(v);v.removeFromSuperview()}
        for p in pads {
            let dot=label("●",size:15,color:padColor(p))
            let name=label(p.name,size:12,color:ink,weight:.semibold,mono:true)
            let volume=levels[p.id] ?? 0
            let bar=label(String(repeating:"▰",count:Int(volume*7))+String(repeating:"▱",count:7-Int(volume*7)),size:10,color:padColor(p),mono:true)
            let count=label(String(format:"%03d",counts[p.id] ?? 0),size:12,color:muted,mono:true)
            let row=stack(.horizontal,[dot,name,spacer(),bar,count],spacing:7)
            padList.addArrangedSubview(row);row.widthAnchor.constraint(equalTo:padList.widthAnchor).isActive=true
        }
    }
}

#if AIRPUNCH_SPARKLE
extension AirPunch: SPUUpdaterDelegate {
    func updater(_ updater:SPUUpdater,mayPerform updateCheck:SPUUpdateCheck) throws {
        if updateBusy {
            throw NSError(domain:"com.sylwesterdigital.airpunch.update",code:1,userInfo:[
                NSLocalizedDescriptionKey:"Stop recording and playback, finish saving, save unsaved sessions, disable Edit pads and Mouse demo, and select No source before checking for updates."])
        }
    }
    func updater(_ updater:SPUUpdater,shouldPostponeRelaunchForUpdate item:SUAppcastItem,untilInvokingBlock installHandler:@escaping () -> Void)->Bool {
        guard updateBusy else{return false}
        updateWaitTimer?.invalidate()
        pendingUpdateInstall=installHandler
        updateWaitTimer=Timer.scheduledTimer(timeInterval:0.5,target:self,selector:#selector(resumePendingUpdate(_:)),userInfo:nil,repeats:true)
        return true
    }
}
#endif

if CommandLine.arguments.contains("--self-test") {
    do { try runSelfTest(); print("AirPunch native self-test passed");exit(0) }
    catch { fputs("AirPunch self-test failed: \(error)\n",stderr);exit(1) }
}
let app=NSApplication.shared
let delegate=AirPunch()
app.delegate=delegate;app.setActivationPolicy(.regular)
app.run()

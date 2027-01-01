import AppKit
import CoreGraphics
import CoreVideo
import QuartzCore
import ScreenCaptureKit
import UniformTypeIdentifiers
import ImageIO

private struct GazeFileError:LocalizedError {
    let message:String
    var errorDescription:String? {message}
}
enum GazeStudyPackage {
    static let type=UTType(exportedAs:"com.sylwesterdigital.airpunch.gazestudy",conformingTo:.package)
    static func save(_ study:EyeStudy,images:[UInt32:Data],to url:URL)throws {
        let fm=FileManager.default
        guard study.valid(),!study.samples.isEmpty,!fm.fileExists(atPath:url.path) else{throw GazeFileError(message:"Choose a new study filename; existing packages are never overwritten.")}
        let tmp=url.deletingLastPathComponent().appendingPathComponent(".airpunch-gaze-"+UUID().uuidString,isDirectory:true)
        do {
            try fm.createDirectory(at:tmp,withIntermediateDirectories:false)
            let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
            try encoder.encode(study).write(to:tmp.appendingPathComponent("study.json"),options:.atomic)
            try Data(study.csv().utf8).write(to:tmp.appendingPathComponent("samples.csv"),options:.atomic)
            for d in study.displays {
                guard let png=images[d.id],!png.isEmpty else{throw GazeFileError(message:"Missing screenshot for "+d.name)}
                try png.write(to:tmp.appendingPathComponent(d.filename),options:.atomic)
            }
            try fm.moveItem(at:tmp,to:url)
        }catch{try? fm.removeItem(at:tmp);throw error}
    }
    static func load(_ url:URL)throws->(EyeStudy,[UInt32:Data]) {
        func read(_ name:String,limit:Int)throws->Data {
            let p=url.appendingPathComponent(name)
            let values=try p.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard values.isRegularFile==true,values.isSymbolicLink != true,(values.fileSize ?? Int.max)<=limit else{throw GazeFileError(message:"Invalid or oversized study member: "+name)}
            return try Data(contentsOf:p)
        }
        let root=try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard root.isDirectory==true,root.isSymbolicLink != true else{throw GazeFileError(message:"Select an AirPunch gaze study package.")}
        let study=try JSONDecoder().decode(EyeStudy.self,from:read("study.json",limit:70_000_000))
        guard study.valid(),!study.samples.isEmpty else{throw GazeFileError(message:"Invalid study data.")}
        var images:[UInt32:Data]=[:]
        for d in study.displays {
            let data=try read(d.filename,limit:32_000_000)
            guard let source=CGImageSourceCreateWithData(data as CFData,nil),
                  let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
                  let w=props[kCGImagePropertyPixelWidth as String] as? NSNumber,
                  let h=props[kCGImagePropertyPixelHeight as String] as? NSNumber,
                  w.intValue>0,h.intValue>0,w.intValue<=8192,h.intValue<=8192,NSImage(data:data) != nil else{throw GazeFileError(message:"Invalid screenshot for "+d.name)}
            images[d.id]=data
        }
        return(study,images)
    }
}

final class EyeTrackingStudio:NSObject,NSWindowDelegate {
    var onActivity:(()->Void)?
    var onRecordingVisibility:((Bool)->Void)?
    var cameraAvailable:(()->Bool)?
    private(set) var active=false
    private(set) var recording=false
    private(set) var dirty=false
    private(set) var capturing=false
    var needsFace:Bool {active && (recording || calibrationRun != nil || keyboardStart != nil || liveButton.state == .on)}
    var busy:Bool {recording || capturing || calibrationRun != nil || keyboardStart != nil || playing}
    private var window:NSWindow?
    private var available:[GazeDisplay]=[]
    private var setup:[GazeDisplay]=[]
    private var imageData:[UInt32:Data]=[:]
    private var calibration:GazeCalibration?
    private var study:EyeStudy?
    private var latest:GazeObservation?
    private var latestTime=0.0
    private var latestAspect=0.0
    private var calibrationAspect=0.0
    private var playing=false
    private var playStart=0.0
    private var playFrom=0.0
    private var cursor=0.0
    private var recordStart=0.0
    private var nextSampleTime=0.0
        private var statusItem:NSStatusItem?
    private var statusSecond = -1
    private var captureToken=UUID()
    private var keyboardStart:Double?
    private var keyboardBuffer:[[Double]]=[]
    private var keyboardLast=0.0
    private struct CalibrationRun {
        let displays:[GazeDisplay]
        var index=0
        var start=0.0
        var stamp=0.0
        var buffer:[GazeObservation]=[]
        var points:[GazeCalibrationPoint]=[]
    }
    private var calibrationRun:CalibrationRun?
    private var targetWindow:GazeTargetWindow?
    private var targetView=GazeTargetView()
    private var screenObserver:NSObjectProtocol?
    private let displayPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    private let captureButton=NSButton(title:"Capture UI",target:nil,action:nil)
    private let importButton=NSButton(title:"Import screenshot…",target:nil,action:nil)
    private let calibrateButton=NSButton(title:"Calibrate 9 points",target:nil,action:nil)
    private let keyboardButton=NSButton(title:"Keyboard reference",target:nil,action:nil)
    private let recordButton=NSButton(title:"Record study",target:nil,action:nil)
    private let liveButton=NSButton(checkboxWithTitle:"Live preview",target:nil,action:nil)
    private let heatButton=NSButton(checkboxWithTitle:"Heatmap",target:nil,action:nil)
    private let headButton=NSButton(checkboxWithTitle:"Include head-only",target:nil,action:nil)
    private let trailButton=NSButton(checkboxWithTitle:"Trail",target:nil,action:nil)
    private let playButton=NSButton(title:"▶ Play",target:nil,action:nil)
    private let rewindButton=NSButton(title:"Start",target:nil,action:nil)
    private let saveButton=NSButton(title:"Save study…",target:nil,action:nil)
    private let openButton=NSButton(title:"Open…",target:nil,action:nil)
    private let newButton=NSButton(title:"New study",target:nil,action:nil)
    private let exportButton=NSButton(title:"Export heatmap…",target:nil,action:nil)
    private let seek=NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    private let status=label("Select a live camera in AirPunch, then capture the interface you want to study.",color:muted)
    private let metrics=label("NO STUDY",color:accent,mono:true)
    private let clock=label("00:00.0",color:ink,mono:true)
    private let canvas=GazeCanvas()
    private let timeline=GazeTimeline()

    private func action(_ control:NSControl,_ selector:Selector){control.target=self;control.action=selector}
    private func build(){
        guard window==nil else{return}
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1260,height:830),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="AirPunch — Eye Tracking Pro";w.minSize=NSSize(width:1110,height:720);w.isReleasedWhenClosed=false;w.delegate=self;w.center()
        let root=NSView();root.wantsLayer=true;root.layer?.backgroundColor=background.cgColor;w.contentView=root
        action(displayPopup,#selector(displayChanged));action(captureButton,#selector(captureScreens));action(importButton,#selector(importScreens))
        action(calibrateButton,#selector(beginCalibration));action(keyboardButton,#selector(beginKeyboard))
        action(recordButton,#selector(recordAction));action(liveButton,#selector(liveChanged))
        action(heatButton,#selector(overlayChanged));action(headButton,#selector(overlayChanged));action(trailButton,#selector(overlayChanged))
        action(playButton,#selector(playAction));action(rewindButton,#selector(rewind));action(seek,#selector(seekChanged))
        action(saveButton,#selector(saveStudy));action(openButton,#selector(openStudy));action(newButton,#selector(newStudy));action(exportButton,#selector(exportHeatmap))
        heatButton.state = .on;trailButton.state = .on;seek.isContinuous=true
        let h=stack(.horizontal,[label("EYE TRACKING PRO",size:24,color:ink,weight:.heavy),spacer(),newButton,openButton,saveButton,exportButton],spacing:9)
        let setupBar=stack(.horizontal,[label("DISPLAYS",color:muted,weight:.semibold,mono:true),displayPopup,captureButton,importButton,calibrateButton,keyboardButton,spacer(),liveButton,recordButton],spacing:8)
        let overlay=stack(.horizontal,[heatButton,headButton,trailButton,spacer(),metrics],spacing:12)
        let transport=stack(.horizontal,[rewindButton,playButton,clock,seek],spacing:9)
        status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        metrics.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        canvas.wantsLayer=true;canvas.layer?.cornerRadius=7;canvas.layer?.masksToBounds=true
        canvas.setContentHuggingPriority(.defaultLow,for:.vertical);canvas.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        canvas.heightAnchor.constraint(greaterThanOrEqualToConstant:270).isActive=true
        timeline.heightAnchor.constraint(equalToConstant:174).isActive=true
        let legend=label("GAZE X/Y teal/yellow  ·  PUPIL X/Y blue/green  ·  HEAD yaw/pitch pink/purple  ·  STATE screen/keyboard/outside/blink/lost",size:10,color:muted,mono:true)
        legend.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let contents=stack(.vertical,[h,setupBar,status,overlay,canvas,timeline,legend,transport],spacing:9)
        root.addSubview(contents);contents.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([contents.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:16),contents.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-16),contents.topAnchor.constraint(equalTo:root.topAnchor,constant:14),contents.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-14)])
        for v in contents.arrangedSubviews {v.widthAnchor.constraint(equalTo:contents.widthAnchor).isActive=true}
        timeline.onSeek={ [weak self] t in self?.seekTo(t)}
        window=w
        screenObserver=NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){ [weak self] _ in self?.screenChanged()}
    }
    private func physicalDisplays()->[GazeDisplay] {
        NSScreen.screens.compactMap { s in
            guard let number=s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else{return nil}
            let id=number.uint32Value,r=CGDisplayBounds(id)
            guard r.width>0,r.height>0 else{return nil}
            return GazeDisplay(id:id,name:s.localizedName,x:Double(r.minX),y:Double(r.minY),width:Double(r.width),height:Double(r.height))
        }.sorted{a,b in a.x==b.x ? a.y<b.y:a.x<b.x}
    }
    private func defaultSelection(_ displays:[GazeDisplay])->[GazeDisplay] {
        if let primary=displays.first(where:{$0.id==CGMainDisplayID()}) {return [primary]}
        return Array(displays.prefix(1))
    }
    private func refreshDisplays(){
        available=physicalDisplays()
        displayPopup.removeAllItems();displayPopup.addItem(withTitle:"All displays (\(available.count))")
        for (i,d) in available.enumerated(){displayPopup.addItem(withTitle:"\(i+1) · "+d.name)}
        if setup.isEmpty {setup=defaultSelection(available)}
        if setup.count==1,let index=available.firstIndex(where:{$0.id==setup[0].id}){displayPopup.selectItem(at:index+1)}else{displayPopup.selectItem(at:0)}
    }
    func show(){
        build()
        if !active {active=true;refreshDisplays();onActivity?()}
        window?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true);refreshView();refreshControls()
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if recording {return false}
        cancelCalibration();keyboardStart=nil;playing=false;liveButton.state = .off
        captureToken=UUID();capturing=false;active=false;latest=nil;onActivity?()
        return true
    }
    func shutdown(){targetWindow?.orderOut(nil);targetWindow=nil;removeStatus();screenObserver.map{NotificationCenter.default.removeObserver($0)};screenObserver=nil}
    func allowQuit()->Bool {
        if recording {stopRecording()}
        if !dirty{return true}
        let a=NSAlert();a.messageText="Unsaved Eye Tracking study";a.informativeText="Save your gaze study before quitting, or discard its local recording.";a.addButton(withTitle:"Cancel");a.addButton(withTitle:"Discard")
        return a.runModal() == .alertSecondButtonReturn
    }
    private func confirmDiscard()->Bool {
        if !dirty{return true}
        let a=NSAlert();a.messageText="Discard the unsaved eye study?";a.informativeText="Save it first if you want to keep its screenshots and tracking data.";a.addButton(withTitle:"Cancel");a.addButton(withTitle:"Discard")
        return a.runModal() == .alertSecondButtonReturn
    }
    private func fail(_ message:String){status.stringValue=message;let a=NSAlert();a.messageText="Eye Tracking Pro";a.informativeText=message;a.runModal()}
    private func resetSetup(_ displays:[GazeDisplay]){
        setup=displays;study=nil;imageData=[:];calibration=nil;calibrationAspect=0;dirty=false;playing=false;cursor=0;liveButton.state = .off;latest=nil
        canvas.heat=[:];canvas.current=nil;canvas.trail=[];onActivity?();refreshView();refreshControls()
    }
    @objc private func newStudy(){
        guard !busy,confirmDiscard() else{return}
        resetSetup(defaultSelection(physicalDisplays()));refreshDisplays();status.stringValue="Capture the interface first, then calibrate each selected screen."
    }
    @objc private func displayChanged(){
        guard !busy,confirmDiscard() else{refreshDisplays();return}
        let i=displayPopup.indexOfSelectedItem
        let choice=i>0 && i<=available.count ? [available[i-1]]:Array(available.prefix(8))
        resetSetup(choice);status.stringValue="Display selection changed. Capture screenshots and recalibrate."
    }
    private func screenChanged(){
        if recording {stopRecording();status.stringValue="Displays changed · study stopped. Existing data is preserved."}
        cancelCalibration();keyboardStart=nil;calibration=nil;calibrationAspect=0;liveButton.state = .off;onActivity?()
        let physical=physicalDisplays()
        if study==nil {
            let ids=Set(setup.map{$0.id});let remaining=physical.filter{ids.contains($0.id)}
            setup=remaining.isEmpty ? defaultSelection(physical):remaining;imageData=[:]
        }
        refreshDisplays();refreshView();refreshControls()
    }
    func cameraStateChanged(){if active {refreshControls()}}
    func sourceChanged(){
        if recording{stopRecording()}
        cancelCalibration();keyboardStart=nil;calibration=nil;calibrationAspect=0;latest=nil;latestTime=0;liveButton.state = .off
        if active {status.stringValue="Camera changed · recalibrate before another recording.";onActivity?();refreshControls()}
    }
    func receive(_ pose:MotionPose,aspect:Double,time:Double){
        guard needsFace,time>latestTime else{return}
        if calibrationAspect>0,abs(aspect-calibrationAspect)>0.015 {
            sourceChanged();status.stringValue="Camera aspect changed · recalibration required.";return
        }
        latest=GazeObservation.from(pose,aspect:aspect);latestTime=time;latestAspect=aspect
    }
    private func observation(_ time:Double)->GazeObservation? {
        guard time-latestTime<0.25 else{return nil}
        return latest
    }
    private func hasImages()->Bool {!setup.isEmpty && setup.allSatisfy{imageData[$0.id] != nil}}
    private func refreshControls(){
        let editable = !busy
        let camera=cameraAvailable?() ?? false
        let review=study != nil
        displayPopup.isEnabled=editable && !review
        newButton.isEnabled=editable;openButton.isEnabled=editable
        captureButton.isEnabled=editable && !review && !setup.isEmpty
        importButton.isEnabled=editable && !review && !setup.isEmpty
        calibrateButton.isEnabled=editable && !review && camera && !setup.isEmpty
        keyboardButton.isEnabled=editable && !review && camera && calibration != nil
        recordButton.isEnabled=recording || (editable && !review && camera && calibration != nil && hasImages())
        recordButton.title=recording ? "Stop":"Record study"
        liveButton.isEnabled=editable && !review && calibration != nil && camera
        playButton.isEnabled=review && !recording && !capturing
        rewindButton.isEnabled=review && !recording;seek.isEnabled=review && !recording
        saveButton.isEnabled=review && !busy && !(study?.samples.isEmpty ?? true)
        exportButton.isEnabled=review && !busy
        if !camera && !review && !capturing && calibrationRun==nil && keyboardStart==nil {
            status.stringValue="Select a live camera in the main AirPunch window. Saved studies can be opened without a camera."
        }
    }
    private func refreshView(){
        canvas.displays=study?.displays ?? setup
        canvas.images=imageData.compactMapValues{NSImage(data:$0)}
        timeline.study=study
        if let d=study {seek.maxValue=max(0.01,d.duration);seek.doubleValue=cursor;metrics.stringValue=summary(d);refreshHeat();renderCursor()}
        else{canvas.heat=[:];timeline.cursor=0;metrics.stringValue=calibrationText()}
    }
    private func calibrationText()->String {
        guard let c=calibration else{return "NOT CALIBRATED"}
        let f=c.fullModel==nil ? "HEAD ONLY":"PUPILS + HEAD"
        return String(format:"%@ · HELD-OUT ERROR %.0f PT%@",f,c.crossCheckPoints,c.keyboard==nil ? "":" · KEYBOARD")
    }

    @objc private func captureScreens(){
        guard !busy,study==nil,!setup.isEmpty else{return}
        guard #available(macOS 14.0,*) else{status.stringValue="Automatic capture requires macOS 14+. Use Import screenshot… on macOS 13.";return}
        if !CGPreflightScreenCaptureAccess(){
            _=CGRequestScreenCaptureAccess()
            guard CGPreflightScreenCaptureAccess() else{
                fail("Allow AirPunch in System Settings → Privacy & Security → Screen & System Audio Recording (Screen Recording on older macOS). Restart AirPunch if requested, then try again.");return
            }
        }
        capturing=true;captureToken=UUID();let token=captureToken
        status.stringValue="Capturing one static screenshot per selected display (AirPunch windows excluded)…";refreshControls()
        SCShareableContent.getExcludingDesktopWindows(false,onScreenWindowsOnly:true){ [weak self] content,error in
            DispatchQueue.main.async {
                guard let self=self,self.captureToken==token,self.capturing else{return}
                guard let content=content else{self.captureFailed(error?.localizedDescription ?? "Displays not available");return}
                self.captureNext(content:content,token:token,index:0,images:[:])
            }
        }
    }
    @available(macOS 14.0,*)
    private func captureNext(content:SCShareableContent,token:UUID,index:Int,images:[UInt32:Data]){
        guard captureToken==token,capturing else{return}
        if index==setup.count {
            imageData=images;capturing=false;status.stringValue="Screenshots captured. Calibrate, then record while the target UI remains in the same layout."
            refreshView();refreshControls();return
        }
        let d=setup[index]
        guard let display=content.displays.first(where:{$0.displayID==d.id}) else{captureFailed("A selected display disappeared. Refresh the selection.");return}
        let excluded=content.applications.filter{$0.processID==ProcessInfo.processInfo.processIdentifier}
        let filter=SCContentFilter(display:display,excludingApplications:excluded,exceptingWindows:[])
        let config=SCStreamConfiguration()
        let w=max(1,CGDisplayPixelsWide(d.id)),h=max(1,CGDisplayPixelsHigh(d.id))
        let ratio=min(1,2560.0/Double(max(w,h)))
        config.width=max(2,Int(Double(w)*ratio));config.height=max(2,Int(Double(h)*ratio));config.showsCursor=false
        SCScreenshotManager.captureImage(contentFilter:filter,configuration:config){ [weak self] image,error in
            DispatchQueue.main.async {
                guard let self=self,self.captureToken==token,self.capturing else{return}
                guard let image=image,abs(Double(image.width)/Double(image.height)-d.width/d.height)<0.06,
                      let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else{self.captureFailed(error?.localizedDescription ?? "Screenshot geometry changed or capture failed");return}
                var next=images;next[d.id]=data
                self.captureNext(content:content,token:token,index:index+1,images:next)
            }
        }
    }
    private func captureFailed(_ message:String){capturing=false;refreshControls();fail(message)}
    @objc private func importScreens(){
        guard !busy,study==nil,!setup.isEmpty else{return}
        var images:[UInt32:Data]=[:]
        for d in setup {
            let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.canChooseDirectories=false;panel.message="Choose the full screenshot for "+d.name
            guard panel.runModal() == .OK,let url=panel.url else{return}
            guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
                  let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:2560,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary),
                  abs(Double(cg.width)/Double(cg.height)-d.width/d.height)<0.06,
                  let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else{fail("The screenshot must have the same aspect ratio as the selected display.");return}
            images[d.id]=data
        }
        imageData=images;status.stringValue="Screenshots imported. Calibrate the selected physical displays.";refreshView();refreshControls()
    }

    private let targets:[Point]=[
        Point(x:0.5,y:0.5),Point(x:0.08,y:0.08),Point(x:0.5,y:0.08),Point(x:0.92,y:0.08),
        Point(x:0.92,y:0.5),Point(x:0.92,y:0.92),Point(x:0.5,y:0.92),Point(x:0.08,y:0.92),Point(x:0.08,y:0.5)
    ]
    @objc private func beginCalibration(){
        guard !busy,study==nil,cameraAvailable?()==true,!setup.isEmpty else{return}
        let a=NSAlert();a.messageText="Calibrate the selected display(s)"
        a.informativeText="Look naturally at each of the nine dots on every selected monitor. Keep the camera and seating position fixed; move your eyes and head as you normally would. Press Escape to cancel."
        a.addButton(withTitle:"Start");a.addButton(withTitle:"Cancel")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        calibration=nil;calibrationAspect=0;latest=nil;latestTime=0;liveButton.state = .off
        calibrationRun=CalibrationRun(displays:setup)
        onActivity?();refreshControls();showTarget()
    }
    private func showTarget(){
        guard var run=calibrationRun else{return}
        let total=run.displays.count*targets.count
        if run.index>=total{finishCalibration(run);return}
        let d=run.displays[run.index/targets.count],p=targets[run.index%targets.count]
        guard let screen=NSScreen.screens.first(where:{($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value==d.id}) else{
            cancelCalibration();fail("Display removed during calibration.");return
        }
        targetWindow?.orderOut(nil)
        let overlay=GazeTargetWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        overlay.isReleasedWhenClosed=false;overlay.level = .screenSaver;overlay.backgroundColor=background
        overlay.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        overlay.onCancel={ [weak self] in self?.cancelCalibration();self?.status.stringValue="Calibration cancelled."}
        targetView=GazeTargetView();overlay.contentView=targetView;overlay.setFrame(screen.frame,display:true)
        targetView.target=p;targetView.progress=0;targetView.valid=false
        targetView.title="DISPLAY \(run.index/targets.count+1)/\(run.displays.count)  ·  TARGET \(run.index%targets.count+1)/9"
        targetView.detail="Look at the white dot and hold naturally · Esc to cancel"
        targetWindow=overlay;overlay.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        run.start=CACurrentMediaTime();run.stamp=0;run.buffer=[];calibrationRun=run
    }
    private func calibrationTick(_ now:Double){
        guard var run=calibrationRun else{return}
        let elapsed=now-run.start
        let o=observation(now)
        targetView.valid=o?.head != nil && !(o?.blink ?? true)
        targetView.progress=min(1,max(0,elapsed/1.7))
        if elapsed>0.62,let o=o,o.head != nil,!o.blink,latestTime>run.stamp {
            run.stamp=latestTime;run.buffer.append(o)
        }
        if elapsed>=1.7 {
            let d=run.displays[run.index/targets.count],target=targets[run.index%targets.count]
            if let point=GazeCalibrationPoint.make(target:GazeDesktop(run.displays).normalized(d.global(target)),observations:run.buffer) {
                run.points.append(point);run.index+=1;calibrationRun=run;showTarget();return
            }
            targetView.detail="Waiting for stable face landmarks · look at the dot · Esc to cancel"
        }
        if elapsed>8 {
            cancelCalibration();fail("Too few confident face samples. Improve the lighting, check the camera, and try again.");return
        }
        calibrationRun=run
    }
    private func cancelCalibration(){
        guard calibrationRun != nil || targetWindow != nil else{return}
        calibrationRun=nil;targetWindow?.orderOut(nil);targetWindow=nil
        onActivity?();refreshControls()
    }
    private func finishCalibration(_ run:CalibrationRun){
        targetWindow?.orderOut(nil);targetWindow=nil;calibrationRun=nil
        guard let model=GazeCalibration.fit(displays:run.displays,points:run.points),latestAspect>0 else{
            onActivity?();refreshControls();fail("Unable to fit a calibration. Try again with visible eyes and stable lighting.");return
        }
        calibration=model;calibrationAspect=latestAspect
        let warning=model.crossCheckPoints>max(model.desktop.width,model.desktop.height)*0.14
        status.stringValue=warning ? "High held-out target error: try recalibrating before relying on the heatmap.":(model.fullModel==nil ? "Head-only calibration. Pupil landmarks were insufficient; enable head-only heatmap explicitly.":"Calibration complete. Optional keyboard reference, then Record study.")
        liveButton.state = .on;window?.makeKeyAndOrderFront(nil)
        metrics.stringValue=calibrationText();onActivity?();refreshControls()
    }
    @objc private func beginKeyboard(){
        guard !busy,calibration != nil,cameraAvailable?()==true else{return}
        let a=NSAlert();a.messageText="Optional keyboard reference"
        a.informativeText="After pressing Start, look at your keyboard naturally for four seconds. This learns an approximate off-screen keyboard posture, not the physical location of the keyboard."
        a.addButton(withTitle:"Start");a.addButton(withTitle:"Cancel")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        keyboardStart=CACurrentMediaTime();keyboardBuffer=[];keyboardLast=0;status.stringValue="Look at your keyboard now…";onActivity?();refreshControls()
    }
    private func keyboardTick(_ now:Double){
        guard let start=keyboardStart else{return}
        let elapsed=now-start
        if elapsed>0.75,let o=observation(now),let head=o.head,latestTime>keyboardLast {
            keyboardLast=latestTime;keyboardBuffer.append(head)
        }
        status.stringValue="Look at the keyboard · \(max(0,Int(ceil(4-elapsed)))) s"
        if elapsed>=4 {
            keyboardStart=nil
            if keyboardBuffer.count>=8,let head=GazeCalibrationPoint.median(keyboardBuffer),let c=calibration {
                let nearest=c.points.map{c.headModel.distance(head,$0.head)}.min() ?? 0
                if nearest>0.28 {
                    calibration?.keyboard=head;status.stringValue="Keyboard reference captured. The classifier remains an estimate."
                }else{status.stringValue="Keyboard posture was too similar to screen calibration. Try again looking down naturally."}
            }else{status.stringValue="Keyboard reference not captured: face tracking insufficient. This step is optional."}
            metrics.stringValue=calibrationText();onActivity?();refreshControls()
        }
    }
    @objc private func liveChanged(){
        if liveButton.state == .off {canvas.current=nil;canvas.trail=[]}
        onActivity?();refreshControls()
    }
    @objc private func recordAction(){
        if recording{stopRecording();return}
        guard !busy,study==nil,hasImages(),let c=calibration,c.displays==setup,cameraAvailable?()==true else{return}
        let actual=physicalDisplays();guard setup.allSatisfy({actual.contains($0)}) else{screenChanged();return}
        let a=NSAlert();a.messageText="Start an Eye Tracking study?"
        a.informativeText="AirPunch will hide its windows and record webcam-derived gaze/head coordinates only. The selected static screenshots are kept locally; no webcam video, audio, keystrokes or actual mouse events are recorded. Click “Stop Eye Study” in the menu bar to finish. Use only with the participant's knowledge and consent."
        a.addButton(withTitle:"Record");a.addButton(withTitle:"Cancel")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        study=EyeStudy(displays:setup,calibration:c);cursor=0;recording=true;dirty=true;playing=false
        liveButton.state = .off;recordStart=CACurrentMediaTime()+1.25;nextSampleTime=recordStart;statusSecond = -1
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.title="● Stop Eye Study"
        item.button?.target=self;item.button?.action=#selector(stopRecordingAction);statusItem=item
        window?.orderOut(nil);onRecordingVisibility?(true);onActivity?();refreshControls()
    }
    @objc func stopRecordingAction(){if recording{stopRecording()}}
    private func removeStatus(){if let item=statusItem{NSStatusBar.system.removeStatusItem(item)};statusItem=nil}
    private func stopRecording(){
        guard recording else{return}
        recording=false;removeStatus()
        let now=CACurrentMediaTime(),end=max(0,min(1800,now-recordStart))
        let last=study?.samples.last?.t ?? 0;study?.duration=max(last,end);cursor=0
        if study?.samples.isEmpty==true {
            study=nil;dirty=false;status.stringValue="Recording stopped before the first sample."
        }else{
            status.stringValue="Study recorded. Replay, inspect heatmap, or save screenshots + JSON + CSV."
        }
        onRecordingVisibility?(false);window?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        onActivity?();refreshView();refreshControls()
    }
    @objc private func overlayChanged(){
        canvas.showHeat=heatButton.state == .on;canvas.showTrail=trailButton.state == .on
        refreshHeat()
    }
    private func refreshHeat(){
        guard let d=study else{canvas.heat=[:];return}
        canvas.heat=GazeCanvas.heatImages(GazeHeatGrid.build(d,includeHead:headButton.state == .on))
    }
    private func summary(_ d:EyeStudy)->String {
        guard !d.samples.isEmpty else{return "NO SAMPLES"}
        let screen=d.samples.filter{$0.state == .screen}.count,eye=d.samples.filter{$0.quality == .pupils}.count
        let keyboard=d.samples.filter{$0.state == .keyboard}.count
        let total=Double(d.samples.count)
        return String(format:"%d SAMPLES · %.0f%% SCREEN · %.0f%% PUPILS · %.0f%% KEYBOARD",d.samples.count,100*Double(screen)/total,100*Double(eye)/total,100*Double(keyboard)/total)
    }
    private func renderCursor(){
        guard let d=study else{return}
        canvas.current=d.sample(at:cursor)
        let start=max(0,cursor-1.25)
        // Keep the short replay trace bounded and avoid scanning the entire take.
        var lo=0,hi=d.samples.count
        while lo<hi {let m=(lo+hi)/2;if d.samples[m].t<start{lo=m+1}else{hi=m}}
        var tail:[GazeSample]=[]
        for i in lo..<min(d.samples.count,lo+85) {
            if d.samples[i].t>cursor{break};tail.append(d.samples[i])
        }
        canvas.trail=tail;timeline.cursor=cursor;seek.doubleValue=cursor
        let minutes=Int(cursor)/60,seconds=cursor-Double(minutes*60)
        clock.stringValue=String(format:"%02d:%04.1f",minutes,seconds)
    }
    private func seekTo(_ t:Double){
        guard let d=study,!recording else{return}
        playing=false;playButton.title="▶ Play";cursor=max(0,min(d.duration,t));renderCursor();refreshControls()
    }
    @objc private func seekChanged(){seekTo(seek.doubleValue)}
    @objc private func rewind(){seekTo(0)}
    @objc private func playAction(){
        guard let d=study,!recording else{return}
        if playing{playing=false;playButton.title="▶ Play";refreshControls();return}
        if cursor>=d.duration-0.001 {cursor=0}
        playing=true;playStart=CACurrentMediaTime();playFrom=cursor;playButton.title="Ⅱ Pause";refreshControls()
    }
    func tick(now:Double){
        guard active else{return}
        if calibrationRun != nil {calibrationTick(now);return}
        if keyboardStart != nil {keyboardTick(now);return}
        if recording,let c=calibration {
            if now<recordStart{return}
            let t=now-recordStart
            if t>=1800 || (study?.samples.count ?? 0)>=36000 {stopRecording();return}
            if now>=nextSampleTime {
                nextSampleTime+=0.05
                if now-nextSampleTime>0.10 {nextSampleTime=now+0.05}
                study?.samples.append(c.estimate(observation(now),time:t));study?.duration=t
            }
            let second=Int(t)
            if second != statusSecond {
                statusSecond=second;statusItem?.button?.title=String(format:"● Stop Eye Study %02d:%02d",second/60,second%60)
            }
            return
        }
        if playing,let d=study {
            cursor=min(d.duration,playFrom+now-playStart);renderCursor()
            if cursor>=d.duration {playing=false;playButton.title="▶ Play";refreshControls()}
        }else if liveButton.state == .on,let c=calibration,study==nil {
            canvas.current=c.estimate(observation(now),time:0)
        }
    }
    @objc private func saveStudy(){
        guard !busy,let d=study,!d.samples.isEmpty else{return}
        let panel=NSSavePanel();panel.allowedContentTypes=[GazeStudyPackage.type]
        panel.nameFieldStringValue="EyeStudy-"+String(Int(Date().timeIntervalSince1970))+".airpunchgaze"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try GazeStudyPackage.save(d,images:imageData,to:url);dirty=false;status.stringValue="Saved "+url.lastPathComponent+" · local PNG screenshots, study.json and samples.csv."}
        catch{fail(error.localizedDescription)}
    }
    @objc private func openStudy(){
        guard !busy else{return}
        let panel=NSOpenPanel();panel.allowedContentTypes=[GazeStudyPackage.type];panel.canChooseDirectories=true;panel.canChooseFiles=true
        guard panel.runModal() == .OK,let url=panel.url else{return}
        _=openFromFinder(url)
    }
    func openFromFinder(_ url:URL)->Bool {
        guard !busy,confirmDiscard() else{return false}
        do{
            let (d,images)=try GazeStudyPackage.load(url)
            build();study=d;setup=d.displays;imageData=images;calibration=nil;calibrationAspect=0;dirty=false;cursor=0;liveButton.state = .off;playing=false;playButton.title="▶ Play"
            show();status.stringValue="Saved study · replay uses captured screenshots, not your current desktop."
            metrics.stringValue=summary(d);onActivity?();refreshControls();return true
        }catch{fail(error.localizedDescription);return false}
    }
    @objc private func exportHeatmap(){
        guard !busy,study != nil else{return}
        let panel=NSSavePanel();panel.allowedContentTypes=[.png];panel.nameFieldStringValue="AirPunch-heatmap.png"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let previous=canvas.current,trail=canvas.trail,visible=canvas.showHeat
        canvas.current=nil;canvas.trail=[];canvas.showHeat=true
        defer{canvas.current=previous;canvas.trail=trail;canvas.showHeat=visible}
        guard let rep=canvas.bitmapImageRepForCachingDisplay(in:canvas.bounds) else{fail("Cannot render heatmap.");return}
        canvas.cacheDisplay(in:canvas.bounds,to:rep)
        guard let data=rep.representation(using:.png,properties:[:]) else{fail("Cannot encode heatmap.");return}
        do{try data.write(to:url,options:.atomic);status.stringValue="Exported heatmap PNG."}catch{fail(error.localizedDescription)}
    }
}

import AppKit
import AVFoundation
import AVKit
import CoreVideo
import QuartzCore
import UniformTypeIdentifiers

/// One in-memory performance and one transport. All controller state lives on
/// the main queue; video encoding and package IO run on private queues.
final class SessionStudio: NSObject, NSWindowDelegate {
    enum State {case idle,recording,finalizing,playing,paused,saving,loading}
    private(set) var state:State = .idle
    private(set) var data:SessionData?
    private(set) var position=0.0
    private(set) var recordingVideo=false
    private(set) var dirty=false
    private var origin=0.0,playOrigin=0.0,lastUI=0.0,nextBeat=0.0
    private var playback:[PlaybackEvent]=[]
    private var cursor=EventCursor()
    private var recorder:SessionVideoRecorder?
    private var movieURL:URL?
    private var temporaryFolder:URL?
    private var player:AVPlayer?
    private var videoRunning=false,videoGeneration=0
    private var lastResync=0.0
    private var timer:Timer?
    private var window:NSWindow?
    var onCapture:(()->SessionData?)?
    var onReplay:((Voice,Double)->Void)?
    var onStopAudio:(()->Void)?
    var onState:((String,Bool,Bool)->Void)?
    var onMetronome:((Bool)->Void)?

    var isRecording:Bool {state == .recording}
    var isPlaying:Bool {state == .playing}
    var locked:Bool {state == .recording || state == .finalizing}
    var busy:Bool {locked || state == .saving || state == .loading}
    var displayDuration:Double {isRecording ? max(position,0.01):data?.duration ?? 0}
    private var defaults=SessionTiming()
    private let timeline=SessionTimeline()
    private let videoView=AVPlayerView()
    private let scroll=NSScrollView()
    private let status=label("Ready to record",color:muted)
    private let transport=label("00:00.000",size:28,color:accent,weight:.bold,mono:true)
    private let stats=label("0 hits",color:muted,mono:true)
    private let detail=label("Click the timeline to seek; click a hit to inspect it.",color:muted,mono:true)
    private let videoStatus=label("No captured video",color:muted)
    private let positionSlider=NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    private let videoCheck=NSButton(checkboxWithTitle:"Record video",target:nil,action:nil)
    private let playVideoCheck=NSButton(checkboxWithTitle:"Play video",target:nil,action:nil)
    private var eventsButton:NSButton!
    private let bpmField=NSTextField(string:"120")
    private let divisionPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    private let strengthSlider=NSSlider(value:1,minValue:0,maxValue:1,target:nil,action:nil)
    private let quantizeCheck=NSButton(checkboxWithTitle:"Quantized playback",target:nil,action:nil)
    private let metroCheck=NSButton(checkboxWithTitle:"Metronome",target:nil,action:nil)
    private let padPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    private let voicePopup=NSPopUpButton(frame:.zero,pullsDown:false)
    private let zoomPopup=NSPopUpButton(frame:.zero,pullsDown:false)
    private var recordButton:NSButton!
    private var playButton:NSButton!
    private var stopButton:NSButton!
    private var saveButton:NSButton!
    private var openButton:NSButton!

    func show() {
        if window==nil {buildWindow()}
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    private func button(_ title:String,_ action:Selector)->NSButton {NSButton(title:title,target:self,action:action)}
    private func buildWindow() {
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.minSize=NSSize(width:920,height:690);w.title="AirPunch Studio — Session";w.isReleasedWhenClosed=false;w.delegate=self
        w.backgroundColor=background;w.center();window=w
        let root=NSView();root.wantsLayer=true;root.layer?.backgroundColor=background.cgColor;w.contentView=root
        recordButton=button("● Record",#selector(recordAction));playButton=button("Play",#selector(playAction));stopButton=button("Stop",#selector(stopAction))
        saveButton=button("Save session…",#selector(saveAction));openButton=button("Open…",#selector(openAction))
        videoCheck.state = .on;playVideoCheck.state = .on
        playVideoCheck.target=self;playVideoCheck.action=#selector(videoPlaybackChanged)
        eventsButton=button("Save drums only…",#selector(saveDrumsAction))
        let upper=stack(.horizontal,[label("STUDIO",size:25,color:ink,weight:.heavy),spacer(),recordButton,playButton,stopButton,videoCheck,openButton,saveButton],spacing:10)
        let transportRow=stack(.horizontal,[transport,stats,spacer(),status],spacing:12)
        status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        positionSlider.target=self;positionSlider.action=#selector(positionChanged);positionSlider.isContinuous=false
        bpmField.target=self;bpmField.action=#selector(timingChanged);bpmField.widthAnchor.constraint(equalToConstant:52).isActive=true
        divisionPopup.addItems(withTitles:["1/4","1/8","1/16","1/32"]);divisionPopup.selectItem(at:2)
        divisionPopup.target=self;divisionPopup.action=#selector(timingChanged)
        strengthSlider.target=self;strengthSlider.action=#selector(timingChanged)
        strengthSlider.widthAnchor.constraint(equalToConstant:105).isActive=true
        for button in [quantizeCheck,metroCheck] {button.target=self;button.action=#selector(timingChanged)}
        let timingRow=stack(.horizontal,[label("BPM",color:muted,mono:true),bpmField,metroCheck,spacer(),quantizeCheck,divisionPopup,label("Strength",color:muted),strengthSlider],spacing:10)
        videoView.controlsStyle = .none
        let videoPanel=NSView();videoPanel.wantsLayer=true;videoPanel.layer?.backgroundColor=NSColor.black.cgColor;videoPanel.layer?.cornerRadius=7
        videoPanel.addSubview(videoView);videoView.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([videoView.leadingAnchor.constraint(equalTo:videoPanel.leadingAnchor),videoView.trailingAnchor.constraint(equalTo:videoPanel.trailingAnchor),
            videoView.topAnchor.constraint(equalTo:videoPanel.topAnchor),videoView.bottomAnchor.constraint(equalTo:videoPanel.bottomAnchor)])
        let preview=stack(.vertical,[videoStatus,videoPanel],spacing:6)
        videoPanel.widthAnchor.constraint(equalTo:preview.widthAnchor).isActive=true
        videoPanel.heightAnchor.constraint(greaterThanOrEqualToConstant:120).isActive=true
        preview.setContentHuggingPriority(.defaultLow,for:.vertical)
        timeline.studio=self;timeline.frame=NSRect(x:0,y:0,width:900,height:240);timeline.autoresizingMask=[.width]
        scroll.documentView=timeline;scroll.hasVerticalScroller=true;scroll.drawsBackground=false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant:210).isActive=true
        padPopup.target=self;padPopup.action=#selector(padChanged)
        voicePopup.addItems(withTitles:["Original sound"]+Voice.allCases.map{$0.title})
        voicePopup.target=self;voicePopup.action=#selector(voiceChanged)
        zoomPopup.addItems(withTitles:["Fit session","5 seconds","15 seconds","60 seconds"]);zoomPopup.target=self;zoomPopup.action=#selector(zoomChanged)
        let mapping=stack(.horizontal,[playVideoCheck,eventsButton,spacer(),label("PLAYBACK SOUND",color:muted,mono:true),padPopup,voicePopup,spacer(),label("ZOOM",color:muted,mono:true),zoomPopup],spacing:8)
        let footer=stack(.horizontal,[detail,spacer(),label("RAW EVENTS PRESERVED",color:accent,mono:true)])
        for v in [upper,transportRow,positionSlider,timingRow,preview,mapping,scroll,footer] {root.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        for v in [upper,transportRow,positionSlider,timingRow,preview,mapping,scroll,footer] {
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:18),v.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-18)])
        }
        NSLayoutConstraint.activate([upper.topAnchor.constraint(equalTo:root.topAnchor,constant:14),
            transportRow.topAnchor.constraint(equalTo:upper.bottomAnchor,constant:10),positionSlider.topAnchor.constraint(equalTo:transportRow.bottomAnchor,constant:8),
            timingRow.topAnchor.constraint(equalTo:positionSlider.bottomAnchor,constant:8),
            preview.topAnchor.constraint(equalTo:timingRow.bottomAnchor,constant:10),
            mapping.topAnchor.constraint(equalTo:preview.bottomAnchor,constant:10),
            scroll.topAnchor.constraint(equalTo:mapping.bottomAnchor,constant:7),
            footer.topAnchor.constraint(equalTo:scroll.bottomAnchor,constant:8),footer.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-12)])
        // Keep fitting predictable at small window heights.
        preview.heightAnchor.constraint(greaterThanOrEqualToConstant:150).isActive=true
        let desired=preview.heightAnchor.constraint(equalToConstant:238);desired.priority = .defaultHigh;desired.isActive=true
        configureControls();updateUI(force:true)
        let t=Timer(timeInterval:1.0/120,repeats:true){[weak self] _ in self?.tick()}
        timer=t;RunLoop.main.add(t,forMode:.common)
    }
    private func message(_ title:String,_ description:String) {
        let alert=NSAlert();alert.messageText=title;alert.informativeText=description;alert.runModal()
    }
    private func confirmDiscard()->Bool {
        guard dirty else{return true}
        let alert=NSAlert();alert.messageText="Discard unsaved session?"
        alert.informativeText="The recorded events and unsaved source video will be discarded. Save the session first to keep them."
        alert.addButton(withTitle:"Keep session");alert.addButton(withTitle:"Discard")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func allowQuit()->Bool {
        if busy {message("Session is busy","Stop recording and wait for any file operation to finish before quitting.");return false}
        return confirmDiscard()
    }
    func shutdown() {timer?.invalidate();player?.pause();cleanTemporary()}
    private func cleanTemporary() {
        if let folder=temporaryFolder {try? FileManager.default.removeItem(at:folder)}
        temporaryFolder=nil
    }
    private func stateChange(_ next:State,_ text:String) {
        state=next;status.stringValue=text
        onState?(text,locked,isPlaying)
        configureEnabled();updateUI(force:true)
    }
    @objc private func recordAction() {
        if isRecording {finishRecording();return}
        guard !busy,!isPlaying,confirmDiscard(),var session=onCapture?() else{return}
        do {
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent("AirPunch-"+UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            player?.pause();player=nil;videoView.player=nil;cleanTemporary();temporaryFolder=folder;movieURL=nil;recorder=nil
            session.timing=defaults
            let f=DateFormatter();f.dateFormat="yyyy-MM-dd HH-mm-ss";session.name="Performance "+f.string(from:Date())
            data=session;dirty=true;position=0;lastUI=0;recordingVideo=videoCheck.state == .on
            if recordingVideo {recorder=SessionVideoRecorder(url:folder.appendingPathComponent(SessionPackage.movie))}
            origin=CACurrentMediaTime();nextBeat=0
            detail.stringValue="Recording live events and hand landmarks."
            videoStatus.stringValue=recordingVideo ? "Recording source video; preview available after Stop.":"Event-only take; no video is being saved."
            configureControls();stateChange(.recording,"REC · "+session.name)
        } catch {message("Could not start recording",error.localizedDescription)}
    }
    func recordFrame(_ buffer:CVPixelBuffer,time:Double) {
        guard isRecording,recordingVideo else{return}
        let t=time-origin
        guard t>=0,t<=SessionData.maxDuration else{return}
        recorder?.accept(buffer,at:t)
    }
    func recordHands(_ sticks:[Stick],time:Double) {
        guard isRecording,let count=data?.hands.count,count<SessionData.maxHandFrames else{return}
        let t=time-origin
        guard t>=0,t<=SessionData.maxDuration,t-(data?.hands.last?.time ?? -1)>=1.0/15 else{return}
        let valid=sticks.filter{[ $0.tip.x,$0.tip.y,$0.base.x,$0.base.y].allSatisfy{$0.isFinite && (-1...2).contains($0)}}
        data?.hands.append(HandFrame(time:t,sticks:Array(valid.prefix(10))))
    }
    func recordHit(_ hit:Hit,pad:Pad,now:Double) {
        guard isRecording,let count=data?.events.count,count<SessionData.maxEvents,data?.pads.contains(where:{$0.id==pad.id})==true else{return}
        let t=now-origin
        guard t>=0,t<=SessionData.maxDuration else{return}
        data?.events.append(PerformanceEvent(time:t,pad:pad.id,voice:pad.voice,velocity:hit.velocity,finger:hit.finger))
    }
    private func finishRecording() {
        guard isRecording else{return}
        position=min(SessionData.maxDuration,max(0,CACurrentMediaTime()-origin))
        data?.duration=position
        stateChange(.finalizing,"Finalizing session…")
        let pending=recorder;recorder=nil
        guard let pending=pending else{completeRecording(nil,warning:nil);return}
        pending.finish { [weak self] result in
            DispatchQueue.main.async {
                guard let self=self else{return}
                switch result {
                case .success(let info): self.completeRecording(info,warning:info.dropped>0 ? "\(info.dropped) video frames skipped" : nil)
                case .failure(let error): self.completeRecording(nil,warning:error.localizedDescription)
                }
            }
        }
    }
    private func completeRecording(_ info:SessionVideo?,warning:String?) {
        data?.video=info
        if info != nil,let folder=temporaryFolder {movieURL=folder.appendingPathComponent(SessionPackage.movie)}
        else{movieURL=nil}
        recordingVideo=false;position=0;configurePlayer();configureControls()
        let message=warning.map{"Take ready · "+$0} ?? "Take ready · Save session"
        stateChange(.idle,message)
        detail.stringValue="\(data?.events.count ?? 0) raw hits · \(data?.hands.count ?? 0) hand frames"
    }
    @objc private func stopAction() {
        if isRecording {finishRecording();return}
        guard !busy else{return}
        player?.pause();videoRunning=false;videoGeneration+=1;onStopAudio?()
        position=0;cursor.seek(0,in:playback);seekVideo()
        stateChange(.idle,"Stopped")
    }
    @objc private func playAction() {
        if isPlaying {pause();return}
        guard !busy,let data=data,data.duration>0 else{return}
        if position>=data.duration {position=0}
        playback=data.playback
        cursor.seek(position,in:playback)
        playOrigin=CACurrentMediaTime()-position
        nextBeat=ceil(position/data.timing.beat)*data.timing.beat
        stateChange(.playing,"Playing · "+data.name)
        seekVideo()
    }
    private func pause() {
        guard isPlaying else{return}
        tick();if !isPlaying{return}
        player?.pause();videoRunning=false;videoGeneration+=1;onStopAudio?();stateChange(.paused,"Paused")
    }
    func seek(_ t:Double,event:PerformanceEvent?=nil) {
        guard !busy,let data=data else{return}
        if isPlaying{pause()}
        position=max(0,min(data.duration,t));cursor.seek(position,in:playback);seekVideo()
        if let event=event {
            detail.stringValue=String(format:"%.3fs  ·  %@  ·  velocity %d  ·  %@",event.time,event.voice.title,Int(event.velocity*127),event.finger?.finger.title ?? "Audition")
        } else {detail.stringValue="Click a hit to inspect its raw timing and velocity."}
        updateUI(force:true)
    }
    @objc private func positionChanged(){seek(positionSlider.doubleValue)}
    private func tick() {
        let now=CACurrentMediaTime()
        if isRecording {
            position=min(SessionData.maxDuration,now-origin)
            if position>=SessionData.maxDuration || (data?.events.count ?? 0)>=SessionData.maxEvents {finishRecording();return}
        } else if isPlaying,let d=data {
            position=min(d.duration,max(0,now-playOrigin))
            let due=cursor.due(through:position,in:playback)
            for e in due {onReplay?(e.voice,e.event.velocity)}
            syncVideo()
            if position>=d.duration {
                player?.pause();videoRunning=false;videoGeneration+=1
                stateChange(.idle,"Playback complete");return
            }
        }
        if (isRecording || isPlaying),let timing=data?.timing,timing.metronome,position>=nextBeat {
            let n=Int(floor(position/timing.beat))
            onMetronome?(n%4==0);nextBeat=Double(n+1)*timing.beat
        }
        if (isRecording || isPlaying),now-lastUI>0.05 {updateUI(force:false)}
    }
    private func configurePlayer() {
        player?.pause();player=nil;videoRunning=false;videoGeneration+=1
        if let url=movieURL,let v=data?.video {
            let p=AVPlayer(url:url);p.isMuted=true;p.actionAtItemEnd = .pause
            player=p;videoView.player=p
            videoStatus.stringValue="RAW VIDEO · \(v.width)×\(v.height) · \(v.frames) frames · \(v.dropped) skipped"
        } else {videoView.player=nil;videoStatus.stringValue="Event-only session · No captured video"}
    }
    private func seekVideo() {
        guard let p=player,let v=data?.video else{return}
        videoGeneration+=1;let token=videoGeneration
        lastResync=CACurrentMediaTime()
        p.pause();videoRunning=false
        let target=max(0,min(v.duration,position-v.start))
        let shouldPlay=playVideoCheck.state == .on && isPlaying && position>=v.start && position<v.start+v.duration
        p.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero){[weak self,weak p] done in
            DispatchQueue.main.async {
                guard let self=self,self.videoGeneration==token,done else{return}
                if shouldPlay && self.isPlaying {p?.play();self.videoRunning=true}
            }
        }
    }
    @objc private func videoPlaybackChanged() {
        if playVideoCheck.state == .off {player?.pause();videoRunning=false;videoGeneration+=1}
        else {seekVideo()}
    }
    private func syncVideo() {
        guard playVideoCheck.state == .on else{return}
        guard let p=player,let v=data?.video else{return}
        let t=position-v.start,now=CACurrentMediaTime()
        if t<0 || t>=v.duration {
            if videoRunning {p.pause();videoRunning=false;videoGeneration+=1}
            return
        }
        if now-lastResync>0.5 && (!videoRunning || abs(p.currentTime().seconds-t)>0.25) {
            lastResync=now;seekVideo()
        }
    }
    @objc private func timingChanged() {
        guard !busy,!isPlaying else{return}
        var t=data?.timing ?? defaults
        let bpm=bpmField.doubleValue
        if bpm.isFinite,(30...300).contains(bpm){t.bpm=bpm}
        let i=divisionPopup.indexOfSelectedItem
        if [4,8,16,32].indices.contains(i){t.division=[4,8,16,32][i]}
        t.strength=strengthSlider.doubleValue;t.quantized=quantizeCheck.state == .on;t.metronome=metroCheck.state == .on
        defaults=t
        if data != nil{data?.timing=t;dirty=true}
        configureTiming();updateUI(force:true)
    }
    @objc private func padChanged(){configureVoice()}
    @objc private func voiceChanged() {
        guard !busy,!isPlaying,let d=data,d.pads.indices.contains(padPopup.indexOfSelectedItem) else{return}
        let id=d.pads[padPopup.indexOfSelectedItem].id,i=voicePopup.indexOfSelectedItem
        if i==0{data?.playbackVoices[id]=nil}
        else if Voice.allCases.indices.contains(i-1){data?.playbackVoices[id]=Voice.allCases[i-1]}
        dirty=true;updateUI(force:true)
    }
    @objc private func zoomChanged() {
        let values:[Double]=[0,5,15,60]
        let i=zoomPopup.indexOfSelectedItem
        if values.indices.contains(i){timeline.zoomSeconds=values[i];timeline.needsDisplay=true}
    }
    private func configureTiming() {
        let t=data?.timing ?? defaults
        bpmField.stringValue=String(format:"%.0f",t.bpm);divisionPopup.selectItem(at:[4,8,16,32].firstIndex(of:t.division) ?? 2)
        strengthSlider.doubleValue=t.strength;quantizeCheck.state=t.quantized ? .on:.off
        metroCheck.state=t.metronome ? .on:.off
    }
    private func configureVoice() {
        guard let d=data,d.pads.indices.contains(padPopup.indexOfSelectedItem) else{voicePopup.selectItem(at:0);return}
        let id=d.pads[padPopup.indexOfSelectedItem].id
        voicePopup.selectItem(at:d.playbackVoices[id].flatMap{Voice.allCases.firstIndex(of:$0)}.map{$0+1} ?? 0)
    }
    private func configureControls() {
        guard window != nil else{return}
        configureTiming();padPopup.removeAllItems();padPopup.addItems(withTitles:data?.pads.map{$0.name} ?? [])
        if padPopup.numberOfItems>0{padPopup.selectItem(at:0)}
        configureVoice();configureEnabled();timeline.fitHeight()
    }
    private func configureEnabled() {
        guard window != nil else{return}
        recordButton.title=isRecording ? "■ Stop recording":"● Record"
        recordButton.isEnabled=isRecording || (!busy && !isPlaying)
        stopButton.isEnabled=isRecording || (!busy && data != nil)
        playButton.title=isPlaying ? "Pause":"Play";playButton.isEnabled = !busy && (data?.duration ?? 0)>0
        saveButton.isEnabled = !busy && !isPlaying && data != nil
        eventsButton.isEnabled=saveButton.isEnabled
        playVideoCheck.isEnabled = !busy && movieURL != nil
        openButton.isEnabled = !busy && !isPlaying;videoCheck.isEnabled = !busy && !isPlaying
        positionSlider.isEnabled = !busy && data != nil
        for control in [bpmField,divisionPopup,strengthSlider,quantizeCheck,metroCheck,padPopup,voicePopup] as [NSControl] {control.isEnabled = !busy && !isPlaying}
        padPopup.isEnabled=padPopup.isEnabled && data != nil;voicePopup.isEnabled=voicePopup.isEnabled && data != nil
    }
    private func updateUI(force:Bool) {
        guard window != nil else{return}
        lastUI=CACurrentMediaTime()
        let ms=max(0,Int(position*1000))
        transport.stringValue=String(format:"%02d:%02d.%03d",ms/60000,(ms/1000)%60,ms%1000)
        if let d=data {stats.stringValue="\(d.events.count) HITS  ·  \(d.hands.count) FRAMES"+(dirty ? "  ·  UNSAVED":"")}
        else{stats.stringValue="0 HITS"}
        positionSlider.maxValue=max(0.01,displayDuration);positionSlider.doubleValue=position
        timeline.needsDisplay=true
        if force {configureEnabled()}
    }
    @objc private func saveAction(){saveCopy(drumsOnly:false)}
    @objc private func saveDrumsAction(){saveCopy(drumsOnly:true)}
    private func saveCopy(drumsOnly:Bool) {
        guard !busy,!isPlaying,var d=data else{return}
        if drumsOnly {d.video=nil;d.hands=[];d.name += " - Drums"}
        let panel=NSSavePanel();panel.nameFieldStringValue=d.name+".airpunch";panel.canCreateDirectories=true
        panel.allowedContentTypes=[UTType(exportedAs:"com.sylwesterdigital.airpunch.session",conformingTo:.package)]
        guard panel.runModal() == .OK,var dest=panel.url else{return}
        if dest.pathExtension.lowercased() != "airpunch"{dest.appendPathExtension("airpunch")}
        d.name=dest.deletingPathExtension().lastPathComponent
        let movie=drumsOnly ? nil:movieURL
        stateChange(.saving,"Saving session…")
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                try SessionPackage.save(d,video:movie,to:dest)
                DispatchQueue.main.async { [weak self] in
                    guard let self=self else{return}
                    if drumsOnly {self.stateChange(.idle,"Drums saved · "+dest.lastPathComponent);return}
                    self.data=d;self.dirty=false
                    self.player?.pause();self.player=nil;self.videoView.player=nil
                    self.movieURL=d.video != nil ? dest.appendingPathComponent(SessionPackage.movie):nil
                    self.cleanTemporary();self.configurePlayer();self.seekVideo()
                    self.stateChange(.idle,"Saved · "+dest.lastPathComponent)
                }
            } catch {DispatchQueue.main.async{[weak self] in self?.stateChange(.idle,"Save failed");self?.message("Session was not saved",error.localizedDescription)}}
        }
    }
    @objc private func openAction() {
        guard !busy,!isPlaying,confirmDiscard() else{return}
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=false
        panel.treatsFilePackagesAsDirectories=false
        panel.allowedContentTypes=[UTType(exportedAs:"com.sylwesterdigital.airpunch.session",conformingTo:.package)]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        loadSession(url)
    }
    func openFromFinder(_ url:URL)->Bool {
        show()
        guard !busy,!isPlaying,confirmDiscard() else{return false}
        loadSession(url);return true
    }
    private func loadSession(_ url:URL) {
        stateChange(.loading,"Opening session…")
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let (d,movie)=try SessionPackage.load(url)
                DispatchQueue.main.async{[weak self] in
                    guard let self=self else{return}
                    self.player?.pause();self.player=nil;self.videoView.player=nil;self.cleanTemporary()
                    self.data=d;self.movieURL=movie;self.dirty=false;self.position=0;self.defaults=d.timing
                    self.configurePlayer();self.configureControls();self.seekVideo();self.stateChange(.idle,"Opened · "+d.name)
                }
            } catch {DispatchQueue.main.async{[weak self] in self?.stateChange(.idle,"Open failed");self?.message("Could not open session",error.localizedDescription)}}
        }
    }
}

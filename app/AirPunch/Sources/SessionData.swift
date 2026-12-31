import Foundation

/// Time values are seconds from the recording's monotonically timed origin.
struct PerformanceEvent: Codable, Equatable, Identifiable {
    var id = UUID()
    var time: Double
    var pad: UUID
    var voice: Voice
    var velocity: Double
    var finger: StickID?
}
struct HandFrame: Codable {
    var time: Double
    var sticks: [Stick]
}
struct SessionVideo: Codable, Equatable {
    var start: Double
    var duration: Double
    var width: Int
    var height: Int
    var frames: Int
    var dropped: Int
}
struct SessionTiming: Codable, Equatable {
    var bpm: Double = 120
    var division = 16
    var strength = 1.0
    var quantized = false
    var metronome = false
    var beat: Double { 60/bpm }
    var grid: Double { beat*4/Double(division) }
    var valid: Bool {
        bpm.isFinite && (30...300).contains(bpm) && [4,8,16,32].contains(division)
            && strength.isFinite && (0...1).contains(strength)
    }
    func playbackTime(_ raw: Double,duration: Double) -> Double {
        guard quantized,valid else { return raw }
        let snapped=(raw/grid).rounded()*grid
        return min(duration,max(0,raw+(snapped-raw)*strength))
    }
}
struct PlaybackEvent {
    let event: PerformanceEvent
    let time: Double
    let voice: Voice
}
struct SessionData: Codable {
    static let maxDuration: Double = 1800
    static let maxEvents = 120_000
    static let maxHandFrames = 30_000
    var schema = 1
    var id = UUID()
    var name = "Untitled performance"
    var created = Date()
    var duration: Double = 0
    var source: String
    var mirrored: Bool
    var aspect: Double
    var pads: [Pad]
    var events: [PerformanceEvent] = []
    var hands: [HandFrame] = []
    var video: SessionVideo?
    var timing = SessionTiming()
    var playbackVoices: [UUID:Voice] = [:]
    var playback: [PlaybackEvent] {
        // Build and sort explicitly. This avoids a Swift type-inference timeout
        // with the combined tuple-producing map/sort/map expression in Xcode 16.
        var indexed: [(index: Int, value: PlaybackEvent)] = []
        indexed.reserveCapacity(events.count)
        for (index, event) in events.enumerated() {
            let adjusted: Double = timing.playbackTime(event.time,duration:duration)
            let assigned: Voice = playbackVoices[event.pad] ?? event.voice
            let value = PlaybackEvent(event:event,time:adjusted,voice:assigned)
            indexed.append((index:index,value:value))
        }
        indexed.sort { lhs, rhs -> Bool in
            if lhs.value.time == rhs.value.time { return lhs.index < rhs.index }
            return lhs.value.time < rhs.value.time
        }
        var result: [PlaybackEvent] = []
        result.reserveCapacity(indexed.count)
        for entry in indexed { result.append(entry.value) }
        return result
    }
    func validated() throws -> SessionData {
        func require(_ condition: Bool,_ message: String) throws {
            if !condition { throw SessionError.invalid(message) }
        }
        try require(schema == 1,"Unsupported session format")
        try require(!name.isEmpty && name.count<=256 && source.count<=1024,"Invalid session title")
        try require(duration.isFinite && duration>=0 && duration<=Self.maxDuration+2,"Invalid duration")
        try require(aspect.isFinite && (0.05...20).contains(aspect),"Invalid aspect ratio")
        try require(timing.valid,"Invalid timing settings")
        let ids=Set(pads.map{$0.id})
        try require(!pads.isEmpty && pads.count<=12 && ids.count==pads.count,"Invalid pad list")
        try require(pads.allSatisfy{!$0.name.isEmpty && $0.name.count<=80 && $0.radius.isFinite && (0.035...0.20).contains($0.radius) &&
            $0.center.x.isFinite && $0.center.y.isFinite && (0...1).contains($0.center.x) && (0...1).contains($0.center.y)},"Invalid pad geometry")
        try require(events.count<=Self.maxEvents && hands.count<=Self.maxHandFrames,"Session data exceeds safety limit")
        try require(Set(events.map{$0.id}).count==events.count,"Duplicate event IDs")
        try require(playbackVoices.keys.allSatisfy{ids.contains($0)},"Unknown playback pad")
        var last = -1.0
        for e in events {
            try require(e.time.isFinite && e.time>=0 && e.time<=duration && e.time>=last &&
                e.velocity.isFinite && (0...1).contains(e.velocity) && ids.contains(e.pad),"Invalid event")
            last=e.time
        }
        last = -1
        for h in hands {
            try require(h.time.isFinite && h.time>=0 && h.time<=duration && h.time>=last && h.sticks.count<=10,"Invalid hand frame")
            for s in h.sticks {
                try require([s.tip.x,s.tip.y,s.base.x,s.base.y].allSatisfy{$0.isFinite && (-1...2).contains($0)},"Invalid hand position")
            }
            last=h.time
        }
        if let v=video {
            try require(v.start.isFinite && v.duration.isFinite && v.start>=0 && v.duration>0 &&
                v.start+v.duration<=duration+0.2 && v.width>0 && v.height>0 && v.width<=8192 && v.height<=8192 &&
                v.frames>0 && v.dropped>=0,"Invalid video metadata")
        }
        return self
    }
}

enum SessionError: LocalizedError {
    case invalid(String)
    case exists
    case noVideo
    var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .exists: return "A file or folder already exists at this location. Choose a new name to keep the previous session."
        case .noVideo: return "No video frames were recorded; the performance data can still be saved."
        }
    }
}

/// Session packages only accept fixed local filenames. Loading never follows
/// embedded paths or symbolic links, and saving stages privately before moving.
enum SessionPackage {
    static let metadata = "session.json"
    static let movie = "camera.mov"
    static let maxMetadataBytes = 150*1024*1024
    static func regular(_ url: URL) throws {
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard v.isRegularFile==true,v.isSymbolicLink != true else { throw SessionError.invalid("Not an ordinary file: "+url.lastPathComponent) }
    }
    static func load(_ url: URL) throws -> (SessionData,URL?) {
        let values=try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard url.isFileURL,values.isDirectory==true,values.isSymbolicLink != true else { throw SessionError.invalid("Select an AirPunch session package") }
        let meta=url.appendingPathComponent(metadata)
        try regular(meta)
        let bytes=try meta.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard bytes>0,bytes<=maxMetadataBytes else {throw SessionError.invalid("Session metadata is too large or empty")}
        let decoder=JSONDecoder();decoder.dateDecodingStrategy = .iso8601
        let data=try decoder.decode(SessionData.self,from:Data(contentsOf:meta)).validated()
        let video=url.appendingPathComponent(movie)
        if data.video != nil {try regular(video);return (data,video)}
        return (data,nil)
    }
    static func save(_ data: SessionData,video: URL?,to url: URL) throws {
        let data=try data.validated(),fm=FileManager.default
        guard url.isFileURL,url.pathExtension.lowercased()=="airpunch" else { throw SessionError.invalid("Use an .airpunch package") }
        guard !fm.fileExists(atPath:url.path) else { throw SessionError.exists }
        if data.video != nil {
            guard let video=video else{throw SessionError.noVideo};try regular(video)
        }
        let staged=url.deletingLastPathComponent().appendingPathComponent(".airpunch-save-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:staged,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:staged)}
        let encoder=JSONEncoder();encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting=[.sortedKeys]
        let encoded=try encoder.encode(data)
        guard encoded.count<=maxMetadataBytes else {throw SessionError.invalid("Session metadata is too large")}
        try encoded.write(to:staged.appendingPathComponent(metadata),options:.atomic)
        if data.video != nil,let video=video { try fm.copyItem(at:video,to:staged.appendingPathComponent(movie)) }
        try fm.moveItem(at:staged,to:url)
    }
}

/// A monotonic event cursor. A time-range poll emits every event once, even
/// if a UI timer wakes late. Seeking rebuilds the cursor deliberately.
struct EventCursor {
    private(set) var index = 0
    mutating func seek(_ time: Double,in events: [PlaybackEvent]) {
        var low=0,high=events.count
        while low<high {
            let middle=(low+high)/2
            if events[middle].time<time {low=middle+1} else {high=middle}
        }
        index=low
    }
    mutating func due(through time: Double,in events: [PlaybackEvent]) -> ArraySlice<PlaybackEvent> {
        let start=min(index,events.count)
        while index<events.count && events[index].time<=time {index+=1}
        return events[start..<min(index,events.count)]
    }
}

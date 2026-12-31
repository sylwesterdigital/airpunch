import AVFoundation
import Foundation

/// One continuously tunable native oscillator. Each frame edge gets its own
/// player/rate pair, sharing only the immutable PCM waveform buffers.
private final class SustainedOscillator {
    let player=AVAudioPlayerNode()
    let rate=AVAudioUnitVarispeed()
    let spatialMixer=AVAudioMixerNode()
    private var desiredPan:Float=0
    private var active:StringTone?
    private var target:StringTone = .sine
    private var hz:Double?
    private var gain:Float=0
    func attach(to engine:AVAudioEngine,format:AVAudioFormat){
        engine.attach(player);engine.attach(rate);engine.attach(spatialMixer)
        engine.connect(player,to:rate,format:format)
        engine.connect(rate,to:spatialMixer,format:format)
        let stereo=AVAudioFormat(standardFormatWithSampleRate:format.sampleRate,channels:2)!
        engine.connect(spatialMixer,to:engine.mainMixerNode,format:stereo)
        player.volume=0
    }
    func set(_ value:Double?,tone:StringTone,pan:Double=0){
        desiredPan=Float(pan.isFinite ? max(-1,min(1,pan)):0)
        if let value=value,value.isFinite{hz=max(55,min(440,value))}else{hz=nil}
        target=tone
    }
    func tick(buffers:[StringTone:AVAudioPCMBuffer],level:Float){
        let wanted=hz != nil && (active==nil || active==target)
        if wanted,let hz=hz{
            if active==nil {
                guard let buffer=buffers[target] else{return}
                player.volume=0;rate.rate=Float(hz/110);spatialMixer.pan=desiredPan
                player.scheduleBuffer(buffer,at:nil,options:.loops,completionHandler:nil)
                player.play();active=target
            }
            let desired=Float(hz/110)
            rate.rate += (desired-rate.rate)*0.55
            spatialMixer.pan += (desiredPan-spatialMixer.pan)*0.40
            gain=min(level,gain+level*0.5)
        }else{gain=max(0,gain-level*0.5)}
        player.volume=gain
        if gain==0 && !wanted && active != nil{player.stop();active=nil}
    }
    func stop(){hz=nil;player.stop();player.volume=0;active=nil;gain=0}
}

/// Each voice is an original procedural one-shot. No recordings or music assets.
/// Buffers are precomputed; triggering only schedules on a pool of player nodes.
final class Synth {
    let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100,channels: 1)!
    private var buffers: [Voice: AVAudioPCMBuffer] = [:]
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private let stringVoice=SustainedOscillator()
    private let frameVoices=(0..<4).map{_ in SustainedOscillator()}
    private var stringBuffers:[StringTone:AVAudioPCMBuffer]=[:]
    static let frameTones:[StringTone]=[.sine,.fm,.bass,.triangle]
    var volume: Float = 0.65 { didSet { engine.mainMixerNode.outputVolume = volume } }
    init() {
        for voice in Voice.allCases { buffers[voice] = Self.make(voice,format: format) }
        for _ in 0..<16 {
            let player = AVAudioPlayerNode()
            engine.attach(player); engine.connect(player,to:engine.mainMixerNode,format: format)
            players.append(player)
        }
        for tone in StringTone.allCases {stringBuffers[tone]=Self.makeString(tone,format:format)}
        stringVoice.attach(to:engine,format:format)
        for voice in frameVoices{voice.attach(to:engine,format:format)}
        engine.mainMixerNode.outputVolume = volume
    }
    func setString(_ hz:Double?,tone:StringTone,pan:Double=0){stringVoice.set(hz,tone:tone,pan:pan)}
    func setFrame(_ frequencies:[Double]?,pans:[Double]?=nil){
        for i in 0..<4 {
            let hz:Double?=frequencies.flatMap{$0.count==4 ? $0[i]:nil}
            let pan:Double=pans.flatMap{$0.count==4 ? $0[i]:nil} ?? 0
            frameVoices[i].set(hz,tone:Self.frameTones[i],pan:pan)
        }
    }
    func tickString(){
        guard engine.isRunning else{return}
        stringVoice.tick(buffers:stringBuffers,level:0.24)
        for voice in frameVoices{voice.tick(buffers:stringBuffers,level:0.12)}
    }
    func stopString(){stringVoice.stop();for voice in frameVoices{voice.stop()}}
    static func makeString(_ tone:StringTone,format:AVAudioFormat)->AVAudioPCMBuffer {
        let frames=AVAudioFrameCount(format.sampleRate)
        let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:frames)!
        buffer.frameLength=frames
        let out=buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            let p=2*Double.pi*110*Double(i)/format.sampleRate
            let wave:Double
            switch tone {
            case .sine:wave=sin(p)
            case .fm:wave=sin(p+1.7*sin(p*3))
            case .bass:wave=tanh(1.6*(sin(p)+0.38*sin(2*p)+0.20*sin(3*p)+0.10*sin(5*p)))
            case .triangle:wave=2/Double.pi*asin(sin(p))
            }
            out[i]=Float(wave*0.7)
        }
        return buffer
    }
    func stopAll() { stopString();for player in players { player.stop() } }
    func start() throws { if !engine.isRunning { try engine.start() } }
    func trigger(_ voice: Voice,velocity: Double) {
        guard engine.isRunning, let buffer = buffers[voice] else { return }
        let player = players[next]; next = (next+1)%players.count
        player.stop(); player.volume = Float(max(0,min(1,velocity)))
        player.scheduleBuffer(buffer,at:nil,options:[],completionHandler:nil); player.play()
    }
    static func make(_ voice: Voice,format: AVAudioFormat) -> AVAudioPCMBuffer {
        let rate = format.sampleRate
        let duration: Double
        switch voice {
        case .bell,.acid: duration=0.48
        case .reese,.fmBass: duration=0.62
        case .metallic: duration=0.36
        default: duration=0.24
        }
        let frames = AVAudioFrameCount(rate*duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format,frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var random: UInt64 = 0xA1B2C3D4
        var phase = 0.0, previousNoise = 0.0, lowpass = 0.0
        for i in 0..<Int(frames) {
            let t = Double(i)/rate
            random = random &* 6364136223846793005 &+ 1
            let noise = Double((random >> 40) & 0xffffff)/8388608-1
            let highNoise = (noise-previousNoise)*0.5; previousNoise = noise
            let value: Double
            switch voice {
            case .kick:
                phase += 2*Double.pi*(47+115*exp(-t*36))/rate
                value = sin(phase)*exp(-t*17)+0.13*noise*exp(-t*100)
            case .click: value = (0.7*highNoise+0.3*sin(2*Double.pi*1850*t))*exp(-t*75)
            case .bell:
                value = (sin(2*Double.pi*680*t)+0.45*sin(2*Double.pi*1037*t)+0.23*sin(2*Double.pi*1661*t))*exp(-t*9)/1.68
            case .zap:
                phase += 2*Double.pi*(120+1150*exp(-t*22))/rate
                value = (sin(phase)+0.25*sin(phase*2))*exp(-t*20)/1.25
            case .wood: value = (sin(2*Double.pi*440*t)+0.4*sin(2*Double.pi*790*t))*exp(-t*42)/1.4
            case .snare: value = (0.8*highNoise+0.35*sin(2*Double.pi*185*t))*exp(-t*23)
            case .reese:
                let a=55.0, b=55.8
                var rich=0.0
                for h in 1...8 {
                    let harmonic=Double(h)
                    rich += (sin(2*Double.pi*a*harmonic*t)+sin(2*Double.pi*b*harmonic*t))/harmonic
                }
                let cutoff=0.045+0.27*exp(-t*12)
                lowpass += cutoff*(rich/4-lowpass)
                value=tanh(2.1*lowpass)*exp(-t*3.8)
            case .fmBass:
                let carrier=2*Double.pi*64*t
                let mod=sin(carrier*2.018)*(1.2+4*exp(-t*12))
                value=tanh(1.45*sin(carrier+mod))*exp(-t*5)
            case .acid:
                phase += 2*Double.pi*(110+85*exp(-t*28))/rate
                let saw=2*(phase/(2*Double.pi)-floor(phase/(2*Double.pi)+0.5))
                let cutoff=0.025+0.6*exp(-t*17)
                lowpass += cutoff*(saw-lowpass)
                value=tanh((lowpass+0.35*(saw-lowpass)*exp(-t*9))*2.8)*exp(-t*7)
            case .metallic:
                let a=sin(2*Double.pi*371*t+3*sin(2*Double.pi*653*t))
                let b=sin(2*Double.pi*1399*t+2*sin(2*Double.pi*1907*t))
                value=(a*0.55+b*0.30+0.15*highNoise)*exp(-t*14)
            }
            let envelope = min(1,t/0.002)*min(1,(duration-t)/0.015)
            out[i] = Float(max(-1,min(1,value*envelope*0.72)))
        }
        return buffer
    }
}

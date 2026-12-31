import AVFoundation
import Foundation

/// Each voice is an original procedural one-shot. No recordings or music assets.
/// Buffers are precomputed; triggering only schedules on a pool of player nodes.
final class Synth {
    let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100,channels: 1)!
    private var buffers: [Voice: AVAudioPCMBuffer] = [:]
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    var volume: Float = 0.65 { didSet { engine.mainMixerNode.outputVolume = volume } }
    init() {
        for voice in Voice.allCases { buffers[voice] = Self.make(voice,format: format) }
        for _ in 0..<16 {
            let player = AVAudioPlayerNode()
            engine.attach(player); engine.connect(player,to:engine.mainMixerNode,format: format)
            players.append(player)
        }
        engine.mainMixerNode.outputVolume = volume
    }
    func start() throws { if !engine.isRunning { try engine.start() } }
    func trigger(_ voice: Voice,velocity: Double) {
        guard engine.isRunning, let buffer = buffers[voice] else { return }
        let player = players[next]; next = (next+1)%players.count
        player.stop(); player.volume = Float(max(0,min(1,velocity)))
        player.scheduleBuffer(buffer,at:nil,options:[],completionHandler:nil); player.play()
    }
    static func make(_ voice: Voice,format: AVAudioFormat) -> AVAudioPCMBuffer {
        let rate = format.sampleRate
        let duration: Double = voice == .bell ? 0.48 : 0.24
        let frames = AVAudioFrameCount(rate*duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format,frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var random: UInt64 = 0xA1B2C3D4
        var phase = 0.0, previousNoise = 0.0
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
            }
            let envelope = min(1,t/0.002)*min(1,(duration-t)/0.015)
            out[i] = Float(max(-1,min(1,value*envelope*0.72)))
        }
        return buffer
    }
}

import AVFoundation
import CoreVideo
import Foundation

/// Writes the raw, silent video source to a MOV. The first video PTS is zero,
/// with its absolute session offset recorded independently for playback.
/// All AVAssetWriter state stays on the writer queue; a small gate bounds memory.
final class SessionVideoRecorder {
    let url: URL
    private let queue=DispatchQueue(label:"airpunch.session.video",qos:.userInitiated)
    private let gate=DispatchSemaphore(value:3)
    private let dropLock=NSLock()
    private var dropped=0
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var error: Error?
    private var offset=0.0,lastTime = -1.0
    private var width=0,height=0,frames=0
    init(url: URL) {self.url=url}
    private func drop() {dropLock.lock();dropped+=1;dropLock.unlock()}
    private func dropCount()->Int {dropLock.lock();defer{dropLock.unlock()};return dropped}
    func accept(_ buffer: CVPixelBuffer,at time: Double) {
        guard time.isFinite,time>=0 else{return}
        guard gate.wait(timeout:.now()) == .success else {drop();return}
        queue.async { [self] in
            defer{gate.signal()}
            append(buffer,at:time)
        }
    }
    private func append(_ buffer: CVPixelBuffer,at time: Double) {
        guard error==nil else{drop();return}
        do {
            if writer==nil {
                width=CVPixelBufferGetWidth(buffer);height=CVPixelBufferGetHeight(buffer)
                guard width>0,height>0,width%2==0,height%2==0 else{throw SessionError.invalid("Recording requires an even video resolution")}
                let w=try AVAssetWriter(outputURL:url,fileType:.mov)
                let i=AVAssetWriterInput(mediaType:.video,outputSettings:[
                    AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,
                    AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:max(1_000_000,min(8_000_000,width*height*5))]
                ])
                i.expectsMediaDataInRealTime=true
                let a=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:i,sourcePixelBufferAttributes:nil)
                guard w.canAdd(i) else{throw SessionError.invalid("Video encoder unavailable")}
                w.add(i)
                guard w.startWriting() else{throw w.error ?? SessionError.invalid("Could not start video encoder")}
                w.startSession(atSourceTime:.zero)
                writer=w;input=i;adaptor=a;offset=time
            }
            guard let writer=writer,let input=input,let adaptor=adaptor else{return}
            guard width==CVPixelBufferGetWidth(buffer),height==CVPixelBufferGetHeight(buffer) else{drop();return}
            let pts=CMTime(seconds:time-offset,preferredTimescale:60_000)
            let seconds=pts.seconds
            guard seconds>lastTime,input.isReadyForMoreMediaData else{drop();return}
            if adaptor.append(buffer,withPresentationTime:pts){lastTime=seconds;frames+=1}
            else {throw writer.error ?? SessionError.invalid("Video frame write failed")}
        } catch {self.error=error;writer?.cancelWriting()}
    }
    /// Called once, after frame submission ends. Completion runs off main.
    func finish(_ completion:@escaping(Result<SessionVideo,Error>)->Void) {
        queue.async { [self] in
            if let error=error {try? FileManager.default.removeItem(at:url);completion(.failure(error));return}
            guard let w=writer,let i=input,frames>0 else {
                writer?.cancelWriting();try? FileManager.default.removeItem(at:url)
                completion(.failure(SessionError.noVideo));return
            }
            let duration=lastTime+1.0/30
            let meta=SessionVideo(start:offset,duration:duration,width:width,height:height,frames:frames,dropped:dropCount())
            w.endSession(atSourceTime:CMTime(seconds:duration,preferredTimescale:60_000))
            i.markAsFinished()
            w.finishWriting {
                if w.status == .completed { completion(.success(meta)) }
                else {
                    try? FileManager.default.removeItem(at:self.url)
                    completion(.failure(w.error ?? SessionError.invalid("Video encoder did not finish")))
                }
            }
        }
    }
}

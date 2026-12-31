import AppKit
import MetalKit
import CoreVideo

func videoRect(in bounds: CGRect, aspect: Double) -> CGRect {
    guard bounds.width > 0,bounds.height > 0,aspect.isFinite,aspect > 0 else { return bounds }
    let w = min(bounds.width,bounds.height*aspect), h = w/aspect
    return CGRect(x: bounds.midX-w/2,y:bounds.midY-h/2,width:w,height:h)
}

final class VideoRenderer: NSObject, MTKViewDelegate {
    let view: MTKView
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var cache: CVMetalTextureCache?
    private var image: CVPixelBuffer?
    var mirrored = true
    var aspect: Double { image.map { Double(CVPixelBufferGetWidth($0))/Double(CVPixelBufferGetHeight($0)) } ?? 16.0/9.0 }
    init(device: MTLDevice) throws {
        guard let q = device.makeCommandQueue() else { throw NSError(domain:"Metal queue",code:1) }
        queue = q
        view = MTKView(frame:.zero,device:device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red:0.025,green:0.043,blue:0.055,alpha:1)
        view.isPaused = true; view.enableSetNeedsDisplay = true
        let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 position [[position]]; float2 uv; };
        vertex V vertexMain(uint i [[vertex_id]]) {
            float2 p[4]={float2(-1,1),float2(-1,-1),float2(1,1),float2(1,-1)};
            float2 u[4]={float2(0,0),float2(0,1),float2(1,0),float2(1,1)};
            V out; out.position=float4(p[i],0,1); out.uv=u[i]; return out;
        }
        fragment float4 fragmentMain(V in [[stage_in]],texture2d<float> video [[texture(0)]],
                                     constant uint &mirror [[buffer(0)]]) {
            constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
            float2 uv=in.uv; if(mirror!=0) uv.x=1-uv.x;
            return float4(video.sample(s,uv).rgb,1);
        }
        """
        let lib = try device.makeLibrary(source:shader,options:nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = lib.makeFunction(name:"vertexMain")
        descriptor.fragmentFunction = lib.makeFunction(name:"fragmentMain")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor:descriptor)
        super.init()
        guard CVMetalTextureCacheCreate(kCFAllocatorDefault,nil,device,nil,&cache) == kCVReturnSuccess else {
            throw NSError(domain:"Metal texture cache",code:2)
        }
        view.delegate = self
    }
    func setImage(_ buffer: CVPixelBuffer?) {
        image = buffer; view.needsDisplay = true
    }
    func mtkView(_ view: MTKView,drawableSizeWillChange size: CGSize) { view.needsDisplay = true }
    func draw(in view: MTKView) {
        guard let descriptor = view.currentRenderPassDescriptor,let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(),let encoder = command.makeRenderCommandEncoder(descriptor:descriptor) else { return }
        if let image = image,let cache = cache {
            var textureRef: CVMetalTexture?
            let width = CVPixelBufferGetWidth(image),height = CVPixelBufferGetHeight(image)
            let status = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault,cache,image,nil,.bgra8Unorm,width,height,0,&textureRef)
            if status == kCVReturnSuccess,let ref = textureRef,let texture = CVMetalTextureGetTexture(ref) {
                let rect = videoRect(in:CGRect(origin:.zero,size:view.drawableSize),aspect:aspect)
                encoder.setViewport(MTLViewport(originX:rect.minX,originY:rect.minY,width:rect.width,height:rect.height,znear:0,zfar:1))
                var mirror: UInt32 = mirrored ? 1 : 0
                encoder.setRenderPipelineState(pipeline); encoder.setFragmentTexture(texture,index:0)
                encoder.setFragmentBytes(&mirror,length:MemoryLayout<UInt32>.size,index:0)
                encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
                command.addCompletedHandler { _ in withExtendedLifetime(ref) {}; withExtendedLifetime(image) {} }
            }
        }
        encoder.endEncoding(); command.present(drawable); command.commit()
    }
}

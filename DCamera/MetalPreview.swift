import SwiftUI
import AVFoundation
import MetalKit
import CoreImage

struct MetalPreviewView: UIViewRepresentable {
    @ObservedObject var cam: CameraEngine

    func makeUIView(context: Context) -> ContainerView {
        let v = ContainerView()
        v.previewLayer.session = cam.session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.mtkView.delegate = context.coordinator
        return v
    }

    func updateUIView(_ uiView: ContainerView, context: Context) {
        if uiView.previewLayer.session !== cam.session { uiView.previewLayer.session = cam.session }
        let useGPU = (cam.currentMode == .cinematic || cam.currentMode == .portrait || cam.currentMode == .dual || cam.nightVideoMode || cam.currentLut != .natural)
        uiView.mtkView.isHidden = !useGPU
        uiView.mtkView.isPaused = !useGPU
    }

    func makeCoordinator() -> Coordinator { Coordinator(cam: cam) }

    class ContainerView: UIView {
        let previewLayer = AVCaptureVideoPreviewLayer()
        let mtkView = MTKView()
        override init(frame: CGRect) {
            super.init(frame: frame)
            layer.addSublayer(previewLayer)
            mtkView.device = MTLCreateSystemDefaultDevice()
            mtkView.framebufferOnly = false
            mtkView.enableSetNeedsDisplay = false
            mtkView.preferredFramesPerSecond = 60
            mtkView.isHidden = true
            mtkView.isPaused = true
            addSubview(mtkView)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() {
            super.layoutSubviews()
            previewLayer.frame = bounds
            mtkView.frame = bounds
        }
    }

    class Coordinator: NSObject, MTKViewDelegate {
        let cam: CameraEngine
        let cmdQueue: MTLCommandQueue?
        let ciCtx: CIContext
        init(cam: CameraEngine) {
            self.cam = cam
            let dev = MTLCreateSystemDefaultDevice()
            self.cmdQueue = dev?.makeCommandQueue()
            self.ciCtx = dev != nil ? CIContext(mtlDevice: dev!, options: [.cacheIntermediates: false]) : CIContext()
        }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard let img = cam.latestGPUCI, let drawable = view.currentDrawable, let cmdBuf = cmdQueue?.makeCommandBuffer() else { return }
            let dSize = view.drawableSize
            let scale = max(dSize.width / img.extent.width, dSize.height / img.extent.height)
            let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let centered = scaled.transformed(by: CGAffineTransform(translationX: (dSize.width - scaled.extent.width) / 2.0, y: (dSize.height - scaled.extent.height) / 2.0))
            ciCtx.render(centered, to: drawable.texture, commandBuffer: cmdBuf, bounds: CGRect(origin: .zero, size: dSize), colorSpace: CGColorSpaceCreateDeviceRGB())
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

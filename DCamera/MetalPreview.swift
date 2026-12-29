import SwiftUI
import MetalKit
import CoreImage

struct MetalPreviewView: UIViewRepresentable {
    @ObservedObject var cam: CameraEngine

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView()
        v.device = MTLCreateSystemDefaultDevice()
        v.framebufferOnly = false
        v.isPaused = false
        v.enableSetNeedsDisplay = false
        v.preferredFramesPerSecond = 60
        v.contentMode = .scaleAspectFill
        v.delegate = context.coordinator
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(cam: cam) }

    class Coordinator: NSObject, MTKViewDelegate {
        let cam: CameraEngine
        let cmdQueue: MTLCommandQueue?
        let ciCtx: CIContext

        init(cam: CameraEngine) {
            self.cam = cam
            let dev = MTLCreateSystemDefaultDevice()
            self.cmdQueue = dev?.makeCommandQueue()
            self.ciCtx = dev != nil ? CIContext(mtlDevice: dev!) : CIContext()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let img = cam.latestDisplayCI,
                  let drawable = view.currentDrawable,
                  let cmdBuf = cmdQueue?.makeCommandBuffer() else { return }
            let dSize = view.drawableSize
            let scaleX = dSize.width / img.extent.width
            let scaleY = dSize.height / img.extent.height
            let scale = max(scaleX, scaleY)
            let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let dx = (dSize.width - scaled.extent.width) / 2.0
            let dy = (dSize.height - scaled.extent.height) / 2.0
            let centered = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
            ciCtx.render(centered, to: drawable.texture, commandBuffer: cmdBuf, bounds: CGRect(origin: .zero, size: dSize), colorSpace: CGColorSpaceCreateDeviceRGB())
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}

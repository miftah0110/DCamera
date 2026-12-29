import SwiftUI
import AVFoundation

struct MetalPreviewView: UIViewRepresentable {
    @ObservedObject var cam: CameraEngine

    func makeUIView(context: Context) -> PreviewHolder {
        let v = PreviewHolder()
        v.previewLayer.session = cam.session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewHolder, context: Context) {
        if uiView.previewLayer.session !== cam.session {
            uiView.previewLayer.session = cam.session
        }
    }

    class PreviewHolder: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

import SwiftUI
struct ContentView: View {
    @StateObject private var cam = CameraEngine()
    @State private var focusPt: CGPoint? = nil
    @State private var showLut = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let img = cam.previewImage { Image(uiImage: img).resizable().scaledToFill().ignoresSafeArea().onTapGesture { loc in focusPt = loc; cam.focusAt(CGPoint(x: loc.x / UIScreen.main.bounds.width, y: loc.y / UIScreen.main.bounds.height)) } }
            if let pt = focusPt { HStack(spacing: 6) { Rectangle().stroke(Color.yellow, lineWidth: 1.5).frame(width: 70, height: 70); Image(systemName: "sun.max.fill").foregroundColor(.yellow) }.position(pt).onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { focusPt = nil } } }
            VStack {
                HStack {
                    Button(cam.waHdMode ? "WA HD .MP4" : "MASTER") { cam.waHdMode.toggle() }.font(.caption2.bold()).padding(.horizontal, 10).padding(.vertical, 5).background(cam.waHdMode ? Color.green : Color.yellow).foregroundColor(.black).cornerRadius(8)
                    Button("1080p • \(cam.targetFPS)") { cam.setFPS(cam.targetFPS == 60 ? 24 : 60) }.font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5).background(.ultraThinMaterial).cornerRadius(8)
                    Spacer()
                    Button { showLut.toggle() } label: { Image(systemName: "camera.filters").foregroundColor(showLut ? .yellow : .white).padding(8).background(.ultraThinMaterial).clipShape(Circle()) }
                }.padding(.horizontal, 16).padding(.top, 8)
                if cam.isRecording { Text(String(format: "%02d:%02d", cam.recordSeconds/60, cam.recordSeconds%60)).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 4).background(Color.red).cornerRadius(6) }
                if !cam.statusToast.isEmpty { Text(cam.statusToast).font(.caption.bold()).padding(.horizontal, 12).padding(.vertical, 5).background(Color.black.opacity(0.8)).foregroundColor(.yellow).cornerRadius(14) }
                Spacer()
                if showLut { ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(LutPreset.allCases, id: \.self) { l in Button(l.rawValue) { cam.currentLut = l }.font(.caption2.bold()).padding(.horizontal, 10).padding(.vertical, 5).background(cam.currentLut == l ? Color.yellow : Color.black.opacity(0.6)).foregroundColor(cam.currentLut == l ? .black : .white).cornerRadius(12) } }.padding(.horizontal) } }
                if cam.currentMode == .cinematic { HStack { Text("f/\(String(format: "%.1f", cam.apertureBlur))").font(.caption.bold()).foregroundColor(.yellow); Slider(value: $cam.apertureBlur, in: 1.4...8.0).tint(.yellow) }.padding(.horizontal, 20).padding(.vertical, 4).background(.ultraThinMaterial).cornerRadius(12).padding(.horizontal) }
                if cam.currentMode == .pro {
                    VStack(spacing: 4) {
                        HStack { Text("ISO \(Int(cam.isoValue))").font(.caption2); Slider(value: $cam.isoValue, in: 32...1600, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow) }
                        HStack { Text("1/\(Int(cam.shutterDenominator))s").font(.caption2); Slider(value: $cam.shutterDenominator, in: 24...250, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow) }
                    }.padding(8).background(.ultraThinMaterial).cornerRadius(12).padding(.horizontal)
                }
                HStack { Image(systemName: "sun.min").foregroundColor(.yellow); Slider(value: Binding(get: { cam.exposureBias }, set: { cam.setExposure($0) }), in: -2...2).tint(.yellow) }.padding(.horizontal, 28)
                HStack(spacing: 12) { ForEach([0.5, 1.0, 2.0, 3.0], id: \.self) { z in Button(z == 0.5 ? "0.5" : "\(Int(z))x") { cam.setZoom(z) }.font(.caption.bold()).frame(width: 34, height: 34).background(abs(cam.zoomFactor - z) < 0.1 ? Color.yellow : Color.black.opacity(0.6)).foregroundColor(abs(cam.zoomFactor - z) < 0.1 ? .black : .white).clipShape(Circle()) } }
                HStack(spacing: 18) { ForEach(CamMode.allCases, id: \.self) { m in Button(m.rawValue) { cam.currentMode = m }.font(.caption.bold()).foregroundColor(cam.currentMode == m ? .yellow : .white.opacity(0.7)) } }.padding(.vertical, 6)
                Button { cam.currentMode == .foto ? cam.capturePhoto() : cam.toggleRecord() } label: {
                    ZStack { Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72); if cam.currentMode == .foto { Circle().fill(.white).frame(width: 60, height: 60) } else { RoundedRectangle(cornerRadius: cam.isRecording ? 8 : 30).fill(.red).frame(width: cam.isRecording ? 30 : 60, height: cam.isRecording ? 30 : 60) } }
                }.padding(.bottom, 16)
            }
        }
    }
}

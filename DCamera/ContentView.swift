import SwiftUI

struct ContentView: View {
    @StateObject private var cam = CameraEngine()
    @State private var focusPt: CGPoint? = nil
    @State private var showTools = false
    @State private var showGrid = true
    @State private var hdrOn = true
    @State private var ratioIdx = 0
    @State private var wheelExpanded = false
    @State private var dragStartZoom: CGFloat = 1.0
    @State private var padOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            cameraPreviewLayer
            overlayLayer
            VStack(spacing: 0) {
                topReferenceBar
                if !cam.statusToast.isEmpty {
                    Text(cam.statusToast)
                        .font(.caption.bold())
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(Color.black.opacity(0.75))
                        .foregroundColor(.yellow)
                        .cornerRadius(14)
                        .padding(.top, 6)
                }
                Spacer()
                if showTools { toolsDrawerView }
                if cam.currentMode == .cinematic && !showTools {
                    HStack {
                        Text(String(format: "f/%.1f", cam.apertureBlur)).font(.caption.bold()).foregroundColor(.yellow)
                        Slider(value: $cam.apertureBlur, in: 1.4...8.0).tint(.yellow)
                    }.padding(.horizontal, 18).padding(.vertical, 6).background(Color.black.opacity(0.65)).cornerRadius(16).padding(.horizontal, 20).padding(.bottom, 6)
                }
                if cam.currentMode == .pro { proSlidersView }
                zoomArcControl
                if !wheelExpanded {
                    shutterAndToolsRow
                    bottomModeCapsuleRow
                }
            }
        }
    }

    private var cameraPreviewLayer: some View {
        ZStack {
            MetalPreviewView(cam: cam)
            if let aiImg = cam.aiPreviewImage {
                Image(uiImage: aiImg).resizable().scaledToFill().allowsHitTesting(false)
            }
        }
        .compositingGroup()
        .ignoresSafeArea()
        .zIndex(1)
        .contentShape(Rectangle())
        .onTapGesture { loc in
            let h = UIScreen.main.bounds.height
            guard loc.y > 100 && loc.y < (h - 210) else { return }
            focusPt = loc
            let w = UIScreen.main.bounds.width
            cam.focusAt(CGPoint(x: loc.x / w, y: loc.y / h))
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { focusPt = nil }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 35)
                .onEnded { g in
                    guard !wheelExpanded, abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
                    let all = CamMode.allCases
                    if let idx = all.firstIndex(of: cam.currentMode) {
                        let nextIdx = g.translation.width < 0 ? min(all.count - 1, idx + 1) : max(0, idx - 1)
                        switchMode(all[nextIdx])
                    }
                }
        )
    }

    private func switchMode(_ m: CamMode) {
        let wasDual = (cam.currentMode == .dual)
        cam.currentMode = m
        showTools = false
        if (m == .dual) != wasDual { cam.configureSession() }
    }

    private var overlayLayer: some View {
        ZStack {
            if showGrid {
                VStack { Spacer(); Rectangle().fill(Color.white.opacity(0.28)).frame(height: 0.7); Spacer(); Rectangle().fill(Color.white.opacity(0.28)).frame(height: 0.7); Spacer() }
                HStack { Spacer(); Rectangle().fill(Color.white.opacity(0.28)).frame(width: 0.7); Spacer(); Rectangle().fill(Color.white.opacity(0.28)).frame(width: 0.7); Spacer() }
            }
            if ratioIdx == 2 || cam.currentMode == .cinematic {
                VStack {
                    Rectangle().fill(Color.black).frame(height: 64)
                    Spacer()
                    Rectangle().fill(Color.black).frame(height: 64)
                }.ignoresSafeArea().allowsHitTesting(false)
            }
            if let pt = focusPt {
                HStack(spacing: 6) {
                    Rectangle().stroke(Color.yellow, lineWidth: 1.3).frame(width: 72, height: 72)
                    Image(systemName: "sun.max.fill").font(.system(size: 15)).foregroundColor(.yellow)
                }.position(pt)
            }
        }.allowsHitTesting(false)
    }

    private var topReferenceBar: some View {
        HStack(spacing: 12) {
            Button { cam.toggleFlash() } label: {
                Image(systemName: cam.flashOn ? "bolt.fill" : "bolt.slash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(cam.flashOn ? .yellow : .white)
            }
            if cam.currentMode == .foto || cam.currentMode == .portrait {
                Button { cam.livePhotoOn.toggle() } label: {
                    Image(systemName: cam.livePhotoOn ? "livephoto" : "livephoto.slash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(cam.livePhotoOn ? .yellow : .white)
                }
            }
            Button { cam.toggleNightVideo() } label: {
                Image(systemName: cam.nightVideoMode ? "moon.fill" : "moon.stars")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(cam.nightVideoMode ? .yellow : .white)
                    .frame(width: 34, height: 34)
                    .background(cam.nightVideoMode ? Color.yellow.opacity(0.22) : Color.clear)
                    .clipShape(Circle())
            }
            Button { withAnimation { showTools.toggle() } } label: {
                VStack(spacing: 0) {
                    Text(String(format: "%.1f", cam.exposureBias)).font(.system(size: 10, weight: .bold))
                    Text("EV").font(.system(size: 7, weight: .bold))
                }.foregroundColor(abs(cam.exposureBias) > 0.05 ? .yellow : .white)
            }
            Button { hdrOn.toggle(); cam.aiProPlusOn = hdrOn } label: {
                Text("HDR")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundColor(hdrOn ? .yellow : .white.opacity(0.6))
            }
            Spacer()
            if cam.isRecording {
                Text(String(format: "%02d:%02d", cam.recordSeconds / 60, cam.recordSeconds % 60))
                    .font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.red).foregroundColor(.white).cornerRadius(8)
            }
            Button {
                cam.resMode = (cam.resMode + 1) % 3
            } label: {
                Text(["HD", "2K", "4K"][cam.resMode])
                    .font(.system(size: 11, weight: .heavy))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.white.opacity(0.16))
                    .foregroundColor(cam.resMode > 0 ? .yellow : .white)
                    .cornerRadius(8)
            }
            Button {
                let nextFps = cam.targetFPS == 60 ? 24 : (cam.targetFPS == 24 ? 30 : 60)
                cam.setFPS(nextFps)
            } label: {
                Text("\(cam.targetFPS)")
                    .font(.system(size: 11, weight: .heavy))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.white.opacity(0.16))
                    .foregroundColor(.yellow)
                    .cornerRadius(8)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background(Color.black.opacity(0.35))
        .contentShape(Rectangle())
        .zIndex(20)
    }
    private var zoomArcControl: some View {
        let mm = Int(round(cam.zoomFactor * 26.0))
        return ZStack {
            if wheelExpanded {
                ZStack {
                    ForEach(0..<31, id: \.self) { i in
                        let zVal = 0.5 + Double(i) * 0.1
                        let angle = (zVal - Double(cam.zoomFactor)) * 22.0
                        if abs(angle) <= 46 {
                            Rectangle()
                                .fill(i % 5 == 0 ? Color.white.opacity(0.95) : Color.white.opacity(0.38))
                                .frame(width: i % 5 == 0 ? 1.8 : 1.0, height: i % 5 == 0 ? 15 : 8)
                                .offset(y: -175)
                                .rotationEffect(.degrees(angle))
                                .offset(y: 165)
                        }
                    }
                    VStack(spacing: 1) {
                        Rectangle().fill(Color.yellow).frame(width: 2.2, height: 16)
                        Text(String(format: "%.1fx", cam.zoomFactor).replacingOccurrences(of: ".", with: ","))
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundColor(.yellow)
                        Text("\(mm)MM")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.7))
                    }.offset(y: 14)
                }
                .frame(height: 115)
            } else {
                HStack(spacing: 14) {
                    ForEach([CGFloat(0.5), CGFloat(1.0), CGFloat(2.0), CGFloat(3.5)], id: \.self) { z in
                        let active = abs(cam.zoomFactor - z) < 0.18
                        let txt = active
                            ? (String(format: "%.1fx", cam.zoomFactor).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",0x", with: "x"))
                            : (z == 0.5 ? "0,5" : (z == 3.5 ? "3,5" : "\(Int(z))"))
                        Button {
                            dragStartZoom = z
                            cam.setZoom(z, smooth: true)
                        } label: {
                            Text(txt)
                                .font(.system(size: active ? 12 : 11, weight: .heavy))
                                .foregroundColor(active ? .yellow : .white)
                                .frame(width: 34, height: 34)
                                .background(active ? Color.black.opacity(0.55) : Color.black.opacity(0.3))
                                .clipShape(Circle())
                        }
                    }
                }
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.15) {
            dragStartZoom = cam.zoomFactor
            withAnimation(.easeOut(duration: 0.15)) { wheelExpanded = true }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 2)
                .onChanged { g in
                    if !wheelExpanded { withAnimation(.easeOut(duration: 0.15)) { wheelExpanded = true } }
                    if abs(g.translation.width) > 2 {
                        cam.setZoom(dragStartZoom - (g.translation.width / 110.0), smooth: false)
                    }
                }
                .onEnded { _ in
                    dragStartZoom = cam.zoomFactor
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { withAnimation(.easeOut(duration: 0.2)) { wheelExpanded = false } }
                }
        )
    }
    private var shutterAndToolsRow: some View {
        HStack {
            Button {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            } label: {
                Group {
                    if let th = cam.lastThumb {
                        Image(uiImage: th).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo.fill").font(.system(size: 16)).foregroundColor(.white.opacity(0.8))
                    }
                }
                .frame(width: 46, height: 46).background(Color.white.opacity(0.16)).clipShape(Circle())
            }
            Spacer()
            Button {
                if cam.currentMode == .foto || cam.currentMode == .portrait { cam.capturePhoto() }
                else { cam.toggleRecord() }
            } label: {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 3.5).frame(width: 72, height: 72)
                    if cam.currentMode == .foto || cam.currentMode == .portrait {
                        Circle().fill(Color.white).frame(width: 60, height: 60)
                    } else {
                        RoundedRectangle(cornerRadius: cam.isRecording ? 8 : 30)
                            .fill(Color.red)
                            .frame(width: cam.isRecording ? 28 : 60, height: cam.isRecording ? 28 : 60)
                    }
                }
            }
            Spacer()
            if cam.isRecording {
                Button { cam.togglePause() } label: {
                    Image(systemName: cam.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 16, weight: .bold)).foregroundColor(.yellow)
                        .frame(width: 46, height: 46).background(Color.white.opacity(0.18)).clipShape(Circle())
                }
            } else {
                Button { withAnimation { showTools.toggle() } } label: {
                    Image(systemName: "circle.grid.3x3.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(showTools ? Color.yellow : Color.yellow.opacity(0.65), lineWidth: 1.5))
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 12)
    }

    private var bottomModeCapsuleRow: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(CamMode.allCases, id: \.self) { m in
                        let label = (m == .portrait) ? "POTRET" : m.rawValue
                        Button { switchMode(m) } label: {
                            Text(label)
                                .font(.system(size: 11, weight: .heavy))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(cam.currentMode == m ? Color.white.opacity(0.16) : Color.clear)
                                .foregroundColor(cam.currentMode == m ? .yellow : .white.opacity(0.85))
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
            }
            .background(Color.white.opacity(0.12))
            .clipShape(Capsule())

            Button { cam.flipCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
    private var toolsDrawerView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                Button(showGrid ? "Grid ON" : "Grid") { showGrid.toggle() }
                    .font(.caption.bold()).foregroundColor(showGrid ? .yellow : .white)
                Button(["16:9", "4:3", "2.39:1"][ratioIdx]) { ratioIdx = (ratioIdx + 1) % 3 }
                    .font(.caption.bold()).foregroundColor(ratioIdx == 2 ? .yellow : .white)
                Text(String(format: "f/%.1f", cam.apertureBlur)).font(.caption.bold()).foregroundColor(.yellow)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LutPreset.allCases, id: \.self) { l in
                        Button(l.rawValue) { cam.currentLut = l }
                            .font(.caption2.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(cam.currentLut == l ? Color.yellow : Color.white.opacity(0.14))
                            .foregroundColor(cam.currentLut == l ? .black : .white).cornerRadius(12)
                    }
                }
            }
            HStack {
                Text("EV").font(.caption2).foregroundColor(.yellow)
                Slider(value: Binding(get: { cam.exposureBias }, set: { cam.setExposure($0) }), in: -2...2).tint(.yellow)
            }
        }.padding(12).background(Color.black.opacity(0.8)).cornerRadius(18).padding(.horizontal, 16).padding(.bottom, 8)
    }

    private var proSlidersView: some View {
        VStack(spacing: 4) {
            HStack { Text("ISO \(Int(cam.isoValue))").font(.caption2); Slider(value: $cam.isoValue, in: 32...1600, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow) }
            HStack { Text("1/\(Int(cam.shutterDenominator))s").font(.caption2); Slider(value: $cam.shutterDenominator, in: 24...250, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow) }
            HStack {
                Text("\(Int(cam.wbKelvin))K").font(.caption2); Slider(value: $cam.wbKelvin, in: 2500...8500, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow)
                Button(cam.focusPeakingOn ? "PEAK ON" : "PEAK") { cam.focusPeakingOn.toggle() }.font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 3).background(cam.focusPeakingOn ? Color.green : Color.white.opacity(0.15)).cornerRadius(6)
                Button(cam.zebraOn ? "ZEBRA ON" : "ZEBRA") { cam.zebraOn.toggle() }.font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 3).background(cam.zebraOn ? Color.red : Color.white.opacity(0.15)).cornerRadius(6)
            }
        }.padding(10).background(Color.black.opacity(0.8)).cornerRadius(14).padding(.horizontal, 16).padding(.bottom, 6)
    }
}

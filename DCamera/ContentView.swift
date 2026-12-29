import SwiftUI

struct ContentView: View {
    @StateObject private var cam = CameraEngine()
    @State private var focusPt: CGPoint? = nil
    @State private var showDrawer = false
    @State private var showGrid = false
    @State private var ratioIdx = 0
    @State private var timerSec = 0
    @State private var countdown = 0
    @State private var wheelExpanded = false
    @State private var dragStartZoom: CGFloat = 1.0
    @State private var padOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            previewLayer
            overlayLayer
            VStack(spacing: 8) {
                topBarView
                if !cam.statusToast.isEmpty {
                    Text(cam.statusToast)
                        .font(.caption.bold())
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(Color.black.opacity(0.8))
                        .foregroundColor(.yellow)
                        .cornerRadius(14)
                }
                Spacer()
                if showDrawer { drawerView }
                if cam.currentMode == .cinematic && !showDrawer {
                    HStack {
                        Text(String(format: "f/%.1f", cam.apertureBlur)).font(.caption.bold()).foregroundColor(.yellow)
                        Slider(value: $cam.apertureBlur, in: 1.4...8.0).tint(.yellow)
                    }.padding(.horizontal, 16).padding(.vertical, 6).background(.ultraThinMaterial).cornerRadius(16).padding(.horizontal, 16)
                }
                if cam.currentMode == .pro { proSlidersView }
                zoomWheelView
                modeWheelView
                bottomBarView
            }
        }
    }

    private var previewLayer: some View {
        Group {
            ZStack {
                MetalPreviewView(cam: cam)
                if let aiImg = cam.aiPreviewImage {
                    Image(uiImage: aiImg).resizable().scaledToFill().allowsHitTesting(false)
                }
            }
            .compositingGroup()
                    .ignoresSafeArea()
                    .gesture(
                        MagnificationGesture()
                            .onChanged { val in
                                wheelExpanded = true
                                cam.setZoom(dragStartZoom * val)
                            }
                            .onEnded { _ in
                                dragStartZoom = cam.zoomFactor
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { wheelExpanded = false }
                            }
                    )
                    .onTapGesture { loc in
                        let h = UIScreen.main.bounds.height
                        guard loc.y > 110 && loc.y < (h - 210) else { return }
                        focusPt = loc
                        let w = UIScreen.main.bounds.width
                        cam.focusAt(CGPoint(x: loc.x / w, y: loc.y / h))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { focusPt = nil }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 35)
                            .onEnded { g in
                                guard abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
                                let all = CamMode.allCases
                                if let idx = all.firstIndex(of: cam.currentMode) {
                                    let nextIdx = g.translation.width < 0 ? min(all.count - 1, idx + 1) : max(0, idx - 1)
                                    let m = all[nextIdx]
                                    let wasDual = (cam.currentMode == .dual)
                                    cam.currentMode = m
                                    showDrawer = false
                                    if (m == .dual) != wasDual { cam.configureSession() }
                                }
                            }
                    )
            }
        }
    }

    private var overlayLayer: some View {
        ZStack {
            Rectangle().fill(abs(cam.rollAngle) < 1.5 ? Color.yellow : Color.white.opacity(0.45)).frame(width: 90, height: 1.5).rotationEffect(.degrees(-cam.rollAngle))
            if let fb = cam.trackedFaceBox { GeometryReader { geo in RoundedRectangle(cornerRadius: 8).stroke(Color.yellow.opacity(0.85), lineWidth: 1.5).frame(width: fb.width * geo.size.width, height: fb.height * geo.size.height).position(x: fb.midX * geo.size.width, y: (1 - fb.midY) * geo.size.height) }.allowsHitTesting(false) }
            if showGrid {
                VStack { Spacer(); Divider().background(Color.white.opacity(0.3)); Spacer(); Divider().background(Color.white.opacity(0.3)); Spacer() }
                HStack { Spacer(); Divider().background(Color.white.opacity(0.3)); Spacer(); Divider().background(Color.white.opacity(0.3)); Spacer() }
            }
            if ratioIdx == 2 || cam.currentMode == .cinematic {
                VStack {
                    Rectangle().fill(Color.black).frame(height: 68)
                    Spacer()
                    Rectangle().fill(Color.black).frame(height: 68)
                }.ignoresSafeArea().allowsHitTesting(false)
            }
            if let pt = focusPt {
                HStack(spacing: 6) {
                    Rectangle().stroke(Color.yellow, lineWidth: 1.5).frame(width: 72, height: 72)
                    Image(systemName: "sun.max.fill").foregroundColor(.yellow)
                }.position(pt)
            }
            if countdown > 0 {
                Text("\(countdown)")
                    .font(.system(size: 68, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(radius: 10)
            }
        }
    }

    private var topBarView: some View {
        HStack(spacing: 8) {
            Button { cam.toggleFlash() } label: {
                Image(systemName: cam.flashOn ? "bolt.fill" : "bolt.slash.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(cam.flashOn ? .black : .white)
                    .frame(width: 32, height: 32)
                    .background(cam.flashOn ? Color.yellow : Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            Button { cam.aiProPlusOn.toggle() } label: {
                        Text("AI+")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundColor(cam.aiProPlusOn ? .black : .white)
                            .frame(width: 32, height: 32)
                            .background(cam.aiProPlusOn ? Color.yellow : Color.white.opacity(0.14))
                            .clipShape(Circle())
                    }
                    Button { cam.toggleNightVideo() } label: {
                Image(systemName: cam.nightVideoMode ? "moon.fill" : "moon")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(cam.nightVideoMode ? .black : .white)
                    .frame(width: 32, height: 32)
                    .background(cam.nightVideoMode ? Color.yellow : Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            if cam.currentMode == .foto || cam.currentMode == .portrait {
                Button { cam.livePhotoOn.toggle() } label: {
                    Image(systemName: cam.livePhotoOn ? "livephoto" : "livephoto.slash")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(cam.livePhotoOn ? .black : .white)
                        .frame(width: 32, height: 32)
                        .background(cam.livePhotoOn ? Color.yellow : Color.white.opacity(0.14))
                        .clipShape(Circle())
                }
            }
            Spacer()
            if cam.isRecording {
                Text(String(format: "%02d:%02d", cam.recordSeconds / 60, cam.recordSeconds % 60))
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.red).cornerRadius(10)
            }
            Spacer()
            Button(cam.is4K ? "4K" : "HD") { cam.is4K.toggle() }
                .font(.caption.bold()).padding(.horizontal, 9).padding(.vertical, 5)
                .background(.ultraThinMaterial).cornerRadius(12)
            Button("\(cam.targetFPS)") { cam.setFPS(cam.targetFPS == 60 ? 30 : 60) }
                .font(.caption.bold()).padding(.horizontal, 9).padding(.vertical, 5)
                .background(.ultraThinMaterial).cornerRadius(12)
            Button { withAnimation { showDrawer.toggle() } } label: {
                Image(systemName: showDrawer ? "chevron.down" : "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial).clipShape(Circle())
            }
        }.padding(.horizontal, 14).padding(.top, 6)
    }
    private var drawerView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                Button { showGrid.toggle() } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "grid").frame(width: 34, height: 34)
                            .background(showGrid ? Color.yellow : Color.white.opacity(0.12))
                            .foregroundColor(showGrid ? .black : .white).clipShape(Circle())
                        Text("Grid").font(.caption2)
                    }
                }
                Button { ratioIdx = (ratioIdx + 1) % 3 } label: {
                    VStack(spacing: 3) {
                        Text(["16:9", "4:3", "2.39:1"][ratioIdx]).font(.caption2.bold())
                            .frame(width: 44, height: 34)
                            .background(ratioIdx == 2 ? Color.yellow : Color.white.opacity(0.12))
                            .foregroundColor(ratioIdx == 2 ? .black : .white).cornerRadius(17)
                        Text("Rasio").font(.caption2)
                    }
                }
                Button { timerSec = timerSec == 0 ? 3 : (timerSec == 3 ? 10 : 0) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "timer").frame(width: 34, height: 34)
                            .background(timerSec > 0 ? Color.yellow : Color.white.opacity(0.12))
                            .foregroundColor(timerSec > 0 ? .black : .white).clipShape(Circle())
                        Text(timerSec == 0 ? "Off" : "\(timerSec)d").font(.caption2)
                    }
                }
                VStack(spacing: 3) {
                    Text(String(format: "f/%.1f", cam.apertureBlur)).font(.caption2.bold())
                        .frame(width: 44, height: 34).background(Color.yellow)
                        .foregroundColor(.black).cornerRadius(17)
                    Text("Bokeh").font(.caption2)
                }
            }
            HStack(spacing: 10) {
                colorPadView
                VStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(LutPreset.allCases, id: \.self) { l in
                                Button(l.rawValue) { cam.currentLut = l }
                                    .font(.caption2.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(cam.currentLut == l ? Color.yellow : Color.white.opacity(0.12))
                                    .foregroundColor(cam.currentLut == l ? .black : .white).cornerRadius(12)
                            }
                        }
                    }
                    HStack {
                        Text("EV").font(.caption2).foregroundColor(.yellow)
                        Slider(value: Binding(get: { cam.exposureBias }, set: { cam.setExposure($0) }), in: -2...2).tint(.yellow)
                    }
                    HStack {
                        Text("f/").font(.caption2).foregroundColor(.yellow)
                        Slider(value: $cam.apertureBlur, in: 1.4...8.0).tint(.yellow)
                    }
                }
            }
        }.padding(10).background(.ultraThinMaterial).cornerRadius(18).padding(.horizontal, 12)
    }

    private var colorPadView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [.orange.opacity(0.45), .blue.opacity(0.4)], startPoint: .topTrailing, endPoint: .bottomLeading))
                .frame(width: 72, height: 72)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.25), lineWidth: 1))
            Circle().fill(Color.yellow).frame(width: 14, height: 14)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                .offset(padOffset)
        }
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { g in
                let x = max(CGFloat(-28), min(CGFloat(28), g.translation.width))
                let y = max(CGFloat(-28), min(CGFloat(28), g.translation.height))
                padOffset = CGSize(width: x, height: y)
                cam.padWarm = Float((x + 28) / 56)
                cam.padContrast = Float(1.22 - ((y + 28) / 56) * 0.42)
            }
        )
    }

    private var proSlidersView: some View {
        VStack(spacing: 4) {
            HStack {
                Text("ISO \(Int(cam.isoValue))").font(.caption2)
                Slider(value: $cam.isoValue, in: 32...1600, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow)
            }
            HStack {
                Text("1/\(Int(cam.shutterDenominator))s").font(.caption2)
                Slider(value: $cam.shutterDenominator, in: 24...250, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow)
            }
            HStack {
                Text("\(Int(cam.wbKelvin))K").font(.caption2)
                Slider(value: $cam.wbKelvin, in: 2500...8500, onEditingChanged: { _ in cam.applyPro() }).tint(.yellow)
                Button(cam.focusPeakingOn ? "PEAK ON" : "PEAK") { cam.focusPeakingOn.toggle() }.font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 3).background(cam.focusPeakingOn ? Color.green : Color.white.opacity(0.15)).cornerRadius(8)
                Button(cam.zebraOn ? "ZEBRA ON" : "ZEBRA") { cam.zebraOn.toggle() }.font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 3).background(cam.zebraOn ? Color.red : Color.white.opacity(0.15)).cornerRadius(8)
            }
        }.padding(8).background(.ultraThinMaterial).cornerRadius(14).padding(.horizontal, 14)
    }
    private var zoomWheelView: some View {
        ZStack {
            if wheelExpanded {
                expandedDialView
            } else {
                compactZoomPills
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !wheelExpanded {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { wheelExpanded = true }
                    }
                    if abs(g.translation.width) > 3 {
                        cam.setZoom(dragStartZoom - (g.translation.width / 95.0), smooth: false)
                    }
                }
                .onEnded { g in
                    if abs(g.translation.width) <= 3 {
                        // Ketukan singkat pada pil angka langsung zoom halus
                        dragStartZoom = cam.zoomFactor
                    } else {
                        dragStartZoom = cam.zoomFactor
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        withAnimation(.easeOut(duration: 0.2)) { wheelExpanded = false }
                    }
                }
        )
    }

    private var expandedDialView: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 1.5))
                .frame(width: 340, height: 340)
                .offset(y: 132)
            ForEach(0..<31, id: \.self) { i in
                let zVal = 0.5 + Double(i) * 0.1
                let angle = (zVal - Double(cam.zoomFactor)) * 26.0
                Rectangle()
                    .fill(i % 5 == 0 ? Color.white : Color.white.opacity(0.4))
                    .frame(width: i % 5 == 0 ? 2 : 1, height: i % 5 == 0 ? 15 : 9)
                    .offset(y: -158)
                    .rotationEffect(.degrees(angle))
                    .offset(y: 132)
            }
            VStack(spacing: 2) {
                Rectangle().fill(Color.yellow).frame(width: 2.5, height: 16)
                Text(String(format: "%.1fx", cam.zoomFactor))
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundColor(.yellow)
            }.offset(y: -14)
        }.frame(height: 82).clipped()
    }

    private var compactZoomPills: some View {
        let stops: [CGFloat] = [0.5, 1.0, 2.0, 3.5]
        return HStack(spacing: 10) {
            ForEach(stops, id: \.self) { z in
                let label = z == 0.5 ? "0.5" : (z == 3.5 ? "3.5" : "\(Int(z))x")
                let active = abs(cam.zoomFactor - z) < 0.15
                Button(label) {
                    dragStartZoom = z
                    cam.setZoom(z)
                }
                .font(.caption.bold())
                .frame(width: 35, height: 35)
                .background(active ? Color.white.opacity(0.24) : Color.white.opacity(0.08))
                .foregroundColor(active ? .yellow : .white)
                .clipShape(Circle())
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.ultraThinMaterial).cornerRadius(22)
    }
    private var modeWheelView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CamMode.allCases, id: \.self) { m in
                    Button {
                        let wasDual = (cam.currentMode == .dual)
                        cam.currentMode = m
                        showDrawer = false
                        if (m == .dual) != wasDual { cam.configureSession() }
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 12, weight: .heavy))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(cam.currentMode == m ? Color.white.opacity(0.16) : Color.clear)
                            .foregroundColor(cam.currentMode == m ? .yellow : .white.opacity(0.75))
                            .cornerRadius(14)
                    }
                }
            }.padding(.horizontal, 12)
        }
    }

    private var bottomBarView: some View {
        HStack {
            Button {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            } label: {
                Group {
                    if let th = cam.lastThumb {
                        Image(uiImage: th).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo.on.rectangle").foregroundColor(.white.opacity(0.85))
                    }
                }
                .frame(width: 48, height: 48).background(Color.white.opacity(0.18)).cornerRadius(12).clipped()
            }
            Spacer()
            Button { triggerCapture() } label: {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 3.5).frame(width: 72, height: 72)
                    if cam.currentMode == .foto || cam.currentMode == .portrait {
                        Circle().fill(Color.white).frame(width: 58, height: 58)
                    } else {
                        RoundedRectangle(cornerRadius: cam.isRecording ? 8 : 29)
                            .fill(Color.red)
                            .frame(width: cam.isRecording ? 28 : 58, height: cam.isRecording ? 28 : 58)
                    }
                }
            }
            Spacer()
            if cam.isRecording { Button { cam.togglePause() } label: { Image(systemName: cam.isPaused ? "play.fill" : "pause.fill").font(.system(size: 16, weight: .bold)).foregroundColor(.yellow).frame(width: 44, height: 44).background(.ultraThinMaterial).clipShape(Circle()) } }
            Button { cam.flipCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 18)).foregroundColor(.white)
                    .frame(width: 44, height: 44).background(.ultraThinMaterial).clipShape(Circle())
            }
        }.padding(.horizontal, 24).padding(.bottom, 14)
    }

    private func triggerCapture() {
        if timerSec > 0 && !cam.isRecording {
            countdown = timerSec
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
                countdown -= 1
                if countdown <= 0 { t.invalidate(); runCapture() }
            }
        } else {
            runCapture()
        }
    }

    private func runCapture() {
        if cam.currentMode == .foto || cam.currentMode == .portrait { cam.capturePhoto() }
        else { cam.toggleRecord() }
    }
}

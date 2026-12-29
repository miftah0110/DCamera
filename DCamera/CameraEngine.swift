import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import CoreMotion
import Photos
import UIKit

enum CamMode: String, CaseIterable { case video = "VIDEO", foto = "FOTO", portrait = "PORTRAIT", cinematic = "CINEMATIC", dual = "DUAL", pro = "PRO" }
enum LutPreset: String, CaseIterable { case natural = "Standard", aiSplash = "AI Color Splash", halation = "Cinema Halation", tealOrange = "Teal & Orange", kodak = "Kodak Gold", moody = "Moody Dark", vibrant = "Vibrant", flatLog = "Apple Log" }

class CameraEngine: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    @Published var currentMode: CamMode = .foto; @Published var currentLut: LutPreset = .natural
    @Published var zoomFactor: CGFloat = 1.0; @Published var targetFPS: Int = 60; @Published var resMode: Int = 0
    @Published var nightVideoMode: Bool = false; @Published var flashOn: Bool = false; @Published var isFrontCam: Bool = false
    @Published var livePhotoOn: Bool = true; @Published var focusPeakingOn: Bool = false; @Published var zebraOn: Bool = false
    @Published var aiProPlusOn: Bool = true; @Published var aiFaceTrackOn: Bool = true
    @Published var apertureBlur: Float = 2.0; @Published var exposureBias: Float = 0.0; @Published var padWarm: Float = 0.0; @Published var padContrast: Float = 1.0
    @Published var isoValue: Float = 100; @Published var shutterDenominator: Double = 120; @Published var wbKelvin: Float = 5500
    @Published var isRecording: Bool = false; @Published var isPaused: Bool = false; @Published var recordSeconds: Int = 0
    @Published var rollAngle: Double = 0.0; @Published var trackedFaceBox: CGRect? = nil
    @Published var lastThumb: UIImage?; @Published var statusToast: String = ""
    var latestGPUCI: CIImage?; var session: AVCaptureSession = AVCaptureSession()

    private var videoDevice: AVCaptureDevice?
    private let videoOutput = AVCaptureVideoDataOutput(); private let frontOutput = AVCaptureVideoDataOutput(); private let audioOutput = AVCaptureAudioDataOutput()
    private let queue = DispatchQueue(label: "dcamera.q", qos: .userInteractive); private let aiQueue = DispatchQueue(label: "dcamera.ai", qos: .utility); private var aiBusy = false; private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private lazy var segReq: VNGeneratePersonSegmentationRequest = { let r = VNGeneratePersonSegmentationRequest(); r.qualityLevel = .fast; r.outputPixelFormat = kCVPixelFormatType_OneComponent8; return r }()
    private let seqHandler = VNSequenceRequestHandler(); private var cachedMaskCI: CIImage?; private var aiStep = 0
    private lazy var faceReq = VNDetectFaceRectanglesRequest(); private let motion = CMMotionManager()
    private var writer: AVAssetWriter?; private var vIn: AVAssetWriterInput?; private var aIn: AVAssetWriterInput?; private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var started = false; private var frameTick = 0; private var outURL: URL?; private var timer: Timer?; private var lastCI: CIImage?; private var latestFrontCI: CIImage?

    override init() {
        super.init()
        if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 0.25; motion.startDeviceMotionUpdates(to: .main) { [weak self] d, _ in if let g = d?.gravity { let a = atan2(g.x, -g.y) * 180.0 / .pi; if abs((self?.rollAngle ?? 0) - a) > 0.6 { self?.rollAngle = a } } } }
        AVCaptureDevice.requestAccess(for: .video) { ok in if ok { AVCaptureDevice.requestAccess(for: .audio) { _ in self.configureSession() } } }
    }
    func configureSession() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            let isDual = (self.currentMode == .dual) && AVCaptureMultiCamSession.isMultiCamSupported
            let s: AVCaptureSession = isDual ? AVCaptureMultiCamSession() : AVCaptureSession()
            self.session = s
            s.beginConfiguration()
            if !isDual { s.sessionPreset = .inputPriority }
            let dev = (self.isFrontCam && !isDual) ? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) : (isDual ? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) : (AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)))
            if let d = dev, let inp = try? AVCaptureDeviceInput(device: d), s.canAddInput(inp) {
                if isDual { s.addInputWithNoConnections(inp) } else { s.addInput(inp) }
                self.videoDevice = d
                self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                self.videoOutput.setSampleBufferDelegate(self, queue: self.queue); self.videoOutput.alwaysDiscardsLateVideoFrames = true
                if isDual, let port = inp.ports(for: .video, sourceDeviceType: d.deviceType, sourceDevicePosition: .back).first {
                    if s.canAddOutput(self.videoOutput) { s.addOutputWithNoConnections(self.videoOutput) }
                    let conn = AVCaptureConnection(inputPorts: [port], output: self.videoOutput)
                    if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
                    if s.canAddConnection(conn) { s.addConnection(conn) }
                } else if s.canAddOutput(self.videoOutput) { s.addOutput(self.videoOutput) }
            }
            if isDual, let fDev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front), let fInp = try? AVCaptureDeviceInput(device: fDev), s.canAddInput(fInp) {
                s.addInputWithNoConnections(fInp)
                if let fPort = fInp.ports(for: .video, sourceDeviceType: fDev.deviceType, sourceDevicePosition: .front).first {
                    self.frontOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    self.frontOutput.setSampleBufferDelegate(self, queue: self.queue)
                    if s.canAddOutput(self.frontOutput) { s.addOutputWithNoConnections(self.frontOutput) }
                    let fConn = AVCaptureConnection(inputPorts: [fPort], output: self.frontOutput)
                    if fConn.isVideoOrientationSupported { fConn.videoOrientation = .portrait }
                    if fConn.isVideoMirroringSupported { fConn.isVideoMirrored = true }
                    if s.canAddConnection(fConn) { s.addConnection(fConn) }
                }
            }
            if let m = AVCaptureDevice.default(for: .audio), let ai = try? AVCaptureDeviceInput(device: m), s.canAddInput(ai) { s.addInput(ai) }
            self.audioOutput.setSampleBufferDelegate(self, queue: self.queue); if s.canAddOutput(self.audioOutput) { s.addOutput(self.audioOutput) }
            s.commitConfiguration()
            if !isDual, let d = self.videoDevice {
                self.applyFPSLocked(d, fps: self.targetFPS)
            }
            if let c = self.videoOutput.connection(with: .video) {
                if c.isVideoOrientationSupported { c.videoOrientation = .portrait }
                if !isDual && c.isVideoMirroringSupported { c.isVideoMirrored = self.isFrontCam }
                if c.isVideoStabilizationSupported {
                    c.preferredVideoStabilizationMode = .cinematicExtended
                }
            }
            s.startRunning()
            self.setZoom(self.zoomFactor, smooth: false)
        }
    }
    func flipCamera() { isFrontCam.toggle(); zoomFactor = 1.0; configureSession() }
    func toggleFlash() { queue.async { guard let d = self.videoDevice, d.hasTorch else { return }; try? d.lockForConfiguration(); let nx = !self.flashOn; d.torchMode = nx ? .on : .off; d.unlockForConfiguration(); DispatchQueue.main.async { self.flashOn = nx } } }
    func toggleNightVideo() {
        let nx = !nightVideoMode
        DispatchQueue.main.async { self.nightVideoMode = nx }
        queue.async {
            guard let d = self.videoDevice else { return }
            try? d.lockForConfiguration()
            if d.isLowLightBoostSupported { d.automaticallyEnablesLowLightBoostWhenAvailable = nx }
            let targetEV: Float = nx ? min(d.maxExposureTargetBias, 1.4) : self.exposureBias
            d.setExposureTargetBias(max(d.minExposureTargetBias, targetEV))
            d.unlockForConfiguration()
        }
    }
    func setZoom(_ f: CGFloat, smooth: Bool = true) { let t = max(0.5, min(3.5, f)); DispatchQueue.main.async { self.zoomFactor = t }; queue.async { guard let d = self.videoDevice else { return }; try? d.lockForConfiguration(); if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }; let mult: CGFloat = (d.deviceType == .builtInDualWideCamera) ? 2.0 : 1.0; let rawZ = max(d.minAvailableVideoZoomFactor, min(t * mult, min(d.maxAvailableVideoZoomFactor, 7.0))); d.ramp(toVideoZoomFactor: rawZ, withRate: smooth ? 18.0 : 32.0); d.unlockForConfiguration() } }
    func setFPS(_ fps: Int) {
        DispatchQueue.main.async { self.targetFPS = fps }
        queue.async {
            guard let d = self.videoDevice else { return }
            self.session.beginConfiguration()
            self.applyFPSLocked(d, fps: fps)
            self.session.commitConfiguration()
        }
    }
    private func applyFPSLocked(_ d: AVCaptureDevice, fps: Int) {
        try? d.lockForConfiguration()
        if let bestFmt = d.formats.first(where: {
            let dim = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            let supportsStab = $0.isVideoStabilizationModeSupported(.cinematic) || $0.isVideoStabilizationModeSupported(.standard)
            return dim.width == 1920 && dim.height == 1080 && $0.isVideoBinned && supportsStab && $0.videoSupportedFrameRateRanges.contains(where: { Int($0.maxFrameRate) >= fps })
        }) {
            d.activeFormat = bestFmt
        }
        let dur = CMTime(value: 1, timescale: CMTimeScale(fps))
        d.activeVideoMinFrameDuration = dur
        d.activeVideoMaxFrameDuration = dur
        d.unlockForConfiguration()
        if let c = self.videoOutput.connection(with: .video), c.isVideoStabilizationSupported {
            if d.activeFormat.isVideoStabilizationModeSupported(.cinematicExtended) {
                c.preferredVideoStabilizationMode = .cinematicExtended
            } else if d.activeFormat.isVideoStabilizationModeSupported(.cinematic) {
                c.preferredVideoStabilizationMode = .cinematic
            } else {
                c.preferredVideoStabilizationMode = .standard
            }
        }
    }
    func setExposure(_ ev: Float) { DispatchQueue.main.async { self.exposureBias = ev }; queue.async { guard let d = self.videoDevice else { return }; try? d.lockForConfiguration(); d.setExposureTargetBias(max(d.minExposureTargetBias, min(ev, d.maxExposureTargetBias))); d.unlockForConfiguration() } }
    func focusAt(_ pt: CGPoint) { queue.async { guard let d = self.videoDevice else { return }; try? d.lockForConfiguration(); if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = pt; d.focusMode = .autoFocus }; if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = pt; d.exposureMode = .autoExpose }; d.unlockForConfiguration() } }
    func applyPro() { queue.async { guard let d = self.videoDevice else { return }; try? d.lockForConfiguration(); d.setExposureModeCustom(duration: CMTime(value: 1, timescale: CMTimeScale(self.shutterDenominator)), iso: max(d.activeFormat.minISO, min(self.isoValue, d.activeFormat.maxISO))); let gains = d.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: self.wbKelvin, tint: 0)); let maxG = d.maxWhiteBalanceGain; let safeG = AVCaptureDevice.WhiteBalanceGains(redGain: max(1, min(gains.redGain, maxG)), greenGain: max(1, min(gains.greenGain, maxG)), blueGain: max(1, min(gains.blueGain, maxG))); if d.isWhiteBalanceModeSupported(.locked) { d.setWhiteBalanceModeLocked(with: safeG) }; d.unlockForConfiguration() } }
    func togglePause() { DispatchQueue.main.async { self.isPaused.toggle() } }
    func capturePhoto() { guard let ci = lastCI, let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }; let ui = UIImage(cgImage: cg); UIImageWriteToSavedPhotosAlbum(ui, nil, nil, nil); DispatchQueue.main.async { self.lastThumb = ui; self.statusToast = self.livePhotoOn ? "LIVE PHOTO Tersimpan!" : "Foto Tersimpan!"; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.statusToast = "" } }; if self.livePhotoOn && !self.isRecording { self.toggleRecord(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { if self.isRecording { self.toggleRecord() } } } }
    func toggleRecord() { if isRecording { DispatchQueue.main.async { self.isRecording = false; self.isPaused = false; self.timer?.invalidate() }; queue.async { guard let w = self.writer, let u = self.outURL else { return }; self.vIn?.markAsFinished(); self.aIn?.markAsFinished(); w.finishWriting { PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: u) }) { ok, _ in DispatchQueue.main.async { self.statusToast = ok ? "MP4 Tersimpan!" : "Gagal"; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.statusToast = "" } } } }; self.writer = nil } } else { queue.async { let u = FileManager.default.temporaryDirectory.appendingPathComponent("DCam_\(Int(Date().timeIntervalSince1970)).mp4"); try? FileManager.default.removeItem(at: u); guard let w = try? AVAssetWriter(outputURL: u, fileType: .mp4) else { return }; let br = self.resMode == 2 ? 42_000_000 : (self.resMode == 1 ? 24_000_000 : 14_000_000); let wO = self.resMode == 2 ? 2160 : (self.resMode == 1 ? 1440 : 1080); let hO = self.resMode == 2 ? 3840 : (self.resMode == 1 ? 2560 : 1920); let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: wO, AVVideoHeightKey: hO, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: br, AVVideoMaxKeyFrameIntervalKey: self.targetFPS, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]]); vi.expectsMediaDataInRealTime = true; let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vi, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: wO, kCVPixelBufferHeightKey as String: hO]); let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128000]); ai.expectsMediaDataInRealTime = true; if w.canAdd(vi) { w.add(vi) }; if w.canAdd(ai) { w.add(ai) }; w.startWriting(); self.writer = w; self.vIn = vi; self.aIn = ai; self.adaptor = ad; self.outURL = u; self.started = false; DispatchQueue.main.async { self.isRecording = true; self.isPaused = false; self.recordSeconds = 0; self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in if !self.isPaused { self.recordSeconds += 1 } } } } } }
    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from conn: AVCaptureConnection) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sb); if output == audioOutput { if isRecording, !isPaused, started, let a = aIn, a.isReadyForMoreMediaData { a.append(sb) }; return }
        if output == frontOutput { if let fpb = CMSampleBufferGetImageBuffer(sb) { self.latestFrontCI = CIImage(cvPixelBuffer: fpb) }; return }
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        if currentMode == .foto && !isRecording && currentLut == .natural && !nightVideoMode && zoomFactor <= 2.0 && padWarm <= 0.01 && abs(padContrast - 1.0) < 0.02 { self.lastCI = CIImage(cvPixelBuffer: pb); return }
        var img = CIImage(cvPixelBuffer: pb)
        if (currentMode == .cinematic || currentMode == .portrait || currentLut == .aiSplash) {
            if !aiBusy {
                aiBusy = true
                let wImg = img.extent.width; let hImg = img.extent.height
                aiQueue.async { [weak self] in
                    defer { self?.aiBusy = false }
                    guard let self = self else { return }
                    if (try? self.seqHandler.perform([self.segReq], on: pb, orientation: .up)) != nil, let m = self.segReq.results?.first?.pixelBuffer {
                        let sx = wImg / CGFloat(CVPixelBufferGetWidth(m))
                        let sy = hImg / CGFloat(CVPixelBufferGetHeight(m))
                        self.cachedMaskCI = CIImage(cvPixelBuffer: m).transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                    }
                }
            }
            if (currentMode == .cinematic || currentMode == .portrait), let mask = cachedMaskCI {
                let smallBg = img.transformed(by: CGAffineTransform(scaleX: 0.2, y: 0.2))
                let blurRad = Double(max(1.2, (9.0 - apertureBlur) * 1.2))
                let blurredUp = smallBg.clampedToExtent().applyingGaussianBlur(sigma: blurRad).cropped(to: smallBg.extent).transformed(by: CGAffineTransform(scaleX: 5.0, y: 5.0)).cropped(to: img.extent)
                let b = CIFilter.blendWithMask(); b.inputImage = img; b.backgroundImage = blurredUp; b.maskImage = mask
                if let o = b.outputImage { img = o }
            }
        }
        let personMaskCI = cachedMaskCI
        if nightVideoMode { let nr = CIFilter.noiseReduction(); nr.inputImage = img; nr.noiseLevel = Float(self.zoomFactor < 1.0 ? 0.055 : 0.03); nr.sharpness = Float(0.45); let cc = CIFilter.colorControls(); cc.inputImage = nr.outputImage ?? img; cc.brightness = 0.08; cc.contrast = 1.12; cc.saturation = 1.08; img = cc.outputImage ?? img }
        if zoomFactor > 2.0 { let nrZ = CIFilter.noiseReduction(); nrZ.inputImage = img; nrZ.noiseLevel = Float(0.025); nrZ.sharpness = Float(0.45); let shZ = CIFilter.sharpenLuminance(); shZ.inputImage = nrZ.outputImage ?? img; shZ.sharpness = Float(min(0.85, (zoomFactor - 2.0) * 0.45)); img = shZ.outputImage ?? img }
        switch currentLut {
        case .aiSplash: let mono = CIFilter.photoEffectNoir(); mono.inputImage = img; if let mCI = personMaskCI, let bgMono = mono.outputImage { let sp = CIFilter.blendWithMask(); sp.inputImage = img; sp.backgroundImage = bgMono; sp.maskImage = mCI; img = sp.outputImage ?? img } else { img = mono.outputImage ?? img }
        case .halation: let bloom = CIFilter.bloom(); bloom.inputImage = img; bloom.intensity = 0.45; bloom.radius = 12.0; let warm = CIFilter.temperatureAndTint(); warm.inputImage = bloom.outputImage ?? img; warm.neutral = CIVector(x: 6900, y: 0); img = warm.outputImage ?? img
        case .tealOrange: let f = CIFilter.colorControls(); f.inputImage = img; f.contrast = 1.15; f.saturation = 1.2; let t = CIFilter.temperatureAndTint(); t.inputImage = f.outputImage; t.neutral = CIVector(x: 6800, y: 0); img = t.outputImage ?? img
        case .kodak: let f = CIFilter.photoEffectTransfer(); f.inputImage = img; img = f.outputImage ?? img
        case .moody: let f = CIFilter.colorControls(); f.inputImage = img; f.brightness = -0.05; f.contrast = 1.22; f.saturation = 0.85; img = f.outputImage ?? img
        case .vibrant: let f = CIFilter.vibrance(); f.inputImage = img; f.amount = 0.65; img = f.outputImage ?? img
        case .flatLog: let f = CIFilter.colorControls(); f.inputImage = img; f.contrast = 0.82; f.saturation = 0.78; img = f.outputImage ?? img
        case .natural: break
        }
        if currentMode == .dual, let fCI = latestFrontCI { let pipW = img.extent.width * 0.30; let scale = pipW / fCI.extent.width; let pipH = fCI.extent.height * scale; let scaledFront = fCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).transformed(by: CGAffineTransform(translationX: img.extent.width - pipW - 42, y: img.extent.height - pipH - 210)); img = scaledFront.composited(over: img) }
        self.lastCI = img; let ext = img.extent.isInfinite ? CGRect(x: 0, y: 0, width: 1080, height: 1920) : img.extent
        var displayImg = img
        if focusPeakingOn, currentMode == .pro { let edges = CIFilter.edges(); edges.inputImage = img; edges.intensity = 6.0; if let eOut = edges.outputImage { displayImg = eOut.composited(over: img) } }
        self.latestGPUCI = displayImg
        if isRecording, !isPaused, let w = writer, let vi = vIn, let ad = adaptor { if !started { w.startSession(atSourceTime: pts); started = true }; if vi.isReadyForMoreMediaData, let p = ad.pixelBufferPool { var dst: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, p, &dst); if let d = dst { ciContext.render(img, to: d); ad.append(d, withPresentationTime: pts) } } }
    }
}

import AVFoundation
import MetalKit
import SwiftUI

/// Máy ảnh: khung ngắm chạy thẳng qua lõi màu film, nên thấy sao chụp vậy.
final class Shooter: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let q = DispatchQueue(label: "nangfilm.camera"), photo = AVCapturePhotoOutput(), video = AVCaptureVideoDataOutput()
    private var sizes: [CMVideoDimensions] = [], device: AVCaptureDevice?, cache: CVMetalTextureCache?, front = false, ready = false
    private var done: ((URL?) -> Void)?
    var onFrame: ((Source, CVPixelBuffer) -> Void)?

    override init() { super.init(); CVMetalTextureCacheCreate(nil, nil, GPU.shared.device, nil, &cache) }

    func start(_ result: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { result(false); return }
            self.q.async { let r = self.ready || self.setup(); if r { self.session.startRunning() }; result(r) }
        }
    }
    func stop() { q.async { self.session.stopRunning() } }

    private func setup() -> Bool {
        session.beginConfiguration(); defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        for i in session.inputs { session.removeInput(i) }
        let types: [AVCaptureDevice.DeviceType] = front ? [.builtInTrueDepthCamera, .builtInWideAngleCamera] : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        guard let d = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: front ? .front : .back).devices.first, let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return false }
        session.addInput(i); device = d
        if !session.outputs.contains(photo), session.canAddOutput(photo) { session.addOutput(photo) }
        if !session.outputs.contains(video), session.canAddOutput(video) {
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]; video.alwaysDiscardsLateVideoFrames = true
            video.setSampleBufferDelegate(self, queue: q); session.addOutput(video)
        }
        photo.maxPhotoQualityPrioritization = .quality
        sizes = d.activeFormat.supportedMaxPhotoDimensions.sorted { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
        if let m = sizes.last { photo.maxPhotoDimensions = m }
        for o in [photo, video] as [AVCaptureOutput] { if let c = o.connection(with: .video) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front }
        } }
        try? d.lockForConfiguration(); if let z = d.virtualDeviceSwitchOverVideoZoomFactors.first, !front { d.videoZoomFactor = CGFloat(truncating: z) }; d.unlockForConfiguration()   // mở máy ở ống kính chính 1x
        ready = true; return true
    }
    func swap() { q.async { self.front.toggle(); _ = self.setup() } }

    private func tune(_ f: @escaping (AVCaptureDevice) -> Void) { q.async { guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }; f(d); d.unlockForConfiguration() } }
    private var base: CGFloat = 1
    func zoomBegan() { q.async { self.base = self.device?.videoZoomFactor ?? 1 } }
    func zoom(_ s: CGFloat) { tune { $0.videoZoomFactor = min(min($0.activeFormat.videoMaxZoomFactor, 20), max($0.minAvailableVideoZoomFactor, self.base * s)) } }
    func bias(_ v: Float) { tune { $0.setExposureTargetBias(min($0.maxExposureTargetBias, max($0.minExposureTargetBias, v))) } }
    /// `p`: điểm chạm trên khung ngắm dọc, 0..1.
    func focus(_ p: CGPoint) {
        let x = front ? 1 - p.x : p.x, o = CGPoint(x: p.y, y: 1 - x)
        tune { d in
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = o; if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus } }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = o; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
        }
    }

    func shoot(flash: Bool, _ f: @escaping (URL?) -> Void) {
        q.async {
            guard self.ready, self.session.isRunning else { f(nil); return }
            self.done = f
            let s = self.photo.availablePhotoCodecTypes.contains(.hevc) ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            s.photoQualityPrioritization = .quality; s.maxPhotoDimensions = self.photo.maxPhotoDimensions
            // 48MP chỉ là một khung đơn. Chỗ tối thì lấy cỡ nhỏ nhất, iPhone sẽ ghép nhiều khung nên sạch nhiễu hơn hẳn.
            if let d = self.device, d.iso > max(d.activeFormat.minISO * 8, 320), let m = self.sizes.first { s.maxPhotoDimensions = m }
            if flash, self.photo.supportedFlashModes.contains(.on) { s.flashMode = .on }
            self.photo.capturePhoto(with: s, delegate: self)
        }
    }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        var out: URL?
        if error == nil, let d = p.fileDataRepresentation() {
            let t = FileManager.default.temporaryDirectory.appendingPathComponent("chup.heic")
            if (try? d.write(to: t, options: .atomic)) != nil { out = try? Editor.keep(t); try? FileManager.default.removeItem(at: t) }
        }
        q.async { let f = self.done; self.done = nil; f?(out) }
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(b), let cache else { return }
        var t: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &t)
        guard let t, let m = CVMetalTextureGetTexture(t) else { return }
        onFrame?(Source(texture: m, headroom: 1), pb)
    }
}

/// Khung ngắm: vẽ từng khung hình qua cùng công thức màu với ảnh đã chụp.
final class Finder: MTKView, MTKViewDelegate {
    private var r = Renderer(), layer0: Layer?, frame0: (Source, CVPixelBuffer?)?, fresh = false
    private let gate = DispatchSemaphore(value: 2)
    var params = Params()
    init() {
        super.init(frame: .zero, device: GPU.shared.device); delegate = self; colorPixelFormat = GPU.displayFormat; preferredFramesPerSecond = 60
        clearColor = MTLClearColor(red: 0.063, green: 0.049, blue: 0.043, alpha: 1); isPaused = true; enableSetNeedsDisplay = false
        (layer as? CAMetalLayer)?.colorspace = Photo.p3
    }
    required init(coder: NSCoder) { fatalError() }
    func show(_ s: Source, _ b: CVPixelBuffer?) { frame0 = (s, b); fresh = true; if isPaused { isPaused = false } }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard fresh, let (s, b) = frame0, drawableSize.width > 10, gate.wait(timeout: .now()) == .success else { return }
        guard let cb = GPU.shared.queue.makeCommandBuffer(), let d = currentDrawable, let rp = currentRenderPassDescriptor else { gate.signal(); return }
        fresh = false; var p = params; p.date = false; p.shp = 0
        let l = r.encode(cb, s, p, maxSide: min(1440, max(drawableSize.width, drawableSize.height)), into: layer0, keepBases: 1, topMax: 1024)
        if let e = cb.makeRenderCommandEncoder(descriptor: rp) {
            if let l {
                layer0 = l; let k = min(drawableSize.width / l.canvas.width, drawableSize.height / l.canvas.height), w = l.canvas.width * k, h = l.canvas.height * k
                e.setRenderPipelineState(GPU.shared.layer8); r.draw(e, l, at: CGRect(x: (drawableSize.width - w) / 2, y: (drawableSize.height - h) / 2, width: w, height: h))
            }
            e.endEncoding()
        }
        cb.present(d); let g = gate, hold = Hold(b: b, s: s)
        cb.addCompletedHandler { _ in withExtendedLifetime(hold) {}; g.signal() }
        cb.commit()
    }
    private struct Hold: @unchecked Sendable { let b: CVPixelBuffer?, s: Source }
}

struct FinderView: UIViewRepresentable {
    let view: Finder
    func makeUIView(context: Context) -> Finder { view }
    func updateUIView(_ v: Finder, context: Context) {}
}

struct CameraScreen: View {
    let start: String
    let done: (URL?, String) -> Void
    @Environment(\.scenePhase) private var phase
    @State private var shooter = Shooter()
    @State private var finder = Finder()
    @State private var cam = "nang"
    @State private var denied = false
    @State private var flash = false
    @State private var busy = false
    @State private var bias: Float = 0
    @State private var bias0: Float?
    @State private var pinching = false
    @State private var mark: CGPoint?
    @State private var note: String?
    @State private var blink = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                round("xmark", "Đóng") { shooter.stop(); done(nil, cam) }
                Spacer(); Text(Catalog.cam(cam)?.n ?? "").font(.system(size: 17, weight: .semibold)); Spacer()
                round(flash ? "bolt.fill" : "bolt.slash", flash ? "Tắt đèn flash" : "Bật đèn flash") { flash.toggle() }.foregroundStyle(flash ? Theme.sun : Theme.ink)
            }.padding(.horizontal, 14).padding(.vertical, 6)
            GeometryReader { g in
                ZStack {
                    FinderView(view: finder).accessibilityLabel("Khung ngắm")
                    if let mark { Circle().stroke(Theme.sun, lineWidth: 1.5).frame(width: 74, height: 74).position(mark).transition(.opacity) }
                    if let note { Text(note).font(.system(size: 16, weight: .semibold)).monospacedDigit().padding(.horizontal, 15).padding(.vertical, 8).background(.black.opacity(0.6), in: Capsule()).frame(maxHeight: .infinity, alignment: .top).padding(.top, 14) }
                    if blink { Color.black }
                    if denied { VStack(spacing: 12) { Text("Nắng Film chưa được dùng máy ảnh.").font(.system(size: 16, weight: .medium)); Button("Mở Cài đặt") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(.borderedProminent) } }
                }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 14).onChanged { d in
                    if pinching { return }
                    if abs(d.translation.height) > abs(d.translation.width) || bias0 != nil {
                        if bias0 == nil { bias0 = bias }; bias = min(2, max(-2, bias0! - Float(d.translation.height / 150))); if abs(bias) < 0.08 { bias = 0 }
                        shooter.bias(bias); note = String(format: "Phơi sáng %+.1f", bias)
                    }
                }.onEnded { d in if bias0 != nil { bias0 = nil; fade() } else if !pinching && abs(d.translation.width) > 40 { step(d.translation.width < 0 ? 1 : -1) } })
                .simultaneousGesture(MagnifyGesture().onChanged { v in if !pinching { pinching = true; shooter.zoomBegan() }; shooter.zoom(v.magnification) }.onEnded { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pinching = false } })
                .simultaneousGesture(SpatialTapGesture().onEnded { t in
                    let w = min(g.size.width, g.size.height * 0.75), h = w / 0.75, x = (t.location.x - (g.size.width - w) / 2) / w, y = (t.location.y - (g.size.height - h) / 2) / h
                    if (0...1).contains(x) && (0...1).contains(y) { shooter.focus(CGPoint(x: x, y: y)); Haptic.tick(); mark = t.location; Task { try? await Task.sleep(for: .seconds(0.9)); withAnimation { mark = nil } } }
                })
            }
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(Catalog.cams) { c in Button { pick(c.id) } label: { Chip(t: c.n, on: c.id == cam) }.buttonStyle(.plain).id(c.id) } }.padding(.horizontal, 14) }
                    .onChange(of: cam) { _, v in withAnimation(.snappy) { sv.scrollTo(v, anchor: .center) } }
            }.frame(height: 36).padding(.vertical, 12)
            HStack {
                Color.clear.frame(width: 50, height: 50); Spacer()
                Button { snap() } label: { Circle().fill(Theme.sun).frame(width: 66, height: 66).padding(5).overlay { Circle().stroke(Theme.ink, lineWidth: 4) }.opacity(busy ? 0.5 : 1) }.disabled(busy || denied).accessibilityLabel("Chụp")
                Spacer(); round("arrow.triangle.2.circlepath.camera", "Đổi máy trước, sau") { shooter.swap() }
            }.padding(.horizontal, 34).padding(.bottom, 14)
        }
        .foregroundStyle(Theme.ink).tint(Theme.sun).background(Theme.bg.ignoresSafeArea())
        .onAppear {
            pick(start); let v = finder
            shooter.onFrame = { s, b in let f = Frame(s: s, b: b); DispatchQueue.main.async { v.show(f.s, f.b) } }
            #if DEBUG
            if let s = Demo.source { Task { while !Task.isCancelled { v.show(s, nil); try? await Task.sleep(for: .milliseconds(33)) } }; return }
            #endif
            shooter.start { ok in DispatchQueue.main.async { denied = !ok } }
        }
        .onDisappear { shooter.stop() }
        .onChange(of: phase) { _, p in if p == .active { shooter.start { _ in } } else if p == .background { shooter.stop() } }
    }
    private struct Frame: @unchecked Sendable { let s: Source, b: CVPixelBuffer }

    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View {
        Button(action: { Haptic.tick(); f() }) { Image(systemName: i).font(.system(size: 18, weight: .medium)).frame(width: 46, height: 46).background(Theme.up.opacity(0.6), in: Circle()) }.accessibilityLabel(l)
    }
    private func pick(_ id: String) { cam = id; var p = Params(); p.use(camera: Catalog.cam(id) ?? Catalog.cams[0]); p.frame = 0; finder.params = p }
    private func step(_ d: Int) {
        let L = Catalog.cams, i = L.firstIndex { $0.id == cam } ?? 0; pick(L[(i + d + L.count) % L.count].id); Haptic.tap(); note = Catalog.cam(cam)?.n; fade()
    }
    private func fade() { Task { try? await Task.sleep(for: .seconds(0.8)); note = nil } }
    private func snap() {
        busy = true; Haptic.done(); blink = true; withAnimation(.easeOut(duration: 0.22)) { blink = false }
        shooter.shoot(flash: flash) { u in DispatchQueue.main.async { busy = false; if let u { shooter.stop(); done(u, cam) } else { note = "Chưa chụp được, thử lại nhé"; fade() } } }
    }
}

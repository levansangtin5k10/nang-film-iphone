import AVFoundation
import AVKit
import MetalKit
import SwiftUI

/// Máy ảnh: khung ngắm chạy thẳng qua lõi màu film, nên thấy sao chụp vậy.
final class Shooter: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let q = DispatchQueue(label: "nangfilm.camera"), photo = AVCapturePhotoOutput(), video = AVCaptureVideoDataOutput()
    private var sizes: [CMVideoDimensions] = [], device: AVCaptureDevice?, cache: CVMetalTextureCache?, front = false, ready = false
    private var done: ((URL?) -> Void)?
    var onFrame: ((Source, CVPixelBuffer) -> Void)?
    private var level: AVCaptureDevice.RotationCoordinator?      // biết máy đang cầm dọc hay ngang, kể cả khi khóa xoay màn hình
    private var watch: NSObjectProtocol?

    override init() {
        super.init(); CVMetalTextureCacheCreate(nil, nil, GPU.chip, nil, &cache)
        watch = NotificationCenter.default.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil) { [weak self] _ in self?.refocus() }
    }
    deinit { if let watch { NotificationCenter.default.removeObserver(watch) } }

    func start(_ result: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { result(false); return }
            self.q.async { let old = self.ready, r = old || self.setup(); if r { if !old { self.depthOn() }; self.session.startRunning() }; result(r) }
        }
    }
    func stop() { q.async { self.session.stopRunning() } }
    /// Đóng hẳn máy ảnh: buông mọi liên hệ với màn hình để bộ nhớ được trả lại.
    func close() { q.async { self.session.stopRunning(); self.onFrame = nil; DispatchQueue.main.async { self.onStops = nil; self.onDepth = nil; self.onZoom = nil } } }

    private func setup() -> Bool {
        session.beginConfiguration(); defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        for i in session.inputs { session.removeInput(i) }
        let types: [AVCaptureDevice.DeviceType] = front ? [.builtInTrueDepthCamera, .builtInWideAngleCamera] : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        guard let d = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: front ? .front : .back).devices.first, let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return false }
        session.addInput(i); device = d; level = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil)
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
        // mốc 1x là ống kính chính; máy có ống siêu rộng thì mốc này là hệ số chuyển ống đầu tiên
        let hop = d.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }, wide = d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        unit = wide ? hop.first ?? 1 : 1
        let top = min(d.maxAvailableVideoZoomFactor, d.activeFormat.videoMaxZoomFactor)
        var L: [CGFloat] = [1]; if wide { L.insert(1 / unit, at: 0) }; if unit * 2 <= top { L.append(2) }
        for h in hop.dropFirst(wide ? 1 : 0) where h / unit > 2.2 { L.append(h / unit) }
        if (try? d.lockForConfiguration()) != nil { d.videoZoomFactor = unit; d.unlockForConfiguration() }
        all = front ? [1] : L; ready = true; return true
    }
    func swap() { q.async { self.front.toggle(); if self.setup() { self.depthOn() } } }

    // MARK: Chân dung, chụp kèm bản đồ độ sâu

    private var portrait = false, limit: ClosedRange<CGFloat>?, all: [CGFloat] = [1]
    var onDepth: ((Bool) -> Void)?
    func setPortrait(_ on: Bool) { q.async { self.portrait = on; if self.ready { self.depthOn() } } }

    /// Khoảng zoom mà máy này đo được độ sâu. nil = không đo được.
    private func depthRange(_ d: AVCaptureDevice) -> ClosedRange<CGFloat>? {
        guard photo.isDepthDataDeliverySupported else { return nil }
        if d.constituentDevices.isEmpty { return 1...max(1, min(d.maxAvailableVideoZoomFactor, 4)) }
        guard #available(iOS 17.2, *) else { return nil }
        // khoảng rộng nhất; máy chỉ cho vài mốc rời thì đứng yên ở mốc gần ống kính chính
        let R = d.activeFormat.supportedVideoZoomRangesForDepthDataDelivery
        if let r = R.filter({ $0.upperBound > $0.lowerBound }).max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) { return r }
        return R.min { abs($0.lowerBound - unit) < abs($1.lowerBound - unit) }
    }
    /// Gọi sau khi phiên chụp đã cấu hình xong. Zoom phải nằm trong khoảng đo được trước khi bật, nếu không iOS báo lỗi.
    private func depthOn() {
        guard let d = device else { return }
        let r = depthRange(d), use = portrait && r != nil; limit = use ? r : nil
        if use, let r, (try? d.lockForConfiguration()) != nil {
            if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
            d.videoZoomFactor = min(r.upperBound, max(r.lowerBound, max(unit, d.videoZoomFactor))); d.unlockForConfiguration()
        }
        if photo.isDepthDataDeliveryEnabled != use, photo.isDepthDataDeliverySupported { session.beginConfiguration(); photo.isDepthDataDeliveryEnabled = use; session.commitConfiguration() }
        var s = all; if let r = limit { s = all.filter { r.contains($0 * unit) }; if s.isEmpty { s = [r.lowerBound / unit] } }
        let z = d.videoZoomFactor / unit, list = s; DispatchQueue.main.async { self.onStops?(list, z); self.onDepth?(r != nil) }
    }
    private func fit(_ d: AVCaptureDevice, _ v: CGFloat) -> CGFloat {
        let lo = max(d.minAvailableVideoZoomFactor, limit?.lowerBound ?? 1), hi = min(d.maxAvailableVideoZoomFactor, limit?.upperBound ?? 20); return max(lo, min(hi, v))
    }

    private func tune(_ f: @escaping (AVCaptureDevice) -> Void) { q.async { guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }; f(d); d.unlockForConfiguration() } }
    private var base: CGFloat = 1, unit: CGFloat = 1
    var onStops: (([CGFloat], CGFloat) -> Void)?, onZoom: ((CGFloat) -> Void)?
    /// Chuyển êm tới mốc zoom, 1 = ống kính chính.
    func zoom(to v: CGFloat) { tune { d in d.ramp(toVideoZoomFactor: self.fit(d, v * self.unit), withRate: 12) } }
    func zoomBegan() { q.async { self.base = self.device?.videoZoomFactor ?? 1 } }
    func zoom(_ s: CGFloat) { tune { d in
        let v = self.fit(d, self.base * s); if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }; d.videoZoomFactor = v
        let x = v / self.unit; DispatchQueue.main.async { self.onZoom?(x) }
    } }
    func bias(_ v: Float) { tune { $0.setExposureTargetBias(min($0.maxExposureTargetBias, max($0.minExposureTargetBias, v))) } }
    /// `p`: điểm chạm trên khung ngắm dọc, 0..1.
    func focus(_ p: CGPoint) {
        let x = front ? 1 - p.x : p.x, o = CGPoint(x: p.y, y: 1 - x)
        tune { d in
            d.isSubjectAreaChangeMonitoringEnabled = true
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = o; if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus } }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = o; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
        }
    }

    /// Khung hình đã đổi khác sau lần chạm lấy nét: trả máy về tự lấy nét liên tục, không để kẹt ở khoảng cách cũ.
    private func refocus() {
        tune { d in
            let mid = CGPoint(x: 0.5, y: 0.5); d.isSubjectAreaChangeMonitoringEnabled = false
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = mid }; if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = mid }; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
        }
    }

    func shoot(flash: Bool, _ f: @escaping (URL?) -> Void) {
        q.async {
            guard self.ready, self.session.isRunning else { f(nil); return }
            self.done = f
            // cầm ngang thì ảnh phải ra ngang
            if let a = self.level?.videoRotationAngleForHorizonLevelCapture, let c = self.photo.connection(with: .video), c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
            let s = self.photo.availablePhotoCodecTypes.contains(.hevc) ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            s.photoQualityPrioritization = .quality; s.maxPhotoDimensions = self.photo.maxPhotoDimensions
            // 48MP chỉ là một khung đơn. Chỗ tối thì lấy cỡ nhỏ nhất, iPhone sẽ ghép nhiều khung nên sạch nhiễu hơn hẳn.
            if let d = self.device, d.iso > max(d.activeFormat.minISO * 8, 320), let m = self.sizes.first { s.maxPhotoDimensions = m }
            // ảnh chân dung lấy cỡ 12MP, cỡ mà mọi máy đều kèm được độ sâu
            if self.portrait, self.photo.isDepthDataDeliveryEnabled { s.isDepthDataDeliveryEnabled = true; if let m = self.sizes.first { s.maxPhotoDimensions = m } }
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
    var press: (() -> Void)?                 // nút âm lượng hay nút Điều khiển camera trên thân máy
    init() {
        super.init(frame: .zero, device: GPU.chip); delegate = self; colorPixelFormat = GPU.displayFormat; preferredFramesPerSecond = 60
        clearColor = MTLClearColor(red: 0.063, green: 0.049, blue: 0.043, alpha: 1); isPaused = true; enableSetNeedsDisplay = false
        (layer as? CAMetalLayer)?.colorspace = Photo.p3
        if #available(iOS 17.2, *) { addInteraction(AVCaptureEventInteraction { [weak self] e in if e.phase == .ended { self?.press?() } }) }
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
    let done: (URL?, String, Bool) -> Void
    var library: () -> Void = {}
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
    @State private var stops: [CGFloat] = []
    @State private var zoom: CGFloat = 1
    @AppStorage("hengio") private var delay = 0      // chụp sau mấy giây
    @AppStorage("chandung") private var portrait = false
    @State private var canDepth = false
    @State private var left = 0
    @State private var waiting: Task<Void, Never>?
    @State private var fading: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                round("xmark", "Đóng") { waiting?.cancel(); shooter.stop(); done(nil, cam, false) }
                if canDepth {
                    round("person.and.background.dotted", "Chân dung") { portrait.toggle(); shooter.setPortrait(portrait); note = tr(portrait ? "Chân dung: xóa phông" : "Tắt chân dung"); fade() }
                        .foregroundStyle(portrait ? Theme.sun : Theme.ink).accessibilityValue(tr(portrait ? "Bật" : "Tắt"))
                } else { Color.clear.frame(width: 46, height: 46) }
                Spacer(); Text(Catalog.cam(cam)?.title ?? "").font(.system(size: 17, weight: .semibold)); Spacer()
                Button { delay = delay == 0 ? 3 : delay == 3 ? 10 : 0; Haptic.tick(); note = delay == 0 ? tr("Tắt hẹn giờ") : tr("Hẹn giờ %ld giây", delay); fade() } label: {
                    HStack(spacing: 2) { Image(systemName: "timer").font(.system(size: delay == 0 ? 18 : 15, weight: .medium)); if delay > 0 { Text("\(delay)").font(.system(size: 14, weight: .semibold)) } }
                        .frame(width: 46, height: 46).background(Theme.up.opacity(0.6), in: Circle()).foregroundStyle(delay == 0 ? Theme.ink : Theme.sun)
                }.accessibilityLabel("Hẹn giờ").accessibilityValue(delay == 0 ? tr("Tắt") : tr("%ld giây", delay))
                round(flash ? "bolt.fill" : "bolt.slash", flash ? "Tắt đèn flash" : "Bật đèn flash") { flash.toggle() }.foregroundStyle(flash ? Theme.sun : Theme.ink)
            }.padding(.horizontal, 14).padding(.vertical, 6)
            GeometryReader { g in
                ZStack {
                    FinderView(view: finder).accessibilityLabel("Khung ngắm")
                    if let mark { Circle().stroke(Theme.sun, lineWidth: 1.5).frame(width: 74, height: 74).position(mark).transition(.opacity) }
                    if let note { Text(note).font(.system(size: 16, weight: .semibold)).monospacedDigit().padding(.horizontal, 15).padding(.vertical, 8).background(.black.opacity(0.6), in: Capsule()).frame(maxHeight: .infinity, alignment: .top).padding(.top, 14) }
                    if left > 0 { Text("\(left)").font(.system(size: 110, weight: .semibold, design: .rounded)).monospacedDigit().shadow(color: .black.opacity(0.5), radius: 12).contentTransition(.numericText()).allowsHitTesting(false) }
                    if stops.count > 1 { zoomBar.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10) }
                    if blink { Color.black }
                    if denied { VStack(spacing: 12) { Text("Nắng Film chưa được dùng máy ảnh.").font(.system(size: 16, weight: .medium)); Button("Mở Cài đặt") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(.borderedProminent) } }
                }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 14).onChanged { d in
                    if pinching { return }
                    if abs(d.translation.height) > abs(d.translation.width) || bias0 != nil {
                        if bias0 == nil { bias0 = bias }; bias = min(2, max(-2, bias0! - Float(d.translation.height / 150))); if abs(bias) < 0.08 { bias = 0 }
                        shooter.bias(bias); note = tr("Phơi sáng %+.1f", Double(bias))
                    }
                }.onEnded { d in if bias0 != nil { bias0 = nil; fade() } else if !pinching && abs(d.translation.width) > 40 { step(d.translation.width < 0 ? 1 : -1) } })
                .simultaneousGesture(MagnifyGesture().onChanged { v in if !pinching { pinching = true; shooter.zoomBegan() }; shooter.zoom(v.magnification) }.onEnded { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pinching = false; note = nil } })
                .simultaneousGesture(SpatialTapGesture().onEnded { t in
                    let w = min(g.size.width, g.size.height * 0.75), h = w / 0.75, x = (t.location.x - (g.size.width - w) / 2) / w, y = (t.location.y - (g.size.height - h) / 2) / h
                    if (0...1).contains(x) && (0...1).contains(y) { shooter.focus(CGPoint(x: x, y: y)); if bias != 0 { bias = 0; shooter.bias(0) }; Haptic.tick(); mark = t.location; Task { try? await Task.sleep(for: .seconds(0.9)); withAnimation { mark = nil } } }
                })
            }
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(Catalog.cams) { c in Button { pick(c.id) } label: { Chip(t: c.n, on: c.id == cam) }.buttonStyle(.plain).id(c.id) } }.padding(.horizontal, 14) }
                    .onChange(of: cam) { _, v in withAnimation(.snappy) { sv.scrollTo(v, anchor: .center) } }
            }.frame(height: 36).padding(.vertical, 12)
            HStack {
                round("photo.on.rectangle", "Mở thư viện ảnh") { waiting?.cancel(); shooter.stop(); library() }; Spacer()
                Button { press() } label: { Circle().fill(Theme.sun).frame(width: 66, height: 66).padding(5).overlay { Circle().stroke(Theme.ink, lineWidth: 4) }.opacity(busy ? 0.5 : 1) }.disabled(busy || denied).accessibilityLabel("Chụp")
                Spacer(); round("arrow.triangle.2.circlepath.camera", "Đổi máy trước, sau") { bias = 0; shooter.swap() }
            }.padding(.horizontal, 34).padding(.bottom, 14)
        }
        .foregroundStyle(Theme.ink).tint(Theme.sun).background(Theme.bg.ignoresSafeArea())
        .onAppear {
            pick(start); let v = finder; v.press = { press() }
            shooter.onFrame = { s, b in let f = Frame(s: s, b: b); DispatchQueue.main.async { v.show(f.s, f.b) } }
            shooter.onStops = { stops = $0; zoom = $1 }; shooter.onDepth = { canDepth = $0 }; shooter.setPortrait(portrait); shooter.onZoom = { zoom = $0; note = String(format: "%.1fx", $0); if !pinching { fade() } }
            #if DEBUG
            if let s = Demo.source { stops = [0.5, 1, 2, 5]; canDepth = true; Task { while !Task.isCancelled { v.show(s, nil); try? await Task.sleep(for: .milliseconds(33)) } }; return }
            #endif
            shooter.start { ok in DispatchQueue.main.async { denied = !ok } }
        }
        .onDisappear { waiting?.cancel(); shooter.close(); finder.press = nil }
        .onChange(of: phase) { _, p in if p == .active { shooter.start { _ in } } else if p == .background { shooter.stop() } }
    }
    private struct Frame: @unchecked Sendable { let s: Source, b: CVPixelBuffer }

    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View {
        Button(action: { Haptic.tick(); f() }) { Image(systemName: i).font(.system(size: 18, weight: .medium)).frame(width: 46, height: 46).background(Theme.up.opacity(0.6), in: Circle()) }.accessibilityLabel(tr(l))
    }
    private func pick(_ id: String) { cam = id; var p = Params(); p.use(camera: Catalog.cam(id) ?? Catalog.cams[0]); p.frame = 0; finder.params = p }
    private func step(_ d: Int) {
        let L = Catalog.cams, i = L.firstIndex { $0.id == cam } ?? 0; pick(L[(i + d + L.count) % L.count].id); Haptic.tap(); note = Catalog.cam(cam)?.title; fade()
    }
    private func fade() { fading?.cancel(); fading = Task { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { note = nil } } }
    private var zoomBar: some View {
        let near = stops.last { $0 <= zoom + 0.02 } ?? stops[0]
        return HStack(spacing: 4) {
            ForEach(stops, id: \.self) { s in
                let on = s == near, v = on ? zoom : s
                Button { zoom = s; shooter.zoom(to: s); Haptic.tick() } label: {
                    Text((v * 10).rounded().truncatingRemainder(dividingBy: 10) == 0 ? String(format: "%.0f", v) : String(format: "%.1f", v)).font(.system(size: on ? 14 : 12.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(on ? Theme.sun : Theme.ink).frame(width: on ? 38 : 32, height: on ? 38 : 32).background(.black.opacity(on ? 0.6 : 0.4), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tr("Thu phóng %.1f lần", Double(s)))
            }
        }.padding(.horizontal, 4).background(.black.opacity(0.22), in: Capsule()).animation(.snappy(duration: 0.2), value: near)
    }
    /// Bấm chụp: có hẹn giờ thì đếm ngược, bấm lần nữa để thôi.
    private func press() {
        if busy || denied { return }
        if left > 0 { waiting?.cancel(); left = 0; Haptic.tick(); return }
        if delay == 0 { snap(); return }
        left = delay
        waiting = Task {
            while left > 0 { Haptic.tick(); try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { left = 0; return }; withAnimation(.snappy) { left -= 1 } }
            snap()
        }
    }
    private func snap() {
        busy = true; Haptic.done(); blink = true; withAnimation(.easeOut(duration: 0.22)) { blink = false }
        shooter.shoot(flash: flash) { u in DispatchQueue.main.async { busy = false; if let u { shooter.stop(); done(u, cam, portrait && canDepth) } else { note = tr("Chưa chụp được, thử lại nhé"); fade() } } }
    }
}

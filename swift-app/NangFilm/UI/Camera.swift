import AVFoundation
import AVKit
import CoreImage
import ImageIO
import MetalKit
import Photos
import SwiftUI

/// Máy ảnh: khung ngắm chạy thẳng qua lõi màu film, nên thấy sao chụp vậy.
final class Shooter: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let q = DispatchQueue(label: "nangfilm.camera"), photo = AVCapturePhotoOutput(), video = AVCaptureVideoDataOutput()
    private var sizes: [CMVideoDimensions] = [], device: AVCaptureDevice?, cache: CVMetalTextureCache?, front = false, ready = false
    private var done: ((URL?) -> Void)?
    var onFrame: ((Source, CVPixelBuffer?) -> Void)?
    private var level: AVCaptureDevice.RotationCoordinator?      // biết máy đang cầm dọc hay ngang, kể cả khi khóa xoay màn hình
    private var watch: [NSObjectProtocol] = [], live = false      // live: màn hình chụp đang mở và muốn máy ảnh chạy

    override init() {
        super.init(); CVMetalTextureCacheCreate(nil, nil, GPU.chip, nil, &cache)
        let c = NotificationCenter.default
        watch = [c.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil) { [weak self] _ in self?.refocus() },
            // app khác giành máy ảnh hay máy quá nóng: khung hình ngừng, đừng để tấm đang chụp treo mãi. Hết bị ngắt thì iOS tự chạy tiếp.
            c.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in self?.giveUp() },
            // dịch vụ máy ảnh của iOS bị khởi động lại: phiên chụp đã dừng, tự mở lại
            c.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in self?.giveUp(); self?.revive() }]
    }
    deinit { watch.forEach(NotificationCenter.default.removeObserver) }
    private func giveUp() { q.async { self.dropLong(); if let f = self.done { self.done = nil; f(nil) } } }
    private func revive() { q.asyncAfter(deadline: .now() + 0.5) { if self.live, self.ready, !self.session.isRunning { self.session.startRunning(); self.flat() } } }

    func start(_ result: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { result(false); return }
            self.q.async { let old = self.ready, r = old || self.setup(); if r { if !old { self.depthOn(); self.sizeFrames() }; self.live = true; self.session.startRunning(); self.flat() }; result(r) }
        }
    }
    func stop() { q.async { self.live = false; self.dropLong(); self.session.stopRunning() } }
    /// Đóng hẳn máy ảnh: buông mọi liên hệ với màn hình để bộ nhớ được trả lại.
    func close() { q.async { self.live = false; self.dropLong(); self.session.stopRunning(); self.onFrame = nil; DispatchQueue.main.async { self.onStops = nil; self.onDepth = nil; self.onZoom = nil; self.onLong = nil; self.onMeter = nil; self.onTaken = nil; self.onFocus = nil } } }

    private func setup() -> Bool {
        session.beginConfiguration(); defer { session.commitConfiguration() }
        session.automaticallyConfiguresApplicationAudioSession = false      // tiếng máy cơ do app tự lo, phần chụp ảnh không được đụng vào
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
        if (try? d.lockForConfiguration()) != nil {
            d.videoZoomFactor = unit
            // nét đặt hẳn vào giữa khung, đúng ô bắt nét nhỏ của Máy phim: để mặc định thì iPhone có khi tự chọn vùng khác trong cảnh
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }; if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
            d.unlockForConfiguration()
        }
        all = front ? [1] : L; ready = true; return true
    }
    /// Ảnh gốc gần kiểu film (không chắc tắt hết việc iPhone ghép nhiều khung khi chụp): một đường cong sáng chung cho cả khung, không tô sáng từng vùng như HDR của điện thoại.
    /// Trời thì giữ độ sáng, bóng tối thì tối thật, như phim. Tắt trong menu thì quay lại cách chụp của iPhone.
    static var plain: Bool { UserDefaults.standard.object(forKey: "motkhung") as? Bool ?? true }
    /// Đổi camera trước sau, bật chân dung hay khởi động lại đều có thể đổi định dạng khung hình và mất cài đặt này, nên gọi lại sau mỗi lần cấu hình xong.
    private func flat() {
        guard let d = device else { return }
        let on = Self.plain, f = d.activeFormat
        guard f.isGlobalToneMappingSupported || f.isVideoHDRSupported, (try? d.lockForConfiguration()) != nil else { return }
        if f.isGlobalToneMappingSupported, d.isGlobalToneMappingEnabled != on { d.isGlobalToneMappingEnabled = on }
        if f.isVideoHDRSupported { d.automaticallyAdjustsVideoHDREnabled = !on; if on, d.isVideoHDREnabled { d.isVideoHDREnabled = false } }
        d.unlockForConfiguration()
    }
    func setPlain() { q.async { self.flat() } }
    func swap() { q.async {
        if self.long != nil || self.done != nil { return }      // đang chụp dở mà đổi máy thì mất tấm đó
        self.front.toggle(); var ok = self.setup(); if !ok { self.front.toggle(); ok = self.setup() }; if ok { self.depthOn(); self.sizeFrames() }
    } }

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
        flat()
        var s = all; if let r = limit { s = all.filter { r.contains($0 * unit) }; if s.isEmpty { s = [r.lowerBound / unit] } }
        let z = d.videoZoomFactor / unit, list = s; DispatchQueue.main.async { self.onStops?(list, z); self.onDepth?(r != nil) }
    }
    private func fit(_ d: AVCaptureDevice, _ v: CGFloat) -> CGFloat {
        let lo = max(d.minAvailableVideoZoomFactor, limit?.lowerBound ?? 1), hi = min(d.maxAvailableVideoZoomFactor, limit?.upperBound ?? 20); return max(lo, min(hi, v))
    }

    private func tune(_ f: @escaping (AVCaptureDevice) -> Void) { q.async { guard self.long == nil, let d = self.device, (try? d.lockForConfiguration()) != nil else { return }; f(d); d.unlockForConfiguration() } }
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
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = o; if self.fixed == nil, d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
        }
    }

    /// Khung hình đã đổi khác sau lần chạm lấy nét: trả máy về tự lấy nét liên tục, không để kẹt ở khoảng cách cũ.
    private func refocus() {
        tune { d in
            let mid = CGPoint(x: 0.5, y: 0.5); d.isSubjectAreaChangeMonitoringEnabled = false
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = mid }; if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = mid }; if self.fixed == nil, d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
        }
    }

    // MARK: tốc độ chọn tay, cho kiểu chụp Máy phim

    private var fixed: Double?, beat = 0, focusing = false
    var onMeter: ((Double) -> Void)?          // khung hình đang sáng hay tối hơn mức đúng mấy nấc
    var onFocus: ((Bool) -> Void)?            // true = ống kính đang dò nét
    /// Giữ cửa trập ở `s` giây, độ nhạy tự chạy theo cho đủ sáng. nil = để máy tự lo.
    func speed(_ s: Double?) { q.async {
        self.fixed = s; if s != nil { return }
        guard self.long == nil, let d = self.device, d.exposureMode == .custom, d.isExposureModeSupported(.continuousAutoExposure), (try? d.lockForConfiguration()) != nil else { return }
        d.exposureMode = .continuousAutoExposure; d.unlockForConfiguration()
    } }
    /// Gọi theo từng khung hình: đo sáng, chỉnh độ nhạy theo tốc độ đang giữ.
    private func watchLight() {
        guard let d = device else { return }
        if d.isAdjustingFocus != focusing { focusing.toggle(); let f = focusing; DispatchQueue.main.async { self.onFocus?(f) } }
        beat += 1; if beat % 6 != 0 { return }
        let off = Double(d.exposureTargetOffset), ev = off + Double(d.exposureTargetBias)
        if let onMeter { DispatchQueue.main.async { onMeter(ev) } }
        guard let s = fixed, done == nil, d.isExposureModeSupported(.custom) else { return }
        let f = d.activeFormat, t = min(f.maxExposureDuration.seconds, max(f.minExposureDuration.seconds, s)), now = d.exposureDuration.seconds, same = d.exposureMode == .custom && abs(now / t - 1) < 0.02
        // đổi tốc độ thì bù ngay bằng độ nhạy, sau đó chỉnh dần theo mức đo được
        let iso = min(f.maxISO, max(f.minISO, d.iso * Float(now / t * pow(2, same ? -off * 0.7 : -off))))
        if same && abs(iso / d.iso - 1) < 0.04 { return }
        guard (try? d.lockForConfiguration()) != nil else { return }
        d.setExposureModeCustom(duration: CMTime(seconds: t, preferredTimescale: 1_000_000), iso: iso, completionHandler: nil); d.unlockForConfiguration()
    }

    // MARK: phơi sáng, gộp nhiều khung hình

    private var long: LongShot?, longDone: ((URL?) -> Void)?, longTold = 0.0, big = false
    var onLong: ((Double) -> Void)?          // phần thời gian đã phơi, 0 đến 1
    /// Bật kiểu phơi sáng: khung hình lấy đủ cỡ 12MP thay vì cỡ màn hình. Máy ít bộ nhớ thì giữ cỡ nhỏ.
    func setLong(_ on: Bool) { q.async { let v = on && ProcessInfo.processInfo.physicalMemory > 5_000_000_000; if on { LongShot.warm() }; if v != self.big { self.big = v; if self.ready { self.sizeFrames() } } } }
    private func sizeFrames() {
        if video.automaticallyConfiguresOutputBufferDimensions == !big { return }
        session.beginConfiguration(); video.automaticallyConfiguresOutputBufferDimensions = !big; if big { video.deliversPreviewSizedOutputBuffers = false }; session.commitConfiguration()
    }
    /// Chụp chồng: tấm đầu hiện mờ trong khung ngắm. nil = thôi.
    private var under: Twice?
    private(set) var turned = 0              // lần chụp gần nhất máy xoay bao nhiêu độ so với cầm dọc
    func setUnder(_ s: Twice.Shot?) { q.async { self.under = s.flatMap { Twice($0, side: 1440) } } }
    private var tilt: Int { let a = Int(((level?.videoRotationAngleForHorizonLevelCapture ?? 90) - 90).rounded()); return front ? -a : a }
    /// Khung hình đưa ra màn hình, có đè lên tấm đầu nếu đang chụp chồng.
    func show(_ s: Source, _ b: CVPixelBuffer?, hold: Any? = nil) {
        guard let under else { onFrame?(s, b); return }
        if let t = under.live(s.texture, hold: hold) { onFrame?(Source(texture: t, headroom: 1), b) }
    }
    #if DEBUG
    func demo(_ s: Source) { q.async { self.show(s, nil) } }
    #endif
    func expose(_ seconds: Double, _ f: @escaping (URL?) -> Void) {
        q.async {
            guard self.ready, self.session.isRunning, self.long == nil, let d = self.device, (try? d.lockForConfiguration()) != nil else { f(nil); return }
            if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
            // khóa nét, màu và độ sáng để mọi khung giống nhau. Trời sáng thì mở cửa trập dài hết mức một khung, cho vệt chuyển động liền mạch.
            if d.isFocusModeSupported(.locked) { d.focusMode = .locked }; if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
            let go = { self.q.async { self.longDone = f; self.longTold = 0; self.long = LongShot(seconds: seconds) } }
            let now = d.exposureDuration.seconds, all = now * Double(d.iso)
            if d.isExposureModeSupported(.custom), now > 0, now < 1 / 30.0 {
                let t = max(now, min(1 / 30.0, all / Double(d.activeFormat.minISO))), iso = min(d.activeFormat.maxISO, max(d.activeFormat.minISO, Float(all / t)))
                d.setExposureModeCustom(duration: CMTime(seconds: t, preferredTimescale: 1_000_000), iso: iso) { _ in go() }
            } else { if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }; go() }
            d.unlockForConfiguration()
        }
    }
    /// Bấm lần nữa để dừng sớm: giữ những gì đã phơi được.
    func endLong() { q.async { if self.long != nil { self.finishLong() } } }
    /// Trả nét, màu và độ sáng về tự động sau khi phơi.
    private func unlock() {
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
        if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }; if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
        if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }; d.unlockForConfiguration()
    }
    private func dropLong() { if long == nil { return }; long = nil; unlock(); let f = longDone; longDone = nil; f?(nil) }
    private func finishLong() {
        guard let l = long else { return }
        let f = longDone; long = nil; longDone = nil
        unlock()
        // khung ngắm luôn ở chiều dọc: máy cầm ngang thì xoay ảnh cho đúng. Camera trước soi gương nên xoay ngược lại.
        let turn = tilt; turned = turn
        let way: CGImagePropertyOrientation = switch (turn + 360) % 360 { case 90: .right; case 180: .down; case 270: .left; default: .up }
        guard let t = l.develop(side: nil, wait: true), let i = Photo.ciImage(t)?.oriented(way) else { f?(nil); return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("phoi.heic")
        do { try Photo.ci.writeHEIF10Representation(of: i, to: u, colorSpace: Photo.p3, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]) } catch { f?(nil); return }
        let k = try? Editor.keep(u); try? FileManager.default.removeItem(at: u); f?(k)
    }
    /// Một khung hình trong lúc phơi. Khung ngắm hiện ảnh đang dần hình thành.
    private func feed(_ l: LongShot, _ pb: CVPixelBuffer, _ m: MTLTexture, _ hold: CVMetalTexture, _ t: Double) {
        guard l.add(pb, m, at: t, hold: hold) else { dropLong(); return }
        let p = l.progress(at: t)
        if p - longTold > 0.02 || p >= 1 { longTold = p; DispatchQueue.main.async { self.onLong?(p) } }
        if p >= 1 { finishLong(); return }
        if l.count % 4 == 1, let s = l.develop(side: 1440, wait: false) { show(Source(texture: s, headroom: 1), pb) }
    }

    /// Máy cho phép tắt tiếng chụp của iOS thì app dùng tiếng màn trập của mình. Nơi luật bắt buộc có tiếng thì iOS giữ tiếng gốc.
    /// Cửa trập đang mở lâu tới mức rung tay cũng nhòe.
    var slow: Bool { (device?.exposureDuration.seconds ?? 0) > 1 / 18.0 }
    var onTaken: (() -> Void)?               // đã phơi xong tấm ảnh, chưa xử lý
    func photoOutput(_ o: AVCapturePhotoOutput, didCapturePhotoFor r: AVCaptureResolvedPhotoSettings) { DispatchQueue.main.async { self.onTaken?() } }
    func shoot(flash: Bool, hush: Bool = false, _ f: @escaping (URL?) -> Void) {
        q.async {
            guard self.ready, self.session.isRunning else { f(nil); return }
            self.done = f; self.turned = self.tilt
            // cầm ngang thì ảnh phải ra ngang
            if let a = self.level?.videoRotationAngleForHorizonLevelCapture, let c = self.photo.connection(with: .video), c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
            let s = self.photo.availablePhotoCodecTypes.contains(.hevc) ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            s.photoQualityPrioritization = .quality; s.maxPhotoDimensions = self.photo.maxPhotoDimensions
            // 48MP chỉ là một khung đơn. Chỗ tối thì lấy cỡ nhỏ nhất, iPhone sẽ ghép nhiều khung nên sạch nhiễu hơn hẳn.
            if let d = self.device, d.iso > max(d.activeFormat.minISO * 8, 320), let m = self.sizes.first { s.maxPhotoDimensions = m }
            // ảnh chân dung lấy cỡ 12MP, cỡ mà mọi máy đều kèm được độ sâu
            if self.portrait, self.photo.isDepthDataDeliveryEnabled { s.isDepthDataDeliveryEnabled = true; if let m = self.sizes.first { s.maxPhotoDimensions = m } }
            if flash, self.photo.supportedFlashModes.contains(.on) { s.flashMode = .on }
            if #available(iOS 18.0, *), hush, self.photo.isShutterSoundSuppressionSupported { s.isShutterSoundSuppressionEnabled = true }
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
    /// Lượt chụp đã kết thúc mà không có ảnh nào về: báo lỗi thay vì để nút chụp khóa mãi.
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishCaptureFor r: AVCaptureResolvedPhotoSettings, error: Error?) { q.async { if let f = self.done { self.done = nil; f(nil) } } }
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(b), let cache else { return }
        var t: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &t)
        guard let t, let m = CVMetalTextureGetTexture(t) else { return }
        if let l = long { feed(l, pb, m, t, CMSampleBufferGetPresentationTimeStamp(b).seconds); return }
        watchLight(); show(Source(texture: m, headroom: 1), pb, hold: t)
    }
}

/// Khung ngắm: vẽ từng khung hình qua cùng công thức màu với ảnh đã chụp.
final class Finder: MTKView, MTKViewDelegate {
    private var r = Renderer(), layer0: Layer?, frame0: (Source, CVPixelBuffer?)?, fresh = false
    private let gate = DispatchSemaphore(value: 2)
    var params = Params()
    var split: CGSize?, apart: CGFloat = 0  // kiểu Máy phim: cỡ ô bắt nét, và hai nửa đang lệch nhau bao nhiêu (point)
    private var drift: CGFloat = 0
    var snappy = false                       // kiểu Máy phim: nút âm lượng ăn ngay lúc ấn xuống, như nút chụp trên màn hình
    var press: (() -> Void)?                 // nút âm lượng hay nút Điều khiển camera trên thân máy
    init() {
        super.init(frame: .zero, device: GPU.chip); delegate = self; colorPixelFormat = GPU.displayFormat; preferredFramesPerSecond = 60
        clearColor = MTLClearColor(red: 0.063, green: 0.049, blue: 0.043, alpha: 1); isPaused = true; enableSetNeedsDisplay = false
        (layer as? CAMetalLayer)?.colorspace = Photo.p3
        if #available(iOS 17.2, *) { addInteraction(AVCaptureEventInteraction { [weak self] e in guard let self else { return }; if snappy { if e.phase == .began { press?() } else { Clack.letGo() } } else if e.phase == .ended { press?() } }) }
    }
    required init(coder: NSCoder) { fatalError() }
    func show(_ s: Source, _ b: CVPixelBuffer?) { frame0 = (s, b); fresh = true; if isPaused { isPaused = false } }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard fresh, let (s, b) = frame0, drawableSize.width > 10, gate.wait(timeout: .now()) == .success else { return }
        guard let cb = GPU.shared.queue.makeCommandBuffer(), let d = currentDrawable, let rp = currentRenderPassDescriptor else { gate.signal(); return }
        fresh = false; var p = params; p.date = false; p.shp = 0
        // máy nóng thì khung ngắm vẽ nhỏ lại cho mát, ảnh chụp ra không đổi
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let l = r.encode(cb, s, p, maxSide: min(hot ? 900 : 1440, max(drawableSize.width, drawableSize.height)), into: layer0, keepBases: 1, topMax: 1024)
        if let e = cb.makeRenderCommandEncoder(descriptor: rp) {
            if let l {
                layer0 = l; let k = min(drawableSize.width / l.canvas.width, drawableSize.height / l.canvas.height), w = l.canvas.width * k, h = l.canvas.height * k
                e.setRenderPipelineState(GPU.shared.layer8); let at = CGRect(x: (drawableSize.width - w) / 2, y: (drawableSize.height - h) / 2, width: w, height: h); r.draw(e, l, at: at)
                drift += (apart - drift) * 0.3; if abs(drift) < 0.2 { drift = 0 }
                if let split, drift != 0 { halves(e, l, at, split) }
            }
            e.endEncoding()
        }
        cb.present(d); let g = gate, hold = Hold(b: b, s: s)
        cb.addCompletedHandler { _ in withExtendedLifetime(hold) {}; g.signal() }
        cb.commit()
    }
    /// Nửa trên của ô bắt nét lệch sang phải, nửa dưới lệch sang trái.
    private func halves(_ e: MTLRenderCommandEncoder, _ l: Layer, _ at: CGRect, _ split: CGSize) {
        let k = contentScaleFactor, W = Int(drawableSize.width), H = Int(drawableSize.height), w = Int(split.width * k), h = Int(split.height * k / 2)
        guard w <= W, 2 * h <= H, h > 0 else { return }
        for top in [true, false] { e.setScissorRect(MTLScissorRect(x: (W - w) / 2, y: H / 2 - (top ? h : 0), width: w, height: h)); r.draw(e, l, at: at.offsetBy(dx: (top ? drift : -drift) * k, dy: 0)) }
        e.setScissorRect(MTLScissorRect(x: 0, y: 0, width: W, height: H))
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
    @AppStorage("phoilau") private var long = 0      // phơi sáng mấy giây, 0 = chụp thường
    @State private var exposed: Double?              // đang phơi: phần đã xong
    @State private var canDepth = false
    private enum Pair { case off, over, half }
    @State private var pair = Pair.off               // hai lần chụp trên một tấm: chồng lên nhau, hay mỗi lần nửa khung
    private var twice: Bool { pair != .off }
    /// Kiểu chụp hai tấm đang chọn giữ qua các lần đóng mở máy ảnh, chỉ về "tắt" khi tắt hẳn app (Sang, 2-1-2027). Tấm đầu chưa ghép thì vẫn bỏ.
    private static var kept = Pair.off
    @State private var first: Twice.Shot?            // tấm đầu đã chụp
    @State private var seen: UIImage?                // hình nhỏ của tấm đầu, đứng như khung ngắm
    @AppStorage("lientiep") private var burst = false      // chụp xong ở lại máy ảnh, ảnh tự lưu
    @Environment(Editor.self) private var m
    // kiểu chụp Máy phim
    @AppStorage("mayphim") private var film = false
    @AppStorage("tocdo") private var speed = 0             // nấc trên núm tốc độ, 0 = tự động
    @AppStorage("cuonphim") private var roll = 36          // số tấm còn lại trong cuộn
    @AppStorage("dalenphim") private var wound = true
    @State private var early = false             // đã gạt cần ngay sau khi chụp, lúc ảnh còn đang về
    @State private var nudge = 0
    @AppStorage("tulenphim") private var autoWind = false
    @AppStorage("tiengmay2") private var sound = true
    @AppStorage("motkhung") private var plain = true      // ảnh gốc không HDR, xem Shooter.plain
    @AppStorage("phimlientiep") private var stay = true    // chụp xong ở lại máy, ảnh tự lưu
    @State private var turning: Int?                       // nấc đang xoay qua, chưa nhấc tay
    @State private var meter = Meter()           // kim đo sáng, ô nét: chỉ hai ô nhỏ đọc, cả màn không vẽ lại theo từng khung hình
    @State private var curtain = 0
    @State private var swing = 0
    @State private var left = 0
    @State private var waiting: Task<Void, Never>?
    @State private var fading: Task<Void, Never>?

    var body: some View {
        GeometryReader { o in
            // kiểu Máy phim: ô ngắm vừa khít tỉ lệ ảnh, cao hết phần còn lại giữa hai mặt máy
            let h = max(120, min(o.size.height - 44 - 6 - 28 - 54 - 5 - 136 - 8, (o.size.width - 22) / 0.75))
            VStack(spacing: 0) {
                if film { filmTop } else { head }
                // giữ nguyên một chỗ trong cây giao diện để khung ngắm không bị dựng lại khi đổi kiểu chụp
                VStack(spacing: 0) {
                    sight.frame(width: film ? h * 0.75 : nil, height: film ? h : nil).clipShape(RoundedRectangle(cornerRadius: film ? 3 : 0))
                    if film { Readout(speed: turning.map { SpeedDial.marks[$0] } ?? exposed.map { String(format: "%.0fs", ceil(Double(long) * (1 - $0))) } ?? SpeedDial.marks[dial], meter: meter, left: roll).frame(width: h * 0.75) }
                }.padding(film ? EdgeInsets(top: 6, leading: 6, bottom: 0, trailing: 6) : EdgeInsets()).background { if film { RoundedRectangle(cornerRadius: 12).fill(.black).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(LinearGradient(colors: [Color(white: 0.5), Color(white: 0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5) } } }
                    .frame(maxHeight: .infinity)
                if film { filmDeck } else { foot }
            }
        }
        .sheet(isPresented: Bindable(Store.shared).showing) { ProSheet() }      // màn hình mua của EditorView không hiện đè lên màn hình chụp được
        .statusBarHidden(film)
        .foregroundStyle(Theme.ink).tint(Theme.sun).background { if film { Leather().ignoresSafeArea() } else { Theme.bg.ignoresSafeArea() } }
        .onAppear {
            pick(start); let v = finder; v.press = { press() }
            pair = Self.kept
            shooter.onFrame = { s, b in let f = Frame(s: s, b: b); DispatchQueue.main.async { v.show(f.s, f.b) } }
            shooter.onStops = { stops = $0; zoom = $1 }; shooter.onDepth = { canDepth = $0 }; shooter.setPortrait(portrait && long == 0); shooter.setLong(long > 0); shooter.onLong = { if exposed != nil { exposed = $0 } }; readyFilm(); shooter.onMeter = { e in if abs(e - meter.ev) > 0.04 { meter.ev = e } }; shooter.onFocus = { meter.sharp = !$0; finder.apart = $0 ? 9 : 0 }; shooter.onZoom = { z in let t = String(format: "%.1fx", z); if t != note { note = t; zoom = z }; if !pinching { zoom = z; fade() } }     // chụm: chỉ dựng lại màn khi số hiện ra đổi, không theo từng khung hình
            #if DEBUG
            if ProcessInfo.processInfo.environment["NF_TIENG"] != nil { Clack.gauge() }
            if let s = Demo.source { stops = [0.5, 1, 2, 5]; canDepth = true; Task { while !Task.isCancelled { shooter.demo(first == nil ? s : Demo.second ?? s); try? await Task.sleep(for: .milliseconds(250)) } }; return }
            #endif
            shooter.start { ok in DispatchQueue.main.async { denied = !ok } }
        }
        .onDisappear { waiting?.cancel(); Self.kept = pair; if let f = first { try? FileManager.default.removeItem(at: f.url) }; shooter.close(); Clack.stop(); finder.press = nil; UIApplication.shared.isIdleTimerDisabled = false }
        // hẹn giờ 10 giây rồi phơi 20 giây là đủ lâu để màn hình tự khóa, khi đó tấm đang phơi bị mất
        .onChange(of: left > 0 || exposed != nil) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onChange(of: phase) { _, p in if p == .active { shooter.start { _ in }; if film { Clack.start() } } else if p == .background { shooter.stop(); Clack.stop() } }
    }
    private struct Frame: @unchecked Sendable { let s: Source, b: CVPixelBuffer? }

    private var head: some View {
        HStack {
            round("xmark", "Đóng") { waiting?.cancel(); shooter.stop(); done(nil, cam, false) }
            if canDepth {
                round("person.and.background.dotted", "Chân dung") { if long > 0 { portrait = true; long = 0; shooter.setLong(false) } else { portrait.toggle() }; shooter.setPortrait(portrait); note = tr(portrait ? "Chân dung: xóa phông" : "Tắt chân dung"); fade() }
                    .foregroundStyle(portrait && long == 0 ? Theme.sun : Theme.ink).accessibilityValue(tr(portrait && long == 0 ? "Bật" : "Tắt"))
            } else { Color.clear.frame(width: 46, height: 46) }
            Spacer(); Text(shotTitle).font(.system(size: 17, weight: .semibold)); Spacer()
            Button { delay = delay == 0 ? 3 : delay == 3 ? 10 : 0; Haptic.tick(); note = delay == 0 ? tr("Tắt hẹn giờ") : tr("Hẹn giờ %ld giây", delay); fade() } label: {
                HStack(spacing: 2) { Image(systemName: "timer").font(.system(size: delay == 0 ? 18 : 15, weight: .medium)); if delay > 0 { Text("\(delay)").font(.system(size: 14, weight: .semibold)) } }
                    .frame(width: 46, height: 46).background(Theme.up.opacity(0.6), in: Circle()).foregroundStyle(delay == 0 ? Theme.ink : Theme.sun)
            }.accessibilityLabel("Hẹn giờ").accessibilityValue(delay == 0 ? tr("Tắt") : tr("%ld giây", delay))
            round(flash ? "bolt.fill" : "bolt.slash", flash ? "Tắt đèn flash" : "Bật đèn flash") { flash.toggle() }.foregroundStyle(flash ? Theme.sun : Theme.ink)
        }.padding(.horizontal, 14).padding(.vertical, 6)
    }
    private var sight: some View {
        GeometryReader { g in
            ZStack {
                FinderView(view: finder).accessibilityLabel("Khung ngắm")
                if let mark { Circle().stroke(Theme.sun, lineWidth: 1.5).frame(width: 74, height: 74).position(mark).transition(.opacity) }
                if let note { Text(note).font(.system(size: 16, weight: .semibold)).monospacedDigit().padding(.horizontal, 15).padding(.vertical, 8).background(.black.opacity(0.6), in: Capsule()).frame(maxHeight: .infinity, alignment: .top).padding(.top, pair == .half ? (film ? 156 : 146) : twice ? 78 : 14) }
                if left > 0 { Text("\(left)").font(.system(size: 110, weight: .semibold, design: .rounded)).monospacedDigit().shadow(color: .black.opacity(0.5), radius: 12).contentTransition(.numericText()).allowsHitTesting(false) }
                if !film && stops.count > 1 && exposed == nil { zoomBar.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10) }
                if !film || twice { twiceButton.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(film ? 20 : 10).opacity(exposed == nil ? 1 : 0) }
                if pair == .half { halves.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(film ? 20 : 10).padding(.top, 54).allowsHitTesting(false) }
                if film { FocusScreen(meter: meter); Curtain(run: curtain) }
                if twice && left == 0 && exposed == nil && !busy { steps.frame(maxHeight: .infinity, alignment: .bottom).padding(.horizontal, 16).padding(.bottom, film ? 24 : 84).allowsHitTesting(false).transition(.opacity) }
                if !film {
                longButton.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 10).padding(.bottom, 10).opacity(exposed == nil ? 1 : 0)
                burstButton.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 10).padding(.bottom, 10).opacity(exposed == nil ? 1 : 0)
                filmButton.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.trailing, 10).padding(.top, 10).opacity(exposed == nil ? 1 : 0)
                }
                if blink { Color.black }
                if denied { VStack(spacing: 12) { Text("Nắng Film chưa được dùng máy ảnh.").font(.system(size: 16, weight: .medium)); Button { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } label: { Text("Mở Cài đặt").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.bg) }.buttonStyle(.borderedProminent).tint(Theme.sun) } }
            }.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 14).onChanged { d in
                if pinching { return }
                if abs(d.translation.height) > abs(d.translation.width) || bias0 != nil {
                    if bias0 == nil { bias0 = bias }; bias = min(2, max(-2, bias0! - Float(d.translation.height / 150))); if abs(bias) < 0.08 { bias = 0 }
                    shooter.bias(bias); note = tr("Độ sáng %+.1f", Double(bias))
                }
            }.onEnded { d in if bias0 != nil { bias0 = nil; fade() } else if !pinching && abs(d.translation.width) > 40 { step(d.translation.width < 0 ? 1 : -1) } })
            .simultaneousGesture(MagnifyGesture().onChanged { v in if !pinching { pinching = true; shooter.zoomBegan() }; shooter.zoom(v.magnification) }.onEnded { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pinching = false; note = nil } })
            .simultaneousGesture(SpatialTapGesture().onEnded { t in
                let w = min(g.size.width, g.size.height * 0.75), h = w / 0.75, x = (t.location.x - (g.size.width - w) / 2) / w, y = (t.location.y - (g.size.height - h) / 2) / h
                if (0...1).contains(x) && (0...1).contains(y) { shooter.focus(CGPoint(x: x, y: y)); if bias != 0 { bias = 0; shooter.bias(0) }; Haptic.tick(); mark = t.location; Task { try? await Task.sleep(for: .seconds(0.9)); withAnimation { mark = nil } } }
            })
        }
    }
    @ViewBuilder private var foot: some View {
        ScrollViewReader { sv in
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(Catalog.cams) { c in Button { pick(c.id) } label: { Chip(t: c.n, on: c.id == cam, pro: c.p != 0) }.buttonStyle(.plain).id(c.id) } }.padding(.horizontal, 14) }
                .onChange(of: cam) { _, v in withAnimation(.snappy) { sv.scrollTo(v, anchor: .center) } }
        }.frame(height: 36).padding(.vertical, 12)
        HStack {
            if burst && (m.lastShot != nil || m.rolling > 0) { lastButton } else { round("photo.on.rectangle", "Mở thư viện ảnh") { waiting?.cancel(); shooter.stop(); library() } }; Spacer()
            Button { press() } label: {
                RoundedRectangle(cornerRadius: exposed == nil ? 33 : 7).fill(Theme.sun).frame(width: exposed == nil ? 66 : 28, height: exposed == nil ? 66 : 28).frame(width: 66, height: 66).padding(5)
                    .overlay { Circle().stroke(Theme.ink.opacity(exposed == nil ? 1 : 0.25), lineWidth: 4); if let exposed { Circle().trim(from: 0, to: exposed).stroke(Theme.sun, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.1), value: exposed) } }
                    .opacity(busy && exposed == nil ? 0.5 : 1).contentShape(Circle())
            }.disabled(busy && exposed == nil || denied).accessibilityLabel(tr(exposed == nil ? "Chụp" : "Dừng phơi sáng"))
            Spacer(); round("arrow.triangle.2.circlepath.camera", "Đổi máy trước, sau") { bias = 0; shooter.swap() }
        }.padding(.horizontal, 34).padding(.bottom, 14)
    }

    // MARK: kiểu chụp Máy phim

    private var dial: Int { switch long { case 0: speed; case 3: 7; case 8: 8; default: 9 } }
    private var stay1: Bool { film ? stay : burst }
    /// Nút sang kiểu Máy phim, chỉ có ở màn hình chụp gọn.
    private var filmButton: some View {
        Button { Haptic.tick(); setFilm(true) } label: { named("camera.aperture", tr("Máy phim"), on: false) }.buttonStyle(.plain).accessibilityLabel("Kiểu chụp Máy phim")
    }
    private func setFilm(_ on: Bool) {
        withAnimation(.easeInOut(duration: 0.25)) { film = on }; note = nil; readyFilm()
        if on && stay { Task { _ = await PHPhotoLibrary.requestAuthorization(for: .addOnly) } }      // chụp xong ở lại máy thì ảnh phải tự lưu được
    }
    /// Đặt máy ảnh theo kiểu chụp đang dùng.
    private func readyFilm() {
        finder.snappy = film; finder.split = film ? FocusScreen.hole : nil; finder.apart = 0; Clack.on = sound
        shooter.speed(film && long == 0 && speed > 0 ? 1 / (Double(SpeedDial.marks[speed]) ?? 60) : nil); if film { Clack.start(); if Clack.faint { note = tr("Âm lượng iPhone đang nhỏ, vuốt mở Trung tâm điều khiển để tăng"); fade(2.5) } } else { Clack.stop() }
    }
    @discardableResult private func setDial(_ i: Int) -> Bool {
        turning = nil; let was = long
        if i > 6, !Store.shared.need() { note = nil; return false }      // phơi sáng thuộc Pro
        if i > 6 { long = [3, 8, 20][i - 7]; speed = 0 } else { long = 0; speed = i }
        if (was > 0) != (long > 0) { shooter.setLong(long > 0); shooter.setPortrait(portrait && long == 0) }
        readyFilm(); tellDial(i); fade(); return true
    }
    private func tellDial(_ i: Int) { note = i == 0 ? tr("Tốc độ tự động") : i > 6 ? tr("Phơi sáng %ld giây, giữ chắc tay", [3, 8, 20][i - 7]) : tr("1/%@ giây", SpeedDial.marks[i]) }
    private func plate(_ i: String, _ l: String, on: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button { Clack.tick(); f() } label: { Image(systemName: i).font(.system(size: 16, weight: .medium)).frame(width: 42, height: 44).contentShape(Rectangle()) }.buttonStyle(KeyPress()).foregroundStyle(on ? Theme.sun : Theme.ink).accessibilityLabel(tr(l)).accessibilityValue(tr(on ? "Bật" : "Tắt"))
    }
    private var filmTop: some View {
        ZStack {
            HStack(spacing: 0) {
                plate("xmark", "Đóng") { waiting?.cancel(); shooter.stop(); done(nil, cam, false) }
                plate("timer", "Hẹn giờ", on: delay > 0) { delay = delay == 0 ? 3 : delay == 3 ? 10 : 0; note = delay == 0 ? tr("Tắt hẹn giờ") : tr("Hẹn giờ %ld giây", delay); fade() }
                plate(flash ? "bolt.fill" : "bolt.slash", "Đèn flash", on: flash) { flash.toggle(); note = tr(flash ? "Bật đèn flash" : "Tắt đèn flash"); fade() }
                Spacer()
                plate("sun.max", "Phơi sáng dài", on: long > 0) { let i = dial < 7 ? 7 : dial == 9 ? 0 : dial + 1; if setDial(i) { tellDial(i); fade() } }.disabled(busy)
                filmMenu
            }.padding(.horizontal, 4)
            Menu {
                ForEach(Catalog.cams) { c in Button { pick(c.id); Clack.tick() } label: { if c.id == cam { Label(menuName(c), systemImage: "checkmark") } else { Text(menuName(c)) } } }
                // đủ mọi màu film như ở dải Film khi chỉnh ảnh, không chỉ 10 máy
                Menu {
                    ForEach(Catalog.looks) { l in let id = "l:" + l.id; Button { pick(id); Clack.tick() } label: { let t = ProTag.shows(l.p != 0) ? l.title + "  PRO" : l.title; if id == cam { Label(t, systemImage: "checkmark") } else { Text(t) } } }
                } label: { Label(cam.hasPrefix("l:") ? tr("Màu film: %@", shotTitle) : tr("Màu film (%ld)", Catalog.looks.count), systemImage: "film") }
            } label: { FilmCard(name: shotTitle, colors: Catalog.cam(cam)?.tones ?? [Theme.sun, Theme.ink]) }.accessibilityLabel("Đổi film").accessibilityValue(shotTitle)
        }.frame(height: 44)
        .background { Color(white: 0.1).overlay(alignment: .bottom) { Color(white: 0.24).frame(height: 1) }.ignoresSafeArea(edges: .top) }
        .zIndex(1)
    }
    private var filmMenu: some View {
        Menu {
            Button { film = false; readyFilm() } label: { Label("Màn hình chụp gọn", systemImage: "camera") }
            Button { bias = 0; shooter.swap() } label: { Label("Đổi máy trước, sau", systemImage: "arrow.triangle.2.circlepath.camera") }
            Button { waiting?.cancel(); shooter.stop(); library() } label: { Label("Mở thư viện ảnh", systemImage: "photo.on.rectangle") }
            Menu { pairItems } label: { Label("Hai ảnh trên một tấm", systemImage: "square.on.square") }
            Toggle(isOn: Binding(get: { stay }, set: { stay = $0; note = tr($0 ? "Chụp xong tự lưu vào Ảnh" : "Chụp xong mở ảnh để chỉnh"); fade() })) { Label("Chụp xong tự lưu vào Ảnh", systemImage: "square.stack") }
            Toggle(isOn: Binding(get: { plain }, set: { plain = $0; shooter.setPlain() })) { Label("Sáng tối tự nhiên", systemImage: "camera.filters") }
            if canDepth { Toggle(isOn: Binding(get: { portrait && long == 0 }, set: { portrait = $0; if $0 && long > 0 { setDial(0) }; shooter.setPortrait($0) })) { Label("Chân dung", systemImage: "person.and.background.dotted") } }
            Toggle(isOn: Binding(get: { sound }, set: { sound = $0; Clack.on = $0 })) { Label("Tiếng máy", systemImage: "speaker.wave.2") }
            Button { sound = true; Clack.on = true; note = Clack.report(); fade(5) } label: { Label("Thử tiếng máy", systemImage: "waveform") }
            // số bản, chạm là chép để gửi
            Button { let i = Bundle.main.infoDictionary ?? [:]; UIPasteboard.general.string = "\(i["CFBundleDisplayName"] as? String ?? "") \(i["CFBundleShortVersionString"] as? String ?? "") (\(i["CFBundleVersion"] as? String ?? ""))"; note = tr("Đã chép"); fade() } label: { Label(tr("Thông tin: bản %@", Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""), systemImage: "info.circle") }
        } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 44).background { KeyCap() }.contentShape(Rectangle()) }.foregroundStyle(Theme.ink).accessibilityLabel("Tùy chọn khác")
    }
    private func menuName(_ c: Camera) -> String { ProTag.shows(c.p != 0) ? c.title + "  PRO" : c.title }
    private static let biases = stride(from: -2.0, through: 2.0, by: 0.5).map { Float($0) }
    private var filmDeck: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Knurl(name: "Độ sáng", marks: Self.biases.map { $0 == 0 ? "0" : String(format: $0.truncatingRemainder(dividingBy: 1) == 0 ? "%+.0f" : "%+.1f", $0) }, at: Self.biases.indices.min { abs(Self.biases[$0] - bias) < abs(Self.biases[$1] - bias) } ?? 4) { bias = Self.biases[$0]; shooter.bias(bias) }
                let L = stops.isEmpty ? [1] : stops
                Knurl(name: "Ống kính", marks: L.map { String(format: ($0 * 10).rounded().truncatingRemainder(dividingBy: 10) == 0 ? "%.0fx" : "%.1fx", $0) }, at: L.indices.min { abs(L[$0] - zoom) < abs(L[$1] - zoom) } ?? 0) { zoom = L[$0]; shooter.zoom(to: L[$0]) }
            }.padding(.horizontal, 12).padding(.vertical, 8).disabled(exposed != nil)
            Chrome.steel.frame(height: 5)
            ZStack(alignment: .topLeading) {
                SpeedDial(at: dial, told: { turning = $0; tellDial($0) }, turn: setDial).scaleEffect(0.85, anchor: .topLeading).offset(x: 12, y: 7).disabled(busy)
                Rectangle().fill(Chrome.red).frame(width: 2.5, height: 10).offset(x: 56.7, y: -5)
                GeometryReader { g in
                    WindLever(left: roll, slack: early || (wound && !(busy && exposed == nil)), swing: swing, nudge: nudge) { if wound { early = true } else { wound = true } }.scaleEffect(WindLever.scale, anchor: .topTrailing).offset(x: g.size.width - WindLever.size.width, y: 5)
                    ReleaseButton(exposed: exposed, press: press).scaleEffect(0.88).position(x: g.size.width * 0.465, y: 50).disabled(denied).accessibilityLabel(tr(exposed == nil ? "Chụp" : "Dừng phơi sáng"))
                    if m.lastShot != nil || m.rolling > 0 { lastButton.scaleEffect(0.8).position(x: g.size.width * 0.465, y: 113) }
                }
                Button { autoWind.toggle(); Clack.tick(); if autoWind && !wound && !busy { windNow() } } label: {
                    HStack(spacing: 7) { Text("Tự lên phim").font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize(); Capsule().fill(Color(white: 0.05)).strokeBorder(Color(white: 0.38), lineWidth: 1).frame(width: 32, height: 19).overlay(alignment: autoWind ? .trailing : .leading) { Circle().fill(autoWind ? AnyShapeStyle(Theme.sun) : AnyShapeStyle(Chrome.shine)).frame(width: 13, height: 13).shadow(color: .black, radius: 1, y: 1).padding(3) }.animation(.snappy(duration: 0.16), value: autoWind) }.frame(height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Theme.ink).offset(x: 14, y: 95).accessibilityValue(tr(autoWind ? "Bật" : "Tắt"))
            }.frame(height: 136).frame(maxWidth: .infinity)
        }
    }
    private func key() { if film { Clack.tick() } else { Haptic.tick() } }
    private func windNow() { swing += 1; wound = true }
    /// Phim vừa chạy qua một tấm. Tay nhanh đã gạt cần rồi thì thôi.
    private func used() { wound = early; early = false; if autoWind && !wound { windNow() } }
    /// Một tấm đã chụp xong: trừ vào cuộn, chờ lên phim.
    private func spend() {
        roll -= 1; if roll <= 0 { roll = 36; note = tr("Hết cuộn, đã lắp cuộn mới"); fade() }
        used()
    }


    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View {
        Button(action: { Haptic.tick(); f() }) { Image(systemName: i).font(.system(size: 18, weight: .medium)).frame(width: 46, height: 46).background(Theme.up.opacity(0.6), in: Circle()) }.accessibilityLabel(tr(l))
    }
    /// Máy đang chọn là một máy ("nang") hay một màu film ("l:<id>").
    private var shotTitle: String { cam.hasPrefix("l:") ? Catalog.look(String(cam.dropFirst(2))).title : Catalog.cam(cam)?.title ?? "" }
    private var shotPro: Bool { cam.hasPrefix("l:") ? Catalog.look(String(cam.dropFirst(2))).p != 0 : Catalog.cam(cam)?.p ?? 0 != 0 }
    private func pick(_ id: String) { cam = id; var p = Params(); p.use(shot: id); p.frame = 0; finder.params = p }
    private func step(_ d: Int) {
        let L = Catalog.cams, i = L.firstIndex { $0.id == cam } ?? 0; pick(L[(i + d + L.count) % L.count].id); Haptic.tap(); note = shotTitle; fade()
    }
    /// Lời báo tự tắt. Không nói bao lâu thì theo độ dài chữ: báo một hai chữ (nấc tốc độ, số zoom) 0,8 giây, câu dài đủ lâu để đọc kịp.
    private func fade(_ t: Double? = nil) {
        let n = note?.split(separator: " ").count ?? 0, s = t ?? (n <= 2 ? 0.8 : max(1.6, Double(n) * 0.28))
        fading?.cancel(); fading = Task { try? await Task.sleep(for: .seconds(s)); if !Task.isCancelled { note = nil } } }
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
        if exposed != nil { shooter.endLong(); if !film { Haptic.tap() }; return }
        if busy || denied { return }
        if left > 0 { waiting?.cancel(); left = 0; key(); return }
        // máy Pro thì cứ ngắm thử thoải mái. Chỉ hỏi mua khi tấm này sẽ tự lưu thẳng vào Ảnh, còn lại thì hỏi lúc bấm Lưu.
        if long > 0 || stay1 && shotPro, !Store.shared.need() { return }
        if film && !wound { Clack.dead(); nudge += 1; note = tr("Gạt hoặc chạm cần để lên phim"); fade(); return }
        early = false; if delay == 0 { snap(); return }
        left = delay
        waiting = Task {
            while left > 0 { key(); try? await Task.sleep(for: .seconds(1)); if Task.isCancelled { left = 0; return }; withAnimation(.snappy) { left -= 1 } }
            snap()
        }
    }
    /// Tấm chụp gần nhất, chạm để mở ra chỉnh.
    private var lastButton: some View {
        Button { guard m.lastShot != nil else { return }; key(); waiting?.cancel(); shooter.stop(); done(nil, cam, false); m.openLast() } label: {
            ZStack {
                if let l = m.lastShot { Image(uiImage: l.thumb).resizable().scaledToFill().frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11)).overlay { RoundedRectangle(cornerRadius: 11).stroke(Theme.ink.opacity(0.7), lineWidth: 1.5) } } else { RoundedRectangle(cornerRadius: 11).fill(Theme.up.opacity(0.6)) }
                if m.rolling > 0 { ProgressView().tint(Theme.ink).frame(width: 46, height: 46).background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 11)) }
            }.frame(width: 46, height: 46).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(m.lastShot == nil).accessibilityLabel("Mở ảnh vừa chụp").accessibilityValue(m.rolling > 0 ? tr("Đang tráng ảnh…") : "")
    }
    /// Nút trong khung ngắm có kèm tên: chỉ có hình thì người dùng không đoán ra.
    private func named(_ icon: String, _ name: String, on: Bool) -> some View {
        VStack(spacing: 2) { Image(systemName: icon).font(.system(size: 16, weight: .medium)); Text(name).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize() }
            .frame(minWidth: 58, minHeight: 46).padding(.horizontal, 5).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 13)).foregroundStyle(on ? Theme.sun : Theme.ink).contentShape(Rectangle())
    }
    @ViewBuilder private var pairItems: some View {
        if first != nil { Button(role: .destructive) { Haptic.tick(); drop1(); note = tr("Đã bỏ tấm thứ nhất, chụp lại"); fade() } label: { Label("Chụp lại tấm thứ nhất", systemImage: "arrow.uturn.backward") } }
        Button { setPair(.over) } label: { Text("Chụp chồng"); Text("Hai cảnh đè lên nhau"); Image(systemName: "square.on.square") }
        Button { setPair(.half) } label: { Text("Nửa khung"); Text("Hai ảnh dọc cạnh nhau"); Image(systemName: "rectangle.split.2x1") }
        if twice { Button { setPair(.off) } label: { Label("Tắt, chụp từng ảnh", systemImage: "xmark") } }
    }
    private var twiceButton: some View {
        let n = first == nil ? 1 : 2, s = pair == .off ? tr("Hai ảnh") : pair == .over ? tr("Chồng %ld/2", n) : tr("Nửa %ld/2", n)
        return Menu { pairItems } label: { named(pair == .half ? "rectangle.split.2x1" : "square.on.square", s, on: twice) }
            .buttonStyle(.plain).disabled(busy).accessibilityLabel("Hai ảnh trên một tấm").accessibilityValue(twice ? s : tr("Tắt"))
    }
    /// Chỉ từng bước lúc chụp hai ảnh trên một tấm: đang ở tấm mấy, giờ làm gì.
    private var steps: some View {
        let second = first != nil, over = pair == .over
        let say = second ? (over ? "Chụp tấm thứ hai" : "Chụp nửa thứ hai") : (over ? "Chụp tấm thứ nhất" : "Chụp nửa thứ nhất")
        let hint = film && !wound ? "Gạt hoặc chạm cần để lên phim" : second ? (over ? "Tấm đầu đang hiện mờ để bạn canh. Chụp xong app tự ghép." : "Chụp xong app tự ghép hai nửa thành một ảnh.")
            : over ? "Chỗ tối của tấm này sẽ hiện rõ tấm sau, nên chụp ngược sáng rất hợp." : "Hai ảnh dọc sẽ nằm cạnh nhau trên một tấm."
        return HStack(spacing: 11) {
            HStack(spacing: 4) { ForEach(0..<2, id: \.self) { i in Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(i == (second ? 1 : 0) ? Chrome.ink : Theme.ink.opacity(0.7)).frame(width: 23, height: 23).background(i == (second ? 1 : 0) ? Theme.sun : .white.opacity(0.16), in: Circle()) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(tr(say)).font(.system(size: 15, weight: .semibold))
                Text(tr(hint)).font(.system(size: 13)).foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.horizontal, 13).padding(.vertical, 9).background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 14)).frame(maxWidth: 340)
            .animation(.easeOut(duration: 0.2), value: second).accessibilityElement(children: .combine)
    }
    /// Hình nhỏ của tấm nửa khung: nửa nào đã chụp, nửa nào đang chờ.
    private var halves: some View {
        HStack(spacing: 3) {
            ZStack { if let seen { Image(uiImage: seen).resizable().scaledToFill().frame(width: 45, height: 60).clipShape(RoundedRectangle(cornerRadius: 3)) } else { RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.sun, lineWidth: 2) } }.frame(width: 45, height: 60)
            RoundedRectangle(cornerRadius: 3).strokeBorder(first == nil ? Theme.ink.opacity(0.3) : Theme.sun, lineWidth: first == nil ? 1.5 : 2).frame(width: 45, height: 60)
        }.padding(4).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
    }
    private func setPair(_ p: Pair) {
        key(); if p != pair { drop1() }; pair = p
        if p == .off { note = tr("Chụp từng ảnh như thường"); fade() } else { note = nil }
    }
    private func drop1() { if let f = first { try? FileManager.default.removeItem(at: f.url) }; first = nil; seen = nil; shooter.setUnder(nil) }
    /// Một lần phơi đã xong. Đang chụp chồng thì giữ tấm đầu lại, có tấm thứ hai mới ghép thành ảnh.
    private func arrived(_ u: URL, _ turn: Int, _ depth: Bool) {
        guard twice else { took(u, depth); return }
        guard let a = first else {
            // cất ở thư mục tạm: kho ảnh của app tự dọn những file không thuộc ảnh đang mở
            let t = FileManager.default.temporaryDirectory.appendingPathComponent("chong-dau.\(u.pathExtension)"); try? FileManager.default.removeItem(at: t)
            guard (try? FileManager.default.moveItem(at: u, to: t)) != nil else { note = tr("Chưa chụp được, thử lại nhé"); fade(); return }
            let s = Twice.Shot(url: t, turn: turn); first = s
            if pair == .over { early = false; shooter.setUnder(s); return }
            Task { seen = await Task.detached { () -> UIImage? in
                let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 260]
                guard let q = CGImageSourceCreateWithURL(t as CFURL, nil), let g = CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary) else { return nil }
                return UIImage(cgImage: g, scale: 1, orientation: [90: .left, 180: .down, 270: .right][((turn % 360) + 360) % 360] ?? .up)
            }.value }
            // máy nửa khung thật phải lên phim giữa hai nửa
            if film { used() }
            return
        }
        busy = true; note = tr("Đang ghép hai tấm…"); let half = pair == .half
        Task {
            let k = await Task.detached(priority: .userInitiated) { () -> URL? in let b = Twice.Shot(url: u, turn: turn); guard let m = half ? Twice.half(a, b) : Twice.merge(a, b) else { return nil }; defer { try? FileManager.default.removeItem(at: m) }; return try? Editor.keep(m) }.value
            busy = false; note = nil
            // chưa ghép được thì vẫn còn tấm đầu, chụp lại tấm sau là xong
            guard let k else { try? FileManager.default.removeItem(at: u); note = tr("Chưa ghép được, chụp lại tấm thứ hai nhé"); fade(); return }
            try? FileManager.default.removeItem(at: u); drop1(); took(k, false)
        }
    }
    private var burstButton: some View {
        Button {
            Haptic.tick()
            if burst { burst = false; note = tr("Chụp xong mở ảnh để chỉnh"); fade(); return }
            Task {
                let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                if ok == .authorized || ok == .limited { burst = true; note = tr("Chụp liên tiếp, ảnh tự lưu vào Ảnh") } else { note = tr("Cần cho phép lưu vào Ảnh trong Cài đặt") }; fade()
            }
        } label: {
            named(burst ? "square.stack.fill" : "square.stack", tr("Liên tiếp"), on: burst)
        }.buttonStyle(.plain).accessibilityLabel("Chụp liên tiếp").accessibilityValue(tr(burst ? "Bật" : "Tắt"))
    }
    /// Có ảnh rồi: mở ra chỉnh, hoặc ở lại chụp tiếp.
    private func took(_ u: URL, _ depth: Bool) {
        let ok = PHPhotoLibrary.authorizationStatus(for: .addOnly)      // quyền có thể bị tắt sau này: khi đó mở ảnh ra như thường
        if film { spend() }
        if stay1 && (ok == .authorized || ok == .limited) { m.develop(u, camera: cam, portrait: depth) } else { shooter.stop(); done(u, cam, depth) }
    }
    /// Phơi sáng: chạm để đổi 3, 8, 20 giây rồi tắt.
    private var longButton: some View {
        Button {
            if long == 0, !Store.shared.need() { return }      // phơi sáng thuộc Pro
            long = long == 0 ? 3 : long == 3 ? 8 : long == 8 ? 20 : 0; Haptic.tick(); shooter.setLong(long > 0); shooter.setPortrait(portrait && long == 0)
            note = long == 0 ? tr("Tắt phơi sáng") : tr("Phơi sáng %ld giây, giữ chắc tay", long); fade()
        } label: {
            named("timelapse", long == 0 ? tr("Phơi sáng") : tr("%ld giây", long), on: long > 0).overlay(alignment: .topTrailing) { if ProTag.shows(true) { ProTag().offset(x: 4, y: -5) } }
        }.buttonStyle(.plain).accessibilityLabel("Phơi sáng dài").accessibilityValue(long == 0 ? tr("Tắt") : tr("%ld giây", long))
    }
    private func snap() {
        #if DEBUG
        if twice, let s = first == nil ? Demo.source : Demo.second ?? Demo.source, let f = s.url, let u = try? Editor.keep(f) { if film { curtain += 1; Clack.shutter() }; arrived(u, 0, false); return }
        if film, Demo.source != nil { curtain += 1; Clack.shutter(); spend(); return }      // máy giả lập không có máy ảnh: chỉ thử phần thao tác
        #endif
        if long > 0 {
            busy = true; exposed = 0; if film { Clack.open() } else { Haptic.done() }
            shooter.expose(Double(long)) { u in DispatchQueue.main.async { busy = false; exposed = nil; if film { Clack.shut() }; if let u { if !film { Haptic.done() }; arrived(u, shooter.turned, false) } else { note = tr("Chưa chụp được, thử lại nhé"); fade() } } }
            return
        }
        busy = true; let own = film && sound      // máy nào không cho tắt tiếng chụp của iPhone thì hai tiếng cùng kêu
        if film { curtain += 1; let soft = speed == 6 || shooter.slow; shooter.onTaken = soft ? { Clack.drop() } : nil; Clack.shutter(sound: own, soft: soft) } else { Haptic.done(); blink = true; withAnimation(.easeOut(duration: 0.22)) { blink = false } }
        shooter.shoot(flash: flash, hush: own) { u in DispatchQueue.main.async { busy = false; if let u { arrived(u, shooter.turned, portrait && canDepth) } else { note = tr("Chưa chụp được, thử lại nhé"); fade() } } }
    }
}

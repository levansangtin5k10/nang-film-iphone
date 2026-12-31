import MetalKit
import SwiftUI

struct Stage: UIViewRepresentable {
    @Environment(Editor.self) private var model
    func makeUIView(context: Context) -> StageView { let v = StageView(model); model.stage = v; return v }
    func updateUIView(_ v: StageView, context: Context) {}
}

/// Khung xem ảnh: vẽ thẳng bằng Metal và nhận mọi thao tác chạm.
///
/// Máy ảnh, Film: kéo ngang lật sang màu kế tiếp theo ngón tay, kéo dọc chỉnh độ đậm film.
/// Thẻ có thanh trượt: kéo ngang chỉnh giá trị, kéo dọc chọn công cụ.
/// Xóa phông: kéo ngang chỉnh độ mờ, chạm vào người hay vật để giữ nét.
/// Điểm sáng: chạm đặt vùng, kéo để dời, chụm để đổi cỡ. Cắt: kéo, chụm, xoay hai ngón.
/// Mọi thẻ: giữ để xem ảnh gốc, chụm để phóng, chạm đúp phóng nhanh, chạm hai ngón để hoàn tác.
final class StageView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    private unowned let model: Editor
    private var rA = Renderer(), rB = Renderer()
    private func renderer() -> Renderer { let r = Renderer(); r.live = true; r.baked = { [weak self] in self?.dirty = true; self?.stale = true; self?.wake() }; return r }
    /// Tay đang kéo hay ảnh đang lật: việc phụ phía sau nên nhường máy.
    var handling: Bool { active || flip != nil }
    private var source: Source?
    private var current: Layer?, previous: Layer?, coming: Layer?, plain: Layer?
    private var plainKey: Params?
    private var peeking = false                   // đang hiện bản xem trước của ảnh sắp mở, chưa theo thông số nào
    private var dirty = false, stale = false, wantFade = false, fadeStart: CFTimeInterval = 0, fadeLong = 0.28
    private var drawn: (mold: Geometry, frame: Int, cap: String, side: CGFloat, rough: Bool)?      // khung hình vừa dựng: đổi độ nét thì tan dần sang, không nhảy
    private var active = false, awakeUntil: CFTimeInterval = 0
    private let gate = DispatchSemaphore(value: 2)
    // phóng ảnh
    private var zoom: CGFloat = 1, pan = CGPoint.zero, zoomTo: Glide?
    /// Lò xo tắt dần, tính theo thời gian thật nên chạy như nhau ở 60 và 120 hình một giây.
    private struct Spring {
        var v: CGFloat = 0
        mutating func pull(_ x: CGFloat, to t: CGFloat, _ w: CGFloat, _ dt: CGFloat) -> CGFloat { let y = x - t, c = v + w * y, e = exp(-w * dt); v = (v - w * c * dt) * e; return t + (y + c * dt) * e }
    }
    private struct Glide { var zoom: CGFloat, pan: CGPoint, w: CGFloat = 17, z = Spring(), x = Spring(), y = Spring() }
    private var last: CFTimeInterval = 0
    private var beat: CFTimeInterval = 0          // khung hình trước trong lúc tay đang kéo, để đo tốc độ
    private let levels: [CGFloat] = [1, 0.8, 0.62]
    private var level = 0, ceiling = 0, lowered = false, times: [Double] = []      // ceiling: nấc từng quá tải, không quay lại
    // lật màu
    private struct Flip { var id: String, dir: CGFloat, x: CGFloat = 0, target: CGFloat? = nil, commit = false, s = Spring() }
    private var flip: Flip?
    private enum Mode { case none, flip, amount, value, menu, pan, spot, crop, corner }
    private var grab = (x: 0, y: 0)               // góc hay cạnh khung cắt đang nắm: -1, 0, 1 theo mỗi chiều
    private var close = false, held: Source?      // held: ảnh đang được giữ tay để xem gốc
    private var mode = Mode.none, v0: Float = 0, i0 = 0, start = Params(), panStart = CGPoint.zero
    private var pinchZoom: CGFloat = 1, pinchPan = CGPoint.zero, pinchAt = CGPoint.zero

    init(_ m: Editor) {
        model = m
        super.init(frame: .zero, device: GPU.chip)
        rA = renderer(); rB = renderer()
        delegate = self; colorPixelFormat = GPU.displayFormat; framebufferOnly = true; isPaused = true; enableSetNeedsDisplay = false
        preferredFramesPerSecond = 120; clearColor = MTLClearColor(red: 0.063, green: 0.049, blue: 0.043, alpha: 1)
        if let l = layer as? CAMetalLayer { l.colorspace = Photo.p3; l.maximumDrawableCount = 3 }
        isMultipleTouchEnabled = true; isAccessibilityElement = true; accessibilityLabel = tr("Ảnh đang chỉnh"); accessibilityHint = tr("Giữ để xem ảnh gốc")

        let pg = UIPanGestureRecognizer(target: self, action: #selector(onPan)); pg.maximumNumberOfTouches = 1
        let pi = UIPinchGestureRecognizer(target: self, action: #selector(onPinch)), ro = UIRotationGestureRecognizer(target: self, action: #selector(onRotate))
        let dt = UITapGestureRecognizer(target: self, action: #selector(onDouble)); dt.numberOfTapsRequired = 2
        let tt = UITapGestureRecognizer(target: self, action: #selector(onTwoTap)); tt.numberOfTouchesRequired = 2
        let st = UITapGestureRecognizer(target: self, action: #selector(onTap)); st.require(toFail: dt)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(onHold)); lp.minimumPressDuration = 0.3; lp.allowableMovement = 5      // kéo chậm không được thành giữ để xem ảnh gốc, ảnh sẽ chớp
        for g in [pg, pi, ro, dt, tt, st, lp] as [UIGestureRecognizer] { g.delegate = self; addGestureRecognizer(g) }
    }
    required init(coder: NSCoder) { fatalError() }

    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        (a is UIPinchGestureRecognizer && b is UIRotationGestureRecognizer) || (b is UIPinchGestureRecognizer && a is UIRotationGestureRecognizer)
    }

    // MARK: gọi từ Editor

    func load(_ s: Source, peek: Bool = false) { peeking = peek; source = s; rA = renderer(); rB = renderer(); current = nil; previous = nil; coming = nil; plain = nil; flip = nil; drawn = nil; ceiling = 0; zoom = 1; pan = .zero; model.comparing = true; wake() }
    /// Đã cân màu xong: ảnh gốc tan dần sang ảnh film.
    func ready() { model.comparing = false; previous = plain; current = nil; fadeLong = 0.28; fadeStart = CACurrentMediaTime(); dirty = true; wake(0.6) }
    /// Ảnh thật đã sẵn sàng sau bản chụp lúc rời app: tan dần từ bản đó sang.
    func swapIn(_ s: Source) { let old = plain; load(s); model.comparing = false; previous = old; fadeLong = 0.28; fadeStart = CACurrentMediaTime(); dirty = true; wake(0.6) }
    func crossfade() { wantFade = true }
    func changed(final: Bool = false) { if !final && !active { grabbed() }; dirty = true; active = !final; wake() }
    /// Bắt đầu một lần kéo: chỉ lúc này mới xét tăng lại độ nét. Giữa lúc kéo thì không đổi lên đổi xuống.
    private func grabbed() {
        if !lowered, times.count >= 30, level > ceiling, times.sorted()[times.count / 2] < budget * 0.4 { level -= 1 }
        times = []; lowered = false
    }
    private var budget: Double {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NF_CHAM"] != nil { return 0.05 }     // giả làm máy yếu: khung nào cũng quá giờ, để thử chỗ hạ độ nét
        #endif
        return window?.screen.maximumFramesPerSecond ?? 60 > 60 ? 11 : 14
    }
    /// Chủ thể vừa tách xong: ảnh tan dần sang bản đã xóa phông, không ngắt tay đang kéo.
    func refresh() { if !active { wantFade = true }; dirty = true; wake() }
    func tabChanged() { cancelFlip(); wake() }
    private func wake(_ t: CFTimeInterval = 0.25) { awakeUntil = max(awakeUntil, CACurrentMediaTime() + t); if isPaused { isPaused = false } }
    private func cancelFlip() { flip = nil; coming = nil }
    override func layoutSubviews() { super.layoutSubviews(); dirty = true; wake() }

    // MARK: vẽ

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { dirty = true; wake() }

    /// Cạnh dài cần dựng để ảnh vừa khít từng pixel màn hình.
    private func side(_ s: Source, _ p: Params) -> CGFloat { min(3000, max(200, whole(s, p) * (active ? levels[level] : 1))) }
    private func whole(_ s: Source, _ p: Params) -> CGFloat {
        let g = Geometry(p, source: s.size, maxSide: 1000), c = Overlay.frame(p, Double(g.width), Double(g.height)).0
        let k = min(drawableSize.width / c.width, drawableSize.height / c.height), z: CGFloat = !active && zoom > 1.25 ? min(2.5, zoom) : 1
        return min(3000, max(200, CGFloat(max(g.width, g.height)) * k * z))
    }
    private func fit(_ l: Layer) -> CGRect {
        let k = min(drawableSize.width / l.canvas.width, drawableSize.height / l.canvas.height) * zoom, w = l.canvas.width * k, h = l.canvas.height * k, s = contentScaleFactor
        return CGRect(x: (drawableSize.width - w) / 2 + pan.x * s, y: (drawableSize.height - h) / 2 + pan.y * s, width: w, height: h)
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        guard let s = source, drawableSize.width > 10 else { isPaused = true; return }
        guard gate.wait(timeout: .now()) == .success else { return }
        guard let cb = GPU.shared.queue.makeCommandBuffer() else { gate.signal(); return }
        let dt = last == 0 || now - last > 0.1 ? 1 / 120 : now - last; last = now; step(CGFloat(dt))
        let measured = dirty, dragging = active; if dragging && beat > 0 && now - beat < 0.25 { Pace.frame(now - beat) }; beat = dragging ? now : 0
        if model.comparing {
            var q = Params(); let p = peeking ? Params() : model.p; q.look = "goc"; q.amt = 0; q.neg = 0; q.ana = 0; q.shp = 0; q.depth = 0; q.grain = 0; q.vig = 0; q.hal = 0; q.dust = 0; q.lks = 0; q.date = false
            q.turn = p.turn; q.flip = p.flip; q.ratio = p.ratio; q.fr = p.fr; q.ang = p.ang; q.cz = p.cz; q.cx = p.cx; q.cy = p.cy; q.frame = p.frame; q.cap = p.cap
            if plainKey != q || plain == nil { plain = rB.encode(cb, s, q, maxSide: side(s, q), into: nil); plainKey = q }
        } else if dirty || current == nil {
            // khuôn ảnh vẫn thế mà độ nét đổi (hạ nấc cho kịp tay, thả tay về đủ nét): tan dần thật nhanh thay vì nhảy
            let q = model.p, size = side(s, q), mold = Geometry(q, source: s.size, maxSide: 1000), sharp = drawn.map { $0.mold == mold && $0.frame == q.frame && $0.cap == q.cap && (abs($0.side - size) > 2 || ($0.rough != active && q.focus != nil)) } ?? false
            if wantFade || (sharp && previous == nil), let c = current { previous = c; current = nil; fadeStart = now; fadeLong = wantFade ? 0.28 : 0.14; wake(0.35) }
            wantFade = false; drawn = (mold, q.frame, q.cap, size, active)
            rA.rough = active
            if let l = rA.encode(cb, s, q, maxSide: size, into: current, keepBases: 3, full: whole(s, q)) { current = l }
            dirty = false
            if rA.waiting { rA.waiting = false; model.prepareFocus(model.p.bs) }
        }
        if stale { stale = false; if let f = flip, let n = coming { let q = model.params(for: f.id); coming = rB.encode(cb, s, q, maxSide: side(s, q), into: n) ?? n } }      // bụi của màu đang lật tới vừa vẽ xong
        guard let d = currentDrawable, let rp = currentRenderPassDescriptor, let e = cb.makeRenderCommandEncoder(descriptor: rp) else { cb.commit(); gate.signal(); return }
        e.setRenderPipelineState(GPU.shared.layer8)
        let shown = model.comparing ? plain : current
        #if DEBUG
        if !model.comparing, let l = shown { Blink.frame(l, model.p, blurred: rA.blurred, fading: previous != nil) }
        #endif
        if let l = shown {
            let r = fit(l), t = min(1, (now - fadeStart) / fadeLong)
            if !model.comparing, let q = previous, t < 1 {
                rA.draw(e, q, at: fit(q)); rA.draw(e, l, at: r, alpha: Float(t * t * (3 - 2 * t))); wake(0.05)
            } else {
                if !model.comparing { previous = nil }
                rA.draw(e, l, at: r)
            }
            if !model.comparing, let f = flip, let n = coming {
                // mép lật chạy theo ngón tay
                let W = drawableSize.width, x = f.dir > 0 ? W - f.x : f.x, H = Int(drawableSize.height)
                let a = Int(max(0, min(W, f.dir > 0 ? x : 0))), b = Int(max(0, min(W, f.dir > 0 ? W : x)))
                if b > a {
                    e.setScissorRect(MTLScissorRect(x: a, y: 0, width: b - a, height: H)); clearStrip(e); rB.draw(e, n, at: fit(n))
                    e.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(W), height: H))
                }
            }
            report(r, l)
        }
        e.endEncoding(); cb.present(d)
        let g = gate, me = Weak(self)
        cb.addCompletedHandler { c in
            g.signal(); let ms = (c.gpuEndTime - c.gpuStartTime) * 1000
            if measured { DispatchQueue.main.async { me.v?.done(ms, dragging) } }
        }
        cb.commit()
        if !dirty && flip?.target == nil && zoomTo == nil && !active && now > awakeUntil { isPaused = true }
    }
    private struct Weak: @unchecked Sendable { weak var v: StageView?; init(_ v: StageView) { self.v = v } }
    /// Khung khác cỡ (viền trắng, không viền): che phần ảnh cũ thò ra ngoài.
    private lazy var blank: Layer = { let l = Layer(photo: GPU.shared.r8([0], 1, 1)!); l.canvas = CGSize(width: 1, height: 1); l.rect = CGRect(x: 2, y: 2, width: 1, height: 1); l.paper = SIMD3(0.063, 0.049, 0.043); return l }()
    private func clearStrip(_ e: MTLRenderCommandEncoder) { rA.draw(e, blank, at: CGRect(x: -4, y: -4, width: drawableSize.width + 8, height: drawableSize.height + 8)) }

    private func done(_ ms: Double, _ dragging: Bool) {
        // máy đuối thì hạ cỡ ảnh trong lúc kéo, mỗi lần kéo chỉ hạ một lần để ảnh không nhấp nháy; thả tay là về đủ nét
        if dragging {
            times.append(ms)
            if times.count > 60 { times.removeFirst() }
            if !lowered, times.count >= 10, level < levels.count - 1 {
                let m = times.sorted()[times.count / 2]; if m > budget { level = m > budget * 1.7 ? levels.count - 1 : level + 1; ceiling = level; lowered = true; times = [] }
            }
        }
        // số ngày: đọc nền phía sau rồi chọn màu dễ nhìn
        if !active, model.p.date, let l = current, let s = source, !dirty {
            let ink = DateInk.measure(l, model.p, s); if ink?.key != rA.dateInk?.key { rA.dateInk = ink; rB.dateInk = ink; wantFade = true; dirty = true; wake() }
        }
    }
    private func report(_ r: CGRect, _ l: Layer) {
        let s = contentScaleFactor, kx = r.width / l.canvas.width / s, q = CGRect(x: r.minX / s + l.rect.minX * kx, y: r.minY / s + l.rect.minY * kx, width: l.rect.width * kx, height: l.rect.height * kx)
        if abs(q.minX - model.photoRect.minX) + abs(q.minY - model.photoRect.minY) + abs(q.width - model.photoRect.width) + abs(q.height - model.photoRect.height) > 0.5 { DispatchQueue.main.async { self.model.photoRect = q } }
    }

    /// Các chuyển động tự chạy: thả tay lật nốt màu, phóng ảnh.
    private func step(_ dt: CGFloat) {
        if var f = flip, let t = f.target {
            f.x = f.s.pull(f.x, to: t, 19, dt)
            if abs(t - f.x) < 2 {
                if f.commit, let n = coming { swap(&rA, &rB); drawn?.rough = true; current = n; previous = nil; coming = nil; flip = nil; let id = f.id; let q = model.params(for: id); model.p = q; model.commit(); active = false } else { cancelFlip() }
            } else { flip = f }
            wake(0.1)
        }
        if var g = zoomTo {
            zoom = g.z.pull(zoom, to: g.zoom, g.w, dt); pan.x = g.x.pull(pan.x, to: g.pan.x, g.w, dt); pan.y = g.y.pull(pan.y, to: g.pan.y, g.w, dt); zoomTo = g
            if abs(g.zoom - zoom) < 0.003 && hypot(g.pan.x - pan.x, g.pan.y - pan.y) < 0.4 && hypot(g.x.v, g.y.v) < 12 { zoom = g.zoom; pan = g.pan; zoomTo = nil; if let s = source, let l = current, abs(side(s, model.p) - CGFloat(max(l.photo.width, l.photo.height))) > 2 { dirty = true } }
            wake(0.1)
        }
    }

    // MARK: thao tác chạm

    private func bounded(_ q: CGPoint, _ z: CGFloat) -> CGPoint {
        guard let l = current else { return .zero }
        let s = contentScaleFactor, k = min(drawableSize.width / l.canvas.width, drawableSize.height / l.canvas.height) * z / s
        let mx = max(0, (l.canvas.width * k - bounds.width) / 2), my = max(0, (l.canvas.height * k - bounds.height) / 2)
        return CGPoint(x: min(mx, max(-mx, q.x)), y: min(my, max(-my, q.y)))
    }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        // app bận giữa lúc đang kéo thì coi như nhấc tay, không để màn hình kẹt ở trạng thái đang kéo
        guard model.hasPhoto, model.busy == nil else { if mode != .none { end(.zero, .zero, max(200, bounds.width), false) }; return }
        let d = g.translation(in: self), W = max(200, bounds.width)
        switch g.state {
        case .began:
            let v = g.velocity(in: self), h = abs(v.x) > abs(v.y); close = (zoomTo?.zoom ?? zoom) > 1.02; if close { zoomTo = nil }; start = model.p; panStart = pan
            if model.tab == .spot { mode = .spot } else if model.tab == .crop { let q = g.location(in: self), d = g.translation(in: self); mode = corner(at: CGPoint(x: q.x - d.x, y: q.y - d.y)) ? .corner : .crop } else if close { mode = .pan }
            else if model.tab == .cam || model.tab == .film { mode = h ? .flip : .amount; v0 = model.p.amt } else if model.tool != nil { mode = h ? .value : .menu; v0 = model.tool.map { model.p[keyPath: $0.key] } ?? 0; i0 = model.toolIndex } else { mode = .none }
            if flip?.target != nil { finishFlipNow() }
            g.setTranslation(.zero, in: self); if mode == .spot { place(g.location(in: self)) }
        case .changed: move(d, W, g)
        case .ended, .cancelled, .failed:
            let v = g.velocity(in: self); end(d, v, W, g.state == .ended)
        default: break
        }
    }

    private func move(_ d: CGPoint, _ W: CGFloat, _ g: UIPanGestureRecognizer) {
        switch mode {
        case .flip:
            let dir: CGFloat = d.x < 0 ? 1 : -1
            if flip == nil || flip!.dir != dir {
                let L = model.strip, i = (model.stripIndex + Int(dir) + L.count) % L.count, id = L[i]; guard let s = source, let cb = GPU.shared.queue.makeCommandBuffer() else { return }
                let q = model.params(for: id); rB.dateInk = nil; rB.rough = true; rB.borrow(rA); coming = rB.encode(cb, s, q, maxSide: side(s, q), into: nil); cb.commit()
                flip = Flip(id: id, dir: dir); model.hud = model.name(id); Haptic.tick()
            }
            flip?.x = abs(d.x) * contentScaleFactor * 1.15; wake()
        case .amount:
            let v = min(1, max(0, v0 - Float(d.y / max(260, bounds.height) * 1.1))); if v != model.p.amt { if v == 0 || v == 1 { Haptic.tick() }; model.p.amt = v; model.syncLive(); model.hud = tr("Độ đậm film") + "  \(Int((v * 100).rounded()))"; changed() }
        case .value:
            guard let t = model.tool else { return }
            model.drag(v0 + Float(d.x / W) * (1 - t.lo) * 0.85); model.hud = tr(t.name) + "  \(Editor.text(model.p[keyPath: t.key], t))"
        case .menu:
            let n = model.tools.count, i = min(n - 1, max(0, i0 + Int((d.y / 34).rounded()))); if model.menu != i { if model.menu != nil { Haptic.tick() }; model.menu = i }
        case .pan:
            // kéo quá mép thì nặng tay dần, thả ra bật lại
            let q = CGPoint(x: panStart.x + d.x, y: panStart.y + d.y), b = bounded(q, zoom); func soft(_ a: CGFloat, _ m: CGFloat) -> CGFloat { let e = a - m; return m + (e < 0 ? -1 : 1) * (1 - 1 / (abs(e) * 0.55 / 260 + 1)) * 260 }
            pan = CGPoint(x: soft(q.x, b.x), y: soft(q.y, b.y)); wake()
        case .spot: place(g.location(in: self))
        case .crop:
            guard let s = source else { return }; let r = model.photoRect, q = Geometry(start, source: s.size, maxSide: 1000)
            model.p.cx = Float(q.offset.x - d.x / max(1, r.width) * q.span.width); model.p.cy = Float(q.offset.y - d.y / max(1, r.height) * q.span.height)
            let c = Geometry(model.p, source: s.size, maxSide: 1000).offset; model.p.cx = Float(c.x); model.p.cy = Float(c.y); changed()
        case .corner:
            let r = model.photoRect, w = max(1, r.width), h = max(1, r.height); var b = (x0: CGFloat(0), y0: CGFloat(0), x1: CGFloat(1), y1: CGFloat(1)); let least: CGFloat = 0.12
            if grab.x < 0 { b.x0 = min(1 - least, max(0, d.x / w)) } else if grab.x > 0 { b.x1 = max(least, min(1, 1 + d.x / w)) }
            if grab.y < 0 { b.y0 = min(1 - least, max(0, d.y / h)) } else if grab.y > 0 { b.y1 = max(least, min(1, 1 + d.y / h)) }
            if model.p.ratio != 0 && model.p.ratio != Ratio.free {      // đang khóa tỉ lệ: hai chiều co như nhau
                let k = min(b.x1 - b.x0, b.y1 - b.y0); if grab.x < 0 { b.x0 = 1 - k } else { b.x1 = k }; if grab.y < 0 { b.y0 = 1 - k } else { b.y1 = k }
            }
            model.cropBox = CGRect(x: b.x0, y: b.y0, width: b.x1 - b.x0, height: b.y1 - b.y0)
        case .none: break
        }
    }
    /// Chỗ chạm có nằm ở góc hay cạnh khung cắt không. Khóa tỉ lệ thì chỉ nắm được góc.
    private func corner(at q: CGPoint) -> Bool {
        let r = model.photoRect, m: CGFloat = 30; if r.width < 60 || r.height < 60 || !r.insetBy(dx: -m, dy: -m).contains(q) { return false }
        grab = (q.x < r.minX + m ? -1 : q.x > r.maxX - m ? 1 : 0, q.y < r.minY + m ? -1 : q.y > r.maxY - m ? 1 : 0)
        let locked = model.p.ratio != 0 && model.p.ratio != Ratio.free, ok = locked ? grab.x != 0 && grab.y != 0 : grab.x != 0 || grab.y != 0
        if ok { Haptic.tick() }; return ok
    }

    private func end(_ d: CGPoint, _ v: CGPoint, _ W: CGFloat, _ ok: Bool) {
        switch mode {
        case .flip:
            if var f = flip {
                let far = abs(d.x) > W * 0.3, fast = v.x * -f.dir > 350; f.commit = ok && (far || fast) && v.x * -f.dir > -200
                f.target = f.commit ? drawableSize.width + 2 : 0; f.s.v = v.x * -f.dir * contentScaleFactor; flip = f; if f.commit { Haptic.tap() }; wake(0.5)
            }
        case .menu: if let i = model.menu, model.tools.indices.contains(i) { model.pick(model.tools[i]); Haptic.tap() }; model.menu = nil
        case .amount, .value, .spot, .crop: model.commit()
        case .pan:
            // thả tay ảnh còn trôi tiếp theo đà
            var g = Glide(zoom: zoom, pan: bounded(CGPoint(x: pan.x + v.x * 0.2, y: pan.y + v.y * 0.2), zoom), w: 6); g.x.v = v.x; g.y.v = v.y
            if hypot(bounded(pan, zoom).x - pan.x, bounded(pan, zoom).y - pan.y) > 0.5 { g.w = 14 }
            zoomTo = g; wake(0.5)
        case .corner:
            if ok, let b = model.cropBox, b.width < 0.99 || b.height < 0.99, let s = source { let q = Geometry.crop(model.p, to: b, source: s.size); model.cropBox = nil; Haptic.tap(); model.edit { $0 = q } } else { model.cropBox = nil }
        case .none: break
        }
        mode = .none; active = false; clearHud()
    }
    /// Vuốt liên tiếp: chốt ngay lần lật trước để không phải chờ.
    private func finishFlipNow() { if var f = flip, f.target != nil { f.x = f.target!; f.s.v = 0; flip = f; step(0) } }
    private func clearHud() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in if self?.mode == Mode.none { self?.model.hud = nil } } }

    private func place(_ q: CGPoint) {
        let r = model.photoRect; if r.width < 1 { return }
        model.p.rx = Float(min(1, max(0, (q.x - r.minX) / r.width))); model.p.ry = Float(min(1, max(0, (q.y - r.minY) / r.height)))
        if model.p.rr == 0 { model.p.rr = 0.45 }; if !UserDefaults.standard.bool(forKey: "davung") { UserDefaults.standard.set(true, forKey: "davung") }; if model.p.rex == 0 && model.p.rwm == 0 && model.p.rsat == 0 { model.p.rex = 0.35; Haptic.tap() }
        model.syncLive(); model.spotMoved(); changed()
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        guard model.hasPhoto, model.busy == nil else { return }
        let at = g.location(in: self)
        if g.state == .began { start = model.p; pinchZoom = zoom; pinchPan = pan; pinchAt = at; zoomTo = nil; active = true; cancelFlip() }
        if model.tab == .spot { model.p.rr = min(1.2, max(0.08, (start.rr == 0 ? 0.45 : start.rr) * Float(g.scale))); model.spotMoved(); changed() }
        else if model.tab == .crop { model.p.cz = min(12, max(1, start.cz * Float(g.scale))); model.hud = tr("Phóng %.1f×", Double(model.p.cz)); changed() }
        else if g.numberOfTouches >= 2 || g.state == .ended {
            // giữ đúng điểm ảnh nằm dưới hai ngón tay
            let z = min(8, max(0.8, pinchZoom * g.scale)), c = CGPoint(x: bounds.midX, y: bounds.midY), k = z / pinchZoom
            if g.state != .ended { zoom = z; pan = CGPoint(x: at.x - c.x - (pinchAt.x - c.x - pinchPan.x) * k, y: at.y - c.y - (pinchAt.y - c.y - pinchPan.y) * k) }; wake()
        }
        if g.state == .ended || g.state == .cancelled {
            active = false
            if model.tab == .spot || model.tab == .crop { model.commit(); clearHud() } else { let z = zoom < 1.05 ? 1 : min(6, zoom); zoomTo = Glide(zoom: z, pan: z == 1 ? .zero : bounded(pan, z)); wake() }
        }
    }

    @objc private func onRotate(_ g: UIRotationGestureRecognizer) {
        guard model.tab == .crop, model.busy == nil else { return }
        if g.state == .began { v0 = model.p.ang }
        var a = min(1, max(-1, v0 + Float(g.rotation) / (.pi / 12))); if abs(a) < 0.03 { a = 0 }
        if a != model.p.ang { if a == 0 { Haptic.tick() }; model.p.ang = a; model.tilting = true; model.syncLive(); changed() }
        if g.state == .ended || g.state == .cancelled { model.tilting = false; model.commit() }
    }

    @objc private func onDouble(_ g: UITapGestureRecognizer) {
        guard model.hasPhoto else { return }; Haptic.tap()
        if model.tab == .crop { model.edit { $0.cz = 1; $0.cx = 0; $0.cy = 0; $0.ang = 0; if $0.ratio == Ratio.free { $0.ratio = 0; $0.fr = 0 } }; return }
        if zoom > 1.02 { zoomTo = Glide(zoom: 1, pan: .zero) } else { let q = g.location(in: self); zoomTo = Glide(zoom: 2.6, pan: bounded(CGPoint(x: -(q.x - bounds.midX) * 1.6, y: -(q.y - bounds.midY) * 1.6), 2.6)) }
        wake(0.6)
    }
    @objc private func onTwoTap() { if model.busy == nil { model.undo() } }
    @objc private func onTap(_ g: UITapGestureRecognizer) {
        window?.endEditing(true)      // đang gõ chú thích: chạm ảnh là gõ xong, bàn phím đóng lại
        if model.hasPhoto, model.busy == nil, model.tab != .spot, model.tab != .crop, onDate(g.location(in: self)) { model.dating = true; Haptic.tap(); return }
        if model.tab == .blur, model.hasPhoto, model.busy == nil, let s = source {
            let q = g.location(in: self), r = model.photoRect; if !r.contains(q) { return }
            let u = Geometry(model.p, source: s.size, maxSide: 1000).toSource((q.x - r.minX) / r.width, (q.y - r.minY) / r.height)
            model.focus(at: CGPoint(x: min(1, max(0, u.x)), y: min(1, max(0, u.y)))); return
        }
        if model.hasPhoto, model.busy == nil, model.tab == .spot { place(g.location(in: self)); model.commit() }
    }
    /// Ngón tay có chạm đúng dòng ngày in trên ảnh không.
    private func onDate(_ q: CGPoint) -> Bool {
        guard model.p.date, let s = source else { return false }
        let r = model.photoRect, b = Overlay.dateBox(model.p, r.width, r.height, Overlay.stamp(model.p, s))
        return CGRect(x: r.minX + b.x - b.w, y: r.minY + b.y - b.s, width: b.w, height: b.s).insetBy(dx: -12, dy: -14).contains(q)
    }
    @objc private func onHold(_ g: UILongPressGestureRecognizer) {
        if g.state == .began, model.hasPhoto, model.busy == nil { held = source; model.comparing = true; Haptic.tap(); wake() }
        // nhấc tay lúc app đang bận vẫn phải thôi hiện ảnh gốc; ảnh mới mở thì tự lo phần của nó
        if g.state == .ended || g.state == .cancelled || g.state == .failed, let h = held { held = nil; if h === source { model.comparing = false; wake() } }
    }
}

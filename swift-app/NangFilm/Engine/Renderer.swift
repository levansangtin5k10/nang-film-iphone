import CoreGraphics
import Foundation
import Metal
import simd

/// Ảnh gốc đã nằm trên GPU (16 bit mỗi kênh, Display P3), kèm mặt nạ người.
final class Source: @unchecked Sendable {
    let id = UUID()
    let texture: MTLTexture
    let headroom: Float               // RAW: phần sáng còn dư trên trắng, ảnh thường = 1
    var size: CGSize { CGSize(width: texture.width, height: texture.height) }
    var date = Date()
    var dated = false                 // ảnh có ghi ngày chụp
    var url: URL?
    var isRaw = false
    var scene = Scene()
    var maskTexture: MTLTexture?
    var heal: Heal.Patch?             // lớp xóa mụn, tính sẵn lúc mở ảnh
    private var subject: Subject?, lock = NSLock(), brief = NSLock()     // `lock` giữ suốt lúc tách chủ thể, `brief` chỉ giữ lúc đọc ghi con trỏ
    /// Tách chủ thể ở lần dùng đầu tiên, mất khoảng nửa giây.
    func focusSubject() -> Subject { lock.lock(); defer { lock.unlock() }; if let subject { return subject }; let q = Subject(self); brief.lock(); subject = q; brief.unlock(); return q }
    /// Chân dung, hoa, thú cưng chụp gần thì xóa phông luôn, như chụp bằng ống kính mở lớn. Ảnh đông người thì để nguyên.
    /// `people`: chỉ làm mờ phông khi chủ thể là người đủ lớn trong khung, hoặc vật chụp sát. Đoán mù vòng 11: tượng giữa quảng trường, máy bán hàng, xe bánh mì, mái vòm bị làm mờ phông đều lộ ngay là ảnh dựng.
    func soften(_ p: inout Params, _ bo: Float, people: Bool = false) -> Subject? {
        if scene.faces.count > 3 { return nil }
        let k = focusSubject()
        let big = scene.mask.reduce(0, +) > 0.06 * Float(max(1, scene.mask.count)) || scene.faces.contains { $0.box.height > 0.1 }
        if k.isCloseUp || (k.hasSubject && !scene.wide && (!people || (scene.hasPerson && big))) { p.bo = bo; _ = k.matte([]) }
        return k
    }
    /// Hỏi nhanh từ luồng màn hình, không bao giờ chờ: đã tách xong chủ thể cho kiểu nét này chưa.
    func focusReady(_ f: Params.Focus) -> Bool {
        brief.lock(); let q = subject; brief.unlock()      // không hỏi `lock`: luồng khác đang cầm nó một thoáng thì ảnh sẽ mất phông mờ đúng một khung hình, thành nháy
        guard let q else { return false }; return f.bx >= 0 || q.ready(f.bs)
    }
    func share(from o: Source) { o.lock.lock(); let q = o.subject; o.lock.unlock(); brief.lock(); subject = q; brief.unlock() }
    init(texture: MTLTexture, headroom: Float) { self.texture = texture; self.headroom = headroom }
}

/// Một khung hình đã tính màu xong, sẵn sàng đưa lên màn hình.
final class Layer {
    var photo: MTLTexture
    var top: MTLTexture?
    var canvas = CGSize.zero, rect = CGRect.zero     // khung hoàn chỉnh và chỗ đặt ảnh, đơn vị pixel
    var paper = SIMD3<Float>(0, 0, 0)
    init(photo: MTLTexture) { self.photo = photo }
}

final class GPU: @unchecked Sendable {
    /// Mở lần đầu phải dịch 16 chương trình vẽ, nên gọi ở luồng nền. Màn hình chỉ cần `chip`, có ngay.
    static let shared = GPU()
    static let chip: MTLDevice = MTLCreateSystemDefaultDevice()!
    let device: MTLDevice, queue: MTLCommandQueue
    let geo, bright, blur, color, layer8, layer16, coc, back, lens, fill, focus, bulb, frontSrc, front, frontFill: MTLRenderPipelineState
    let grid: MTLComputePipelineState
    static var librarySource: String?      // công cụ thử trên máy Mac nạp thẳng mã shader
    static let displayFormat: MTLPixelFormat = .bgr10a2Unorm

    init() {
        let device = GPU.chip
        self.device = device
        queue = device.makeCommandQueue()!
        let lib = try! GPU.librarySource.map { try device.makeLibrary(source: $0, options: nil) } ?? device.makeDefaultLibrary()!
        func pipe(_ fs: String, _ f: MTLPixelFormat, blend: Bool, add: String?) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: add ?? "fullVS")!; d.fragmentFunction = lib.makeFunction(name: fs)
            let c = d.colorAttachments[0]!; c.pixelFormat = f
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .sourceAlpha; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            if add != nil { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one }
            return try! lib.device.makeRenderPipelineState(descriptor: d)
        }
        // dịch song song trên các nhân máy, nhanh hơn nhiều so với lần lượt từng cái
        let names = ["geoFS", "brightFS", "blurFS", "colorFS", "layerFS", "layerFS", "cocFS", "backFS", "lensFS", "fillFS", "focusFS", "bulbFS", "frontSrcFS", "frontFS", "frontFillFS"]
        var made = [MTLRenderPipelineState?](repeating: nil, count: names.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: names.count) { i in
            let p = pipe(names[i], i == 4 ? GPU.displayFormat : .rgba16Float, blend: i == 4 || i == 5, add: i == 11 ? "bulbVS" : nil)
            lock.lock(); made[i] = p; lock.unlock()
        }
        geo = made[0]!; bright = made[1]!; blur = made[2]!; color = made[3]!; layer8 = made[4]!; layer16 = made[5]!; coc = made[6]!; back = made[7]!; lens = made[8]!; fill = made[9]!
        focus = made[10]!; bulb = made[11]!; frontSrc = made[12]!; front = made[13]!; frontFill = made[14]!
        grid = try! device.makeComputePipelineState(function: lib.makeFunction(name: "gridCS")!)
    }

    func texture(_ w: Int, _ h: Int, _ f: MTLPixelFormat = .rgba16Float, mips: Bool = false, usage: MTLTextureUsage = [.shaderRead, .renderTarget], storage: MTLStorageMode = .private) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: mips)
        d.usage = usage; d.storageMode = storage
        return device.makeTexture(descriptor: d)
    }

    func r8(_ px: [UInt8], _ w: Int, _ h: Int) -> MTLTexture? {
        guard let t = texture(w, h, .r8Unorm, usage: .shaderRead, storage: .shared) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w); return t
    }

    func rgba16(_ px: [Float16], _ w: Int, _ h: Int) -> MTLTexture? {
        guard let t = texture(w, h, usage: .shaderRead, storage: .shared) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 8); return t
    }

    func pass(_ cb: MTLCommandBuffer, _ p: MTLRenderPipelineState, to t: MTLTexture, clear: MTLClearColor? = nil, keep: Bool = false, _ body: (MTLRenderCommandEncoder) -> Void) {
        let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = t
        d.colorAttachments[0].loadAction = keep ? .load : clear == nil ? .dontCare : .clear; d.colorAttachments[0].storeAction = .store
        if let clear { d.colorAttachments[0].clearColor = clear }
        guard let e = cb.makeRenderCommandEncoder(descriptor: d) else { return }
        e.setRenderPipelineState(p); body(e); e.endEncoding()
    }
}

struct ColorU {
    var zx: Float = 0, zy: Float = 0, a: Float = 1, b: Float = 0, c: Float = 0, d: Float = 1, tx: Float = 0, ty: Float = 0
    var amt: Float = 0, smooth: Float = 0, bright: Float = 0, rosy: Float = 0, even: Float = 0, ex: Float = 0, con: Float = 0, hi: Float = 0
    var sh: Float = 0, wh: Float = 0, bk: Float = 0, warm: Float = 0, tint: Float = 0, sat: Float = 0, dh: Float = 0, nr: Float = 0
    var grain: Float = 0, gz: Float = 0, vig: Float = 0, hal: Float = 0, leak: Float = 0, depth: Float = 0, pop: Float = 0, shp: Float = 0
    var skp: Float = 0, ana: Float = 0, heal: Float = 0, fr: Float = 0, fe: Float = 0, pr: Float = 0, fd: Float = 0, bm: Float = 0
    var rr: Float = 0, rcx: Float = 0, rcy: Float = 0, rex: Float = 0, rwm: Float = 0, rsat: Float = 0, rinv: Float = 0, headroom: Float = 1
    var hasMask: Float = 0, hasFace: Float = 0, flash: Float = 0, leakN: Float = 0, hasDust: Float = 0, hasProt: Float = 0, seed: Float = 0, outScale: Float = 1
    var lk0 = SIMD8<Float>(), lk1 = SIMD8<Float>(), lk2 = SIMD8<Float>()
    var hx: Float = 0, hy: Float = 0, hw: Float = 1, hh: Float = 1, cool: Float = 0, lop: Float = 0, near0: Float = 0, haze: Float = 0
    var mem: Float = 0, x1: Float = 0, x2: Float = 0, x3: Float = 0
}

struct LayU { var cx, cy, cw, ch, px, py, pw, ph, pr, pg, pb, alpha, hasTop, hasPhoto, vw, vh: Float }

/// Tính một ảnh theo bộ thông số. Mỗi Renderer giữ bộ nhớ đệm riêng; dùng trên một luồng.
final class Renderer {
    var gpu: GPU { GPU.shared }
    private struct Base { var geo: Geometry, src: UUID, focus: Params.Focus?, raw, tex, grid, tight, wide: MTLTexture, rough: Bool, lent = false }     // lent: đang dùng chung với Renderer khác, không được ghi đè
    private var bases: [Base] = []
    private var lut: MTLTexture?, lutKey: Params.LutKey?
    private var face: MTLTexture?, faceKey: [[Float]]?, faceSrc: UUID?
    private var prot: (geo: Geometry, src: UUID, map: Protect)?
    private var dust: (key: String, name: String, tex: MTLTexture)?
    private let bake = Bake<String, MTLTexture>(), tops = Bake<String, MTLTexture>(), luts = Bake<Params.LutKey, [Float16]>()
    /// Màn hình gắn vào để được gọi (luồng chính) khi việc ở luồng nền đã xong.
    var baked: (() -> Void)?
    /// Bụi, chữ và viền khung, bảng màu tính bằng CPU mất cả chục mili giây nên không làm trên luồng màn hình.
    private final class Bake<K: Equatable, T>: @unchecked Sendable {
        typealias Made = (key: K, name: String, value: T)
        private let lock = NSLock(); private var busy = false, turn = 0, bad: K?, got: Made?
        /// Bản vừa làm xong, lấy một lần.
        func poll() -> Made? { lock.lock(); defer { got = nil; lock.unlock() }; return got }
        /// Bỏ bản đang làm dở và bản chưa lấy, để không lấy nhầm bản cũ về sau.
        func drop() { lock.lock(); got = nil; turn += 1; lock.unlock() }
        /// Mỗi lúc chỉ làm một bản. Đang làm dở thì thôi, xong sẽ gọi `done` để màn hình xin tiếp bản mới nhất.
        func start(_ key: K, _ name: String, _ make: @escaping () -> T?, _ done: (() -> Void)?) {
            lock.lock(); let skip = busy || key == bad, n = turn; if !skip { busy = true }; lock.unlock(); if skip { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let t = make(); self.lock.lock(); self.busy = false; if let t { if n == self.turn { self.got = (key, name, t) } } else { self.bad = key }; self.lock.unlock()
                DispatchQueue.main.async { done?() }
            }
        }
    }
    private var top: (key: String, name: String, tex: MTLTexture?)?
    private lazy var white: MTLTexture = gpu.r8([255], 1, 1)!
    private lazy var zero: MTLTexture = gpu.r8([0], 1, 1)!
    /// Màu số ngày in, đo lại sau mỗi lần dựng để luôn đọc được trên nền ảnh.
    var dateInk: DateInk?
    /// Đang kéo tay: phần phông mờ tính ở nửa cỡ cho kịp màn hình, buông tay thì dựng lại đủ nét.
    var rough = false
    /// Dùng cho màn hình: chưa tách xong chủ thể thì vẽ ảnh chưa xóa phông và bật `waiting`, thay vì bắt màn hình đứng chờ.
    var live = false, waiting = false
    private(set) var blurred = false         // khung hình vừa dựng có xóa phông không
    var plainFX = false                      // ảnh thu nhỏ: bỏ hạt và bụi

    /// Mượn ảnh nền đã tính của Renderer kia, để lật sang màu mới không phải dựng lại từ đầu.
    func borrow(_ o: Renderer) {
        for i in o.bases.indices where !bases.contains(where: { $0.src == o.bases[i].src && $0.geo == o.bases[i].geo && $0.focus == o.bases[i].focus }) {
            o.bases[i].lent = true; bases.append(o.bases[i])
        }
        if bases.count > 4 { bases.removeFirst(bases.count - 4) }
        if face == nil { face = o.face; faceKey = o.faceKey; faceSrc = o.faceSrc }
        if prot == nil { prot = o.prot }
    }
    /// Ảnh tạm chỉ dùng trong lúc dựng nền, giữ lại để khỏi xin bộ nhớ mới mỗi khung hình.
    private var scratch: [String: MTLTexture] = [:]
    private func temp(_ name: String, _ w: Int, _ h: Int, mips: Bool = false) -> MTLTexture? {
        if let t = scratch[name], t.width == w, t.height == h { return t }
        let t = gpu.texture(w, h, mips: mips); scratch[name] = t; return t
    }

    private func base(_ cb: MTLCommandBuffer, _ s: Source, _ g: Geometry, _ want: Params.Focus?, keep: Int) -> Base? {
        let id = s.id; var fo = want
        if live, let f = want, !s.focusReady(f) { fo = nil; waiting = true }
        blurred = fo != nil
        if let i = bases.firstIndex(where: { $0.src == id && $0.geo == g && $0.focus == fo && (rough || !$0.rough) }) { let b = bases.remove(at: i); bases.append(b); return b }
        // kéo thanh màu mà máy vừa hạ cỡ ảnh: phông không đổi, dựng đủ nét một lần rồi dùng mãi, khỏi mềm đi lúc kéo rồi sắc lại lúc thả tay
        let coarse = rough && !bases.contains { $0.src == id && $0.focus == fo && !$0.rough && $0.geo.resized(g) }
        var u: [Float] = [g.m.a, g.m.b, g.m.c, g.m.d, g.m.tx, g.m.ty].map(Float.init)
        func geom(_ t: MTLTexture) { gpu.pass(cb, gpu.geo, to: t) { e in
            e.setFragmentBytes(&u, length: 24, index: 0); e.setFragmentTexture(s.texture, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) } }
        // dùng lại bộ đệm cùng cỡ khi kéo nghiêng ảnh, khỏi xin bộ nhớ mới mỗi khung hình
        var old: Base?
        if fo != nil, let i = bases.firstIndex(where: { $0.src == id && $0.geo == g && $0.focus != nil }) { old = bases.remove(at: i) } else if bases.count >= keep { old = bases.removeFirst() }
        if old?.lent == true { old = nil }
        func same(_ t: MTLTexture?, _ w: Int, _ h: Int) -> MTLTexture? { if let t, t.width == w, t.height == h { return t }; return nil }
        let tw = max(1, Int((Double(g.width) / Double(g.height) * 64).rounded()))
        let k = min(1, 512 / Double(max(g.width, g.height))), hw = max(1, Int(Double(g.width) * k)), hh = max(1, Int(Double(g.height) * k))
        let identity = g.m == .identity && g.width == s.texture.width && g.height == s.texture.height
        guard let raw = identity ? s.texture : (old?.raw === s.texture ? nil : same(old?.raw, g.width, g.height)) ?? gpu.texture(g.width, g.height),
              let thumb = temp("thumb", tw, 64),
              let grid = same(old?.grid, tw, 576) ?? gpu.texture(tw, 576, .r16Float, usage: [.shaderRead, .shaderWrite]),
              let small = temp("small", hw, hh), let br = temp("br", hw, hh), let tmp = temp("tmp", hw, hh),
              let tight = same(old?.tight, hw, hh) ?? gpu.texture(hw, hh), let wide = same(old?.wide, hw, hh) ?? gpu.texture(hw, hh) else { return nil }
        // kéo thước độ xóa: khung hình không đổi nên ảnh nền còn nguyên, khỏi dựng lại
        let kept = old.map { $0.src == id && $0.geo == g && $0.raw === raw } ?? false
        if !identity && !kept { geom(raw) }
        geom(thumb)
        var tex = raw
        if let fo {
            let spare = old.flatMap { $0.tex === $0.raw ? nil : same($0.tex, g.width, g.height) }
            if let t = defocus(cb, s, g, fo, raw, thumb, spare, coarse) { tex = t }
        }
        if tex === raw { geom(small) } else {
            var one: [Float] = [1, 0, 0, 1, 0, 0]
            gpu.pass(cb, gpu.geo, to: small) { e in e.setFragmentBytes(&one, length: 24, index: 0); e.setFragmentTexture(tex, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        }
        if let e = cb.makeComputeCommandEncoder() {
            e.setComputePipelineState(gpu.grid); e.setTexture(thumb, index: 0); e.setTexture(grid, index: 1)
            var q: [Float] = [Float(min(g.width, g.height)), Float(g.height)]; e.setBytes(&q, length: 8, index: 0)
            let w = gpu.grid.threadExecutionWidth
            e.dispatchThreadgroups(MTLSize(width: (tw + w - 1) / w, height: (576 + 7) / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: w, height: 8, depth: 1))
            e.endEncoding()
        }
        gpu.pass(cb, gpu.bright, to: br) { e in e.setFragmentTexture(small, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
        let mn = Float(min(hw, hh))
        func blur(_ from: MTLTexture, _ to: MTLTexture, _ sigma: Float) {
            for (a, b, x, y) in [(from, tmp, Float(1), Float(0)), (tmp, to, 0, 1)] {
                var v: [Float] = [x, y, max(0.6, sigma), 0]
                gpu.pass(cb, gpu.blur, to: b) { e in e.setFragmentBytes(&v, length: 16, index: 0); e.setFragmentTexture(a, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
            }
        }
        blur(br, tight, mn * 0.011); blur(br, wide, mn * 0.042)
        let b = Base(geo: g, src: id, focus: fo, raw: raw, tex: tex, grid: grid, tight: tight, wide: wide, rough: coarse && fo != nil)
        bases.append(b); return b
    }

    private struct Defocus { let coc, back, lens, fill: MTLTexture }
    private var spots: [SIMD4<Float>] = [], spotsOf = 0
    /// Làm mờ phông. Trả về ảnh cùng cỡ với `raw`.
    private func defocus(_ cb: MTLCommandBuffer, _ s: Source, _ g: Geometry, _ f: Params.Focus, _ raw: MTLTexture, _ thumb: MTLTexture, _ spare: MTLTexture?, _ rough: Bool) -> MTLTexture? {
        let sub = s.focusSubject(), lens = Lens.at(f.bl), point = f.bx >= 0, m = point ? nil : sub.matte(f.bs)
        let k = min(1, 2400 / Double(max(g.width, g.height))), w = max(8, Int(Double(g.width) * k)), h = max(8, Int(Double(g.height) * k))
        // giữ sẵn cả bộ đệm lúc kéo lẫn lúc buông, để chạm tay vào hay nhấc tay lên không phải xin lại bộ nhớ
        let n = rough ? 2 : 1, tag = rough ? "keo" : ""
        guard let c = temp("coc", w, h), let b = temp("back", w, h, mips: true), let l = temp("lens" + tag, w / n, h / n), let q = temp("fill" + tag, w / n, h / n) else { return nil }
        let t = Defocus(coc: c, back: b, lens: l, fill: q)
        guard let out = spare ?? gpu.texture(g.width, g.height) else { return nil }
        // chưa thấy chủ thể thì lấy nét ở giữa ảnh
        var at = point ? g.fromSource(CGFloat(f.bx), CGFloat(f.by)) : CGPoint(x: 0.5, y: 0.5)
        if lens.kind == .band, let o = m, o.foot < 1.5 { at.y = max(0.3, min(0.8, g.fromSource(0.5, CGFloat(o.foot)).y - 0.08)) }
        let d0: Float = point ? sub.focusDepth(at: CGPoint(x: CGFloat(f.bx), y: CGFloat(f.by))) : m?.depth ?? sub.middle
        if spots.isEmpty || spotsOf != f.bl { spots = lens.samples(); spotsOf = f.bl }
        let lead: Float = m?.lead ?? 0, flat = lens.kind == .band || (lens.kind == .pan && m != nil), calm: Float = flat ? 0 : m == nil ? 1 : sub.still ? 0.6 : 0, ahead: Float = flat ? 0 : sub.front(d0 + lead, calm)
        // vòng mờ tính theo ảnh gốc: cắt gần thì phông mờ to theo
        let zoom = Double(max(1, min(3, 1 / max(g.span.width, g.span.height))))
        var u: [Float] = [g.m.a, g.m.b, g.m.c, g.m.d, g.m.tx, g.m.ty].map(Float.init)
        let far: Float = min(m?.far ?? 1, max(0.2, d0 * 0.82))
        let R: Float = Float(Double(min(w, h)) * 0.095 * zoom) * f.bo * f.bo * lens.size * (lens.kind == .lens ? m?.open ?? sub.open : 1), hasM: Float = m == nil ? 0 : 1, hasD: Float = sub.depth == nil || flat ? 0 : 1, foot: Float = lens.kind == .pan ? 2 : m?.foot ?? 2
        u += [Float(w), Float(h), R, f.boh * lens.glow * (1 - 0.6 * sub.room), hasM, hasD, d0, foot]
        u += [Float(at.x), Float(at.y), 1 - hasM, s.headroom, Float(spots.count), lens.eye, ahead, (!sub.bulbs.isEmpty || lens.foam > 0) && f.boh > 0.01 ? 1 : 0, min(0.7, 0.42 * lens.fall * f.bo * f.bo), lead]
        // ảnh đêm đã có từng ngọn đèn vẽ riêng nên bù ít hơn
        let still: Float = 1 - sub.room, foam: Float = sub.sparks == nil ? 0 : lens.foam * f.boh * 1300 * (0.3 + 0.7 * sub.sun) * still
        u += [lens.haze * min(1, f.bo * 1.3), lens.bend, lens.kind.rawValue, lens.gap(spots.count), far, 1 - sub.sun, foam, calm, sub.dull]
        func go(_ p: MTLRenderPipelineState, _ to: MTLTexture, _ T: [MTLTexture]) {
            gpu.pass(cb, p, to: to) { e in
                e.setFragmentBytes(&u, length: u.count * 4, index: 0); e.setFragmentBytes(spots, length: spots.count * 16, index: 1); for (i, x) in T.enumerated() { e.setFragmentTexture(x, index: i) }
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        go(gpu.coc, t.coc, [raw, m?.texture ?? white, m?.behind ?? sub.depth ?? white])
        go(gpu.back, t.back, [raw, t.coc, thumb, sub.sparks ?? zero])
        if let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: t.back); b.endEncoding() }
        go(gpu.lens, t.lens, [t.back, t.coc]); go(gpu.fill, t.fill, [t.lens, t.coc])
        if lens.bulb > 0, f.boh > 0.01, !sub.bulbs.isEmpty {
            // từng ngọn đèn thành một đốm sắc nét, cộng thêm lên phông đã mờ
            let rim = lens.outline.map { SIMD2<Float>(Float($0.x), Float($0.y)) }
            var B: [SIMD4<Float>] = []
            // đèn nằm sát nhau thì ngọn yếu mờ dần đi, để viền các đốm không chồng thành búi
            var kept: [SIMD3<Float>] = []; let W = Float(w), H = Float(h)
            for b in sub.bulbs.sorted(by: { $0.power > $1.power }) {
                let q = g.fromSource(CGFloat(b.x), CGFloat(b.y)), here = SIMD2<Float>(Float(q.x) * W, Float(q.y) * H)
                var blur: Float = 1
                if sub.depth != nil { let d: Float = sub.depth(at: CGPoint(x: CGFloat(b.x), y: CGFloat(b.y))); blur = max(0.1, min(1, abs(d0 - d) / far * 0.85)) }
                let apart: Float = 0.35, near: Float = R * blur * apart, wide: Float = max(1, R * blur * apart); var show: Float = 1
                for k in kept {
                    let gap: Float = simd_distance(SIMD2<Float>(k.x, k.y), here); if gap >= near + wide { continue }
                    show *= 1 - k.z * (1 - max(0, gap - near) / wide); if show < 0.02 { break }
                }
                if show < 0.02 { continue }
                kept.append(SIMD3<Float>(here.x, here.y, show))
                let gain: Float = b.power * 1.8 * f.boh * lens.bulb * show * (lens.foam > 0 ? 1 - 0.7 * sub.sun : 1), c = b.color * gain
                B.append(SIMD4<Float>(Float(q.x), Float(q.y), lens.edging, lens.core)); B.append(SIMD4<Float>(c.x, c.y, c.z, lens.line))
            }
            if !B.isEmpty, let buf = gpu.device.makeBuffer(bytes: B, length: B.count * 16, options: .storageModeShared) {
                gpu.pass(cb, gpu.bulb, to: t.fill, keep: true) { e in
                    e.setVertexBytes(&u, length: u.count * 4, index: 0); e.setVertexBytes(rim, length: rim.count * 8, index: 1); e.setVertexBuffer(buf, offset: 0, index: 2); e.setVertexTexture(t.coc, index: 0)
                    e.setFragmentBytes(&u, length: u.count * 4, index: 0); e.setFragmentTexture(t.coc, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rim.count * 3, instanceCount: B.count / 2)
                }
            }
        }
        var fore = white
        if ahead > 0.02, let a = temp("truoc1", max(8, w / 2), max(8, h / 2), mips: true), let b = temp("truoc2", max(8, w / 2), max(8, h / 2)), let c = temp("truoc3", max(8, w / 2), max(8, h / 2)) {
            go(gpu.frontSrc, a, [raw, t.coc]); if let e = cb.makeBlitCommandEncoder() { e.generateMipmaps(for: a); e.endEncoding() }
            go(gpu.front, b, [a, t.coc, sub.depth ?? white]); go(gpu.frontFill, c, [b]); fore = c
        }
        go(gpu.focus, out, [raw, t.coc, t.back, t.fill, fore, thumb])
        return out
    }

    func reset() { scratch = [:]; bases = []; prot = nil; dust = nil; top = nil; face = nil; faceKey = nil }

    private func lutTexture(_ p: Params) -> MTLTexture? {
        let k = p.lutKey
        if k == lutKey, let lut { return lut }
        // tay đang kéo trên cùng một film: bảng màu tính ở luồng nền, xong là hiện, màn hình không phải chờ
        if live, rough, let old = lut, lutKey?.look == k.look {
            let g = luts.poll(), t = g.flatMap { upload($0.value) }; if let g, let t { lut = t; lutKey = g.key }
            if lutKey != k { luts.start(k, "", { Grade.table(p) }, baked) }
            return lut ?? old
        }
        luts.drop(); guard let t = upload(Grade.table(p)) else { return nil }
        lut = t; lutKey = k; return t
    }
    private func upload(_ data: [Float16]) -> MTLTexture? {
        let d = MTLTextureDescriptor(), N = Grade.N
        d.textureType = .type3D; d.pixelFormat = .rgba16Float; d.width = N; d.height = N; d.depth = N; d.usage = .shaderRead; d.storageMode = .shared
        guard let t = gpu.device.makeTexture(descriptor: d) else { return nil }
        data.withUnsafeBytes { t.replace(region: MTLRegionMake3D(0, 0, 0, N, N, N), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: N * 8, bytesPerImage: N * N * 8) }
        return t
    }

    static func rng(_ k: Int) -> () -> Double {
        var z = Double(UInt32(truncatingIfNeeded: k &* 2654435761)).truncatingRemainder(dividingBy: 2147483647); if z == 0 { z = 1 }
        return { z = (z * 16807).truncatingRemainder(dividingBy: 2147483647); return z / 2147483647 }
    }

    /// Dựng phần màu và hiệu ứng thân máy vào layer. Trả về false nếu thiếu bộ nhớ.
    @discardableResult
    func encode(_ cb: MTLCommandBuffer, _ s: Source, _ p: Params, maxSide: CGFloat, into old: Layer?, keepBases: Int = 2, shared: Bool = false, topMax: CGFloat = 4096, bands: Int = 1, full fullSide: CGFloat? = nil) -> Layer? {
        let g = Geometry(p, source: s.size, maxSide: maxSide), id = s.id
        // khuôn ảnh đo ở một cỡ cố định: đổi độ nét lúc kéo tay không tính là đổi khuôn, nên viền, ngày và bụi vẫn nằm yên trên ảnh
        let mold = Geometry(p, source: s.size, maxSide: 1000)
        guard let b = base(cb, s, g, p.focus, keep: keepBases), let lut = lutTexture(p) else { return nil }
        let photo: MTLTexture
        if let t = old?.photo, t.width == g.width, t.height == g.height { photo = t } else {
            guard let t = gpu.texture(g.width, g.height, storage: .shared) else { return nil }; photo = t
        }
        let f = Catalog.look(p.look), sc = s.scene, W = Double(g.width), H = Double(g.height), m = min(W, H)
        var u = ColorU()
        u.zx = Float(W); u.zy = Float(H)
        u.a = Float(g.m.a); u.b = Float(g.m.b); u.c = Float(g.m.c); u.d = Float(g.m.d); u.tx = Float(g.m.tx); u.ty = Float(g.m.ty)
        // bảng màu đang hiện có thể chậm hơn tay một nhịp: độ đậm phải đi cùng bảng đó, không thì ảnh giật sáng tối
        u.amt = f.id == "goc" ? 0 : lutKey?.amt ?? p.amt; if let q = fullSide { let f = Geometry(p, source: s.size, maxSide: q); u.x2 = Float(min(f.width, f.height)) }
        u.smooth = p.smooth; u.bright = p.bright; u.rosy = p.rosy; u.even = p.even
        u.ex = p.exp; u.con = p.con; u.hi = p.hi; u.sh = p.sh; u.wh = p.wh; u.bk = p.bk; u.warm = p.warm; u.tint = p.tint; u.sat = p.sat; u.dh = p.dh; u.nr = p.nr
        u.grain = plainFX ? 0 : p.grain * (1 + 0.6 * max(0, p.push)) * (1 - 0.35 * max(0, -p.push)); u.gz = p.gz
        u.vig = p.vig; u.hal = p.hal; u.leak = p.leak; u.depth = p.depth; u.pop = sc.hasPerson ? p.pop : 0; u.shp = p.shp
        if p.bo > 0.005 { u.shp -= 0.95 * min(0.13, max(0, p.shp)) }     // phông đã mờ thì chủ thể tự nổi, làm nét thêm chỉ thấy gắt
        u.skp = f.skp; u.ana = p.ana; u.mem = p.mem; u.x3 = p.soft; u.x1 = p.toc; u.fr = p.fringe; u.fe = p.fe; u.pr = p.pr; u.fd = p.fd; u.bm = p.bm; u.cool = p.look == "lamchieu" ? 0.85 * min(1, p.amt * 1.2) : 0
        if p.rex != 0 || p.rwm != 0 || p.rsat != 0 { u.rr = p.rr == 0 ? 0.45 : p.rr }
        u.rcx = p.rx; u.rcy = p.ry; u.rex = p.rex; u.rwm = p.rwm; u.rsat = p.rsat; u.rinv = p.rinv ? 1 : 0
        u.headroom = s.headroom; u.flash = p.flash; u.outScale = 0.6
        u.hasMask = sc.hasPerson && s.maskTexture != nil ? 1 : 0
        if p.heal > 0, let h = s.heal { u.heal = p.heal; u.hx = Float(h.rect.minX); u.hy = Float(h.rect.minY); u.hw = Float(h.rect.width); u.hh = Float(h.rect.height) }
        if !p.fcg.isEmpty {
            if faceKey != p.fcg || faceSrc != id { face = Overlay.faceMap(p.fcg, source: s.size, gpu: gpu); faceKey = p.fcg; faceSrc = id }
            u.hasFace = face == nil ? 0 : 1
        }
        // chỗ có người: bớt vệt sáng và bụi trên mặt
        var pm: Protect?
        if (sc.hasPerson || !sc.faces.isEmpty) && (p.lks > 0 || p.dust > 0) && !plainFX {
            if let q = prot, q.geo == g, q.src == id { pm = q.map } else if let q = Protect.make(sc, g, gpu) { prot = (g, id, q); pm = q }
            u.hasProt = pm == nil ? 0 : 1
        }
        if p.lks > 0 {
            let r = Renderer.rng(p.lk * 31 + 7), n = 1 + Int(r() * 2.4), bw = f.bw != 0
            u.leakN = Float(n)
            for i in 0..<n {
                let side = Int(r() * 4), t = r()
                let cx = side == 0 ? -m * 0.05 : side == 1 ? W + m * 0.05 : t * W, cy = side == 2 ? -m * 0.05 : side == 3 ? H + m * 0.05 : t * H
                let R0 = 0.5 + r() * 0.6
                let col: [Double] = bw ? [232, 230, 226] : [[255, 120, 40], [255, 70, 30], [255, 170, 70], [255, 95, 45]][Int(r() * 4)]
                let a = Double(p.lks) * (0.75 + r() * 0.25)
                let v = SIMD8<Float>(Float(cx / W), Float(cy / H), Float(R0), Float(a), Float(col[0] / 255), Float(col[1] / 255), Float(col[2] / 255), 0)
                if i == 0 { u.lk0 = v } else if i == 1 { u.lk1 = v } else { u.lk2 = v }
            }
        }
        if p.dust > 0 && !plainFX {
            // trên màn hình thì bụi vẽ ở luồng nền: đang kéo vẽ cỡ nhỏ cho kịp, thả tay mới vẽ đủ nét
            let long = CGFloat(max(g.width, g.height)), full = min(1, topMax / long), name = "\(Overlay.dustCount(p.dust))|\(p.lk)|\(mold.width)x\(mold.height)|", key = name + "\(g.width)|\(pm.map { ObjectIdentifier($0).hashValue } ?? 0)|\(full)", low = min(full, 1300 / long)
            if let g = bake.poll() { dust = (g.key, g.name, g.value) }
            if dust?.key != key {
                if !live { dust = Overlay.dust(p, W * full, H * full, pm, gpu).map { (key, name, $0) } }
                else if !rough || dust?.name != name {      // nghiêng hay dời khung thì bụi vẫn nằm yên trên tấm phim
                    let k = rough ? low : full, gpu = gpu; bake.start(rough && low < full ? name : key, name, { Overlay.dust(p, W * k, H * k, pm, gpu) }, baked)
                }
            }
            u.hasDust = dust == nil ? 0 : 1
        }
        // tách lớp gần xa: cần bản đồ độ gần. Trên màn hình mà chưa đo xong thì hiện ảnh trước, đo xong vẽ lại.
        var gap: MTLTexture = white, own: MTLTexture = zero
        if (p.lop > 0.01 || p.soft > 0.01) && !plainFX {     // ống nhựa cũng cần độ gần: cảnh xa mềm hơn chủ thể
            let at = p.focus ?? Params.Focus(bo: 0, boh: 0, bs: p.bs, bx: -1, by: -1, bl: 0)
            if live && !s.focusReady(at) { waiting = true } else {
                let sub = s.focusSubject()
                if let d = sub.depth {
                    let mine = at.bx >= 0 ? nil : sub.matte(at.bs)
                    gap = d; own = mine?.alpha ?? zero; u.lop = p.lop; u.haze = sub.airy
                    u.near0 = at.bx >= 0 ? sub.focusDepth(at: CGPoint(x: CGFloat(at.bx), y: CGFloat(at.by))) : mine?.depth ?? sub.middle
                }
            }
        }
        func paint(_ cb: MTLCommandBuffer, _ i: Int) { gpu.pass(cb, gpu.color, to: photo, keep: i > 0) { e in
            if bands > 1 { let y = g.height * i / bands; e.setScissorRect(MTLScissorRect(x: 0, y: y, width: g.width, height: g.height * (i + 1) / bands - y)) }
            e.setFragmentBytes(&u, length: MemoryLayout<ColorU>.stride, index: 0)
            let T: [MTLTexture] = [b.tex, lut, b.grid, b.tight, b.wide, s.maskTexture ?? white, u.hasFace > 0 ? face! : white, u.hasDust > 0 ? dust!.tex : white, pm?.texture ?? white, s.heal?.texture ?? white, gap, own]
            for (i, t) in T.enumerated() { e.setFragmentTexture(t, index: i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        } }
        if bands > 1 {
            // ảnh rất lớn: chia dải, mỗi dải một lượt gửi, để GPU của điện thoại không bị ngắt giữa chừng
            cb.commit()
            for i in 0..<bands { guard let c = gpu.queue.makeCommandBuffer() else { return nil }; paint(c, i); c.commit(); c.waitUntilCompleted(); if c.error != nil { return nil } }
        } else { paint(cb, 0) }
        // khung và chữ
        let out = old ?? Layer(photo: photo); out.photo = photo
        let (canvas, rect, paper) = Overlay.frame(p, W, H)
        out.canvas = canvas; out.rect = rect; out.paper = paper
        let shape = "\(p.frame)|\(mold.width)x\(mold.height)", same = Overlay.topKey(p, .zero, s, dateInk) + "|" + shape + "#", tk = same + "\(canvas)"
        if let g = tops.poll() { top = (g.key, g.name, g.value) }
        if top?.key != tk, !(live && rough && top?.key.hasPrefix(same) == true) {     // đang kéo mà chỉ đổi độ nét thì giữ nguyên lớp cũ
            if !live || Overlay.bare(p) { top = (tk, shape, Overlay.top(p, canvas: canvas, rect: rect, source: s, ink: dateInk, maxSide: topMax, gpu: gpu)) } else {
                if top?.name != shape { top = nil }
                let ink = dateInk, gpu = gpu; tops.start(tk, shape, { Overlay.top(p, canvas: canvas, rect: rect, source: s, ink: ink, maxSide: topMax, gpu: gpu) }, baked)
            }
        }
        out.top = plainFX ? nil : top?.tex
        return out
    }

    /// Vẽ một layer vào khung chữ nhật `at` (pixel) của đích.
    func draw(_ e: MTLRenderCommandEncoder, _ l: Layer, at r: CGRect, alpha: Float = 1) {
        var u = LayU(cx: Float(r.minX), cy: Float(r.minY), cw: Float(r.width), ch: Float(r.height),
                     px: Float(l.rect.minX / l.canvas.width), py: Float(l.rect.minY / l.canvas.height), pw: Float(l.rect.width / l.canvas.width), ph: Float(l.rect.height / l.canvas.height),
                     pr: l.paper.x, pg: l.paper.y, pb: l.paper.z, alpha: alpha, hasTop: l.top == nil ? 0 : 1, hasPhoto: 1, vw: 0, vh: 0)
        e.setFragmentBytes(&u, length: MemoryLayout<LayU>.stride, index: 0)
        e.setFragmentTexture(l.photo, index: 0); e.setFragmentTexture(l.top ?? white, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    /// Dựng ảnh hoàn chỉnh (cả khung, chữ) ra một texture đọc được. Chạy đồng bộ, dùng khi lưu và khi đo.
    func still(_ s: Source, _ p: Params, maxSide: CGFloat, flat: Bool = false) -> MTLTexture? {
        let g = Geometry(p, source: s.size, maxSide: maxSide), bands = g.width * g.height > 9_000_000 ? (g.width * g.height + 3_999_999) / 4_000_000 : 1
        guard var cb = gpu.queue.makeCommandBuffer(), let l = encode(cb, s, p, maxSide: maxSide, into: nil, keepBases: 1, bands: bands) else { return nil }
        if bands > 1 { if cb.error != nil { return nil }; guard let c = gpu.queue.makeCommandBuffer() else { return nil }; cb = c; bases = []; scratch = [:] }      // ảnh lớn đã lên màu xong: trả ngay các lớp nền trước khi in khung và ngày
        // số ngày cần biết nền phía sau: dựng ảnh, đo, rồi in
        if p.date && !flat {
            cb.commit(); cb.waitUntilCompleted(); if cb.error != nil { return nil }
            dateInk = DateInk.measure(l, p, s)
            guard let c2 = gpu.queue.makeCommandBuffer() else { return nil }
            let tk = Overlay.topKey(p, l.canvas, s, dateInk)
            top = (tk, "", Overlay.top(p, canvas: l.canvas, rect: l.rect, source: s, ink: dateInk, maxSide: 4096, gpu: gpu)); l.top = top?.tex
            return finish(c2, l)
        }
        if flat { cb.commit(); cb.waitUntilCompleted(); return cb.error == nil ? l.photo : nil }
        return finish(cb, l)
    }
    private func finish(_ cb: MTLCommandBuffer, _ l: Layer) -> MTLTexture? {
        if l.top == nil && l.rect.size == l.canvas { cb.commit(); cb.waitUntilCompleted(); return cb.error == nil ? l.photo : nil }
        let w = Int(l.canvas.width), h = Int(l.canvas.height)
        guard let t = gpu.texture(w, h, storage: .shared) else { return nil }
        gpu.pass(cb, gpu.layer16, to: t, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)) { draw($0, l, at: CGRect(x: 0, y: 0, width: w, height: h)) }
        cb.commit(); cb.waitUntilCompleted(); return cb.error == nil ? t : nil
    }
}

extension MTLTexture {
    /// Đọc vùng ảnh 16 bit về CPU, giá trị 0...1.
    func floats(_ x: Int = 0, _ y: Int = 0, _ w: Int? = nil, _ h: Int? = nil) -> (px: [Float16], w: Int, h: Int) {
        let w = min(w ?? width, width - x), h = min(h ?? height, height - y)
        var a = [Float16](repeating: 0, count: max(0, w * h * 4))
        #if os(macOS)
        // công cụ dựng ảnh thử trên máy Mac: chip đồ họa rời không cho CPU đọc thẳng texture, phải chép qua một vùng nhớ chung
        if w > 0 && h > 0, let b = device.makeBuffer(length: w * h * 8, options: .storageModeShared), let cb = GPU.shared.queue.makeCommandBuffer(), let e = cb.makeBlitCommandEncoder() {
            e.copy(from: self, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: x, y: y, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: w * 8, destinationBytesPerImage: w * h * 8)
            e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            a.withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: b.contents(), byteCount: w * h * 8) }
            return (a, w, h)
        }
        #endif
        if w > 0 && h > 0 { a.withUnsafeMutableBytes { getBytes($0.baseAddress!, bytesPerRow: w * 8, from: MTLRegionMake2D(x, y, w, h), mipmapLevel: 0) } }
        return (a, w, h)
    }
}

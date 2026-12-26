import Foundation
import simd

/// Bảng màu 3D: film, chất âm bản, từng màu, đường cong, tông màu. Chép công thức từ grade() của bản web.
enum Grade {
    static let N = 33
    private static let HU: [Float] = [0, 30, 60, 120, 170, 215, 250, 310]
    @inline(__always) static func cl(_ x: Float) -> Float { min(1, max(0, x)) }
    @inline(__always) static func lum(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }

    struct Hue { var hs, hk, hl: [Float] }

    static func mixHue(_ c: SIMD3<Float>, _ f: Hue) -> SIMD3<Float> {
        if f.hk.isEmpty { return c }
        let r = c.x, g = c.y, b = c.z, top = max(r, g, b), ch = top - min(r, g, b)
        if ch < 1e-4 { return c }
        var h = 60 * (top == r ? (g - b) / ch : top == g ? (b - r) / ch + 2 : (r - g) / ch + 4)
        if h < 0 { h += 360 }
        var i = 7; while i > 0 && HU[i] > h { i -= 1 }
        let n = (i + 1) % 8, t = (h - HU[i]) / ((n != 0 ? HU[n] : 360) - HU[i])
        func at(_ a: [Float]) -> Float { a[i] + (a[n] - a[i]) * t }
        var y = lum(c)
        let w = at(f.hs) * .pi / 180, k = at(f.hk), cb = (b - y) / 1.8556 * k, cr = (r - y) / 1.5748 * k
        let dr = 1.5748 * (cb * sin(w) + cr * cos(w)), db = 1.8556 * (cb * cos(w) - cr * sin(w)), dg = -(0.2126 * dr + 0.0722 * db) / 0.7152
        y = cl(y * (1 + at(f.hl) * ch))
        var q: Float = 1
        let dd = SIMD3(dr, dg, db)
        for j in 0..<3 { let d = dd[j]
            if y + d > 1 { q = min(q, (1 - y) / d) }
            if y + d < 0 { q = min(q, -y / d) }
        }
        return SIMD3(y + dr * q, y + dg * q, y + db * q)
    }

    static func curve(_ x: Float, _ c: [Float]) -> Float {
        let i = min(3, Int(x * 4)), t = x * 4 - Float(i)
        func sl(_ n: Int) -> Float {
            if n == 0 { return c[1] - c[0] }; if n == 4 { return c[4] - c[3] }
            let a = c[n] - c[n - 1], b = c[n + 1] - c[n]; return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        let u = t * t, v = u * t
        return c[i] * (2 * v - 3 * u + 1) + sl(i) * (v - 2 * u + t) + c[i + 1] * (3 * u - 2 * v) + sl(i + 1) * (v - u)
    }

    /// Màu film thật, tra trong bảng dựng từ số liệu hãng phim. Thiếu bảng thì trả nil, dùng công thức cũ.
    private static func real(_ c: SIMD3<Float>, _ f: Look) -> SIMD3<Float>? {
        guard let k = f.ph else { return nil }
        let T = Catalog.film, size = N * N * N * 3, start = k * size
        if T.count < start + size { return nil }
        let top = Float(N - 1), q = simd_clamp(c, .zero, .one) * top
        let r = min(Int(q.x), N - 2), g = min(Int(q.y), N - 2), b = min(Int(q.z), N - 2)
        let t = SIMD3<Float>(q.x - Float(r), q.y - Float(g), q.z - Float(b))
        var o = SIMD3<Float>.zero
        for n in 0..<8 {
            let i = n & 1, j = (n >> 1) & 1, h = n >> 2
            let wr: Float = i == 1 ? t.x : 1 - t.x, wg: Float = j == 1 ? t.y : 1 - t.y, wb: Float = h == 1 ? t.z : 1 - t.z
            let w: Float = wr * wg * wb
            if w <= 0 { continue }
            let a = start + (((b + h) * N + g + j) * N + r + i) * 3
            o += SIMD3<Float>(Float(T[a]), Float(T[a + 1]), Float(T[a + 2])) * (w / 255)
        }
        return o
    }

    static func js(_ c: SIMD3<Float>, _ f: Look, _ hue: Hue) -> SIMD3<Float> {
        if f.id == "goc" { return c }
        if let o = real(c, f) { return o }
        var q: SIMD3<Float>
        if f.bw != 0 { q = SIMD3(repeating: 0.35 * c.x + 0.5 * c.y + 0.15 * c.z) } else {
            let v = lum(c), s = f.s * (1 - f.m * min(1, 3 * max(0, c.y - max(c.x, c.z))))
            q = mixHue(SIMD3(repeating: v) + (c - v) * s, hue)
        }
        var o = SIMD3<Float>()
        for i in 0..<3 {
            var x = cl(q[i]); x = f.cv.isEmpty ? x + (x * x * (3 - 2 * x) - x) * f.c : curve(x, f.cv)
            o[i] = f.l[i] + pow(cl(x), 1 / f.y[i]) * (f.g[i] - f.l[i])
        }
        let v = cl(lum(o))
        for i in 0..<3 { o[i] += f.a[i] * (1 - v) * (1 - v) + f.h[i] * v * v }
        return o
    }

    /// Âm bản rồi in ra giấy: chân và vai film, ba lớp màu tương phản lệch nhau.
    static func negf(_ c: SIMD3<Float>, _ a: Float, _ pp: Float) -> SIMD3<Float> {
        var lin = SIMD3<Float>()
        for i in 0..<3 { lin[i] = pow(max(1e-4, cl(c[i])), 2.2) }
        let y = max(1e-4, lum(lin)), ly = log2(y / 0.18) * (1 + 0.2 * pp), G: SIMD3<Float> = [0.66, 0.635, 0.585] * (1 + 0.12 * pp)
        var o = SIMD3<Float>()
        for i in 0..<3 {
            let x = ly + (log2(lin[i] / 0.18) * (1 + 0.2 * pp) - ly) * (1.16 + 0.1 * pp)
            o[i] = 0.028 + 0.945 / (1 + Foundation.exp(-x * G[i] * 1.1))
        }
        let oy = lum(o), ch = o.max() - o.min()
        if ch > 0.42 { let k = (0.42 + 0.3 * (1 - Foundation.exp(-(ch - 0.42) / 0.3))) / ch; o = SIMD3(repeating: oy) + (o - oy) * k }
        return c + (o - c) * a
    }

    static func skin(_ c: SIMD3<Float>) -> Float {
        let y = 0.299 * c.x + 0.587 * c.y + 0.114 * c.z, a = ((c.x - y) * 0.713 - 0.1) / 0.1, b = ((c.z - y) * 0.564 + 0.08) / 0.1
        return cl(1.8 - a * a - b * b) * cl((y - 0.12) / 0.15)
    }

    static func make(_ p: Params) -> (SIMD3<Float>) -> SIMD3<Float> {
        let f = Catalog.look(p.look), fh = Hue(hs: f.hs, hk: f.hk, hl: f.hl), G = after(p)
        return { G($0, js($0, f, fh)) }
    }

    /// Phần sau màu film gốc: nhận màu ảnh và màu film đã tính sẵn của nó (`js`), rồi in ra giấy ảnh.
    /// Trắng của film hay xám và ngả vàng, còn ảnh scan film thật có trắng gần bằng giấy, gần như không ám:
    /// kéo vùng sáng lên trắng giấy, gỡ bớt sắc ám ở đó, vùng tối và vùng giữa giữ nguyên màu film.
    private static func after(_ p: Params) -> (SIMD3<Float>, SIMD3<Float>) -> SIMD3<Float> {
        let f = Catalog.look(p.look), G = tone(p)
        if f.id == "goc" { return G }
        // bảng film thật đã có sẵn trắng giấy, độ đậm và sắc của nó, không sửa thêm
        if measured(f) { let a = min(1, p.amt * 1.2); return { c, l in inkBlue(G(c, l), a) } }
        // trắng của riêng film, không tính đường cong và hai tông người dùng tự chỉnh, để chỉnh tay vẫn có tác dụng đủ
        var q = p; q.cvs = Params().cvs; q.sa = 0; q.ha2 = 0
        let w = tone(q)(.one, js(.one, f, Hue(hs: f.hs, hk: f.hk, hl: f.hl))), white = max(0.6, w.max()), cast = (w - SIMD3<Float>(repeating: lum(w))) * 0.95
        let paper: Float = p.pw > 0 ? p.pw : ["hn88", "xua", "lien", "hethan", "hethanluc", "ngay200"].contains(f.id) ? 0.95 : 0.985
        let lift = max(0, paper / white - 1), full = min(1, p.amt * 1.2), old = f.bw == 0 ? full : 0
        let airy = full * cl((1 - white) / 0.06)      // film vốn đã trắng tinh thì không đẩy sáng thêm kẻo cháy
        // film nhạt màu thì hoa vàng cũng nhạt theo một phần, không để riêng màu vàng nổi lên
        let gold = f.hk.count > 3 ? old * cl((f.s * (f.hk[2] + f.hk[3]) / 2 - 0.15) / 0.5) : old
        return { c, l in
            var o = G(c, l)
            if old > 0 {
                // chỗ gần trắng mới gỡ sắc ám, đồ vật vàng cam sáng vẫn giữ màu
                let y = cl(lum(o) / white), ch = o.max() - o.min(), r = cl((ch - 0.1) / 0.25), plain: Float = 1 - r * r * (3 - 2 * r)
                o -= cast * (y * y * y * plain)
                // màu càng rực càng bị thuốc nhuộm film chặn lại; màu tối thì sẫm xuống như đỏ của film, không chói như màn hình
                let z0 = cl((ch - 0.15) / 0.5), z = z0 * z0 * (3 - 2 * z0) * old, l1 = lum(o), v = SIMD3<Float>(repeating: l1)
                let keep: Float = 1 - 0.1 * z, dense: Float = 1 - 0.16 * z * cl(1.3 - 1.8 * l1)
                o = (v + (o - v) * keep) * dense
            }
            let y = cl(lum(o) / white)
            if lift > 0 { o *= 1 + lift * pow(y, 1.2) }
            // vùng gần trắng của ảnh scan film thật sáng hẳn lên, không xám đục
            let y5 = y * y * y * y * y; o *= 1 + airy * y5 * (1 - y)
            return old > 0 ? inkBlue(plainGrey(c, keepGold(c, o, gold), (f.nt ?? 0) * old), old) : o
        }
    }

    private static func measured(_ f: Look) -> Bool { f.ph.map { Catalog.film.count >= ($0 + 1) * N * N * N * 3 } ?? false }
    private static func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float { let q = cl((x - a) / (b - a)); return q * q * (3 - 2 * q) }

    /// Trời đêm và đồ xanh sẫm: cảm biến điện thoại cho ra xanh tím chói, film thì trầm như mực. Chỉ bớt rực ở màu xanh vừa tối vừa rực.
    private static func inkBlue(_ o: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let t = o.max(), d = t - o.min()
        if t != o.z || d < 0.5 * t || t < 1e-4 { return o }
        let h = 240 + 60 * (o.x - o.y) / d, y = lum(o)
        let w = ramp(0.5, 0.8, d / t) * ramp(212, 230, h) * (1 - ramp(262, 285, h)) * (1 - ramp(0.25, 0.5, y)) * a
        let v = SIMD3<Float>(repeating: y)
        return v + (o - v) * (1 - 0.38 * w) + SIMD3(0, 0.09 * w * d, 0)
    }

    /// Vải vàng, hoa vàng, đồ ăn cam: phần kéo sáng ở trên làm kênh đỏ chạm trần trước nên màu nhạt thành kem.
    /// Giữ lại gần đủ độ đậm của màu gốc ở đúng những chỗ vàng cam vừa sáng vừa rực, chừa da người.
    private static func keepGold(_ c: SIMD3<Float>, _ o: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let t = c.max(), d = t - c.min()
        if t != c.x && t != c.y || t < 0.5 || d < 0.3 * t { return o }
        let s = d / t, h = t == c.x ? 60 * (c.y - c.z) / d : 120 + 60 * (c.z - c.x) / d
        // da người không rực tới mức này: đồ thật rực thì không nhường cho da nữa
        let ease: Float = 1 - 0.7 * skin(c) * (1 - ramp(0.6, 0.8, s))
        let band: Float = ramp(12, 25, h) * (1 - ramp(60, 90, h))
        let w: Float = ramp(0.3, 0.5, s) * ramp(0.5, 0.75, t) * band * ease * a
        // hoa vàng, hoa cam rất rực: film đẩy sáng quá thì hết chỗ cho màu, hoa nhạt thành kem. Giữ độ sáng và sắc của ảnh gốc.
        let yc: Float = max(lum(c), 1e-4), y1: Float = min(lum(o), yc * 1.06), k0: Float = 0.95 * y1 / yc
        let rich: Float = ramp(0.45, 0.75, s)
        let lemon: Float = ramp(0.25, 0.5, s) * ramp(40, 52, h) * ramp(0.8, 0.95, t)
        let mix: Float = 0.8 * w * max(rich, lemon)
        let hue: SIMD3<Float> = (c - SIMD3<Float>(repeating: yc)) * k0
        let goal: SIMD3<Float> = SIMD3<Float>(repeating: y1) + hue
        let b: SIMD3<Float> = o + (goal - o) * mix
        let m: Float = max(b.max(), 1e-4), room: Float = max(m - b.min(), 1e-4)
        let gain: Float = min(1.6, max(1, 0.95 * s * m / room))
        let k: Float = 1 + w * (gain - 1)
        let v = SIMD3<Float>(repeating: lum(b)), q = v + (b - v) * k
        return q - max(0, q.max() - 1)
    }

    /// Chỗ xám, trắng, đen trong ảnh film sạch màu, chỉ đồ vật mới có màu: bớt sắc ám ở chỗ nhạt, chừa da người.
    private static func plainGrey(_ c: SIMD3<Float>, _ o: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        if a <= 0 { return o }
        let v = SIMD3<Float>(repeating: lum(o))
        return v + (o - v) * (1 - a * (1 - ramp(0.05, 0.22, o.max() - o.min())) * (1 - 0.8 * skin(c)))
    }

    private static func tone(_ p: Params) -> (SIMD3<Float>, SIMD3<Float>) -> SIMD3<Float> {
        let f = Catalog.look(p.look)
        let U = Hue(hs: p.qs.map { $0 * 32 }, hk: p.qk.enumerated().map { 1 + $1 + ($0 == 1 ? p.sk : 0) }, hl: p.ql.map { $0 * 0.7 })
        let hsl = p.sk != 0 || (p.qs + p.qk + p.ql).contains { $0 != 0 }
        func isId(_ c: [Float]) -> Bool { zip(c, Params.Curves.id).allSatisfy { abs($0 - $1) < 0.004 } }
        let cm = !isId(p.cvs.m), cc = [p.cvs.r, p.cvs.g, p.cvs.b], ccOn = cc.map { !isId($0) }
        func tintOf(_ h: Float) -> SIMD3<Float> {
            var c = SIMD3<Float>()
            for (i, n) in [Float(0), 8, 4].enumerated() { let k = fmod(n + h * 12, 12); c[i] = 0.5 - 0.5 * max(-1, min(k - 3, 9 - k, 1)) }
            return c - lum(c)
        }
        let S = tintOf(p.sc), H = tintOf(p.hc), bt = f.bt.map { SIMD3($0[0], $0[1], $0[2]) } ?? .zero
        // bảng film thật đã là âm bản in ra giấy: chỉ phần người dùng kéo thêm mới cộng vào
        let scan = measured(f), neg: Float = scan ? max(0, p.neg - 0.55) + min(0.5, abs(p.push) * 0.5) : p.neg
        return { c, l in
            var o: SIMD3<Float>
            if f.id == "goc" { o = c } else if scan { o = c + (l - c) * p.amt } else if f.bw != 0 {
                let y = lum(c), a = max(p.amt, 0.5); o = SIMD3(repeating: y) + (l - y) * a
            } else { o = c + (l - c) * (p.amt * (1 - 0.3 * skin(c))) }
            if neg != 0 && f.bw == 0 { o = negf(o, neg * (1 - 0.5 * skin(c)), p.push) }
            if p.deep != 0 { o *= 1 - p.deep * 0.42 * pow(max(0, o.max() - o.min()), 1.4) }
            if hsl { o = mixHue(simd_clamp(o, .zero, .one), U) }
            if cm { for i in 0..<3 { o[i] = curve(min(0.9999, cl(o[i])), p.cvs.m) } }
            for i in 0..<3 where ccOn[i] { o[i] = curve(min(0.9999, cl(o[i])), cc[i]) }
            if p.sa != 0 || p.ha2 != 0 {
                let y = cl(lum(o)), a = p.sa * 0.34 * (1 - y) * (1 - y) * min(1, y * 6 + 0.25), b = p.ha2 * 0.34 * y * y * min(1, (1 - y) * 6 + 0.25)
                o += S * a + H * b
            }
            if !scan && (f.bn != 0 || f.bt != nil) {
                let y = cl(lum(o)), w0 = 1 - cl(y / 0.32), w = w0 * w0, m = 1 - w * f.bn
                o = SIMD3(repeating: y) + (o - y) * m + bt * w
            }
            return o
        }
    }

    /// RGBA16Float, đỏ chạy nhanh nhất. Chia đều cho các nhân CPU, khoảng 1 đến 3 ms trên iPhone.
    static func table(_ p: Params) -> [Float16] {
        lock.lock(); let ready = warmed.first { $0.key == p.lutKey }?.px; lock.unlock()
        return ready ?? build(p)
    }
    /// Tính trước bảng màu của hai màu nằm cạnh, để vuốt sang là có ngay.
    nonisolated(unsafe) private static var warmed: [(key: Params.LutKey, px: [Float16])] = []
    static func warm(_ p: Params) {
        let k = p.lutKey; lock.lock(); let had = warmed.contains { $0.key == k }; lock.unlock(); if had { return }
        let t = build(p); lock.lock(); warmed.append((k, t)); if warmed.count > 6 { warmed.removeFirst() }; lock.unlock()
    }
    private static func build(_ p: Params) -> [Float16] {
        let G = after(p), N = N, F = film(p.look)
        var out = [Float16](repeating: 1, count: N * N * N * 4)
        out.withUnsafeMutableBufferPointer { buf in
            let b0 = UnsafeSendable(buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: N) { b in
                for g in 0..<N { for r in 0..<N {
                    let i = (b * N + g) * N + r, j = i * 4, o = simd_clamp(G(SIMD3(Float(r), Float(g), Float(b)) / 32, F[i]), .zero, .one)
                    b0.p[j] = Float16(o.x); b0.p[j + 1] = Float16(o.y); b0.p[j + 2] = Float16(o.z)
                } }
            }
        }
        return out
    }
    struct UnsafeSendable<T>: @unchecked Sendable { let p: UnsafeMutablePointer<T>; init(_ p: UnsafeMutablePointer<T>) { self.p = p } }

    /// Màu film gốc chỉ phụ thuộc loại film, lại là phần tính nặng nhất. Giữ lại mọi film đã tính (mỗi film 0,6 MB), nếu không
    /// thì lúc dựng dải ô màu các film khác đẩy mất film đang dùng và tay kéo bị khựng. Máy thiếu bộ nhớ thì `forget`.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var films: [String: [SIMD3<Float>]] = [:]
    static func forget() { lock.lock(); films = [:]; warmed = []; lock.unlock() }
    private static func film(_ id: String) -> [SIMD3<Float>] {
        lock.lock(); let kept = films[id]; lock.unlock()
        if let kept { return kept }
        let f = Catalog.look(id), fh = Hue(hs: f.hs, hk: f.hk, hl: f.hl), N = N
        var px = [SIMD3<Float>](repeating: .zero, count: N * N * N)
        px.withUnsafeMutableBufferPointer { buf in
            let q = UnsafeSendable(buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: N) { b in
                for g in 0..<N { for r in 0..<N { q.p[(b * N + g) * N + r] = js(SIMD3(Float(r), Float(g), Float(b)) / 32, f, fh) } }
            }
        }
        lock.lock(); films[id] = px; lock.unlock()
        return px
    }
}

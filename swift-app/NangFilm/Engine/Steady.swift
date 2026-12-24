import Foundation

/// Dời, xoay và phóng rất nhẹ giữa hai khung hình, tính theo cạnh ngắn: p' = p + a*p + b*(xoay p) + t, gốc ở giữa ảnh.
struct Nudge: Equatable {
    var a: Float = 0, b: Float = 0, x: Float = 0, y: Float = 0
    /// Độ lệch lớn nhất ở góc ảnh, theo cạnh ngắn. `tall`: nửa cạnh dài chia cạnh ngắn.
    func reach(_ tall: Float) -> Float { max(abs(x), abs(y)) + (abs(a) + abs(b)) * tall }
}

/// Bù rung tay khi gộp nhiều khung hình. Khung đầu làm mốc, các khung sau được đo độ lệch so với mốc.
/// Người, xe đang chạy qua bị coi là điểm lạc và bỏ qua, nên nền vẫn đứng yên.
final class Steady {
    private struct Level { let w, h: Int; var px: [Float]; var at: [Int32] = [], g: [SIMD2<Float>] = [] }
    private var ref: [Level] = [], last = Nudge()
    /// Khung mốc quá trơn (trời đêm, tường trắng), không có nét nào để bám.
    var blind: Bool { ref.first.map { $0.at.count < 60 } ?? false }

    /// Ảnh xám thu nhỏ từ khung BGRA, mỗi điểm lấy trung bình 16 mẫu rải đều trong ô. Cạnh ngắn khoảng 240 điểm.
    static func gray(_ p: UnsafePointer<UInt8>, _ W: Int, _ H: Int, _ row: Int) -> (px: [Float], w: Int, h: Int) {
        let k = max(1, min(W, H) / 240), w = W / k, h = H / k
        var o = [Float](repeating: 0, count: w * h); let q = [0, 1, 2, 3].map { min(k - 1, ($0 * 2 + 1) * k / 8) }
        o.withUnsafeMutableBufferPointer { o in
            for y in 0..<h { for x in 0..<w {
                var s = 0; for v in q { let r = p + (y * k + v) * row; for u in q { let c = r + (x * k + u) * 4; s += Int(c[0]) + 2 * Int(c[1]) + Int(c[2]) } }
                o[y * w + x] = Float(s) / Float(16 * 4 * 255)
            } }
        }
        return (o, w, h)
    }
    private static func half(_ a: Level) -> Level {
        let w = a.w / 2, h = a.h / 2; var o = [Float](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { let i = y * 2 * a.w + x * 2; o[y * w + x] = (a.px[i] + a.px[i + 1] + a.px[i + a.w] + a.px[i + a.w + 1]) / 4 } }
        return Level(w: w, h: h, px: o)
    }
    private static func pyramid(_ px: [Float], _ w: Int, _ h: Int) -> [Level] { let a = Level(w: w, h: h, px: px), b = half(a); return [a, b, half(b)] }

    /// Trả về độ lệch cần bù, hoặc nil nếu không khớp được với khung mốc.
    func track(_ px: [Float], _ w: Int, _ h: Int) -> Nudge? {
        let P = Self.pyramid(px, w, h)
        if ref.isEmpty { ref = P.map(Self.edges); return Nudge() }
        guard ref[0].w == w, ref[0].h == h else { return nil }
        var n = last, good = false
        for l in [2, 1, 0] { good = Self.solve(ref[l], P[l], &n, l == 0 ? 6 : 12) }
        if !good { return nil }
        last = n; return n
    }
    /// Chọn những điểm có nét rõ trên khung mốc, tối đa khoảng 6000 điểm.
    private static func edges(_ l0: Level) -> Level {
        var l = l0, all: [(Int32, SIMD2<Float>, Float)] = []
        for y in 2..<l.h - 2 { for x in 2..<l.w - 2 {
            let i = y * l.w + x, g = SIMD2((l.px[i + 1] - l.px[i - 1]) / 2, (l.px[i + l.w] - l.px[i - l.w]) / 2), m = g.x * g.x + g.y * g.y
            if m > 1.6e-5 { all.append((Int32(i), g, m)) }
        } }
        if all.count > 6000 { let s = all.map { $0.2 }.sorted(), cut = s[s.count - min(s.count, 12000)]; let k = all.filter { $0.2 >= cut }; all = stride(from: 0, to: k.count, by: max(1, k.count / 6000)).map { k[$0] } }
        l.at = all.map { $0.0 }; l.g = all.map { $0.1 }; return l
    }
    private static func solve(_ R: Level, _ I: Level, _ n: inout Nudge, _ rounds: Int) -> Bool {
        if R.at.count < 60 { return false }
        let w = I.w, h = I.h, S = Float(min(w, h)), cx = Float(w - 1) / 2, cy = Float(h - 1) / 2
        var err = [Float](repeating: .nan, count: R.at.count), scale: Float = 0.1, seen = 0
        for _ in 0..<rounds {
            var mags: [Float] = []; mags.reserveCapacity(R.at.count / 4 + 1); seen = 0
            I.px.withUnsafeBufferPointer { px in
                for (j, i) in R.at.enumerated() {
                    let x = Float(Int(i) % w) - cx, y = Float(Int(i) / w) - cy
                    let u = x + n.a * x - n.b * y + n.x * S + cx, v = y + n.a * y + n.b * x + n.y * S + cy
                    if !(u >= 0 && v >= 0 && u < Float(w - 1) && v < Float(h - 1)) { err[j] = .nan; continue }
                    let ui = Int(u), vi = Int(v), f = u - Float(ui), g = v - Float(vi), k = vi * w + ui
                    let s = (px[k] * (1 - f) + px[k + 1] * f) * (1 - g) + (px[k + w] * (1 - f) + px[k + w + 1] * f) * g
                    err[j] = s - R.px[Int(i)]; seen += 1; if j & 3 == 0 { mags.append(abs(err[j])) }
                }
            }
            if seen < R.at.count / 2 || mags.count < 10 { return false }
            mags.sort(); scale = max(0.004, mags[mags.count / 2] * 2.5)
            var H = [Double](repeating: 0, count: 16), q = [Double](repeating: 0, count: 4); let c2 = scale * scale
            for (j, i) in R.at.enumerated() {
                let e = err[j]; if e.isNaN { continue }
                let r = e * e / c2; if r > 9 { continue }
                let t = 1 / (1 + r), W = Double(t * t), x = (Float(Int(i) % w) - cx) / S, y = (Float(Int(i) / w) - cy) / S, g = R.g[j] * S
                let J = [Double(g.x * x + g.y * y), Double(g.y * x - g.x * y), Double(g.x), Double(g.y)]
                for a in 0..<4 { q[a] += W * J[a] * Double(e); for b in a..<4 { H[a * 4 + b] += W * J[a] * J[b] } }
            }
            for a in 0..<4 { for b in 0..<a { H[a * 4 + b] = H[b * 4 + a] }; H[a * 5] *= 1.0001 }
            guard let d = solve4(H, q) else { return false }
            n.a -= Float(d[0]); n.b -= Float(d[1]); n.x -= Float(d[2]); n.y -= Float(d[3])
            if n.reach(1) > 0.25 || n.reach(1).isNaN { return false }
            if d.map(abs).max()! * Double(S) < 0.01 { break }
        }
        return scale < 0.25
    }
    private static func solve4(_ A0: [Double], _ b0: [Double]) -> [Double]? {
        var A = A0, b = b0
        for i in 0..<4 {
            var p = i; for r in 0..<4 where r > i && abs(A[r * 4 + i]) > abs(A[p * 4 + i]) { p = r }
            if abs(A[p * 4 + i]) < 1e-9 { return nil }
            if p != i { for c in 0..<4 { A.swapAt(i * 4 + c, p * 4 + c) }; b.swapAt(i, p) }
            for r in 0..<4 where r > i { let f = A[r * 4 + i] / A[i * 4 + i]; for c in i..<4 { A[r * 4 + c] -= f * A[i * 4 + c] }; b[r] -= f * b[i] }
        }
        var x = [Double](repeating: 0, count: 4)
        for i in [3, 2, 1, 0] { var s = b[i]; for c in 0..<4 where c > i { s -= A[i * 4 + c] * x[c] }; x[i] = s / A[i * 4 + i] }
        return x
    }
}

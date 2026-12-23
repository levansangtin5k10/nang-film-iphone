import CoreGraphics
import Foundation
import Metal
import simd

/// Xóa mụn và vết nhỏ trên mặt.
///
/// Chỉ tìm những chấm tròn đỏ hoặc sẫm hơn da quanh nó; nếp nhăn, sợi tóc, bóng mũi đều kéo dài nên bị loại.
/// Kết quả là một lớp bù màu mịn cộng vào ảnh gốc, vì vậy lỗ chân lông ở chỗ đó vẫn còn nguyên.
enum Heal {
    struct Patch { let texture: MTLTexture, rect: CGRect, count: Int }     // rect theo ảnh gốc 0...1
    private struct Spot { var x, y, r: Int, power, red: Float }

    static func make(_ t: MTLTexture, _ faces: [Scene.Face]) -> Patch? {
        guard let big = faces.map(\.box.height).max(), big > 0.08 else { return nil }
        let H = CGFloat(t.height), side = CGFloat(max(t.width, t.height)), k = min(1, 480 / (big * H))
        guard 200 <= big * H, let g = Photo.pixels(t, maxSide: side * k) else { return nil }
        // vùng chứa mọi khuôn mặt đủ lớn
        let use = faces.filter { $0.box.height * CGFloat(g.h) >= 200 }
        var all = CGRect.null; for f in use { all = all.union(oval(f.box)) }
        all = all.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)); if all.isNull || all.isEmpty { return nil }
        let x0 = Int(all.minX * CGFloat(g.w)), y0 = Int(all.minY * CGFloat(g.h)), w = min(g.w - x0, Int(all.width * CGFloat(g.w))), h = min(g.h - y0, Int(all.height * CGFloat(g.h)))
        if w < 60 || h < 60 { return nil }
        var I = [SIMD3<Float>](repeating: .zero, count: w * h)
        for y in 0..<h { for x in 0..<w { let q = ((y + y0) * g.w + x + x0) * 4; I[y * w + x] = SIMD3(Float(g.px[q]), Float(g.px[q + 1]), Float(g.px[q + 2])) / 255 } }
        var out = [SIMD3<Float>](repeating: .zero, count: w * h), n = 0
        for f in use {
            var skin = [Float](repeating: 0, count: w * h); let o = oval(f.box)
            func px(_ r: CGRect) -> CGRect { CGRect(x: r.minX * CGFloat(g.w) - CGFloat(x0), y: r.minY * CGFloat(g.h) - CGFloat(y0), width: r.width * CGFloat(g.w), height: r.height * CGFloat(g.h)) }
            let e = px(o), keep = f.skip.map(px)
            for y in max(0, Int(e.minY))..<max(0, min(h, Int(e.maxY))) { for x in max(0, Int(e.minX))..<max(0, min(w, Int(e.maxX))) {
                if near(x, y, e) && tone(I[y * w + x]) > 0.25 && !keep.contains(where: { inside(x, y, $0) }) { skin[y * w + x] = 1 }
            } }
            n += clean(I, skin, w, h, Float(f.box.height * CGFloat(g.h)) / 480, &out)
        }
        if n == 0 { return nil }
        var a = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<w * h { a[i * 4] = Float16(out[i].x); a[i * 4 + 1] = Float16(out[i].y); a[i * 4 + 2] = Float16(out[i].z) }
        guard let m = GPU.shared.rgba16(a, w, h) else { return nil }
        return Patch(texture: m, rect: CGRect(x: CGFloat(x0) / CGFloat(g.w), y: CGFloat(y0) / CGFloat(g.h), width: CGFloat(w) / CGFloat(g.w), height: CGFloat(h) / CGFloat(g.h)), count: n)
    }

    /// Khung mặt của Vision chỉ tới chân mày: nới lên trán, bớt hai bên để không chạm tóc và tai.
    private static func oval(_ b: CGRect) -> CGRect { CGRect(x: b.minX + b.width * 0.03, y: b.minY - b.height * 0.2, width: b.width * 0.94, height: b.height * 1.2) }
    private static func inside(_ x: Int, _ y: Int, _ r: CGRect) -> Bool {
        let u: CGFloat = (CGFloat(x) - r.midX) / max(1, r.width / 2), v: CGFloat = (CGFloat(y) - r.midY) / max(1, r.height / 2); return u * u + v * v < 1
    }
    /// Khung bo góc, rộng hơn hình bầu dục: mặt nghiêng có thái dương nằm sát góc khung.
    private static func near(_ x: Int, _ y: Int, _ r: CGRect) -> Bool {
        let u: CGFloat = (CGFloat(x) - r.midX) / max(1, r.width / 2), v: CGFloat = (CGFloat(y) - r.midY) / max(1, r.height / 2); let a = u * u, b = v * v; return a * a + b * b < 1
    }
    private static let L = SIMD3<Float>(0.2126, 0.7152, 0.0722)
    /// Giống hàm skin() trong Shaders.metal.
    private static func tone(_ q: SIMD3<Float>) -> Float {
        let v: Float = q.x * 0.299 + q.y * 0.587 + q.z * 0.114, x: Float = ((q.x - v) * 0.713 - 0.1) / 0.1, w: Float = ((q.z - v) * 0.564 + 0.08) / 0.1
        return max(0, min(1, 1.8 - x * x - w * w)) * max(0, min(1, (v - 0.12) / 0.15))
    }
    private static func blur(_ a: [Float], _ w: Int, _ h: Int, _ s: Float) -> [Float] {
        let r = max(1, Int((s * 0.98).rounded())); return Near.box(Near.box(Near.box(a, w, h, r), w, h, r), w, h, r)
    }

    private static func clean(_ I: [SIMD3<Float>], _ skin: [Float], _ w: Int, _ h: Int, _ u: Float, _ out: inout [SIMD3<Float>]) -> Int {
        let n = w * h, wide = 13 * u
        let W = blur(skin, w, h, wide), core = blur(skin, w, h, 3 * u)
        var S = [SIMD3<Float>](repeating: .zero, count: n), M = S
        for c in 0..<3 {
            let p = I.map { $0[c] }, s = blur(p, w, h, 1.8 * u); var q = p; for i in 0..<n { q[i] *= skin[i] }
            let m = blur(q, w, h, wide); for i in 0..<n { S[i][c] = s[i]; M[i][c] = m[i] / (W[i] + 1e-4) }
        }
        var dark = [Float](repeating: 0, count: n), red = dark, d = dark
        for i in 0..<n where core[i] > 0.6 {
            let lm = dot(M[i], L), ls = dot(S[i], L)
            dark[i] = (lm - ls) / max(lm, 0.12) * 0.6; red[i] = (S[i].x - S[i].y) - (M[i].x - M[i].y)
            d[i] = max(dark[i], -0.01) + 0.9 * max(red[i], 0)
        }
        func at(_ a: [Float], _ x: Float, _ y: Float) -> Float { a[max(0, min(h - 1, Int(y.rounded()))) * w + max(0, min(w - 1, Int(x.rounded())))] }
        let dir = (0..<12).map { i -> SIMD2<Float> in let a = Float(i) * .pi / 6; return SIMD2(cos(a), sin(a)) }
        let edge = max(4, Int(24 * u)), gap = max(2, Int(5 * u)); var found: [Spot] = []
        if w <= edge * 2 || h <= edge * 2 { return 0 }
        for y in edge..<h - edge { for x in edge..<w - edge {
            let i = y * w + x, p = d[i]; if p < 0.04 { continue }
            var top = true
            scan: for b in -gap...gap { for a in -gap...gap where d[i + b * w + a] > p { top = false; break scan } }
            // nốt ruồi: sẫm hẳn mà không đỏ, là nét riêng của người ta nên giữ lại
            if !top || (dark[i] > 0.15 && red[i] < 0.03) { continue }
            for r0 in [4, 6, 8, 11, 14] as [Float] {
                let r = r0 * u; var low = 0, ok = 0
                for q in dir { if at(d, Float(x) + q.x * r, Float(y) + q.y * r) < 0.4 * p { low += 1 }; if at(skin, Float(x) + q.x * r * 1.5, Float(y) + q.y * r * 1.5) > 0.5 { ok += 1 } }
                if low >= 11 { if ok >= 11 { found.append(Spot(x: x, y: y, r: max(2, Int(r.rounded())), power: p, red: red[i])) }; break }
            }
        } }
        let reach = 45 * u
        let spots = found.filter { s in
            if s.red >= 0.02 { return true }
            // tàn nhang và chân râu: nhiều chấm không đỏ nằm sát nhau, để nguyên
            var near = -1; for t in found { let a = Float(s.x - t.x), b = Float(s.y - t.y); if a * a + b * b < reach * reach { near += 1 } }
            return near < 7
        }
        for s in spots {
            let R = Float(s.r), m = Int(R * 1.6) + 2
            var P: [SIMD2<Float>] = [], C: [SIMD3<Float>] = [], Y: [Float] = []
            for q in dir { let x = max(0, min(Float(w - 1), Float(s.x) + q.x * R * 1.6)), y = max(0, min(Float(h - 1), Float(s.y) + q.y * R * 1.6)), c = S[Int(y.rounded()) * w + Int(x.rounded())]; P.append(SIMD2(x, y)); C.append(c); Y.append(dot(c, L)) }
            let med = Y.sorted()[6], G = Y.map { v -> Float in let e = (v - med) / 0.05; return exp(-e * e) }
            for y in max(0, s.y - m)...min(h - 1, s.y + m) { for x in max(0, s.x - m)...min(w - 1, s.x + m) {
                let a = Float(x - s.x), b = Float(y - s.y), r = (a * a + b * b).squareRoot() / R, t = max(0, min(1, (r - 0.75) / 0.75)), k = 1 - t * t * (3 - 2 * t); if k <= 0 { continue }
                var sum = SIMD3<Float>.zero, tot: Float = 0
                for j in 0..<12 { let e = SIMD2<Float>(Float(x), Float(y)) - P[j], g = G[j] / (dot(e, e) + R * R * 0.3); sum += C[j] * g; tot += g }
                let i = y * w + x, v = (sum / max(tot, 1e-6) - S[i]) * k; if dot(abs(v), .one) > dot(abs(out[i]), .one) { out[i] = v }
            } }
        }
        return spots.count
    }
}

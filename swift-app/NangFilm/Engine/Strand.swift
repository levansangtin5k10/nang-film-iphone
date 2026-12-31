import Foundation

/// Sợi mảnh sáng chìa ra ngoài chủ thể (ria mèo, tóc bay ngược nắng, râu lúa cầm trên tay): mặt nạ thô không ôm tới nên chúng bị xóa mờ theo phông.
/// Ở đây tìm những đường sáng mảnh mọc ra từ mép chủ thể, có ngọn, nằm trên phông vốn đã nhòe, rồi giữ chúng nét như chủ thể.
/// Không nhận: đường chạy dọc mép (mép vải, bóng dưới chân), đường dài chạm khung (rãnh tường, cột), đường trên phông nét nhiều mảng (băng rôn, lá).
/// Thử trên ảnh mèo ngược sáng tocnang0 (lượt 359) và bộ lá nắng; nguyên mẫu Python: cong-cu/strand.py.
enum Strand {
    /// `px`: RGBA8 của ảnh dẫn, `x`: độ phủ chủ thể 0...1 cùng cỡ. Trả về phần độ phủ thêm cho sợi (0 ở chỗ không có), hoặc nil nếu không có sợi nào.
    static func find(_ px: [UInt8], _ x: [Float], _ w: Int, _ h: Int) -> [Float]? {
        let n = w * h, mn = min(w, h)
        guard w > 32, h > 32, px.count >= n * 4, x.count == n else { return nil }
        let Y: [Float] = Near.fill(n) { i in lum(px, i) }
        // đường sáng mảnh: trị riêng âm lớn của ma trận Hessian, ở hai cỡ
        var R = [Float](repeating: 0, count: n)
        for s: Float in [1.0, 1.6] {
            let b = gauss(Y, w, h, s)
            for v in 1..<(h - 1) { for u in 1..<(w - 1) {
                let i = v * w + u
                let c: Float = b[i]
                let xx: Float = 4 * (b[i + 1] + b[i - 1] - 2 * c)
                let yy: Float = 4 * (b[i + w] + b[i - w] - 2 * c)
                let p1: Float = b[i + w + 1] - b[i + w - 1], p2: Float = b[i - w + 1] - b[i - w - 1]
                let xy: Float = p1 - p2
                let m: Float = (xx + yy) / 2, e: Float = (xx - yy) / 2
                let d: Float = (e * e + xy * xy).squareRoot(), l2: Float = m - d, l1: Float = m + d
                if l2 < 0 && abs(l1) < 0.5 * abs(l2) { R[i] = max(R[i], -l2 * s * s) }
            } }
        }
        // sáng hơn nền quanh nó
        let bg = Near.box(Y, w, h, 4)
        // nền quanh sợi phải vốn đã nhòe: đo độ gắt ở ảnh thu nhỏ 4 lần để chính các sợi mảnh không tính vào
        let w4 = w / 4, h4 = h / 4
        var s4 = [Float](repeating: 0, count: w4 * h4)
        for v in 0..<h4 { for u in 0..<w4 { var t: Float = 0; for b in 0..<4 { for a in 0..<4 { t += Y[(v * 4 + b) * w + u * 4 + a] } }; s4[v * w4 + u] = t / 16 } }
        s4 = median3(s4, w4, h4)
        var g4 = [Float](repeating: 0, count: w4 * h4)
        for v in 1..<(h4 - 1) { for u in 1..<(w4 - 1) {
            let i = v * w4 + u
            let gx = (s4[i - w4 + 1] + 2 * s4[i + 1] + s4[i + w4 + 1]) - (s4[i - w4 - 1] + 2 * s4[i - 1] + s4[i + w4 - 1])
            let gy = (s4[i + w4 - 1] + 2 * s4[i + w4] + s4[i + w4 + 1]) - (s4[i - w4 - 1] + 2 * s4[i - w4] + s4[i - w4 + 1])
            g4[i] = (gx * gx + gy * gy).squareRoot()
        } }
        let ob = Near.fill(n) { x[$0] < 0.5 ? Float(1) : 0 }
        let gb = Near.fill(n) { i in g4[min(h4 - 1, i / w / 4) * w4 + min(w4 - 1, i % w / 4)] * ob[i] }
        let busyT = Near.box(gb, w, h, 15), obT = Near.box(ob, w, h, 15)
        var S = [Float](repeating: 0, count: n)
        for i in 0..<n where R[i] > 0 {
            let busy = busyT[i] / max(obT[i], 1e-3)
            let r = R[i] * clamp((Y[i] - bg[i] - 0.04) / 0.08) * clamp((0.5 - busy) / 0.15)
            S[i] = clamp((r - 0.04) / 0.08)
        }
        // mọc dần từ mép chủ thể theo những điểm có dáng sợi
        var inside = [Bool](repeating: false, count: n), on = inside
        for i in 0..<n where x[i] > 0.5 { inside[i] = true }
        var front: [Int] = []
        for v in 0..<h { for u in 0..<w {
            let i = v * w + u; guard !inside[i] && S[i] > 0.3 else { continue }
            var near = false
            for b in max(0, v - 2)...min(h - 1, v + 2) { for a in max(0, u - 2)...min(w - 1, u + 2) where inside[b * w + a] { near = true } }
            if near { on[i] = true; front.append(i) }
        } }
        if front.isEmpty { return nil }
        let reach = Int(Float(mn) * 0.22)
        for _ in 0..<reach {
            var next: [Int] = []
            for i in front { let u = i % w, v = i / w
                for b in max(0, v - 1)...min(h - 1, v + 1) { for a in max(0, u - 1)...min(w - 1, u + 1) {
                    let j = b * w + a; if !on[j] && !inside[j] && S[j] > 0.15 { on[j] = true; next.append(j) }
                } }
            }
            if next.isEmpty { break }; front = next
        }
        // khoảng cách tới chủ thể (gần đúng, hai lượt)
        var dist = [Float](repeating: 1e9, count: n)
        for i in 0..<n where inside[i] { dist[i] = 0 }
        let D: Float = 1.4142
        for v in 0..<h { for u in 0..<w { let i = v * w + u; var d = dist[i]
            if u > 0 { d = min(d, dist[i - 1] + 1) }; if v > 0 { d = min(d, dist[i - w] + 1); if u > 0 { d = min(d, dist[i - w - 1] + D) }; if u < w - 1 { d = min(d, dist[i - w + 1] + D) } }
            dist[i] = d } }
        for v in stride(from: h - 1, through: 0, by: -1) { for u in stride(from: w - 1, through: 0, by: -1) { let i = v * w + u; var d = dist[i]
            if u < w - 1 { d = min(d, dist[i + 1] + 1) }; if v < h - 1 { d = min(d, dist[i + w] + 1); if u < w - 1 { d = min(d, dist[i + w + 1] + D) }; if u > 0 { d = min(d, dist[i + w - 1] + D) } }
            dist[i] = d } }
        for i in 0..<n where on[i] && dist[i] < 3 { on[i] = false }
        // từng sợi: mảnh, có ngọn, chĩa ra xa khỏi chủ thể, không chạm khung
        var lab = [Int32](repeating: -1, count: n), add = [Float](repeating: 0, count: n), any = false
        for s0 in 0..<n where on[s0] && lab[s0] < 0 {
            var Q = [s0], k = 0; lab[s0] = 0
            var x0 = w, y0 = h, x1 = 0, y1 = 0; var far: Float = 0
            while k < Q.count { let i = Q[k]; k += 1; let u = i % w, v = i / w
                x0 = min(x0, u); x1 = max(x1, u); y0 = min(y0, v); y1 = max(y1, v); far = max(far, dist[i])
                for b in max(0, v - 1)...min(h - 1, v + 1) { for a in max(0, u - 1)...min(w - 1, u + 1) { let j = b * w + a; if on[j] && lab[j] < 0 { lab[j] = 0; Q.append(j) } } }
            }
            let L = Float(max(x1 - x0 + 1, y1 - y0 + 1)), a = Float(Q.count), edge = x0 == 0 || y0 == 0 || x1 == w - 1 || y1 == h - 1
            if a >= 6 && L >= 8 && L <= Float(mn) * 0.2 && a <= L * 4 && far < Float(reach) * 0.85 && far >= 0.5 * L && !edge {
                for i in Q { add[i] = S[i] }; any = true
            }
        }
        if !any { return nil }
        add = gauss(add, w, h, 0.7)
        return Near.fill(n) { i in inside[i] ? 0 : clamp(add[i] * 1.3) }
    }

    /// Ghi sợi vào kết quả tách nền: độ phủ theo độ sáng (sợi sáng là chủ thể, nền tối hơn là phông), để ảnh đủ cỡ vẫn nét từng sợi.
    static func apply(_ add: [Float], _ px: [UInt8], _ w: Int, _ h: Int, _ out: inout Matting.Result) {
        let n = w * h
        let Y: [Float] = Near.fill(n) { i in lum(px, i) }
        // nền dưới sợi: trung bình những điểm quanh đó không thuộc sợi
        let free = Near.fill(n) { add[$0] < 0.05 ? Float(1) : 0 }
        let fy = Near.box(Near.fill(n) { Y[$0] * free[$0] }, w, h, 3), fw = Near.box(free, w, h, 3)
        let zone = Near.box(add, w, h, 2)
        for i in 0..<n where zone[i] > 0.01 {
            let base = fy[i] / max(fw[i], 1e-3)
            var top = Y[i]; let u = i % w, v = i / w
            for b in max(0, v - 2)...min(h - 1, v + 2) { for a in max(0, u - 2)...min(w - 1, u + 2) where add[b * w + a] > 0.2 { top = max(top, Y[b * w + a]) } }
            let k = 1 / max(top - base, 0.06), q = clamp(zone[i] * 4)
            let was = SIMD4<Float>(Float(out.coef[i * 4]), Float(out.coef[i * 4 + 1]), Float(out.coef[i * 4 + 2]), Float(out.coef[i * 4 + 3]))
            let cr = Float(px[i * 4]) / 255, cg = Float(px[i * 4 + 1]) / 255, cb = Float(px[i * 4 + 2]) / 255
            let old: Float = was.x * cr + was.y * cg + was.z * cb + was.w
            if old > 0.9 { continue }      // đã là chủ thể
            let line = SIMD4<Float>(0.299 * k, 0.587 * k, 0.114 * k, -base * k)
            let c = was * (1 - q) + line * q
            for j in 0..<4 { out.coef[i * 4 + j] = Float16(c[j]) }
            out.alpha[i] = max(out.alpha[i], UInt8(clamp(add[i]) * 255))
        }
    }

    private static func clamp(_ v: Float) -> Float { max(0, min(1, v)) }
    private static func lum(_ px: [UInt8], _ i: Int) -> Float {
        let r = Float(px[i * 4]), g = Float(px[i * 4 + 1]), b = Float(px[i * 4 + 2])
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255
    }

    private static func gauss(_ a: [Float], _ w: Int, _ h: Int, _ s: Float) -> [Float] {
        let r = max(1, Int((s * 3).rounded(.up)))
        var k = (-r...r).map { exp(-Float($0 * $0) / (2 * s * s)) }; let t = k.reduce(0, +); k = k.map { $0 / t }
        var m = [Float](repeating: 0, count: a.count), o = m
        for v in 0..<h { for u in 0..<w { var z: Float = 0; for d in -r...r { z += a[v * w + min(w - 1, max(0, u + d))] * k[d + r] }; m[v * w + u] = z } }
        for v in 0..<h { for u in 0..<w { var z: Float = 0; for d in -r...r { z += m[min(h - 1, max(0, v + d)) * w + u] * k[d + r] }; o[v * w + u] = z } }
        return o
    }

    private static func median3(_ a: [Float], _ w: Int, _ h: Int) -> [Float] {
        var o = a
        for v in 1..<max(1, h - 1) { for u in 1..<max(1, w - 1) {
            var z: [Float] = []; z.reserveCapacity(9)
            for b in -1...1 { for c in -1...1 { z.append(a[(v + b) * w + u + c]) } }
            z.sort(); o[v * w + u] = z[4]
        } }
        return o
    }
}

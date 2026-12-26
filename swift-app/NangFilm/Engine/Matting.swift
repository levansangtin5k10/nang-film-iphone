import Foundation
import simd

/// Tách viền chủ thể: từ mặt nạ thô, tính lại từng điểm ở dải viền xem thuộc áo, tóc hay phông.
///
/// Trong mỗi ô 5×5, độ phủ được coi là hàm bậc nhất của màu (closed-form matting, Levin 2008), nên đường cắt
/// tự chạy về đúng mép vật dù mặt nạ lệch vài điểm. Chỉ giải ở dải viền, mỗi ảnh tính một lần.
enum Matting {
    static let side: CGFloat = 1200
    #if os(macOS)
    static var dump: String?     // công cụ dựng thử: ghi lại ảnh dẫn và mặt nạ thô, để thử viền ngay trên Linux
    #endif
    struct Result { var coef: [Float16]; var alpha: [UInt8] }     // độ phủ = coef.rgb · màu + coef.a

    /// `px`: ảnh RGBA8, `mask`: mặt nạ thô 0...1 cùng cỡ, `faces`, `pets`: khung các khuôn mặt, chó mèo (0...1, gốc ở góc trên bên trái).
    static func refine(_ px: [UInt8], _ mask: [Float], _ w: Int, _ h: Int, faces: [CGRect] = [], pets: [CGRect] = []) -> Result {
        #if os(macOS)
        if let d = dump {
            var b = Data("\(w) \(h)\n".utf8); b.reserveCapacity(w * h * 4 + 16)
            for i in 0..<w * h { b.append(contentsOf: [px[i * 4], px[i * 4 + 1], px[i * 4 + 2], UInt8(max(0, min(1, mask[i])) * 255)]) }
            try? b.write(to: URL(fileURLWithPath: d))
        }
        #endif
        let n = w * h, r = 2, area: Float = 25, k = Float(max(w, h)) / Float(side)
        // chắc chắn là chủ thể, chắc chắn là phông, còn lại là dải viền phải giải
        var three = [[Float]](repeating: [], count: 3)
        three.withUnsafeMutableBufferPointer { p in let q = Grade.UnsafeSendable(p.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: 3) { j in (q.p + j).pointee = j == 0 ? distance(w, h) { mask[$0] <= 0.6 } : j == 1 ? distance(w, h) { mask[$0] > 0.3 } : distance(w, h) { mask[$0] <= 0.35 } } }
        let inside = three[0], outside = three[1]
        // vùng mặt nạ lưỡng lự nhưng nằm sâu trong lòng chủ thể (cánh hoa lốm đốm, áo hoa văn) vẫn là chủ thể
        let deep = three[2]
        let rin = max(3, 8 * k), rout = max(2, 4 * k)
        // chân, tay, cành mảnh hơn dải viền: giữ đường giữa làm chỗ chắc chắn, kẻo cả chân bị giải nhầm thành phông khi hai bên cùng tối
        let tress = crown(faces, w, h), fuzz = fur(tress, pets, w, h)
        let widest = peak(inside, w, h, Int(rin)), thin = 3 * k
        func spine(_ i: Int) -> Bool { inside[i] > thin && inside[i] <= rin && widest[i] <= rin && inside[i] >= 0.75 * widest[i] && mask[i] > 0.9 }
        var x = mask, open = [Bool](repeating: false, count: n), slim = open, box = (x0: w, y0: h, x1: -1, y1: -1)
        for i in 0..<n {
            if inside[i] > rin || deep[i] > rin * 2.2 { x[i] = 1 } else if spine(i) { x[i] = 1; slim[i] = true } else if outside[i] > rout * (1 + tress[i]) { x[i] = 0 } else {
                open[i] = true; let u = i % w, v = i / w
                box = (min(box.x0, u), min(box.y0, v), max(box.x1, u), max(box.y1, v))
            }
        }
        var out = Result(coef: [Float16](repeating: 0, count: n * 4), alpha: [])
        if box.x1 >= 0 && w > 8 && h > 8 {
            let I = Near.fill(n) { i in SIMD3(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2])) / 255 }
            // các ô có chạm dải viền
            var near = [Bool](repeating: false, count: n)
            for v in box.y0...box.y1 { for u in box.x0...box.x1 where open[v * w + u] {
                for b in max(r, v - r)...min(h - 1 - r, max(r, v + r)) { for a in max(r, u - r)...min(w - 1 - r, max(r, u + r)) { near[b * w + a] = true } }
            } }
            let cells = near.indices.filter { near[$0] }
            solve(&x, I, open, cells, w, r, area)
            // càng xa mặt nạ càng khó là chủ thể: khe tối của phông dính vào tóc thì bỏ dần
            for i in 0..<n where open[i] && outside[i] > 0 {
                let t = max(0, min(1, (outside[i] - 1.5 * k) / (rout * (1 + tress[i]) - 1.5 * k))); x[i] *= 1 - t * t * (3 - 2 * t)
            }
            attach(&x, open, slim, w, h)
            calm(&x, I, open, fuzz, w, h, k)
            let hair = trim(&x, open, fuzz, w, h, k)
            fit(x, I, cells, w, r, area, &out)
            // mép liền thì bám theo đường vừa gọt, không bám theo màu: phông có vệt cùng màu da sẽ không mọc thành răng cưa
            for i in 0..<n where open[i] && hair[i] < 1 {
                let q = 0.12 + 0.88 * hair[i]; var v: Float = 0
                for c in 0..<3 { out.coef[i * 4 + c] *= Float16(q); v += Float(out.coef[i * 4 + c]) * I[i][c] }
                let was = v / q + Float(out.coef[i * 4 + 3])
                out.coef[i * 4 + 3] = Float16(max(0, min(1, was)) * q + x[i] * (1 - q) - v)
            }
            // đốm lẻ nằm ngoài mặt nạ, quanh nó hầu như toàn phông: bỏ
            let around = Near.box(x, w, h, max(2, Int(3 * k)))
            for i in 0..<n where open[i] && outside[i] > 0 {
                let t = max(0, min(1, (around[i] - 0.1) / 0.25)), q = t * t * (3 - 2 * t); x[i] *= q
                for c in 0..<4 { out.coef[i * 4 + c] *= Float16(q) }
            }
        }
        for i in 0..<n where out.coef[i * 4 + 3] == 0 && !open[i] && out.coef[i * 4] == 0 { out.coef[i * 4 + 3] = Float16(x[i]) }
        out.alpha = Near.fill(n) { UInt8(max(0, min(1, x[$0])) * 255) }
        return out
    }

    private struct Cell { var m: SIMD3<Float>, V: simd_float3x3 }
    private static func cells(_ I: UnsafeBufferPointer<SIMD3<Float>>, _ at: [Int], _ w: Int, _ r: Int, _ area: Float, _ eps: Float) -> [Cell] {
        spread(at.count) { k in
            let c = at[k]; var m = SIMD3<Float>.zero
            for b in -r...r { let q = c + b * w; for a in -r...r { m += I[q + a] } }
            m /= area
            var X = SIMD3<Float>(repeating: 0), Y = X, Z = X
            for b in -r...r { let q = c + b * w; for a in -r...r { let d = I[q + a] - m; X += d * d.x; Y += d * d.y; Z += d * d.z } }
            X /= area; Y /= area; Z /= area; X.x += eps; Y.y += eps; Z.z += eps
            return Cell(m: m, V: simd_float3x3(X, Y, Z).inverse)
        }
    }

    /// Tính một mảng bằng tất cả các nhân của máy.
    private static func spread(_ n: Int, _ f: (Int) -> Cell) -> [Cell] {
        [Cell](unsafeUninitializedCapacity: n) { p, count in
            let q = p.baseAddress, part = 2048
            if let q { DispatchQueue.concurrentPerform(iterations: (n + part - 1) / part) { j in for k in j * part..<min(n, (j + 1) * part) { (q + k).initialize(to: f(k)) } } }
            count = n
        }
    }
    /// Chia các ô (xếp theo hàng) thành dải ngang 32 hàng. Hai dải cách nhau một dải không ghi đè lên nhau, nên chạy cùng lúc được.
    private static func strips(_ at: [Int], _ w: Int) -> [[Range<Int>]] {
        var out: [[Range<Int>]] = [[], []], a = 0
        while a < at.count {
            let s = at[a] / (w * 32); var b = a + 1
            while b < at.count && at[b] / (w * 32) == s { b += 1 }
            out[s % 2].append(a..<b); a = b
        }
        return out
    }

    /// Giải bằng gradient liên hợp, chỉ trên các điểm của dải viền.
    private static func solve(_ x: inout [Float], _ I: [SIMD3<Float>], _ open: [Bool], _ at: [Int], _ w: Int, _ r: Int, _ area: Float) {
        let n = x.count, pull: Float = 3e-4, prior = x, U = open.indices.filter { open[$0] }
        var y = [Float](repeating: 0, count: n), R = y, D = y
        I.withUnsafeBufferPointer { I in
            let C = cells(I, at, w, r, area, 1e-5), bands = strips(at, w)
            let one = Near.fill(n) { SIMD4(I[$0], 1) }      // màu kèm số 1: cộng dồn màu và tổng trong cùng một phép
            func apply(_ s: [Float]) {     // y = L·s
                one.withUnsafeBufferPointer { one in s.withUnsafeBufferPointer { s in y.withUnsafeMutableBufferPointer { y in
                    y.update(repeating: 0)
                    for side in bands { DispatchQueue.concurrentPerform(iterations: side.count) { j in for i in side[j] {
                        let c = at[i], k = C[i]; var u = SIMD4<Float>.zero
                        for b in -r...r { let q = c + b * w; for a in -r...r { u += one[q + a] * s[q + a] } }
                        let t = u.w / area, v = SIMD3(u.x, u.y, u.z), g = k.V * (v / area - k.m * t), e = t - dot(g, k.m)
                        for b in -r...r { let q = c + b * w; for a in -r...r { y[q + a] += (s[q + a] - dot(g, I[q + a]) - e) / area } }
                    } } }
                } } }
            }
            apply(x)
            var rr: Float = 0
            for i in U { R[i] = pull * (prior[i] - x[i]) - y[i]; D[i] = R[i]; rr += R[i] * R[i] }
            let first = rr
            for _ in 0..<(at.count > 500_000 ? 20 : 45) where rr > first * 1e-5 && rr > 0 {
                apply(D)
                var dq: Float = 0; for i in U { dq += D[i] * (y[i] + pull * D[i]) }
                if dq <= 0 { break }
                let al = rr / dq; var s: Float = 0
                for i in U { x[i] += al * D[i]; R[i] -= al * (y[i] + pull * D[i]); s += R[i] * R[i] }
                let be = s / rr; for i in U { D[i] = R[i] + be * D[i] }
                rr = s
            }
            for i in U { x[i] = max(0, min(1, x[i])) }
        }
    }

    /// Quần đen trên mặt đường xám: hai bên gần như cùng màu thì màu không chỉ được mép ở đâu, đường cắt sẽ lởm chởm.
    /// Chỗ đó lấy đường cong êm chạy theo mặt nạ. Tóc trên nền sáng thì khác màu rõ nên giữ nguyên từng sợi.
    private static func calm(_ x: inout [Float], _ I: [SIMD3<Float>], _ open: [Bool], _ tress: [Float], _ w: Int, _ h: Int, _ k: Float) {
        let n = x.count, r = max(3, Int(7 * k)), far = max(2, Int(5 * k)), y = x
        // màu trung bình của phía chủ thể và phía phông ở quanh mỗi điểm
        let a = Near.box(y, w, h, r), soft = Near.box(Near.box(y, w, h, far), w, h, far)
        var F = [[Float]](), B = F
        for c in 0..<3 {
            F.append(Near.box(Near.fill(n) { I[$0][c] * y[$0] }, w, h, r)); B.append(Near.box(Near.fill(n) { I[$0][c] * (1 - y[$0]) }, w, h, r))
        }
        for i in 0..<n where open[i] && a[i] > 0.02 && a[i] < 0.98 {
            var gap: Float = 0; for c in 0..<3 { let d = F[c][i] / a[i] - B[c][i] / (1 - a[i]); gap += d * d }
            let t = max(0, min(1, (gap.squareRoot() - 0.28) / 0.35)), keep = max(tress[i], t * t * (3 - 2 * t))
            let even = max(0, min(1, (soft[i] - 0.5) * 2.2 + 0.5)); x[i] = y[i] * keep + even * (1 - keep)
        }
    }

    /// Vùng tóc quanh mỗi khuôn mặt: ở đó giữ nguyên từng sợi, không gọt thành đường cong liền.
    private static func crown(_ faces: [CGRect], _ w: Int, _ h: Int) -> [Float] {
        var z = [Float](repeating: 0, count: w * h)
        for f in faces where f.height * CGFloat(h) > 40 {
            let fw = Float(f.width) * Float(w), fh = Float(f.height) * Float(h), cx = Float(f.midX) * Float(w), cy = Float(f.midY) * Float(h) - 0.2 * fh, rx = 1.45 * fw, ry = 1.45 * fh
            for y in max(0, Int(cy - ry))..<max(0, min(h, Int(cy + ry))) { for x in max(0, Int(cx - rx))..<max(0, min(w, Int(cx + rx))) {
                let u = (Float(x) - cx) / rx, v = (Float(y) - cy) / ry, t = max(0, min(1, (1 - u * u - v * v) / 0.4))
                // má và cằm là mép da liền, chỉ hai bên mới có tóc xõa
                let low = max(0, min(1, (v - 0.14) / 0.2)), side = max(0, min(1, (abs(u) - 0.3) / 0.12)), keep = 1 - low * (1 - side)
                z[y * w + x] = max(z[y * w + x], t * t * (3 - 2 * t) * keep)
            } }
        }
        return z
    }

    /// Thêm bộ lông của chó mèo vào vùng tóc: lông tơ ở mép cũng phải giữ, gọt đi trông như hình dán.
    private static func fur(_ tress: [Float], _ pets: [CGRect], _ w: Int, _ h: Int) -> [Float] {
        var z = tress
        for f in pets where f.height * CGFloat(h) > 60 {
            let fw = Float(f.width) * Float(w), fh = Float(f.height) * Float(h), soft = max(4, 0.08 * min(fw, fh))
            let x0 = Float(f.minX) * Float(w) - soft, x1 = x0 + fw + 2 * soft, y0 = Float(f.minY) * Float(h) - soft, y1 = y0 + fh + 2 * soft
            for y in max(0, Int(y0))..<max(0, min(h, Int(y1))) { for x in max(0, Int(x0))..<max(0, min(w, Int(x1))) {
                let u = min(Float(x) - x0, x1 - Float(x)), v = min(Float(y) - y0, y1 - Float(y)), t = max(0, min(1, min(u, v) / soft))
                z[y * w + x] = max(z[y * w + x], 0.9 * t * t * (3 - 2 * t))
            } }
        }
        return z
    }

    /// Mép da, mép áo là một đường liền: răng cưa cỡ một hai điểm ở đó là lỗi, gọt cho êm.
    /// Tóc và lông có nhiều điểm nửa trong nửa đục quanh nhau, nên nhận ra được và để yên.
    private static func trim(_ x: inout [Float], _ open: [Bool], _ tress: [Float], _ w: Int, _ h: Int, _ k: Float) -> [Float] {
        let n = x.count, y = x, r = max(1, Int((2 * k).rounded())), wide = max(3, Int(7 * k))
        let hair = Near.box(Near.fill(n) { 4 * y[$0] * (1 - y[$0]) }, w, h, wide), soft = Near.box(Near.box(y, w, h, r), w, h, r)
        var out = [Float](repeating: 1, count: n)     // 1 là tóc, 0 là mép liền
        for i in 0..<n where open[i] {
            let t = max(0, min(1, (hair[i] - 0.34) / 0.14)), keep = max(tress[i], t * t * (3 - 2 * t))
            x[i] = y[i] * keep + max(0, min(1, (soft[i] - 0.5) * 2 + 0.5)) * (1 - keep); out[i] = keep
        }
        return out
    }

    /// Bỏ các mảnh vụn rời khỏi chủ thể: vệt phông tối giống màu tóc nằm lơ lửng ngoài viền, mẩu mảnh (`slim`) không nối được tới phần thân dày.
    private static func attach(_ x: inout [Float], _ open: [Bool], _ slim: [Bool], _ w: Int, _ h: Int) {
        var on = [Bool](repeating: false, count: x.count), Q: [Int] = []
        for i in x.indices where !open[i] && !slim[i] && x[i] > 0.5 { on[i] = true; Q.append(i) }
        var k = 0
        while k < Q.count {
            let i = Q[k], u = i % w, v = i / w; k += 1
            func go(_ j: Int) { if !on[j] && x[j] > 0.4 { on[j] = true; Q.append(j) } }
            if u > 0 { go(i - 1) }; if u < w - 1 { go(i + 1) }; if v > 0 { go(i - w) }; if v < h - 1 { go(i + w) }
        }
        for i in x.indices where (open[i] || slim[i]) && !on[i] && x[i] > 0.3 { x[i] = 0 }
    }

    /// Đổi kết quả thành hệ số theo màu, để ảnh đủ độ phân giải vẫn có mép nét từng sợi.
    private static func fit(_ x: [Float], _ I: [SIMD3<Float>], _ at: [Int], _ w: Int, _ r: Int, _ area: Float, _ out: inout Result) {
        var sum = [SIMD4<Float>](repeating: .zero, count: x.count), hit = [Float](repeating: 0, count: x.count)
        I.withUnsafeBufferPointer { I in
            let C = cells(I, at, w, r, area, 6e-4)
            let S = Near.fill(at.count) { i -> SIMD4<Float> in
                let c = at[i], k = C[i]; var t: Float = 0, v = SIMD3<Float>.zero
                for b in -r...r { let q = c + b * w; for a in -r...r { let p = x[q + a]; t += p; v += I[q + a] * p } }
                t /= area; let g = k.V * (v / area - k.m * t); return SIMD4(g, t - dot(g, k.m))
            }
            // mỗi dải hàng tự cộng phần rơi vào mình, theo đúng thứ tự các ô, nên kết quả không đổi khi chia cho nhiều nhân
            let h = x.count / w, band = 32
            func first(_ row: Int) -> Int { var a = 0, b = at.count; while a < b { let m = (a + b) / 2; if at[m] < row * w { a = m + 1 } else { b = m } }; return a }
            sum.withUnsafeMutableBufferPointer { sum in hit.withUnsafeMutableBufferPointer { hit in
                let sum = Grade.UnsafeSendable(sum.baseAddress!), hit = Grade.UnsafeSendable(hit.baseAddress!)
                DispatchQueue.concurrentPerform(iterations: (h + band - 1) / band) { j in
                    let y0 = j * band, y1 = min(h, y0 + band)
                    for i in first(max(0, y0 - r))..<first(min(h, y1 + r)) {
                        let c = at[i], v = c / w, s = S[i]
                        for b in max(-r, y0 - v)...min(r, y1 - 1 - v) { let q = c + b * w; for a in -r...r { sum.p[q + a] += s; hit.p[q + a] += 1 } }
                    }
                }
            } }
        }
        for i in x.indices where hit[i] > 0 {
            var s = sum[i]; s.w += (area - min(area, hit[i])) * x[i]; s /= max(area, hit[i])
            for j in 0..<4 { out.coef[i * 4 + j] = Float16(s[j]) }
        }
    }

    /// Giá trị lớn nhất trong ô vuông bán kính r quanh mỗi điểm.
    private static func peak(_ a: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] { Subject.slide(a, w, h, r, true) }

    /// Khoảng cách gần đúng tới điểm gần nhất thỏa điều kiện.
    static func distance(_ w: Int, _ h: Int, _ hit: (Int) -> Bool) -> [Float] {
        var d = [Float](repeating: 1e6, count: w * h); let s: Float = 1.4142
        for i in 0..<w * h where hit(i) { d[i] = 0 }
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x; var v = d[i]
            if x > 0 { v = min(v, d[i - 1] + 1) }
            if y > 0 { v = min(v, d[i - w] + 1); if x > 0 { v = min(v, d[i - w - 1] + s) }; if x < w - 1 { v = min(v, d[i - w + 1] + s) } }
            d[i] = v
        } }
        for y in stride(from: h - 1, through: 0, by: -1) { for x in stride(from: w - 1, through: 0, by: -1) {
            let i = y * w + x; var v = d[i]
            if x < w - 1 { v = min(v, d[i + 1] + 1) }
            if y < h - 1 { v = min(v, d[i + w] + 1); if x > 0 { v = min(v, d[i + w - 1] + s) }; if x < w - 1 { v = min(v, d[i + w + 1] + s) } }
            d[i] = v
        } }
        return d
    }

    /// Đổi cỡ mặt nạ về cỡ ảnh dẫn, có làm mượt khi thu nhỏ.
    static func resize(_ a: [Float], _ w: Int, _ h: Int, _ W: Int, _ H: Int) -> [Float] {
        if w == W && h == H { return a }
        var o = [Float](repeating: 0, count: W * H); let kx = Float(w) / Float(W), ky = Float(h) / Float(H)
        func at(_ x: Float, _ y: Float) -> Float {
            let u = max(0, min(Float(w - 1), x)), v = max(0, min(Float(h - 1), y)), i = Int(u), j = Int(v), p = min(w - 1, i + 1), q = min(h - 1, j + 1), f = u - Float(i), g = v - Float(j)
            return (a[j * w + i] * (1 - f) + a[j * w + p] * f) * (1 - g) + (a[q * w + i] * (1 - f) + a[q * w + p] * f) * g
        }
        o.withUnsafeMutableBufferPointer { b in let o = Grade.UnsafeSendable(b.baseAddress!); DispatchQueue.concurrentPerform(iterations: H) { y in for x in 0..<W {
            let u = (Float(x) + 0.5) * kx - 0.5, v = (Float(y) + 0.5) * ky - 0.5
            o.p[y * W + x] = (at(u - kx / 4, v - ky / 4) + at(u + kx / 4, v - ky / 4) + at(u - kx / 4, v + ky / 4) + at(u + kx / 4, v + ky / 4)) / 4
        } } }
        return o
    }
}

import CoreGraphics
import CoreML
import Foundation
import Vision

/// Đo xa gần từ một tấm ảnh thường, để phông mờ dần theo khoảng cách như ống kính thật.
/// Mô hình Depth Anything V2 Small (Apache 2.0, bản Core ML của Apple), chạy ngay trên máy, không gửi ảnh đi đâu.
enum Near {
    static var url: URL? = Bundle.main.url(forResource: "XaGan", withExtension: "mlmodelc")
    private static let model: VNCoreMLModel? = {
        guard let u = url else { return nil }
        do { return try VNCoreMLModel(for: MLModel(contentsOf: u, configuration: MLModelConfiguration())) } catch { print("Đo xa gần:", error.localizedDescription); return nil }
    }()
    /// Nạp sẵn lúc rảnh để lần mở Xóa phông đầu tiên không phải chờ.
    static func warm() { _ = model }

    /// Độ gần 0...1 (1 là gần nhất), cùng khung với ảnh. `gray` là ảnh dẫn cỡ w × h, giúp mép độ gần bám đúng mép vật.
    static func read(_ img: CGImage, _ gray: [Float], _ w: Int, _ h: Int) -> [Float]? {
        guard let model else { return nil }
        let q = VNCoreMLRequest(model: model); q.imageCropAndScaleOption = .scaleFill
        do { try VNImageRequestHandler(cgImage: img, options: [:]).perform([q]) } catch { print("Đo xa gần:", error.localizedDescription); return nil }
        guard let pb = (q.results?.first as? VNPixelBufferObservation)?.pixelBuffer else { print("Đo xa gần: không đọc được kết quả"); return nil }
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let W = CVPixelBufferGetWidth(pb), H = CVPixelBufferGetHeight(pb), rb = CVPixelBufferGetBytesPerRow(pb), at = CVPixelBufferGetBaseAddress(pb)!
        var a = [Float](repeating: 0, count: W * H)
        switch CVPixelBufferGetPixelFormatType(pb) {
        case kCVPixelFormatType_OneComponent16Half: for y in 0..<H { let r = (at + y * rb).assumingMemoryBound(to: UInt16.self); for x in 0..<W { a[y * W + x] = half(r[x]) } }
        case kCVPixelFormatType_OneComponent32Float: for y in 0..<H { let r = (at + y * rb).assumingMemoryBound(to: Float32.self); for x in 0..<W { a[y * W + x] = r[x] } }
        case kCVPixelFormatType_OneComponent8: for y in 0..<H { let r = (at + y * rb).assumingMemoryBound(to: UInt8.self); for x in 0..<W { a[y * W + x] = Float(r[x]) } }
        default: print("Đo xa gần: kiểu dữ liệu lạ"); return nil
        }
        let v = a.filter { $0.isFinite }.sorted(); if v.count < 100 { return nil }
        let lo = v[v.count / 200], hi = v[v.count * 199 / 200]; if hi - lo < 1e-4 { return nil }
        a = a.map { $0.isFinite ? max(0, min(1, ($0 - lo) / (hi - lo))) : 0 }
        return follow(Matting.resize(a, W, H, w, h), gray, w, h, max(4, max(w, h) / 70))
    }

    private static func half(_ b: UInt16) -> Float {
        let e = Int(b >> 10) & 31, m = Float(b & 1023), s: Float = b & 0x8000 == 0 ? 1 : -1
        return e == 31 ? .nan : e == 0 ? s * m * 0x1p-24 : s * (1 + m / 1024) * powf(2, Float(e - 15))
    }

    /// Lọc theo ảnh dẫn (guided filter, He 2010): bản đồ nhỏ phóng lên vẫn sắc ở mép vật.
    static func follow(_ p: [Float], _ g: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        let n = w * h, eps: Float = 6e-4
        let mg = box(g, w, h, r), mp = box(p, w, h, r)
        let gg = box((0..<n).map { g[$0] * g[$0] }, w, h, r), gp = box((0..<n).map { g[$0] * p[$0] }, w, h, r)
        var a = [Float](repeating: 0, count: n), b = a
        for i in 0..<n { a[i] = (gp[i] - mg[i] * mp[i]) / (gg[i] - mg[i] * mg[i] + eps); b[i] = mp[i] - a[i] * mg[i] }
        a = box(a, w, h, r); b = box(b, w, h, r)
        return (0..<n).map { max(0, min(1, a[$0] * g[$0] + b[$0])) }
    }

    /// Ngọn cây, cành khô, chóp mái in lên nền trời: mô hình hay cho độ gần nhạt dần về phía ngọn, nên lá nửa nét nửa mờ.
    /// Vật gần hơn `most` để yên: nó sẽ mờ, kéo cảnh sau lưng về phía nó thì có mảnh rơi đúng vào mặt nét.
    /// Nền trơn ở xa thì đoán được màu ngay sau lưng cành lá; chỗ nào khác hẳn màu đó là vật, cho nó cùng độ gần với phần thân kề bên.
    static func crisp(_ d: [Float], _ px: [UInt8], _ w: Int, _ h: Int, upTo most: Float) -> [Float] {
        let n = w * h, long = max(w, h); if n == 0 || d.count != n || px.count < n * 4 { return d }
        let C = (0..<3).map { (c: Int) -> [Float] in (0..<n).map { Float(px[$0 * 4 + c]) / 255 } }
        let g = (0..<n).map { C[0][$0] * 0.3 + C[1][$0] * 0.59 + C[2][$0] * 0.11 }
        // nền chắc chắn: ở rất xa, trơn và sáng. Trời đêm thì thôi, đèn phố loang màu lung tung
        let r = max(2, long / 250), m = box(g, w, h, r), mm = box(g.map { $0 * $0 }, w, h, r), md = box(d, w, h, r)
        let far = Matting.distance(w, h) { !(md[$0] < 0.06 && m[$0] > 0.3 && mm[$0] - m[$0] * m[$0] < 4.8e-4) }
        let sure = far.map { $0 > 1.5 ? Float(1) : 0 }
        if sure.reduce(0, +) < Float(n) * 0.02 { return d }
        // loang màu nền vào phía sau vật, từ vòng gần ra vòng rộng
        let part = C.map { c in (0..<n).map { c[$0] * sure[$0] } }
        var back = [[Float]](repeating: [Float](repeating: 0, count: n), count: 3), got = [Float](repeating: 0, count: n), R = max(3, long / 110)
        while R < long / 8 {
            let k = box(sure, w, h, R), v = part.map { box($0, w, h, R) }
            for i in 0..<n where got[i] < 1 && k[i] > 1e-4 { let t = min(1 - got[i], k[i] * 3); for c in 0..<3 { back[c][i] += v[c][i] / k[i] * t }; got[i] += t }
            R *= 2
        }
        let q = max(3, long / 45), flat = box(d, w, h, 1), top = box(peak(flat, w, h, q), w, h, q), close = box(peak(flat, w, h, q * 3), w, h, q)
        // hàng nào không còn nền ở xa thì đã là chân trời hay mặt đất, không phải ngọn cây
        let open = (0..<h).map { y -> Float in let r = d[(y * w)..<(y * w + w)].sorted(); return 1 - ramp(0.02, 0.06, r[w / 20]) }
        func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let e = (0..<n).map { i -> Float in got[i] < 0.3 ? 0 : (0..<3).map { abs(C[$0][i] - back[$0][i] / got[i]) }.max()! }
        let up = (0..<n).map { i -> Float in
            if got[i] < 0.3 || top[i] <= d[i] { return d[i] }
            return d[i] + (top[i] - d[i]) * ramp(0.07, 0.17, e[i]) * ramp(0.3, 0.8, got[i]) * ramp(0.1, 0.28, d[i] / top[i]) * open[i / w] * (1 - ramp(most, most + 0.12, close[i]))     // chưa hề nổi lên thì là cảnh xa, để yên
        }
        return stand(up, e.map { $0 > 0.07 }, sure, w, h, reach: max(4, long / 32))
    }

    /// Thân và cành mảnh in trên trời: cả cây đứng ở một khoảng cách, nên khúc nào bị đo xa hơn thì lấy theo khúc liền kề.
    private static func stand(_ d: [Float], _ solid: [Bool], _ sky: [Float], _ w: Int, _ h: Int, reach: Int) -> [Float] {
        let n = w * h, ways = [(1, 0), (0, 1), (1, 1), (1, -1)]
        func sees(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int) -> Bool {
            for k in 1...reach { let u = x + dx * k, v = y + dy * k; if u < 0 || v < 0 || u >= w || v >= h { return false }; if sky[v * w + u] > 0 { return true } }
            return false
        }
        // mảnh: đi về hai phía ngược nhau đều gặp trời ngay
        var thin = [Bool](repeating: false, count: n), any = false
        for y in 0..<h { for x in 0..<w where solid[y * w + x] && sky[y * w + x] == 0 {
            if ways.contains(where: { sees(x, y, $0.0, $0.1) && sees(x, y, -$0.0, -$0.1) }) { thin[y * w + x] = true; any = true }
        } }
        if !any { return d }
        var o = d
        func take(_ i: Int, _ x: Int, _ y: Int, _ s: Int) {
            for (dx, dy) in [(-1, 0), (-1, -1), (0, -1), (1, -1)] {
                let u = x + dx * s, v = y + dy * s; if u < 0 || v < 0 || u >= w || v >= h { continue }
                let j = v * w + u, near = o[j]; if solid[j] && near > o[i] && d[i] > near * 0.52 { o[i] = near }
            }
        }
        for _ in 0..<3 {
            for y in 0..<h { for x in 0..<w where thin[y * w + x] { take(y * w + x, x, y, 1) } }
            for y in stride(from: h - 1, through: 0, by: -1) { for x in stride(from: w - 1, through: 0, by: -1) where thin[y * w + x] { take(y * w + x, x, y, -1) } }
        }
        return o
    }
    /// Giá trị lớn nhất trong ô vuông cạnh 2r+1.
    private static func peak(_ s: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        func pass(_ s: [Float], _ len: Int, _ rows: Int, _ step: Int, _ next: Int) -> [Float] {
            var o = s, Q = [Int](repeating: 0, count: len)
            for y in 0..<rows {
                let k = y * next; var a = 0, b = 0      // hàng đợi giảm dần
                for x in 0..<(len + r) {
                    if x < len { let v = s[k + x * step]; while b > a && s[k + Q[b - 1] * step] <= v { b -= 1 }; Q[b] = x; b += 1 }
                    let c = x - r; if c < 0 { continue }
                    while Q[a] < c - r { a += 1 }
                    o[k + c * step] = s[k + Q[a] * step]
                }
            }
            return o
        }
        return pass(pass(s, w, h, 1, w), h, w, w, 1)
    }

    /// Trung bình trong ô vuông cạnh 2r+1.
    static func box(_ s: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var t = s, o = s; let band = 64
        s.withUnsafeBufferPointer { s in t.withUnsafeMutableBufferPointer { t in
            let s = Grade.UnsafeSendable(UnsafeMutablePointer(mutating: s.baseAddress!)), t = Grade.UnsafeSendable(t.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: (h + 15) / 16) { j in for y in j * 16..<min(h, j * 16 + 16) {
                let a = s.p + y * w, b = t.p + y * w; var c: Double = 0, m = 0
                for x in 0..<min(w, r) { c += Double(a[x]); m += 1 }
                for x in 0..<w { if x + r < w { c += Double(a[x + r]); m += 1 }; if x - r - 1 >= 0 { c -= Double(a[x - r - 1]); m -= 1 }; b[x] = Float(c / Double(m)) }
            } }
        } }
        t.withUnsafeBufferPointer { t in o.withUnsafeMutableBufferPointer { o in
            let t = Grade.UnsafeSendable(UnsafeMutablePointer(mutating: t.baseAddress!)), o = Grade.UnsafeSendable(o.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: (w + band - 1) / band) { j in
                let x0 = j * band, n = min(band, w - x0), a = t.p + x0, b = o.p + x0; var m = 0
                withUnsafeTemporaryAllocation(of: Double.self, capacity: n) { c in
                    c.initialize(repeating: 0)
                    for y in 0..<min(h, r) { let q = a + y * w; for x in 0..<n { c[x] += Double(q[x]) }; m += 1 }
                    for y in 0..<h {
                        if y + r < h { let q = a + (y + r) * w; for x in 0..<n { c[x] += Double(q[x]) }; m += 1 }
                        if y - r - 1 >= 0 { let q = a + (y - r - 1) * w; for x in 0..<n { c[x] -= Double(q[x]) }; m -= 1 }
                        let q = b + y * w, d = Double(m); for x in 0..<n { q[x] = Float(c[x] / d) }
                    }
                }
            }
        } }
        return o
    }

    /// Độ gần của riêng phông: sát viền chủ thể lấy theo phông bên cạnh, để không còn quầng nét quanh người.
    static func behind(_ d: [Float], _ mask: [Float], _ w: Int, _ h: Int) -> [Float] {
        let n = w * h, grow = max(2, max(w, h) / 90), fat = box(mask, w, h, grow)
        var keep = [Float](repeating: 0, count: n), out = d, got = [Float](repeating: 0, count: n), sum = got
        for i in 0..<n { keep[i] = fat[i] < 0.02 ? 1 : 0 }
        var r = grow
        // lấp dần từ vòng gần ra vòng rộng
        while r < max(w, h) {
            let k = box(keep, w, h, r), v = box((0..<n).map { d[$0] * keep[$0] }, w, h, r)
            var left = false
            for i in 0..<n where got[i] < 1 { let m = min(1 - got[i], k[i] * 4); if k[i] > 1e-4 { sum[i] += v[i] / k[i] * m; got[i] += m }; if got[i] < 0.99 { left = true } }
            if !left { break }; r *= 2
        }
        for i in 0..<n where keep[i] == 0 && got[i] > 0.01 { out[i] = sum[i] / got[i] }
        return out
    }

    /// Tìm nốt phần chủ thể mà mặt nạ bỏ sót: lan từ phần đã có sang chỗ liền kề, cùng độ gần và nổi hẳn lên khỏi hai bên.
    /// Mặt đất dưới chân cũng cùng độ gần nhưng trải đều theo chiều ngang nên không bị lan vào.
    /// Tường, trụ cổng, hàng rào ngay cạnh người cũng cùng độ gần: phần thêm phải là thân người (`body`) hoặc bị mép trên ảnh cắt ngang, và nằm thẳng trên phần đã có.
    /// Trả về mặt nạ của phần thêm: 1 là chắc chắn, 0.45 là dải viền để Matting tự giải. nil = không thiếu gì.
    static func complete(_ mask: [Float], _ d: [Float], _ others: [Bool], _ w: Int, _ h: Int, body: (Int) -> Bool = { _ in false }) -> [Float]? {
        let n = w * h, reach = Int(Float(w) * 0.3), bins = 64
        if n == 0 || mask.count != n || d.count != n || others.count != n { return nil }
        let q = d.map { max(0, min(bins - 1, Int($0 * Float(bins)))) }
        // độ gần của những gì ở hai bên trên cùng một hàng: mức một phần tư thấp nhất
        var base = [Float](repeating: 0, count: n)
        for y in 0..<h {
            let row = y * w; var hist = [Int](repeating: 0, count: bins), m = 0
            for x in 0..<min(w, reach) { hist[q[row + x]] += 1; m += 1 }
            for x in 0..<w {
                if x + reach < w { hist[q[row + x + reach]] += 1; m += 1 }
                if x - reach - 1 >= 0 { hist[q[row + x - reach - 1]] -= 1; m -= 1 }
                var s = 0, b = 0
                while b < bins - 1 { s += hist[b]; if s * 4 > m { break }; b += 1 }
                base[row + x] = Float(b) / Float(bins)
            }
        }
        let core = Matting.distance(w, h) { mask[$0] <= 0.5 }
        var out = [Bool](repeating: false, count: n), from = [Float](repeating: 0, count: n), root = [Int](repeating: 0, count: n), Q: [Int] = []
        for i in 0..<n where core[i] > 3 { out[i] = true; from[i] = d[i]; root[i] = i % w; Q.append(i) }
        let had = mask.filter { $0 > 0.5 }.count; var k = 0
        while k < Q.count {
            let i = Q[k], x = i % w; k += 1
            for j in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w] where j >= 0 && j < n && !out[j] {
                if mask[j] <= 0.5 {
                    let step: Float = abs(d[j] - d[i]), away: Float = abs(d[j] - from[i]), rise: Float = d[j] - base[j]
                    if others[j] || step >= 0.05 || away >= 0.15 || rise <= 0.09 { continue }
                }
                out[j] = true; from[j] = from[i]; root[j] = mask[j] > 0.5 ? j % w : root[i]; Q.append(j)
            }
        }
        // chỉ nhận mảng lớn và dày, bỏ vệt mỏng quanh viền
        let thick = Matting.distance(w, h) { !out[$0] || mask[$0] > 0.5 }
        var add = thick.map { $0 > 3 }, seen = [Bool](repeating: false, count: n), total = 0
        for i in 0..<n where add[i] && !seen[i] {
            var part = [i], p = 0; seen[i] = true
            while p < part.count {
                let j = part[p], x = j % w; p += 1
                for t in [x > 0 ? j - 1 : -1, x < w - 1 ? j + 1 : -1, j - w, j + w] where t >= 0 && t < n && add[t] && !seen[t] { seen[t] = true; part.append(t) }
            }
            let size = Float(part.count), aside = Float(part.filter { abs($0 % w - root[$0]) > w / 10 }.count) / size, own = Float(part.filter(body).count) / size
            let cropped = part.filter { $0 < w * 6 }.count > w / 40, edge = part.filter { $0 % w < 5 || $0 % w >= w - 5 }.count > h / 40
            if part.count < n * 6 / 1000 || !(own > 0.5 || (cropped && !edge && aside < 0.3)) { for j in part { add[j] = false } } else { total += part.count }
        }
        // thêm nhiều hơn cả phần đã có thì nhiều khả năng đã lan nhầm sang phông
        if total == 0 || Float(total) > Float(had) * 1.2 { return nil }
        let far = Matting.distance(w, h) { add[$0] }, deep = Matting.distance(w, h) { far[$0] > 3.5 && mask[$0] <= 0.5 }
        var more = [Float](repeating: 0, count: n)
        for i in 0..<n where far[i] <= 7.5 && !others[i] { more[i] = deep[i] > 3.5 ? 1 : 0.45 }
        return more
    }
}

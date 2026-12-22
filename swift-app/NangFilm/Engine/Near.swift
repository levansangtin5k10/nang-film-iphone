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

    /// Trung bình trong ô vuông cạnh 2r+1.
    static func box(_ s: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var t = s, o = s
        s.withUnsafeBufferPointer { s in t.withUnsafeMutableBufferPointer { t in
            for y in 0..<h {
                let k = y * w; var c: Double = 0, m = 0
                for x in 0..<min(w, r) { c += Double(s[k + x]); m += 1 }
                for x in 0..<w { if x + r < w { c += Double(s[k + x + r]); m += 1 }; if x - r - 1 >= 0 { c -= Double(s[k + x - r - 1]); m -= 1 }; t[k + x] = Float(c / Double(m)) }
            }
        } }
        t.withUnsafeBufferPointer { t in o.withUnsafeMutableBufferPointer { o in
            var c = [Double](repeating: 0, count: w), m = 0
            for y in 0..<min(h, r) { for x in 0..<w { c[x] += Double(t[y * w + x]) }; m += 1 }
            for y in 0..<h {
                if y + r < h { for x in 0..<w { c[x] += Double(t[(y + r) * w + x]) }; m += 1 }
                if y - r - 1 >= 0 { for x in 0..<w { c[x] -= Double(t[(y - r - 1) * w + x]) }; m -= 1 }
                for x in 0..<w { o[y * w + x] = Float(c[x] / Double(m)) }
            }
        } }
        return o
    }

    /// Giá trị lớn nhất (hoặc nhỏ nhất) trong ô vuông cạnh 2r+1.
    static func extreme(_ s: [Float], _ w: Int, _ h: Int, _ r: Int, big: Bool) -> [Float] {
        var t = s, o = s
        s.withUnsafeBufferPointer { s in t.withUnsafeMutableBufferPointer { t in
            for y in 0..<h { for x in 0..<w {
                var m = s[y * w + x]
                for u in max(0, x - r)...min(w - 1, x + r) { let q = s[y * w + u]; m = big ? max(m, q) : min(m, q) }
                t[y * w + x] = m
            } }
        } }
        t.withUnsafeBufferPointer { t in o.withUnsafeMutableBufferPointer { o in
            for y in 0..<h {
                let a = max(0, y - r), b = min(h - 1, y + r)
                for x in 0..<w { o[y * w + x] = t[a * w + x] }
                if b > a { for v in (a + 1)...b { for x in 0..<w { let q = t[v * w + x]; o[y * w + x] = big ? max(o[y * w + x], q) : min(o[y * w + x], q) } } }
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
}

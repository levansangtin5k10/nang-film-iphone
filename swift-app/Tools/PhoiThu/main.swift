// Thử kiểu chụp phơi sáng trên máy Mac: từ một ảnh thật, tạo chuỗi khung hình có rung tay, nhiễu và đèn xe chạy qua,
// gộp bằng đúng lõi của app rồi đo xem nền có đứng yên và sạch nhiễu, vệt đèn có liền và sáng không.
//   phoi <thư mục NangFilm> <ảnh> <đầu tên file ra>
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Metal

/// Một khung nhỏ có hai đèn chạy sang phải, giống hệt chuỗi khung của bản tính trên máy chủ. `z` phóng to khung lên mấy lần.
func small(_ f: Int, _ z: Int = 1) -> CVPixelBuffer {
    let w = 160 * z, h = 96 * z; var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &pb)
    CVPixelBufferLockBaseAddress(pb!, []); let p = CVPixelBufferGetBaseAddress(pb!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(pb!)
    let lamps: [(Float, SIMD3<Float>)] = [(30, SIMD3<Float>(255, 250, 240)), (66, SIMD3<Float>(255, 120, 60))], cx: Float = 10 + Float(f) * 2.3
    for y in 0..<h { for x in 0..<w {
        let X = Float(x / z), Y = Float(y / z), dark = (x / z / 8 + y / z / 8) % 2 == 0
        var c = SIMD3<Float>(repeating: dark ? 40 : 70)
        for (cy, lamp) in lamps { let dx = X - cx, dy = Y - cy, d = (dx * dx + dy * dy).squareRoot(), v = max(Float(0), min(Float(1), 1.6 - d / 6)); c += (lamp - c) * v }
        let o = y * row + x * 4; p[o] = UInt8(c.z + 0.5); p[o + 1] = UInt8(c.y + 0.5); p[o + 2] = UInt8(c.x + 0.5); p[o + 3] = 255
    } }
    CVPixelBufferUnlockBaseAddress(pb!, []); return pb!
}
/// So lõi của app với bản tính trên máy chủ (đã chỉnh theo video xe chạy thật): in ra màu dọc theo hai vệt đèn.
/// Màu vệt đèn chỉ được đánh giá trên video thật; chuỗi này chỉ để biết hai bản tính ra giống nhau.
func khop() {
    let w = 160, h = 96, l = LongShot(seconds: 2); var cache: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, GPU.chip, nil, &cache)
    for f in 0..<60 {
        let pb = small(f); var t: CVMetalTexture?; CVMetalTextureCacheCreateTextureFromImage(nil, cache!, pb, nil, .bgra8Unorm, w, h, 0, &t)
        _ = l.add(pb, CVMetalTextureGetTexture(t!)!, at: Double(f) / 30, hold: (t, pb))
    }
    let r = Photo.pixels(l.develop(side: nil, wait: true)!, maxSide: 9999)!; print("KHOP cỡ", r.w, r.h, "gộp", l.count, "bỏ", l.skipped)
    for y in [22, 26, 30, 34, 38, 58, 62, 66, 70, 74] {
        var line = "KHOP hàng \(y)"
        for x in [44, 80, 116] { let o = ((y - (h - r.h) / 2) * r.w + x - (w - r.w) / 2) * 4; line += "  \(r.px[o]),\(r.px[o + 1]),\(r.px[o + 2])" }
        print(line)
    }
}
/// Ghi chuỗi khung đó thành một video để thử phần gộp video của app.
func phim(_ u: URL) {
    try? FileManager.default.removeItem(at: u)
    let a = try! AVAssetWriter(outputURL: u, fileType: .mov), i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 960, AVVideoHeightKey: 576])
    i.transform = CGAffineTransform(rotationAngle: .pi / 2)      // như video quay dọc, để thử luôn phần xoay
    let d = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: nil); a.add(i); a.startWriting(); a.startSession(atSourceTime: .zero)
    for f in 0..<60 { while !i.isReadyForMoreMediaData { usleep(5000) }; d.append(small(f, 6), withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 30)) }
    i.markAsFinished(); let g = DispatchSemaphore(value: 0); a.finishWriting { g.signal() }; g.wait(); print("PHIM", a.status == .completed ? "ghi xong" : "LOI \(String(describing: a.error))")
}

let args = CommandLine.arguments, root = URL(fileURLWithPath: args[1])
func code(_ n: String) -> String { try! String(contentsOf: root.appendingPathComponent("Engine/\(n).metal"), encoding: .utf8) }
GPU.librarySource = code("Shaders"); LongShot.librarySource = code("Long"); Catalog.folder = root.appendingPathComponent("Resources")
if args[2] == "khop" { khop(); exit(0) }
if args[2] == "phim" { phim(URL(fileURLWithPath: args[3])); exit(0) }
let src = try! Photo.open(URL(fileURLWithPath: args[2])), base = Photo.pixels(src.texture, maxSide: 1600)!, BW = base.w, BH = base.h
let W = BW * 8 / 10, H = BH * 8 / 10, S = Float(min(W, H)), cx = Float(W) / 2, cy = Float(H) / 2
func write(_ g: CGImage, _ n: String) { let w = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[3] + n) as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w) }
var noise = [Float](repeating: 0, count: 1 << 16), rng = SystemRandomNumberGenerator(); for i in noise.indices { noise[i] = (Float.random(in: -1...1, using: &rng) + Float.random(in: -1...1, using: &rng)) * 9 }

/// Một khung hình BGRA. `t` từ 0 đến 1.
func frame(_ f: Int, _ t: Float, shake: Bool) -> CVPixelBuffer {
    var pb: CVPixelBuffer?; CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &pb)
    let k: Float = shake && f > 0 ? 1 : 0, b = k * 0.006 * sin(t * 8 + 1), tx = k * 0.014 * sin(t * 13), ty = k * 0.012 * cos(t * 9), off = Int.random(in: 0..<65536)
    CVPixelBufferLockBaseAddress(pb!, []); let p = CVPixelBufferGetBaseAddress(pb!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(pb!), det = 1 + b * b
    DispatchQueue.concurrentPerform(iterations: H) { y in
        for x in 0..<W {
            let u = Float(x) + 0.5 - cx - tx * S, v = Float(y) + 0.5 - cy - ty * S, X = (u + b * v) / det, Y = (v - b * u) / det
            let q = X + Float(BW) / 2 - 0.5, r = Y + Float(BH) / 2 - 0.5, i = max(0, min(BW - 2, Int(q))), j = max(0, min(BH - 2, Int(r))), a = q - Float(i), c = r - Float(j), o = (j * BW + i) * 4
            // hai đèn đỏ chạy sang phải, hai đèn trắng chạy sang trái
            let red = min(hypot(X + S * 0.9 - t * S * 1.8, Y - S * 0.2), hypot(X + S * 0.84 - t * S * 1.8, Y - S * 0.2)), white = min(hypot(X - S * 0.9 + t * S * 1.8, Y - S * 0.3), hypot(X - S * 0.82 + t * S * 1.8, Y - S * 0.3)), R = S * 0.011
            for ch in 0..<3 {
                var l = (Float(base.px[o + ch]) * (1 - a) + Float(base.px[o + 4 + ch]) * a) * (1 - c) + (Float(base.px[o + BW * 4 + ch]) * (1 - a) + Float(base.px[o + BW * 4 + 4 + ch]) * a) * c
                if red < R { l = ch == 0 ? 255 : 70 }; if white < R { l = [255, 250, 235][ch] }
                l += noise[(y &* 7919 &+ x &* 3 &+ ch &+ off &+ y * x) & 65535]; p[y * row + x * 4 + 2 - ch] = UInt8(max(0, min(255, l)))
            }
            p[y * row + x * 4 + 3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(pb!, []); return pb!
}
var cache: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, GPU.chip, nil, &cache)
let n = 90
for shake in [false, true] {
    let l = LongShot(seconds: 3); var ms = 0.0
    for f in 0..<n {
        let pb = frame(f, Float(f) / Float(n), shake: shake); var c: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache!, pb, nil, .bgra8Unorm, W, H, 0, &c)
        let a = DispatchTime.now().uptimeNanoseconds; if !l.add(pb, CVMetalTextureGetTexture(c!)!, at: Double(f) / 30, hold: (c, pb)) { print("PHOI LOI: không gộp được khung", f) }; ms += Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6
        if f == 45 && shake { let t = l.develop(side: 700, wait: true)!; write(Photo.cgImage(t)!, "_giua.png") }
        if f == 0 && shake { write(Photo.cgImage(l.develop(side: nil, wait: true)!)!, "_motkhung.png") }
    }
    guard let t = l.develop(side: nil, wait: true) else { print("PHOI LOI: không tráng được"); exit(1) }
    write(Photo.cgImage(t)!, shake ? "_rung.png" : "_yen.png")
    // nền ở nửa trên ảnh, không có đèn chạy qua: so với ảnh gốc
    let r = Photo.pixels(t, maxSide: 99999)!, ox = (BW - r.w) / 2, oy = (BH - r.h) / 2; var e = 0, m = 0, trail = 0, plain = 0
    for y in 4..<r.h * 45 / 100 { for x in 4..<r.w - 4 { for ch in 0..<3 { e += abs(Int(r.px[(y * r.w + x) * 4 + ch]) - Int(base.px[((y + oy) * BW + x + ox) * 4 + ch])); m += 1 } } }
    let ty = r.h / 2 + Int(S * 0.2); for x in r.w / 4..<r.w * 3 / 4 { trail += Int(r.px[(ty * r.w + x) * 4]); plain += Int(base.px[((ty + oy) * BW + x + ox) * 4]) }
    print(shake ? "PHOI rung" : "PHOI yên", "cỡ", r.w, r.h, "từ", W, H, "gộp", l.count, "bỏ", l.skipped, String(format: "nền lệch %.2f/255, vệt đỏ %d so với nền %d, %.1f ms mỗi khung", Double(e) / Double(m), trail / (r.w / 2), plain / (r.w / 2), ms / Double(n)))
}

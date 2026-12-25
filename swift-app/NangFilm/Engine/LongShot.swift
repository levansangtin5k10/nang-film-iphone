import CoreGraphics
import CoreVideo
import Foundation
import Metal

/// Chụp phơi sáng. iPhone không cho app để cửa trập mở nhiều giây, nên gộp mọi khung hình trong khoảng đó lại:
/// nền sạch nhiễu, nước mịn, đèn xe kéo thành vệt. Rung tay được bù từng khung. Dùng trên một luồng.
final class LongShot {
    /// Ba chương trình tính nhỏ, chỉ dịch khi dùng tới kiểu chụp này.
    private struct Kit { let add, tint, dev: MTLComputePipelineState }
    static var librarySource: String?          // công cụ thử trên máy Mac nạp thẳng mã
    private static let kit: Kit? = {
        let d = GPU.chip
        guard let lib = librarySource.flatMap({ try? d.makeLibrary(source: $0, options: nil) }) ?? d.makeDefaultLibrary() else { return nil }
        func p(_ n: String) -> MTLComputePipelineState? { lib.makeFunction(name: n).flatMap { try? d.makeComputePipelineState(function: $0) } }
        guard let a = p("longAddCS"), let t = p("longTintCS"), let v = p("longDevCS") else { return nil }
        return Kit(add: a, tint: t, dev: v)
    }()
    static func warm() { _ = kit }

    let seconds: Double
    private(set) var count = 0, skipped = 0
    private var w = 0, h = 0, tw = 0, th = 0, sum: MTLBuffer?, tint: MTLBuffer?, began: Double?, latest = 0.0
    /// GPU bỏ dở một khung, thường do app bị chuyển ra sau: ảnh gộp thiếu ánh sáng nên không dùng được.
    private final class Flag: @unchecked Sendable { var on = false }
    private let fault = Flag()
    var broken: Bool { fault.on }
    private let steady = Steady(), gate = DispatchSemaphore(value: 3)
    private var drift: Float = 0               // lệch xa nhất đã bù, để cắt mép
    private static let most: Float = 0.06      // lệch quá mức này thì bỏ khung, không cắt mất nhiều ảnh

    init(seconds: Double) { self.seconds = seconds }

    /// Phần thời gian đã chụp, 0 đến 1.
    func progress(at t: Double) -> Double { began.map { min(1, max(0, (t - $0) / seconds)) } ?? 0 }

    /// Thêm một khung BGRA. `tex` là chính khung đó trên GPU, `hold` giữ bộ nhớ của nó tới khi GPU đọc xong.
    func add(_ pb: CVPixelBuffer, _ tex: MTLTexture, at t: Double, hold: Any?) -> Bool {
        guard let kit = Self.kit else { return false }
        if sum == nil {
            w = tex.width; h = tex.height; tw = w / 2; th = h / 2
            guard let a = GPU.chip.makeBuffer(length: w * h * 16, options: .storageModePrivate), let b = GPU.chip.makeBuffer(length: tw * th * 8, options: .storageModePrivate), let cb = GPU.shared.queue.makeCommandBuffer(), let e = cb.makeBlitCommandEncoder() else { return false }
            e.fill(buffer: a, range: 0..<a.length, value: 0); e.fill(buffer: b, range: 0..<b.length, value: 0); e.endEncoding(); cb.commit(); sum = a; tint = b
        }
        guard let sum, let tint, tex.width == w, tex.height == h else { return false }
        if began == nil { began = t }; latest = t
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        let g = CVPixelBufferGetBaseAddress(pb).map { Steady.gray($0.assumingMemoryBound(to: UInt8.self), w, h, CVPixelBufferGetBytesPerRow(pb)) }
        CVPixelBufferUnlockBaseAddress(pb, .readOnly)
        guard let g else { return false }
        let tall = Float(max(w, h)) / Float(min(w, h)) / 2, n = steady.track(g.px, g.w, g.h)
        // cảnh tối trơn không có gì để bám: coi như máy đặt yên. Khung lệch quá nhiều thì bỏ.
        if let n { if n.reach(tall) > Self.most { skipped += 1; return true }; drift = max(drift, n.reach(tall)) } else if steady.blind == false { skipped += 1; return true }
        let q = n ?? Nudge(); var u: (Float, Float, Float, Float, UInt32, UInt32, UInt32, UInt32) = (q.a, q.b, q.x, q.y, UInt32(w), UInt32(h), UInt32(tw), UInt32(th))
        gate.wait()
        guard let cb = GPU.shared.queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else { gate.signal(); return false }
        e.setTexture(tex, index: 0); e.setBytes(&u, length: 32, index: 1)
        for (p, b, x, y) in [(kit.add, sum, w, h), (kit.tint, tint, tw, th)] { e.setComputePipelineState(p); e.setBuffer(b, offset: 0, index: 0); Self.go(e, p, x, y) }
        e.endEncoding(); let gate = gate, fault = fault; cb.addCompletedHandler { b in withExtendedLifetime(hold) {}; if b.error != nil { fault.on = true }; gate.signal() }
        cb.commit(); count += 1; return true
    }
    private static func go(_ e: MTLComputeCommandEncoder, _ p: MTLComputePipelineState, _ x: Int, _ y: Int) {
        let tw = p.threadExecutionWidth; e.dispatchThreadgroups(MTLSize(width: (x + tw - 1) / tw, height: (y + 7) / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: 8, depth: 1))
    }

    /// Tráng ảnh từ những gì đã gộp. `side`: cạnh dài tối đa, nil = đủ cỡ.
    func develop(side: Int?, wait: Bool) -> MTLTexture? {
        guard count > 0, let kit = Self.kit, let sum, let tint else { return nil }
        // mép ảnh là chỗ có khung thiếu dữ liệu do bù rung: ảnh cuối cắt bỏ, đều hai chiều để giữ tỉ lệ
        let edge = side == nil ? min(Self.most, drift) : 0, z = CGSize(width: Double(w) * Double(1 - 2 * edge), height: Double(h) * Double(1 - 2 * edge)), k = side.map { min(1, CGFloat($0) / max(z.width, z.height)) } ?? 1
        guard let t = GPU.shared.texture(Int(z.width * k), Int(z.height * k), usage: [.shaderRead, .shaderWrite]), let cb = GPU.shared.queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else { return nil }
        var u: (Float, Float, UInt32, UInt32, UInt32, UInt32, Float) = (Float(count), edge, UInt32(w), UInt32(h), UInt32(tw), UInt32(th), Float(latest - (began ?? latest)))
        e.setComputePipelineState(kit.dev); e.setTexture(t, index: 0); e.setBuffer(sum, offset: 0, index: 0); e.setBuffer(tint, offset: 0, index: 1); e.setBytes(&u, length: 28, index: 2)
        Self.go(e, kit.dev, t.width, t.height); e.endEncoding(); cb.commit()
        if wait { cb.waitUntilCompleted(); if cb.error != nil || broken { return nil } }
        return t
    }
}

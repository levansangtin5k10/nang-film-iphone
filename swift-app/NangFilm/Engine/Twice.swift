import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal

/// Chụp chồng hai ảnh lên một tấm. Khung ngắm và ảnh cuối dùng chung một công thức nên thấy sao chụp vậy.
final class Twice {
    /// Một lần phơi: file ảnh đã thẳng đứng, và lúc chụp máy đang xoay bao nhiêu độ so với cầm dọc.
    struct Shot { let url: URL, turn: Int }
    private static let pipe: MTLComputePipelineState? = GPU.chip.makeDefaultLibrary()?.makeFunction(name: "twiceCS").flatMap { try? GPU.chip.makeComputePipelineState(function: $0) }

    /// Tấm đầu, xoay về chiều dọc như khung ngắm đang thấy.
    private let under: MTLTexture
    private var pool: [MTLTexture] = [], next = 0
    private let gate = DispatchSemaphore(value: 3)
    init?(_ s: Shot, side: CGFloat) {
        guard Self.pipe != nil, let (i, _) = try? Photo.image(s.url, maxSide: side), let t = try? Photo.texture(i.oriented(Self.way(-s.turn)), maxSide: side, mips: false, raw: false) else { return nil }
        under = t
    }
    /// Xoay theo chiều kim đồng hồ.
    private static func way(_ a: Int) -> CGImagePropertyOrientation { switch ((a % 360) + 360) % 360 { case 90: .right; case 180: .down; case 270: .left; default: .up } }

    private static func run(_ cb: MTLCommandBuffer, _ a: MTLTexture, _ b: MTLTexture, _ out: MTLTexture) -> Bool {
        guard let pipe, let e = cb.makeComputeCommandEncoder() else { return false }
        e.setComputePipelineState(pipe); e.setTexture(a, index: 0); e.setTexture(b, index: 1); e.setTexture(out, index: 2)
        let w = pipe.threadExecutionWidth; e.dispatchThreadgroups(MTLSize(width: (out.width + w - 1) / w, height: (out.height + 7) / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: w, height: 8, depth: 1)); e.endEncoding(); return true
    }
    /// Khung ngắm: đè hình đang thấy lên tấm đầu. nil = GPU còn bận, bỏ khung này. `hold` giữ bộ nhớ của khung hình tới khi GPU đọc xong.
    func live(_ t: MTLTexture, hold: Any?) -> MTLTexture? {
        if pool.first?.width != t.width || pool.first?.height != t.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: t.width, height: t.height, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
            pool = (0..<6).compactMap { _ in GPU.chip.makeTexture(descriptor: d) }; next = 0
        }
        guard pool.count == 6, gate.wait(timeout: .now()) == .success else { return nil }
        let out = pool[next]
        guard let cb = GPU.shared.queue.makeCommandBuffer(), Self.run(cb, under, t, out) else { gate.signal(); return nil }
        next = (next + 1) % 6; let gate = gate; cb.addCompletedHandler { _ in withExtendedLifetime(hold) {}; gate.signal() }; cb.commit(); return out
    }

    /// Ghép hai file thành một ảnh mới, giữ ngày chụp và thông tin máy của tấm sau. nil = không ghép được.
    static func merge(_ a: Shot, _ b: Shot) -> URL? {
        // 12MP là đủ cho ảnh chồng và vừa bộ nhớ mọi máy
        let side: CGFloat = 4032
        guard let (i, _) = try? Photo.image(b.url, maxSide: side), let first = Twice(a, side: side), let top = try? Photo.texture(i.oriented(way(-b.turn)), maxSide: side, mips: false, raw: false),
              let out = GPU.shared.texture(top.width, top.height, usage: [.shaderRead, .shaderWrite]), let cb = GPU.shared.queue.makeCommandBuffer(), run(cb, first.under, top, out) else { return nil }
        cb.commit(); cb.waitUntilCompleted()
        guard cb.error == nil, var o = Photo.ciImage(out)?.oriented(way(b.turn)) else { return nil }
        var p: [String: Any] = [:]; for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary] { if let v = i.properties[k as String] { p[k as String] = v } }
        o = o.settingProperties(p)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("chong.heic"), q = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
        do { try Photo.ci.writeHEIF10Representation(of: o, to: u, colorSpace: Photo.p3, options: q) } catch {
            guard (try? Photo.ci.writeHEIFRepresentation(of: o, to: u, format: .RGBA8, colorSpace: Photo.p3, options: q)) != nil else { return nil }
        }
        return u
    }
}

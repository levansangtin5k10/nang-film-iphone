import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal

/// Hai lần chụp trên một tấm phim: chồng lên nhau, hoặc mỗi lần một nửa khung. Khung ngắm và ảnh cuối dùng chung một công thức nên thấy sao chụp vậy.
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
        guard cb.error == nil, let o = Photo.ciImage(out)?.oriented(way(b.turn)) else { return nil }
        return write(o, as: i)
    }
    /// Nửa khung: hai ảnh dọc cạnh nhau, giữa là khe tối của phim. Cầm ngang thì cả tấm xoay theo, thành hai ảnh ngang xếp trên dưới.
    static func half(_ a: Shot, _ b: Shot) -> URL? {
        let h: CGFloat = 2700, w = h * 0.75, gap = (h * 0.024).rounded()
        guard let (i, _) = try? Photo.image(a.url, maxSide: h), let (j, _) = try? Photo.image(b.url, maxSide: h) else { return nil }
        func fit(_ c: CIImage, _ s: Shot, _ x: CGFloat) -> CIImage {
            let o = c.oriented(way(-s.turn)), k = max(w / o.extent.width, h / o.extent.height)
            let z = abs(k - 1) < 0.001 ? o : o.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": k, "inputAspectRatio": 1])
            let W = o.extent.width * k, H = o.extent.height * k
            return z.transformed(by: CGAffineTransform(translationX: -o.extent.minX * k - (W - w) / 2, y: -o.extent.minY * k - (H - h) / 2)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h)).transformed(by: CGAffineTransform(translationX: x, y: 0))
        }
        // xoay cả tấm xong thì tấm chụp trước vẫn phải ở bên trái hay bên trên
        let back = [180, 270].contains(((b.turn % 360) + 360) % 360), far = w + gap
        let all = fit(i, a, back ? far : 0).composited(over: fit(j, b, back ? 0 : far)).composited(over: CIImage(color: CIColor(red: 0.03, green: 0.025, blue: 0.022))).cropped(to: CGRect(x: 0, y: 0, width: far + w, height: h))
        return write(all.oriented(way(b.turn)), as: j)
    }
    private static func write(_ i0: CIImage, as i: CIImage) -> URL? {
        var p: [String: Any] = [:]; for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary] { if let v = i.properties[k as String] { p[k as String] = v } }
        let o = i0.settingProperties(p)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("chong.heic"), q = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
        do { try Photo.ci.writeHEIF10Representation(of: o, to: u, colorSpace: Photo.p3, options: q) } catch {
            guard (try? Photo.ci.writeHEIFRepresentation(of: o, to: u, format: .RGBA8, colorSpace: Photo.p3, options: q)) != nil else { return nil }
        }
        return u
    }
}

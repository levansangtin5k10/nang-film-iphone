import CoreGraphics
import CoreImage
import Foundation
import Metal
import Vision

/// Chủ thể cần giữ nét khi xóa phông: người, thú cưng, ly cà phê... kèm chiều sâu nếu iPhone có lưu trong ảnh.
/// Chỉ tính khi người dùng mở mục Xóa phông lần đầu, chạy ngay trên máy.
final class Subject: @unchecked Sendable {
    struct Matte {
        var texture: MTLTexture
        var foot: Float          // chỗ chủ thể chạm đất (0..1 từ trên xuống), 2 = bị mép ảnh cắt ngang
        var depth: Float         // độ gần của chủ thể, 0..1
    }
    private(set) var auto: [Int] = []
    private(set) var depth: MTLTexture?
    private var depthPx: [Float] = [], dw = 0, dh = 0
    private var labels: [UInt8] = [], lw = 0, lh = 0
    private var handler: VNImageRequestHandler?, found: VNInstanceMaskObservation?
    private var person: MTLTexture?, personFoot: Float = 2
    private var mattes: [[Int]: Matte] = [:]
    private let lock = NSLock()
    var hasSubject: Bool { !auto.isEmpty || person != nil }

    init(_ s: Source) {
        readDepth(s)
        if let cg = Photo.cgImage(s.texture, maxSide: 2048) {
            let h = VNImageRequestHandler(cgImage: cg, options: [:]), q = VNGenerateForegroundInstanceMaskRequest()
            do { try h.perform([q]) } catch { print("Tách chủ thể:", error.localizedDescription) }
            if let o = q.results?.first, !o.allInstances.isEmpty { handler = h; found = o; readLabels(o); auto = choose(o, s.scene) }
        }
        if auto.isEmpty && s.scene.hasPerson, let t = s.maskTexture {
            person = t; personFoot = Subject.foot(256, 256) { s.scene.mask[$0] }
        }
    }

    private func readLabels(_ o: VNInstanceMaskObservation) {
        let pb = o.instanceMask; CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        lw = CVPixelBufferGetWidth(pb); lh = CVPixelBufferGetHeight(pb); labels = [UInt8](repeating: 0, count: lw * lh)
        let rb = CVPixelBufferGetBytesPerRow(pb), d = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<lh { for x in 0..<lw { labels[y * lw + x] = d[y * rb + x] } }
    }

    /// Có người thì giữ nét người chính, không thì vật lớn nhất. Người nhỏ ở xa được làm mờ cùng phông.
    private func choose(_ o: VNInstanceMaskObservation, _ s: Scene) -> [Int] {
        var area = [Int: Double](), human = [Int: Double]()
        for y in 0..<lh { for x in 0..<lw {
            let l = Int(labels[y * lw + x]); if l == 0 { continue }
            area[l, default: 0] += 1
            if s.hasPerson && s.maskAt((CGFloat(x) + 0.5) / CGFloat(lw), (CGFloat(y) + 0.5) / CGFloat(lh)) > 0.5 { human[l, default: 0] += 1 }
        } }
        let score = s.hasPerson && !human.isEmpty ? human : area, top = score.values.max() ?? 0
        if top < Double(lw * lh) * 0.004 { return [] }
        return o.allInstances.filter { score[$0, default: 0] > top * 0.35 }.sorted()
    }

    /// Vật nằm dưới điểm chạm, tính theo ảnh gốc. nil = chạm vào phông.
    func instance(at p: CGPoint) -> Int? {
        if labels.isEmpty { return nil }
        let x = Int(p.x * CGFloat(lw)), y = Int(p.y * CGFloat(lh)); var n = [Int: Int]()
        for v in max(0, y - 2)...max(0, min(lh - 1, y + 2)) where v < lh { for u in max(0, x - 2)...max(0, min(lw - 1, x + 2)) where u < lw { let l = Int(labels[v * lw + u]); if l > 0 { n[l, default: 0] += 1 } } }
        return n.max { $0.value < $1.value }?.key
    }
    func depth(at p: CGPoint) -> Float {
        if depthPx.isEmpty { return 0 }
        return depthPx[min(dh - 1, max(0, Int(p.y * CGFloat(dh)))) * dw + min(dw - 1, max(0, Int(p.x * CGFloat(dw))))]
    }

    func matte(_ pick: [Int]) -> Matte? {
        lock.lock(); defer { lock.unlock() }
        let ids = pick.isEmpty ? auto : pick
        if let m = mattes[ids] { return m }
        var m: Matte?
        if let o = found, let h = handler, !ids.isEmpty, let pb = try? o.generateScaledMaskForImage(forInstances: IndexSet(ids), from: h) {
            CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), rb = CVPixelBufferGetBytesPerRow(pb) / 4
            let d = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: Float32.self)
            var a = [UInt8](repeating: 0, count: w * h)
            a.withUnsafeMutableBufferPointer { q in for y in 0..<h { for x in 0..<w { q[y * w + x] = UInt8(max(0, min(1, d[y * rb + x])) * 255) } } }
            if let t = GPU.shared.r8(a, w, h) {
                let f = Subject.foot(w, h) { Float(a[$0]) / 255 }
                m = Matte(texture: t, foot: f, depth: mean(ids))
            }
        } else if let t = person { m = Matte(texture: t, foot: personFoot, depth: 1) }
        if let m { mattes[ids] = m }
        return m
    }

    private func mean(_ ids: [Int]) -> Float {
        if depthPx.isEmpty || labels.isEmpty { return 1 }
        var v: [Float] = []
        for y in 0..<lh { for x in 0..<lw where ids.contains(Int(labels[y * lw + x])) { v.append(depth(at: CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(lw), y: (CGFloat(y) + 0.5) / CGFloat(lh)))) } }
        return v.isEmpty ? 1 : v.sorted()[v.count / 2]
    }

    /// Tìm chân chủ thể để phông gần chân mờ ít, càng xa càng mờ nhiều như ống kính thật.
    private static func foot(_ w: Int, _ h: Int, _ at: (Int) -> Float) -> Float {
        for y in stride(from: h - 1, through: 0, by: -max(1, h / 200)) {
            var n = 0; for x in stride(from: 0, to: w, by: max(1, w / 256)) where at(y * w + x) > 0.6 { n += 1 }
            if n >= 3 { let f = Float(y) / Float(h); return f > 0.96 ? 2 : f }
        }
        return 2
    }

    /// Ảnh chân dung của iPhone có kèm bản đồ độ gần.
    private func readDepth(_ s: Source) {
        guard let u = s.url, let i = CIImage(contentsOf: u, options: [.auxiliaryDisparity: true, .applyOrientationProperty: true]), i.extent.width > 16 else { return }
        let k = min(1, 768 / max(i.extent.width, i.extent.height)), w = Int(i.extent.width * k), h = Int(i.extent.height * k)
        let j = i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
        var a = [Float](repeating: 0, count: w * h)
        // CIContext ghi hàng trên cùng trước, khớp với chiều của ảnh trên GPU
        a.withUnsafeMutableBytes { Photo.ci.render(j, toBitmap: $0.baseAddress!, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .Rf, colorSpace: nil) }
        let v = a.filter { $0.isFinite }.sorted(); if v.count < 100 { return }
        let lo = v[v.count / 100], hi = v[v.count * 99 / 100]; if hi - lo < 1e-4 { return }
        depthPx = a.map { $0.isFinite ? max(0, min(1, ($0 - lo) / (hi - lo))) : 0 }; dw = w; dh = h
        depth = GPU.shared.r8(depthPx.map { UInt8($0 * 255) }, w, h)
    }
}

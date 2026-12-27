import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal
#if os(iOS)
import os
#endif
import UniformTypeIdentifiers

enum PhotoError: LocalizedError {
    case unreadable, raw, memory, save
    var errorDescription: String? {
        switch self {
        case .unreadable: tr("Không đọc được ảnh này.")
        case .raw: tr("iPhone chưa hỗ trợ file RAW của máy ảnh này.")
        case .memory: tr("Ảnh quá lớn so với bộ nhớ còn trống.")
        case .save: tr("Chưa lưu được ảnh. Hãy thử lại.")
        }
    }
}

/// Đọc và ghi ảnh. Mọi bước giữ 16 bit và dải màu Display P3.
enum Photo {
    nonisolated(unsafe) static var p3 = CGColorSpace(name: CGColorSpace.displayP3)!, p3x = CGColorSpace(name: CGColorSpace.extendedDisplayP3)!
    static let ci = CIContext(mtlCommandQueue: GPU.shared.queue, options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!, .cacheIntermediates: false])

    static func isRaw(_ url: URL) -> Bool {
        if let s = CGImageSourceCreateWithURL(url as CFURL, nil), let t = CGImageSourceGetType(s) as String?, let u = UTType(t) { return u.conforms(to: .rawImage) }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) ?? false
    }

    static func image(_ url: URL, maxSide: CGFloat?) throws -> (CIImage, raw: Bool) {
        if isRaw(url) {
            guard let r = CIRAWFilter(imageURL: url) else { throw PhotoError.raw }
            if r.isLensCorrectionSupported { r.isLensCorrectionEnabled = true }
            if r.isSharpnessSupported { r.sharpnessAmount = 0.15 }
            if r.isDetailSupported { r.detailAmount = 0.2 }
            r.extendedDynamicRangeAmount = 1        // giữ phần sáng còn dư trong file RAW
            let n = max(r.nativeSize.width, r.nativeSize.height)
            if let m = maxSide, n > m { r.scaleFactor = Float(m / n) }
            guard let o = r.outputImage else { throw PhotoError.raw }
            return (o, true)
        }
        guard let i = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { throw PhotoError.unreadable }
        return (i, false)
    }

    /// Ảnh lớn đôi khi làm GPU nghẽn nhất thời: thử lại một lần trước khi báo lỗi.
    static func texture(_ i: CIImage, maxSide: CGFloat?, mips: Bool, raw: Bool) throws -> MTLTexture {
        let t = try once(i, maxSide: maxSide, mips: mips, raw: raw)
        if !raw || !torn(t) { return t }
        // rửa RAW trên card đồ họa đôi khi bỏ sót một ô, để lại mảng đen thẳng cạnh: rửa lại, vẫn thiếu thì rửa bằng bộ xử lý, chậm hơn nhưng đủ ảnh
        #if os(macOS)
        print("  RAW thiếu ô, rửa lại")
        #endif
        ci.clearCaches(); let u = try once(i, maxSide: maxSide, mips: mips, raw: raw)
        return torn(u) ? try upload(i, maxSide: maxSide, mips: mips, raw: raw, slow: true) : u
    }
    /// Ảnh RAW có mảng nào chưa được vẽ không. Vùng tối thật luôn còn nhiễu nên không bao giờ bằng đúng 0 cả một ô rộng.
    private static func torn(_ t: MTLTexture) -> Bool {
        guard let i = CIImage(mtlTexture: t, options: [.colorSpace: p3x]) else { return false }
        let k = 192 / CGFloat(max(t.width, t.height)), w = max(1, Int(CGFloat(t.width) * k)), h = max(1, Int(CGFloat(t.height) * k)), side = 5
        var a = [Float](repeating: 1, count: w * h * 4)
        // lấy mẫu từng điểm, không trộn, để số 0 vẫn đúng là 0
        a.withUnsafeMutableBytes { ci.render(i.samplingNearest().transformed(by: CGAffineTransform(scaleX: k, y: k)), toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBAf, colorSpace: p3x) }
        if w < side || h < side { return false }
        var run = [Int](repeating: 0, count: w)       // cạnh ô vuông toàn số 0 lớn nhất có góc dưới phải ở điểm này
        for y in 0..<h {
            var corner = 0
            for x in 0..<w {
                let j = (y * w + x) * 4, empty = a[j] == 0 && a[j + 1] == 0 && a[j + 2] == 0, up = run[x]
                run[x] = empty ? 1 + (x > 0 && y > 0 ? min(up, corner, run[x - 1]) : 0) : 0
                corner = up; if run[x] >= side { return true }
            }
        }
        return false
    }
    private static func once(_ i: CIImage, maxSide: CGFloat?, mips: Bool, raw: Bool) throws -> MTLTexture {
        do { return try upload(i, maxSide: maxSide, mips: mips, raw: raw) } catch PhotoError.memory { ci.clearCaches(); return try upload(i, maxSide: maxSide, mips: mips, raw: raw) }
    }
    private static func upload(_ i0: CIImage, maxSide: CGFloat?, mips: Bool, raw: Bool, slow: Bool = false) throws -> MTLTexture {
        let gpu = GPU.shared
        var i = i0.transformed(by: CGAffineTransform(translationX: -i0.extent.minX, y: -i0.extent.minY))
        if let m = maxSide, max(i.extent.width, i.extent.height) > m + 1 {
            let k = m / max(i.extent.width, i.extent.height)
            i = i.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": k, "inputAspectRatio": 1]).cropped(to: CGRect(x: 0, y: 0, width: (i.extent.width * k).rounded(.down), height: (i.extent.height * k).rounded(.down)))
        }
        let w = Int(i.extent.width.rounded(.down)), h = Int(i.extent.height.rounded(.down))
        guard w > 0, h > 0, w <= 16384, h <= 16384 else { throw PhotoError.unreadable }
        guard let t = gpu.texture(w, h, mips: mips, usage: [.shaderRead, .shaderWrite, .renderTarget]), let cb = gpu.queue.makeCommandBuffer() else { throw PhotoError.memory }
        if slow {
            guard w * h <= 24_000_000, let q = gpu.device.makeBuffer(length: w * h * 8, options: .storageModeShared), let b = cb.makeBlitCommandEncoder() else { throw PhotoError.memory }
            let calm = CIContext(options: [.useSoftwareRenderer: true, .workingFormat: CIFormat.RGBAh, .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!, .cacheIntermediates: false])
            calm.render(i, toBitmap: q.contents(), rowBytes: w * 8, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBAh, colorSpace: raw ? p3x : p3)
            b.copy(from: q, sourceOffset: 0, sourceBytesPerRow: w * 8, sourceBytesPerImage: w * h * 8, sourceSize: MTLSize(width: w, height: h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            if mips && t.mipmapLevelCount > 1 { b.generateMipmaps(for: t) }
            b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            if cb.error != nil { throw PhotoError.memory }
            return t
        }
        let d = CIRenderDestination(mtlTexture: t, commandBuffer: cb); d.colorSpace = raw ? p3x : p3; d.isFlipped = true; d.isClamped = !raw
        _ = try ci.startTask(toRender: i, from: CGRect(x: 0, y: 0, width: w, height: h), to: d, at: .zero)
        if mips && t.mipmapLevelCount > 1, let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: t); b.endEncoding() }
        cb.commit(); cb.waitUntilCompleted()
        if cb.error != nil { throw PhotoError.memory }
        return t
    }

    static let previewSide: CGFloat = 3000

    /// Mở ảnh để chỉnh: bản 3000 px.
    static func open(_ url: URL) throws -> Source {
        let (i, raw) = try image(url, maxSide: previewSide)
        let s = Source(texture: try texture(i, maxSide: previewSide, mips: true, raw: raw), headroom: raw ? 2 : 1)
        s.url = url; s.isRaw = raw; if let d = date(url) { s.date = d; s.dated = true }
        return s
    }

    /// Bản xem trước nằm sẵn trong file RAW hay ảnh rất lớn. Ảnh thường mở đã nhanh nên trả về nil.
    static func peek(_ url: URL) -> Source? {
        guard let q = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any] else { return nil }
        let w = p[kCGImagePropertyPixelWidth] as? Double ?? 0, h = p[kCGImagePropertyPixelHeight] as? Double ?? 0
        guard isRaw(url) || w * h > 20e6 else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: false, kCGImageSourceCreateThumbnailFromImageIfAbsent: false, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600]
        guard let g = CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary), max(g.width, g.height) >= 300, let t = try? texture(CIImage(cgImage: g), maxSide: 1600, mips: true, raw: false) else { return nil }
        return Source(texture: t, headroom: 1)
    }

    /// Dọn các bản đã lưu lần trước trong thư mục tạm, để app không phình dần theo số ảnh.
    static func sweep(keeping u: URL) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("NangFilm-") && f.lastPathComponent != u.lastPathComponent { try? fm.removeItem(at: f) }
    }

    /// Tìm người, mặt và đo sáng. Tách riêng để ảnh hiện lên trước.
    static func analyse(_ s: Source) {
        guard let cg = cgImage(s.texture, maxSide: 1280) else { return }
        (s.scene, s.maskTexture) = Scene.read(cg, gpu: GPU.shared); s.heal = Heal.make(s.texture, s.scene.faces)
    }

    /// Số triệu điểm ảnh còn dựng được với bộ nhớ đang trống. iOS tắt hẳn app khi dùng quá phần được cấp, nên phải hỏi trước.
    /// Lúc lưu có khoảng năm lớp ảnh 16 bit (8 byte mỗi điểm) nằm cùng lúc, chừa lại một phần tư.
    private static var room: Double {
        #if os(iOS)
        let free = Double(os_proc_available_memory())
        return free > 0 ? max(12, free * 0.75 / 40e6) : .infinity       // 0 là máy không cho biết (máy giả lập)
        #else
        return .infinity
        #endif
    }

    /// Ảnh đủ độ phân giải để lưu. Máy ít bộ nhớ thì giới hạn lại.
    static func full(of s: Source, crop: Bool, cap: Double = .infinity) throws -> Source {
        guard let url = s.url else { return s }
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        let mp = min(gb > 7 ? (crop ? 32 : 48) : gb > 5 ? 24 : 12, cap, room)
        var limit: CGFloat?
        if let q = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double {
            if max(w, h) <= Double(previewSide) { return s }
            if w * h > mp * 1e6 { limit = max(w, h) * sqrt(mp * 1e6 / (w * h)) }
        } else { limit = sqrt(mp * 1e6 * 1.33) }
        let (i, raw) = try image(url, maxSide: limit)
        let f = Source(texture: try texture(i, maxSide: limit, mips: false, raw: raw), headroom: s.headroom)
        f.scene = s.scene; f.maskTexture = s.maskTexture; f.heal = s.heal; f.share(from: s); f.date = s.date; f.dated = s.dated; f.url = url; return f
    }

    static func date(_ url: URL) -> Date? {
        if let s = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let d = e[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"; if let q = f.date(from: d) { return q }
        }
        return nil
    }

    static func ciImage(_ t: MTLTexture) -> CIImage? {
        CIImage(mtlTexture: t, options: [.colorSpace: p3])?.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(t.height)))
    }
    static func cgImage(_ t: MTLTexture, maxSide: CGFloat? = nil) -> CGImage? {
        guard var i = ciImage(t) else { return nil }
        if let m = maxSide, max(i.extent.width, i.extent.height) > m { let k = m / max(i.extent.width, i.extent.height); 
            // thu rất nhỏ mà chỉ lấy mẫu thẳng thì ảnh bị răng cưa
            i = k < 0.4 ? i.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": k, "inputAspectRatio": 1]).cropped(to: CGRect(x: 0, y: 0, width: (i.extent.width * k).rounded(), height: (i.extent.height * k).rounded()))
                : i.samplingLinear().transformed(by: CGAffineTransform(scaleX: k, y: k))
        }
        return ci.createCGImage(i, from: i.extent.integral, format: .RGBA8, colorSpace: p3)
    }

    /// Điểm ảnh RGBA8, hàng trên cùng trước, cùng mã màu với ảnh trên GPU.
    static func pixels(_ t: MTLTexture, maxSide m: CGFloat) -> (px: [UInt8], w: Int, h: Int)? {
        guard let i = ciImage(t) else { return nil }
        let k = min(1, m / max(i.extent.width, i.extent.height)), w = max(1, Int((i.extent.width * k).rounded())), h = max(1, Int((i.extent.height * k).rounded()))
        let j = i.clampedToExtent().transformed(by: CGAffineTransform(scaleX: CGFloat(w) / i.extent.width, y: CGFloat(h) / i.extent.height))
        var a = [UInt8](repeating: 0, count: w * h * 4)
        a.withUnsafeMutableBytes { ci.render(j, toBitmap: $0.baseAddress!, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: p3) }
        return (a, w, h)
    }

    enum Format: String, CaseIterable { case heic = "HEIC 10 bit", jpeg = "JPEG" }

    /// Dựng ảnh đủ độ phân giải rồi ghi ra file.
    static func export(_ s: Source, _ p: Params, _ format: Format) throws -> (url: URL, w: Int, h: Int) {
        ci.clearCaches()
        // thiếu bộ nhớ thì lưu nhỏ hơn, còn hơn là mất ảnh
        do { return try write(s, p, format, cap: .infinity) } catch PhotoError.memory { ci.clearCaches(); return try write(s, p, format, cap: 12) }
    }
    private static func write(_ s: Source, _ p: Params, _ format: Format, cap: Double) throws -> (url: URL, w: Int, h: Int) {
        let f = try full(of: s, crop: !Geometry.identityCrop(p), cap: cap), r = Renderer()
        guard let t = r.still(f, p, maxSide: 16384) else { throw PhotoError.memory }
        r.reset()
        guard var i = ciImage(t) else { throw PhotoError.save }
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        i = i.settingProperties([kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifDateTimeOriginal as String: df.string(from: s.date)], kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFSoftware as String: "Nang Film"]])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NangFilm-\(Int(Date().timeIntervalSince1970))").appendingPathExtension(format == .heic ? "heic" : "jpg")
        let q = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
        if format == .heic {
            do { try ci.writeHEIF10Representation(of: i, to: url, colorSpace: p3, options: q) } catch { try ci.writeHEIFRepresentation(of: i, to: url, format: .RGBA8, colorSpace: p3, options: q) }
        } else { try ci.writeJPEGRepresentation(of: i, to: url, colorSpace: p3, options: q) }
        return (url, t.width, t.height)
    }
}

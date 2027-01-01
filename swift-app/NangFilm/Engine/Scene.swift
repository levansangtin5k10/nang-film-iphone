import CoreGraphics
import CoreImage
import Foundation
import Metal
import Vision

/// Những gì máy nhìn thấy trong ảnh: người, mặt, độ sáng. Chạy ngay trên iPhone, không gửi đi đâu.
struct Scene {
    struct Face { var box: CGRect; var eyes: [CGPoint]; var mouth: CGPoint?; var skip: [CGRect] = [] }     // 0..1, gốc trên trái; skip: mắt, mày, môi, lỗ mũi
    var mask: [Float] = []                 // 256x256, trải kín ảnh
    var faces: [Face] = []
    var hasPerson = false
    var thumb: [UInt8] = [], tw = 0, th = 0 // RGBA sRGB, cạnh dài 320
    var square: [UInt8] = []               // 96x96 sRGB để đo sáng
    var tags: [String: Float] = [:]        // cảnh trong ảnh theo bộ nhận dạng có sẵn của máy (trong nhà, hoàng hôn...), rỗng nếu máy không nhận được
    func has(_ t: String...) -> Float { t.map { tags[$0] ?? 0 }.max() ?? 0 }
    /// Trong nhà tới mức nào, 0 đến 1.
    var indoor: Double { Double(max(0, min(1, (has("interior_room", "interior_shop", "restaurant", "bar", "chandelier", "candle", "lamp") - max(has("sunset_sunrise"), has("outdoor", "sky", "night_sky") * 0.8)) * 2.5))) }

    /// Nhà cửa, đền tháp, phố, núi nhìn từ xa, không có người hay thú, hoặc người chỉ nhỏ xíu trong cảnh. Ống kính thật ở khoảng cách này nét gần như cả ảnh; làm mờ thì nhà phía sau nhòe đột ngột, trông như cắt dán.
    /// Không hỏi nhãn "structure": máy gọi cả mặt bàn gỗ, cái ghế là structure.
    var wide: Bool {
        // máy không phải lúc nào cũng gắn nhãn outdoor cho bãi biển, đồng lúa: trời, nước, cát, núi rõ thì cũng là ngoài trời
        let out = max(has("outdoor"), has("sky", "blue_sky", "ocean", "water_body", "beach", "sand", "land", "rice_field", "cityscape", "mountain", "hill"))
        if out < 0.5 || has("animal", "mammal", "bird", "food", "tableware") > 0.3 { return false }
        if hasPerson || !faces.isEmpty { return mask.reduce(0, +) < 0.025 * Float(max(1, mask.count)) && !faces.contains { $0.box.height > 0.06 } }
        return has("building", "house", "tower", "castle", "bridge", "monument", "cityscape", "storefront", "mountain", "hill", "sky", "blue_sky", "cloudy", "ocean", "water_body", "beach", "sand", "rice_field", "land") > 0.3
    }

    /// Tranh vẽ, bản khắc, trang sách chụp lại: cả mặt giấy nằm trên một mặt phẳng. Lượt 317: hai bản khắc gắn nhãn illustrations 0,94 và 0,71, ảnh chụp thật cao nhất 0,31.
    /// Không hỏi nhãn "art": người xăm hình cũng được gắn art 0,65 (dandan0, lượt 325). Ảnh có người thật rõ thì không phải tranh.
    /// Trời âm u: nhãn mây cao mà không có trời xanh, nắng. Lá sáng lúc ấy là ánh trời tản đều, không phải nắng xuyên kẽ lá (xedap0 cloudy .89, treem0 .56; bộ lá nắng không có nhãn mây trong 8 nhãn đầu)
    var overcast: Float { has("blue_sky", "sunny", "sunset_sunrise") > 0.3 ? 0 : min(1, max(0, (has("cloudy", "overcast", "fog", "haze") - 0.4) / 0.4)) }
    // tranh cổ động, tranh tường chụp thẳng: mặt vẽ cũng ra khuôn mặt, nhãn tranh chỉ .31 (aodai1 bị cắt cô gái vẽ ra nét, phần còn lại mờ). Ảnh người thật có people > .3 (ảnh cũ hangrao0 .34 vẫn giữ mờ)
    var flat: Bool { framed || has("painting") > 0.5 || (has("illustrations", "document", "printed_page", "drawing", "painting", "sketch") > 0.5 && has("people", "adult", "child", "baby") < 0.5 && faces.isEmpty) || (has("illustrations", "painting", "drawing") > 0.28 && has("people", "adult", "child", "baby") < 0.3) }
    /// Nhãn painting rõ (> .5) chỉ gặp ở tranh thật, kể cả tranh vẽ người như thật (tranh1, people .62): tranh là mặt phẳng, không xóa phông.
    /// Ảnh chụp hay quét lại một tấm ảnh in, trang sách: có viền bìa trơn ở ít nhất ba cạnh, trong viền là ảnh có vân. Ảnh đó đã có độ nét riêng của nó,
    /// thêm xóa phông sẽ ra đốm giả trên mặt giấy (nhomban0 ảnh nhóm bạn xưa, hoadao0 trang sách). Đo trên ảnh nhỏ: ở mỗi cạnh, trong 12% ngoài cùng
    /// có một dải trơn dày 2% chạy suốt cạnh, rồi vào trong là chỗ có vân.
    var framed: Bool {
        guard tw > 40, th > 40, thumb.count >= tw * th * 4 else { return false }
        let mn = min(tw, th), K = mn * 12 / 100, run = max(2, mn * 2 / 100)
        func Y(_ x: Int, _ y: Int) -> Float { let i = (y * tw + x) * 4; return (0.299 * Float(thumb[i]) + 0.587 * Float(thumb[i + 1]) + 0.114 * Float(thumb[i + 2])) / 255 }
        func sd(_ v: [Float]) -> Float { let m = v.reduce(0, +) / Float(v.count); return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Float(v.count)).squareRoot() }
        func side(_ line: (Int) -> [Float]) -> Bool {
            let s = (0...K).map { sd(line($0)) }
            var cur = 0
            for i in 0..<K { cur = s[i] < 0.02 ? cur + 1 : 0; if cur >= run && (s[(i + 1)...].max() ?? 0) > 0.035 { return true } }
            return false
        }
        let x0 = tw / 10, x1 = tw * 9 / 10, y0 = th / 10, y1 = th * 9 / 10
        let n = [side { k in (x0..<x1).map { Y($0, k) } }, side { k in (x0..<x1).map { Y($0, th - 1 - k) } },
                 side { k in (y0..<y1).map { Y(k, $0) } }, side { k in (y0..<y1).map { Y(tw - 1 - k, $0) } }].filter { $0 }.count
        return n >= 3
    }

    func maskAt(_ x: CGFloat, _ y: CGFloat) -> Float {
        if mask.isEmpty || x < 0 || y < 0 || x > 1 || y > 1 { return 0 }
        let X = min(254.999, max(0, Float(x) * 256 - 0.5)), Y = min(254.999, max(0, Float(y) * 256 - 0.5)), u = Int(X), v = Int(Y), a = X - Float(u), b = Y - Float(v), j = v * 256 + u
        let t: Float = mask[j] * (1 - a) + mask[j + 1] * a, d: Float = mask[j + 256] * (1 - a) + mask[j + 257] * a
        return t * (1 - b) + d * b
    }

    static func pixels(_ img: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
        var a = [UInt8](repeating: 0, count: w * h * 4)
        a.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.interpolationQuality = .high; c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return a
    }

    /// `img`: ảnh đã xoay đúng chiều, cạnh dài khoảng 1024 đến 1600.
    static func read(_ img: CGImage, gpu: GPU) -> (Scene, MTLTexture?) {
        var s = Scene(), tex: MTLTexture?
        let k = min(1, 320 / Double(max(img.width, img.height)))
        s.tw = max(1, Int((Double(img.width) * k).rounded())); s.th = max(1, Int((Double(img.height) * k).rounded()))
        s.thumb = pixels(img, s.tw, s.th); s.square = pixels(img, 96, 96)
        let seg = VNGeneratePersonSegmentationRequest(); seg.qualityLevel = .accurate; seg.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let fl = VNDetectFaceLandmarksRequest(), kind = VNClassifyImageRequest(), all: [VNRequest] = [seg, fl, kind]
        // lần lượt từng việc: đã thử chạy cùng lúc, đo trên máy Mac chậm hơn 14 đến 100%
        let H = VNImageRequestHandler(cgImage: img, options: [:]); for r in all { try? H.perform([r]) }
        for o in kind.results ?? [] where o.confidence > 0.05 { s.tags[o.identifier] = o.confidence }
        if let pb = seg.results?.first?.pixelBuffer {
            CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), rb = CVPixelBufferGetBytesPerRow(pb), d = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            var m = [Float](repeating: 0, count: 65536), n = 0, sure = 0, mid = 0
            for y in 0..<256 { for x in 0..<256 {
                let x0 = x * w / 256, x1 = max(x0 + 1, (x + 1) * w / 256), y0 = y * h / 256, y1 = max(y0 + 1, (y + 1) * h / 256); var a = 0
                for v in y0..<y1 { for u in x0..<x1 { a += Int(d[v * rb + u]) } }
                let q = Float(a) / Float((x1 - x0) * (y1 - y0) * 255); m[y * 256 + x] = q
                if q > 0.6 { n += 1 }; if q > 0.9 { sure += 1 }; if q > 0.15 && q < 0.85 { mid += 1 }
            } }
            s.mask = m; s.hasPerson = Double(n) > 65536 * 0.012 && Double(sure) > Double(n) * 0.6 && Double(mid) < Double(n) * 1.2
            if s.hasPerson, let t = gpu.texture(w, h, .r8Unorm, usage: .shaderRead, storage: .shared) { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: d, bytesPerRow: rb); tex = t }
        }
        for o in fl.results ?? [] where o.confidence > 0.5 && o.boundingBox.height > 0.03 {
            let b = o.boundingBox
            func mid(_ r: VNFaceLandmarkRegion2D?) -> CGPoint? {
                guard let P = r?.normalizedPoints, !P.isEmpty else { return nil }
                let c = P.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }, n = CGFloat(P.count)
                return CGPoint(x: b.minX + c.x / n * b.width, y: 1 - (b.minY + c.y / n * b.height))
            }
            /// Khung bao của một nét mặt, nới thêm theo bề cao khuôn mặt.
            func around(_ r: VNFaceLandmarkRegion2D?, _ px: CGFloat, _ py: CGFloat, low: Bool = false) -> CGRect? {
                guard let P = r?.normalizedPoints, !P.isEmpty else { return nil }
                let X = P.map(\.x), Y = P.map { 1 - $0.y }, x0 = X.min()! - px, x1 = X.max()! + px, y1 = Y.max()! + py, y0 = low ? y1 - 2 * py - 0.06 : Y.min()! - py
                return CGRect(x: b.minX + x0 * b.width, y: 1 - b.maxY + y0 * b.height, width: (x1 - x0) * b.width, height: (y1 - y0) * b.height)
            }
            let L = o.landmarks
            s.faces.append(Face(box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), eyes: [mid(L?.leftEye), mid(L?.rightEye)].compactMap { $0 }, mouth: mid(L?.outerLips),
                                skip: [around(L?.leftEye, 0.06, 0.06), around(L?.rightEye, 0.06, 0.06), around(L?.leftEyebrow, 0.05, 0.05), around(L?.rightEyebrow, 0.05, 0.05), around(L?.outerLips, 0.06, 0.05), around(L?.nose, 0.03, 0.03, low: true)].compactMap { $0 }))
        }
        return (s, tex)
    }
}

/// Vùng cần giữ sạch (người, nhất là mặt) khi rải vệt sáng và bụi. Theo protM() của bản web.
final class Protect {
    var d: [Float] = [], w = 0, h = 0, texture: MTLTexture?
    func at(_ x: Double, _ y: Double) -> Double { Double(d[min(h - 1, max(0, Int(y * Double(h)))) * w + min(w - 1, max(0, Int(x * Double(w))))]) }

    static func make(_ s: Scene, _ g: Geometry, _ gpu: GPU) -> Protect? {
        let k = 160 / Double(max(g.width, g.height)), w = max(2, Int(Double(g.width) * k)), h = max(2, Int(Double(g.height) * k)), n = w * h
        var P = [Float](repeating: 0, count: n), S = P
        for y in 0..<h { for x in 0..<w {
            let ux: CGFloat = (CGFloat(x) + 0.5) / CGFloat(w), uy: CGFloat = (CGFloat(y) + 0.5) / CGFloat(h), q = g.toSource(ux, uy); P[y * w + x] = min(1, s.maskAt(q.x, q.y) * 1.6)
            for f in s.faces {
                let rx: CGFloat = f.box.width * 0.675, ry: CGFloat = f.box.height * 0.75
                let dx: CGFloat = (q.x - f.box.midX) / rx, dy: CGFloat = (q.y - f.box.midY - ry * 0.05) / ry
                let r = Float((dx * dx + dy * dy).squareRoot()), a: Float = r < 0.7 ? 1 : max(0, (1 - r) / 0.3), i = y * w + x
                S[i] = max(S[i], a)
            }
        } }
        func box(_ A: [Float], _ r: Int) -> [Float] {
            var t = A, o = A
            for v in 0..<h { var s: Float = 0; for u in -r...r { s += A[v * w + min(w - 1, max(0, u))] }
                for u in 0..<w { t[v * w + u] = s / Float(2 * r + 1); s += A[v * w + min(w - 1, u + r + 1)] - A[v * w + max(0, u - r)] } }
            for u in 0..<w { var s: Float = 0; for v in -r...r { s += t[min(h - 1, max(0, v)) * w + u] }
                for v in 0..<h { o[v * w + u] = s / Float(2 * r + 1); s += t[min(h - 1, v + r + 1) * w + u] - t[max(0, v - r) * w + u] } }
            return o
        }
        let mn = Double(min(w, h)), rb = max(3, Int((mn * 0.075).rounded())), rs = max(1, Int((mn * 0.015).rounded()))
        let Pb = box(box(box(P, rb), rb), rb), Sb = box(box(S, rs), rs), fc = !s.faces.isEmpty, o = Protect(); o.w = w; o.h = h
        var a = [UInt8](repeating: 0, count: n); o.d = [Float](repeating: 0, count: n)
        for i in 0..<n {
            o.d[i] = max(P[i], Pb[i], fc ? Sb[i] : 0)
            let v1: Float = 1 - 0.52 * min(1, Pb[i] * 1.3), v2: Float = 1 - 0.96 * min(1, max(S[i], Sb[i]) * 1.25), v: Float = 1 - v1 * v2; a[i] = UInt8(max(0, min(1, v)) * 255)
        }
        o.texture = gpu.r8(a, w, h); return o
    }
}

// MARK: tự cân sáng

enum Auto {
    private static func st(_ t: Double, _ l: Double) -> Double { 2.2 * log2(t / max(0.04, l)) / 1.65 }
    private static func lim(_ q: Double, _ a: Double, _ z: Double) -> Float { Float((min(z, max(a, q)) * 100).rounded() / 100) }
    private static func med(_ a: [Double], _ f: Double) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * f))] }

    /// Đo ảnh rồi đặt phơi sáng, cân trắng, vùng tối, vùng sáng. Theo auto() của bản web.
    static func light(_ R: inout Params, _ s: Scene) {
        let N = 96, T = Double(N * N), d = s.square; if d.count < N * N * 4 { return }
        var sk: [Double] = [], sc: [Double] = [], pp: [Double] = [], ne = [0.0, 0, 0, 0], sl = ne, white = 0.0, dark = 0.0, cm = 0.0
        for i in 0..<N * N {
            let r = Double(d[i * 4]) / 255, g = Double(d[i * 4 + 1]) / 255, b = Double(d[i * 4 + 2]) / 255, l = 0.2126 * r + 0.7152 * g + 0.0722 * b, y = 0.299 * r + 0.587 * g + 0.114 * b, ch = max(r, g, b) - min(r, g, b)
            let e1 = ((r - y) * 0.713 - 0.1) / 0.1, e2 = ((b - y) * 0.564 + 0.08) / 0.1, k = 1.8 - e1 * e1 - e2 * e2
            let q = s.hasPerson ? Double(s.mask[(i / N) * 256 / N * 256 + (i % N) * 256 / N]) : 1
            sc.append(l); cm += ch / T; if q > 0.7 { pp.append(l) }
            if k > 0.9 && y > 0.2 && ch > 0.06 && q > 0.7 { sk.append(l) }
            func add(_ a: inout [Double]) { a[0] += pow(r, 2.2); a[1] += pow(g, 2.2); a[2] += pow(b, 2.2); a[3] += 1 }
            if (s.hasPerson ? k > 0.3 : k > 0.9) && y > 0.15 && y < 0.92 && ch > 0.04 && q > 0.7 { add(&sl) }
            if l > 0.94 { white += 1 }; if l < 0.14 { dark += 1 }
            if ch < 0.11 && l > 0.2 && l < (b > r ? 0.62 : 0.93) { add(&ne) }
        }
        let face = Double(sk.count) > T * 0.008, S = med(sc, 0.5), lo = med(sc, 0.05), hi = med(sc, 0.96)
        let sub: Double? = face ? st(0.6, med(sk, 0.6)) : s.hasPerson && Double(pp.count) > T * 0.04 ? st(0.4, med(pp, 0.55)) : nil
        let all = st(0.44, sc.reduce(0, +) / T), e = sub.map { $0 * 0.5 + all * 0.22 } ?? all * 0.6
        var w = 0.0, ti = 0.0
        if ne[3] > T * 0.03 { w = log2(ne[2] / ne[0]) * 0.5; ti = log2(ne[1] / sqrt(ne[0] * ne[2])) * 1.1 }
        if face && sl[3] > T * 0.006 {
            let U = log2(sl[0] / sl[1]), V = log2(sl[2] / sl[1]), sv = U * 0.838 - V * 0.545, ev = U * 0.545 + V * 0.838, hn = ne[3] > T * 0.03
            var ws = -(max(0, sv - 1.2) - max(0, 0.6 - sv)) / 0.62 * 0.8 + (ev > 0.12 ? min(0.3, (ev - 0.12) / 0.19 * 0.6) : 0)
            let ts = ev < -0.13 ? min(0.4, (-0.13 - ev) / 0.47 * 1.6) * (sv > 1.3 ? 0.6 : 1) : 0
            ws = max(-0.3, min(0.3, ws)); w = hn ? w * 0.5 + ws * 0.5 : ws * 0.85; ti = hn ? ti * 0.5 + ts * 0.5 : ts * 0.85
        }
        R.nr = lim((0.3 - S) * 2.2 + (dark / T > 0.35 ? 0.1 : 0), 0, 0.6)
        let key = keyed(sc)
        R.exp = lim(e < 0 ? e * (S > 0.62 ? 0.95 : 0.6) * (1 - 0.85 * key) : e, S > 0.62 ? -0.5 : -0.22, S < 0.14 ? 0.75 : 0.45)
        R.hi = lim(-0.06 - min(white / T, 0.12) * 1.6 - max(0, e) * 0.4, -0.4, 0)
        R.sh = lim(dark / T * 0.55 + (face && med(sk, 0.15) < 0.38 ? 0.18 : 0) + (S < 0.14 ? 0.18 : 0), 0, 0.62)
        R.con = lim((0.8 - (hi - lo)) * 0.7 + 0.08, 0, 0.35)
        R.aw = lim(w + 0.05, face ? -0.3 : -0.08, face ? 0.3 : 0.1)
        if deepSkin(s) { R.aw = max(R.aw, -0.05) }     // da rất sẫm gần như xám: khăn áo màu cam dễ bị nhầm là ánh vàng, kéo lạnh đi thì da ngả xanh
        // đèn vàng: gỡ bớt lớp cam cho tường và da về gần tự nhiên, vẫn chừa lại chút ấm của căn phòng
        // ánh nến thì ngược lại: màu ấm chính là cái đẹp của ảnh, chỉ gỡ khoảng bốn phần mười
        let glow = lamp(s), flame = Double(max(0, s.has("candle") - s.has("lamp", "chandelier")))
        if glow > 0.55 { R.aw = max(-1, min(R.aw, 0) - Float((glow - 0.55) * 1.2)) * Float(1 - 0.65 * flame); ti = min(ti, 0.05) }
        // ngoài trời ban ngày không có ánh sáng xanh lá: màu xanh đo được là của ruộng, của cây, gỡ đi thì trời và mây ngả tím hồng
        if !s.hasPerson && s.faces.isEmpty && S > 0.25 && s.has("outdoor", "sky") > 0.5 && s.has("night_sky") < 0.3 { ti = min(ti, 0.08) }
        R.warm = Catalog.cam(R.cam)?.s.warm.map { R.aw + $0 } ?? R.aw
        R.tint = lim(ti, -0.2, face ? 0.4 : 0.2); R.sat = lim(0.16 - cm * 0.75, -0.16, 0.12)
        R.pop = s.hasPerson && Double(pp.count) < T * 0.72 ? 0.35 : 0
    }

    /// Ánh đèn vàng trong nhà: ảnh ngả cam bao nhiêu khẩu so với đèn trắng. Hoàng hôn, nắng chiều và phố đêm trả về 0, vì màu ấm ở đó là của cảnh.
    /// Đo ở những chỗ sáng (tường, trần, khăn bàn) và bỏ phần người, vì da và áo cam không nói lên màu đèn.
    static func lamp(_ s: Scene) -> Double {
        let N = 96, d = s.square; if d.count < N * N * 4 { return 0 }
        let inside = s.indoor; if inside <= 0 { return 0 }
        var e = [0.0, 0, 0], n = 0
        for i in 0..<N * N {
            if s.hasPerson && s.mask[(i / N) * 256 / N * 256 + (i % N) * 256 / N] > 0.3 { continue }
            let c = [d[i * 4], d[i * 4 + 1], d[i * 4 + 2]].map { Double($0) / 255 }, m = c.max()!
            if m > 0.985 || m < 0.06 { continue }     // bóng đèn cháy trắng không còn màu
            for k in 0..<3 { e[k] += pow(c[k], 11) }; n += 1
        }
        if n < N * N / 8 || e[2] <= 0 { return 0 }
        return max(0, min(2.4, log2(e[0] / e[2]) / 5)) * inside
    }

    /// Ảnh vốn sáng (tường trắng, bàn trắng, tuyết) chứ không phải bị cháy: nền rất sáng nhưng vẫn có chỗ tối thật. 0 đến 1.
    private static func keyed(_ l: [Double]) -> Double {
        max(0, min(1, (med(l, 0.5) - 0.55) / 0.22)) * max(0, min(1, (0.55 - med(l, 0.05)) / 0.2))
    }

    private struct M { var L, s, rg: Double; var top = 0.0 }      // top: phần sáng nhất của mặt
    private static func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func LS(_ y: Double) -> Double { y > 0.008856 ? 116 * cbrt(y) - 16 : 903.3 * y }
    private static func YL(_ l: Double) -> Double { l > 8 ? pow((l + 16) / 116, 3) : l / 903.3 }

    private static func face(_ b: CGRect, _ W: Int, _ H: Int, _ px: (Int) -> (Double, Double, Double)) -> M? {
        let x0 = max(0, Int((b.minX + b.width * 0.2) * CGFloat(W))), x1 = min(W, Int((b.maxX - b.width * 0.2) * CGFloat(W))), y0 = max(0, Int((b.minY + b.height * 0.2) * CGFloat(H))), y1 = min(H, Int((b.maxY - b.height * 0.2) * CGFloat(H)))
        if x1 <= x0 || y1 <= y0 { return nil }
        var a: [Double] = [], sa: [Double] = [], rg: [Double] = []; let st = max(1, (x1 - x0) / 40)
        for y in stride(from: y0, to: y1, by: st) { for x in stride(from: x0, to: x1, by: st) {
            let (r, g, b) = px(y * W + x), M = max(r, g, b); a.append(LS(0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)))
            sa.append(M > 0 ? (M - min(r, g, b)) / M : 0); rg.append(r > 0.031 ? (r - g) / r : 0)
        } }
        return a.count < 4 ? nil : M(L: a.reduce(0, +) / Double(a.count), s: med(sa, 0.5), rg: med(rg, 0.5), top: med(a, 0.95))
    }

    /// Dựng thử ảnh, đo độ sáng từng khuôn mặt rồi bù cho tới khi đẹp. Da ngăm được giữ đúng màu da.
    static func faces(_ R: inout Params, _ src: Source, _ rd: Renderer) {
        R.fcg = []; let s = src.scene; if s.faces.isEmpty || !s.hasPerson { return }
        struct I { var f: Scene.Face, L0, lo, hi: Double, dk: Bool, top: Double }
        let O = s.thumb; func t8(_ i: Int) -> (Double, Double, Double) { (Double(O[i * 4]) / 255, Double(O[i * 4 + 1]) / 255, Double(O[i * 4 + 2]) / 255) }
        let F = s.faces.compactMap { f in face(f.box, s.tw, s.th, t8).map { (f, $0) } }; if F.isEmpty { return }
        let mr = F.map { $0.1.rg }.min()!
        let L = F.map { f, m -> I in
            let dk = (m.rg >= 0.36 && m.s >= 0.5 && m.L < 64) || (F.count > 1 && m.rg - mr >= 0.05 && m.s >= 0.4 && m.L < 62)
            return I(f: f, L0: m.L, lo: dk ? max(m.L - 1, min(44, m.L + 7)) : min(57, m.L + 13), hi: dk ? max(m.L + 5, min(46, m.L + 9)) : 67.5, dk: dk, top: max(84, min(92, m.top + 6)))   // da ngăm bị khuất sáng thì nâng nhẹ
        }
        if L.contains(where: { $0.dk }) && R.sh > 0.3 { R.sh = 0.3 }
        R.fcg = L.map { o in
            let b = o.f.box; var v: [Float] = [b.midX, b.midY, b.width / 2, b.height / 2, 0].map(Float.init)
            if o.f.eyes.count == 2, let m = o.f.mouth { v += [o.f.eyes[0].x, o.f.eyes[0].y, o.f.eyes[1].x, o.f.eyes[1].y, m.x, m.y].map(Float.init) } else { v += [-1, -1, -1, -1, -1, -1] }
            return v
        }
        // mặt nhỏ ở xa: bù rất nhẹ, tránh đốm sáng tối loang lổ trong đám đông
        let cap = L.map { o -> Double in 0.15 + 0.85 * max(0, min(1, (Double(o.f.box.height) - 0.05) / 0.1)) }
        // đo trên ảnh đầy đủ, chưa cắt, không khung, không ngày
        // không nâng cả ảnh quá tay chỉ vì mặt tối, phần còn lại để bù riêng ở mặt. Quanh mặt có nhiều vải vàng, cam sáng thì nâng ít hơn nữa, kẻo vải nhạt thành màu kem.
        let gold = brightGold(s), top = gold > 0.02 ? 0.55 - 0.5 * min(1, gold / 0.2) : max(0.55, Double(R.exp))
        if gold > 0.02 { R.exp = min(R.exp, Float(top)) }
        // da sẫm giữa phông tối: hạ sáng cả ảnh trước, bù riêng ở mặt càng ít thì trán và chân tóc càng tự nhiên
        let spare = L.contains { $0.dk } ? 0.15 : 0.45
        for _ in 0..<5 {
            var q = R; q.turn = 0; q.flip = false; q.ratio = 0; q.ang = 0; q.cz = 1; q.frame = 0; q.date = false; q.dust = 0
            guard let t = rd.still(src, q, maxSide: 900, flat: true) else { return }
            let px = t.floats(); var A: [Double] = [], B: [Double] = [], ok = true
            for o in L {
                let m = face(o.f.box, px.w, px.h) { i in (Double(px.px[i * 4]), Double(px.px[i * 4 + 1]), Double(px.px[i * 4 + 2])) }, v = m?.L ?? o.L0
                var up = log2(YL(o.lo) / YL(max(1, v))), dn = log2(YL(o.hi) / YL(max(1, v)))
                if let t = m?.top, t > 1 { var room = log2(YL(o.top) / YL(t)); if room < 0 { room *= 3 }; up = min(up, room); dn = min(dn, room); if room < -0.15 { ok = false } }     // trán, gò má không được cháy trắng. Vùng sáng bị vai film nén lại nên phải hạ gấp ba mới thấy
                A.append(up > 0 ? up : dn < 0 ? dn : min(0, up)); B.append(dn < 0 ? dn : max(0, dn)); if v < o.lo - 0.5 || v > o.hi + 0.5 { ok = false }
            }
            if ok { break }
            let lo = A.map { $0 - 0.6 }.max()!, hi = B.map { $0 + spare }.min()!
            var gg = lo <= hi ? (lo > 0 ? lo : hi < 0 ? hi : 0) : (lo + hi) / 2; gg = max(-1, min(0.5, gg))
            let ne = min(top, max(-0.6, Double(R.exp) + gg / 1.65)); gg = (ne - Double(R.exp)) * 1.65; R.exp = Float((ne * 100).rounded() / 100)
            for i in L.indices { let a = A[i] - gg, b = B[i] - gg, l = a > 0 ? a : b < 0 ? b : 0; R.fcg[i][4] = Float((max(-0.9 * cap[i], min(0.75 * cap[i], Double(R.fcg[i][4]) + l * 1.15)) * 100).rounded() / 100) }
        }
    }

    /// Phần ảnh có màu vàng, cam vừa sáng vừa rực, từ 0 tới 1.
    private static func brightGold(_ s: Scene) -> Double {
        let O = s.thumb, count = O.count / 4; if count == 0 { return 0 }
        var n = 0
        for i in 0..<count {
            let r = Double(O[i * 4]) / 255, g = Double(O[i * 4 + 1]) / 255, b = Double(O[i * 4 + 2]) / 255, d = r - min(g, b)
            if r > 0.72 && r >= g && r >= b && d > 0.4 * r { let h = 60 * (g - b) / d; if h > 12 && h < 66 { n += 1 } }
        }
        return Double(n) / Double(count)
    }

    /// Da sau khi lên film không được đậm cam hơn da thật quá nhiều: quá thì hạ riêng độ đậm màu cam.
    static func skin(_ R: inout Params, _ src: Source, _ rd: Renderer) {
        let s = src.scene, O = s.thumb, F = s.faces.filter { $0.box.height > 0.05 }
        R.sk = 0; if F.isEmpty || !s.hasPerson { return }
        let was: [M?] = F.map { f in face(f.box, s.tw, s.th) { i in (Double(O[i * 4]) / 255, Double(O[i * 4 + 1]) / 255, Double(O[i * 4 + 2]) / 255) } }
        for _ in 0..<2 {
            var q = R; q.turn = 0; q.flip = false; q.ratio = 0; q.ang = 0; q.cz = 1; q.frame = 0; q.date = false; q.dust = 0; q.bo = 0
            guard let t = rd.still(src, q, maxSide: 700, flat: true) else { return }
            let px = t.floats(); var over = 0.0, n = 0.0
            for (i, f) in F.enumerated() {
                guard let a = was[i], let b = face(f.box, px.w, px.h, { k in (Double(px.px[k * 4]), Double(px.px[k * 4 + 1]), Double(px.px[k * 4 + 2])) }) else { continue }
                let w = Double(f.box.height); over += w * (b.s - min(0.62, max(0.36, a.s) + 0.05)); n += w
            }
            if n == 0 || over / n < 0.015 { return }
            R.sk = max(-0.4, R.sk - Float(over / n * 1.6))
        }
    }

    // MARK: một chạm cho đẹp

    enum Mood: String { case night, golden, person, sky, green, indoor, grey, day }

    /// Ảnh này thuộc kiểu nào: đêm, chiều nắng, chân dung, trời rộng, cây lá...
    static func mood(_ s: Scene) -> Mood {
        let d = s.square, N = 96, T = Double(N * N); if d.count < N * N * 4 { return .day }
        var Y = 0.0, dark = 0.0, lit = 0.0, warm = 0.0, blue = 0.0, green = 0.0, ch = 0.0, red = 0.0, seen = 0.0, soft = 0.0, high: [Double] = []
        for i in 0..<N * N {
            let r = Double(d[i * 4]) / 255, g = Double(d[i * 4 + 1]) / 255, b = Double(d[i * 4 + 2]) / 255, l = 0.2126 * r + 0.7152 * g + 0.0722 * b, mx = max(r, g, b), c = mx - min(r, g, b)
            if i < N * N / 3 { high.append(l) }
            Y += l / T; ch += c / T; if l < 0.14 { dark += 1 / T }
            if l > 0.5 { lit += 1 / T; if i < N * N * 2 / 3 { warm += (r - b) / T } }
            if i < N * N / 2 && b == mx && c > 0.08 && l > 0.28 { blue += 1 / T }
            if i < N * N * 3 / 4 && l > 0.3 { seen += 1 / T; if r - b > 0.05 { soft += 1 / T } }
            if g == mx && c > 0.08 && g > r * 1.03 { green += 1 / T }
            if r == mx && c > 0.15 && l < 0.6 { red += 1 / T }
        }
        let big = s.faces.map { Double($0.box.height) }.max() ?? 0, body = s.mask.isEmpty ? 0 : Double(s.mask.reduce(0) { $0 + ($1 > 0.6 ? 1 : 0) }) / Double(s.mask.count)
        if s.hasPerson && (big > 0.1 || body > 0.16) && Y > 0.16 { return .person }
        if lamp(s) > 0.55 { return .indoor }      // phòng ánh đèn vàng, đừng nhầm với hoàng hôn
        high.sort(); let above = high[high.count / 2], open = Double(high.filter { $0 > 0.5 }.count) / Double(high.count)
        // đất tối đen nhưng trời còn sáng và nắng còn vàng: mặt trời sắp lặn, chưa phải đêm
        if Y < 0.27 && dark > 0.35 && lit < 0.13 { return above > 0.2 && warm / max(0.01, lit) > 0.13 ? .golden : .night }
        // phố đêm nhiều đèn: cả ảnh không tối hẳn, nhưng trời phía trên thì tối
        if Y < 0.33 && above < 0.235 && open < 0.2 && lit < 0.25 && green < 0.3 { return .night }
        if lit > 0.1 && warm / lit > 0.13 { return .golden }
        if lit > 0.12 && dark > 0.28 && soft / max(0.01, seen) > 0.3 { return .golden }     // ngược sáng lúc chiều muộn: trời chỉ hồng nhẹ nhưng vẫn là hoàng hôn
        if blue > 0.12 { return .sky }
        if green > 0.3 { return .green }
        if red > 0.35 { return .indoor }
        return ch < 0.09 ? .grey : .day
    }

    private static func warmth(_ s: Scene, _ m: Mood) -> Float {
        let n = s.square.count / 4; if n == 0 || (m != .golden && m != .grey) { return 0 }
        var c = 0.0, dark = 0.0
        for i in 0..<n {
            let r = Double(s.square[i * 4]) / 255, g = Double(s.square[i * 4 + 1]) / 255, b = Double(s.square[i * 4 + 2]) / 255
            c += max(r, g, b) - min(r, g, b); if 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.14 { dark += 1 }
        }
        c /= Double(n); dark /= Double(n)
        return Float(m == .golden ? max(0, 1 - c / 0.25) : dark > 0.2 ? 0.45 : 0)
    }

    /// Ảnh ngả vàng cam tới mức nào: chênh đỏ và xanh dương trung bình.
    private static func cast(_ s: Scene) -> Double {
        let n = s.square.count / 4; if n == 0 { return 0 }
        var t = 0.0; for i in 0..<n { t += Double(s.square[i * 4]) - Double(s.square[i * 4 + 2]) }
        return t / Double(n) / 255
    }

    /// Những kiểu film hợp với từng loại ảnh, hợp nhất đứng đầu: (film, độ đậm, chất âm bản).
    static func recipes(_ m: Mood, warm: Bool = false) -> [(look: String, amt: Float, neg: Float)] {
        switch m {
        // mỗi kiểu một tính cách khác hẳn nhau, để bấm lần nữa là thấy ảnh đổi thật: trong trẻo, nâu ấm, mềm dịu, đen trắng
        case .night: [("demngoc", 1, 0.3), ("mem160", 1, 0.3), ("nauam", 1, 0.3), ("bac", 0.9, 0.3)]
        case .golden: [("chieu", 1, 0.4), ("mem160", 1, 0.35), ("lamchieu", 1, 0.35), ("bac", 0.9, 0.35)]
        case .person where warm: [("xanh400", 1, 0.25), ("mem160", 1, 0.25), ("vang200", 1, 0.25), ("bac", 0.9, 0.3)]     // ảnh đã ấm sẵn thì không phủ thêm nắng
        case .person: [("vang200", 1, 0.25), ("mem160", 1, 0.25), ("xanh400", 1, 0.25), ("bac", 0.9, 0.3)]
        case .sky: [("hanoi", 1, 0.35), ("mem160", 1, 0.35), ("lamchieu", 1, 0.35), ("bac", 0.9, 0.35)]     // trời xanh vẫn phải là xanh thật; kiểu 2 là mem160 sáng nhẹ, vang200 quá gần hanoi (bộ thử: các kiểu khác nhau 7,7 lên 8,0)
        case .green: [("hanoi", 1, 0.35), ("mem160", 1, 0.35), ("lamchieu", 1, 0.35), ("bac", 0.9, 0.35)]
        case .indoor: [("vang200", 1, 0.25), ("mem160", 1, 0.35), ("lamchieu", 1, 0.35), ("bac", 0.9, 0.35)]
        case .grey: [("xanh400", 1, 0.3), ("mem160", 1, 0.3), ("nauam", 1, 0.35), ("bac", 0.9, 0.35)]
        case .day: [("vang200", 1, 0.25), ("mem160", 1, 0.35), ("lamchieu", 1, 0.35), ("bac", 0.9, 0.35)]
        }
    }

    /// Có khuôn mặt da rất sẫm đủ lớn trong ảnh.
    private static func deepSkin(_ s: Scene, under: Double = 38) -> Bool {
        let O = s.thumb
        return s.hasPerson && s.faces.contains { f in f.box.height > 0.08 && (face(f.box, s.tw, s.th) { i in (Double(O[i * 4]) / 255, Double(O[i * 4 + 1]) / 255, Double(O[i * 4 + 2]) / 255) }).map { $0.L < under } ?? false }
    }

    private static func choices(_ s: Scene, _ m: Mood) -> [(look: String, amt: Float, neg: Float)] {
        let L = recipes(m, warm: cast(s) > 0.11)
        // da rất sẫm nằm trong vùng tối của film: màu nhuộm bóng xanh két sẽ làm da ngả xanh, nên đổi sang màu nắng vàng
        let deep = deepSkin(s)
        // film trường quay cũng ngả xanh ở vùng tối: thay bằng màu nâu ấm; dương bản, mềm dịu và xanh lam làm da xám xanh: thay bằng màu nâu ấm hoặc màu ảnh gia đình
        if !deep { return L }
        let swap: [String: (look: String, amt: Float)] = ["hanoi": ("chandung", 0.9), "phoco": ("nauam", 0.85), "nangtat": ("vang200", 0.75), "xanh200": ("chandung", 0.8), "phimtruong": ("nauam", 0.85), "mem160": ("nauam", 0.85), "duongban": ("hn88", 0.9), "lamchieu": ("hn88", 0.9), "xanh400": ("hn88", 0.9), "ngay200": ("xua", 0.9)]
        // không màu nào được lặp lại, để lần bấm nào cũng ra kiểu khác
        var used = Set(L.map(\.look).filter { swap[$0] == nil })
        var out: [(look: String, amt: Float, neg: Float)] = L.map { r in
            guard let q = swap[r.look] else { return r }
            let spare: [(look: String, amt: Float)] = [q, ("nauam", 0.85), ("hn88", 0.9), ("chandung", 0.9), ("vang200", 0.75)]
            let pick = spare.first { !used.contains($0.look) } ?? q
            used.insert(pick.look)
            return (look: pick.look, amt: pick.amt, neg: r.neg)
        }
        // màu nâu trầm làm da rất sẫm hơi xám: để ở lần bấm thứ ba, lần đầu dùng màu ấm hơn
        if out.count > 2, out[0].look == "hn88" { out.swapAt(0, 2) }
        return out
    }

    /// Các màu film hợp với ảnh này, hợp nhất đứng đầu.
    static func suits(_ s: Scene) -> [String] { choices(s, mood(s)).map(\.look) }

    /// Một chạm chỉnh cả ảnh: sáng, màu, da, film, hạt và quầng sáng. Khung, ngày, cắt cúp và xóa phông được giữ nguyên.
    static func beauty(_ p: inout Params, _ src: Source, _ rd: Renderer, turn: Int = 0, forFilm: Bool = false) {
        let s = src.scene, m = mood(s), L = choices(s, m), r = L[turn % L.count]
        light(&p, s); p.warm = p.aw; p.mem = 0.2; p.toc = 0      // mem: hạ nổi khối vùng nhỏ, hạt mịn như film (đoán mù vòng 27: kiểu Tự động bị bắt 32/44, mây đá kiểu HDR); nút Đậm chất film đặt mem riêng sau đó
        if (0..<5).contains(where: { base($0, true) == p.cvs || base($0, false) == p.cvs }) { p.cvs = Params.Curves() }      // đường màu do nút Đậm chất film đặt lần trước, không phải của người dùng
        // vùng tối kéo sáng trưng và vùng sáng ép xám là dấu vết rõ nhất của ảnh điện thoại: film để tối ra tối, trắng ra trắng
        p.sh *= 0.65; p.hi *= 0.4
        if m == .golden { p.sat = max(0, p.sat); p.exp = max(-0.1, p.exp) }
        p.use(look: Catalog.look(r.look)); p.amt = r.amt; p.neg = r.neg
        p.depth = min(p.depth, s.hasPerson ? 0.15 : m == .night ? 0.1 : -0.15)      // nổi khối lớn dương làm mây, đá kiểu HDR điện thoại (đoán mù vòng 27, 28); nút Đậm chất film đặt lại sau
        if r.look == "lamchieu" { p.tint -= m == .grey ? 0.32 : 0.12 }
        if r.look == "mem160" && !forFilm && m != .night { p.bk = min(p.bk, -0.08) }      // vòng 29: đen của kiểu này xám 20, film quét đen khoảng 7     // nền xám ngả đỏ gặp xanh lam sẽ thành tím
        // chân trời hoàng hôn giữ màu cam, film không đẩy sang vàng chanh
        if m == .golden && p.qs[1] == 0 && p.qs[2] == 0 { p.qs[1] = -0.1; p.qs[2] = -0.3 }
        if m == .night {
            // đêm dịu: vùng tối còn thấy người và mái nhà, đèn đường vàng gắt bớt cam, trời đêm xanh sâu chứ không tím điện
            p.con = min(0.1, p.con); p.sh = max(0.28, p.sh); p.bk = max(0.15, p.bk); p.warm -= Float(max(0, min(0.25, (cast(s) - 0.15) * 1.5)))
            if r.look != "demngoc" && r.look != "nangtat" && p.qk[6] == 0 && p.qs[6] == 0 { p.qk[6] = -0.5; p.qs[6] = -0.45
                if p.qk[5] == 0 && p.qs[5] == 0 { p.qk[5] = -0.3; p.qs[5] = -0.2 } }     // trời đêm xanh mực, không xanh điện
        }
        // thân máy sạch: chỉ giữ quầng sáng và hạt mịn, bỏ bụi, viền màu, đèn chớp
        p.ana = 0.35; p.dust = 0; p.fringe = 0; p.flash = 0; p.fe = 0; p.pr = 0; p.fd = 0; p.push = 0; p.deep = 0; p.leak = 0; p.lks = 0
        p.grain = min(0.2, p.grain); p.gz = 0.38; p.vig = min(0.24, p.vig); p.hal = max(0.12, min(0.35, p.hal)); p.bm = m == .golden ? 0.32 : m == .night ? 0.16 : 0.1
        p.lop = turn % 4 == 3 ? 0.6 : s.hasPerson || m == .indoor || m == .person ? 1 : 0.8        // tách lớp gần, giữa, xa
        p.shp = p.bo > 0.005 ? 0.1 : 0.15; p.dh = 0; p.rex = 0; p.rwm = 0; p.rsat = 0; p.rr = 0
        let y = s.square.isEmpty ? [] : stride(from: 0, to: s.square.count, by: 4).map { 0.2126 * Double(s.square[$0]) + 0.7152 * Double(s.square[$0 + 1]) + 0.0722 * Double(s.square[$0 + 2]) }.sorted()
        if !y.isEmpty { let range = (y[y.count * 97 / 100] - y[y.count * 3 / 100]) / 255; if range < 0.62 { p.dh = Float(min(0.3, (0.62 - range) * 0.9)) } }     // ảnh bệt, có sương thì làm trong
        // nắng ngược hắt vào ống kính: cả chỗ tối nhất cũng xám. Gỡ lớp màn đó để mặt và tóc có lại chiều sâu.
        if !y.isEmpty && m != .night { let veil = max(0, min(1, (y[y.count / 50] / 255 - 0.17) / 0.12)); p.dh = max(p.dh, Float(0.7 * veil)) }
        // hai tông: vùng sáng ngả vàng nắng, vùng tối ngả nâu. Ảnh vốn đã rực thì không thêm, màu dựng từ số liệu film cũng không vì đã có sẵn sắc của film.
        let measured = Catalog.look(r.look).ph != nil, tone = measured || r.look == "bac" || r.look == "ngay200" ? 0 : warmth(s, m); p.sc = 0.06; p.hc = 0.105; p.sa = 0.5 * tone; p.ha2 = 0.3 * tone     // vùng sáng chỉ ấm nhẹ: mây và tường trắng trong ảnh film thật không ngả vàng
        p.pw = r.look == "hanoi" || r.look == "phoco" || r.look == "vang200" ? 0.97 : r.look == "ngay200" ? 0.94 : m == .night ? 0.95 : m == .golden || m == .sky ? 0.97 : 0.985
        let big = s.faces.map { Double($0.box.height) }.max() ?? 0
        if s.hasPerson && big > 0.05 { p.smooth = big > 0.12 ? 0.32 : 0.22; p.bright = 0.08; p.rosy = 0.1; p.even = 0.22 } else { p.smooth = 0; p.bright = 0; p.rosy = 0; p.even = 0 }
        p.heal = big > 0.08 ? 0.85 : 0
        p.fcg = []; p.sk = 0
        if s.hasPerson && big > 0.05 { faces(&p, src, rd); skin(&p, src, rd) } else {
            // dựng thử, đo rồi chỉnh tiếp cho tới khi độ sáng và độ đậm màu vừa mắt
            let bright = y.map { $0 / 255 }, own = bright.isEmpty ? 0 : bright.reduce(0, +) / Double(bright.count)
            let room = m == .indoor && lamp(s) > 0.55     // phòng ánh đèn vẫn phải là buổi tối, không kéo sáng như ban ngày
            // ảnh film chụp ngoài trời ban ngày sáng và thoáng: ảnh tối thì nâng lên, ảnh vốn sáng thì giữ độ sáng, không kéo về xám
            // nút Tự động (đoán mù vòng 29): ảnh nào cũng sáng như nhau (giữa 59, film 50 và chênh nhiều hơn), nên theo độ sáng vốn có của ảnh hơn
            let base = m == .indoor || m == .person ? 0.46 : forFilm ? max(0.5, min(0.72, own * 0.97)) : max(0.36, min(0.7, own * 0.95))
            let white = 0.46 + keyed(bright) * max(0, min(0.24, own * 0.94 - 0.46))      // nền trắng thì giữ trắng
            let goal = m == .night ? 0.27 : room ? 0.33 : m == .golden ? 0.42 : max(base, forFilm ? white : white - 0.1)
            for _ in 0..<2 {
                var q = p; q.turn = 0; q.flip = false; q.ratio = 0; q.ang = 0; q.cz = 1; q.frame = 0; q.date = false; q.bo = 0
                guard let t = rd.still(src, q, maxSide: 360, flat: true) else { break }
                let f = t.floats(); var Y = 0.0, C = 0.0, W = 0.0, n = 0.0
                for i in stride(from: 0, to: f.w * f.h * 4, by: 12) { let r = Double(f.px[i]), g = Double(f.px[i + 1]), b = Double(f.px[i + 2]), l = 0.2126 * r + 0.7152 * g + 0.0722 * b; Y += l; C += max(r, g, b) - min(r, g, b); if l > 0.93 { W += 1 }; n += 1 }
                Y /= n; C /= n; W /= n
                let e = m == .golden && Y > goal ? min(0, st(0.56, Y)) : st(goal, Y);     // hoàng hôn rực thì giữ nguyên độ rực
                p.exp = lim(Double(p.exp) + max(-0.22, min(0.25, e * 0.45)), -0.55, m == .night ? 0.4 : room ? 0.3 : 0.6)
                if W > 0.03 { p.hi = max(-0.6, p.hi - Float(min(0.08, W * 0.6))) }
                let rich = m == .golden ? 0.46 : 0.3
                if C > rich { p.sat = max(-0.3, p.sat - Float(C - rich)) } else if C < 0.12 && m != .grey { p.sat = min(0.2, p.sat + Float(0.12 - C)) }
            }
        }
    }

    /// Nút "Đậm chất film": ánh sáng và màu như nút Tự động, thêm đủ dấu vết của máy film. Bấm lần nữa thì đổi màu film và đổi chỗ vệt sáng, bụi.
    /// Xóa phông giữ nguyên như đang có. Khung chỉ thêm viền phim khi ảnh chưa có khung nào.
    static func film(_ p: inout Params, _ src: Source, _ rd: Renderer, turn: Int = 0) {
        beauty(&p, src, rd, turn: turn, forFilm: true)
        let s = src.scene, m = mood(s), mono = p.look == "bac", close = (s.faces.map { Double($0.box.height) }.max() ?? 0) > 0.12
        p.lk += 1
        // chân dung gần: hạt mịn hơn, để da không lấm tấm. Đêm và đen trắng: hạt to, như film độ nhạy cao
        p.grain = close ? 0.15 : mono ? 0.32 : m == .night ? 0.24 : 0.18
        // Mỗi cuộn phim một khác: phim nhạy thấp nét và gần như sạch hạt, phim nhạy cao mềm và hạt to. Tấm nào cũng hạt đều như nhau thì lộ là ảnh dựng.
        let stock = p.lk / 3 % 4
        p.grain *= [0.5, 0.6, 1.1, 0.9][stock]; p.mem = [0.15, 0.2, 0.28, 0.35][stock]; p.gz = (m == .night || mono ? 0.1 : 0) + [0.03, 0.05, 0.22, 0.15][stock]      // đoán mù vòng 17: cuộn sạch nhất bị bắt 7/8, cuộn hạt vừa lừa được 4/4
        // Ảnh quét từ phim gần như không có chỗ nào xám hẳn: màu đầy hơn, vùng tối và giữa ngả lục nhẹ. Mỗi cuộn, mỗi máy quét lệch một kiểu.
        // Hoàng hôn và ánh nến đã rực sẵn thì thêm rất ít. Có mặt người thì đi đường riêng: film chân dung, da hồng, không phủ vàng.
        // Da rất sẫm gần như xám nên máy quét dễ kéo lạnh: giữ màu nắng ấm của nút Tự động, không cân lại.
        // Đo 60 ảnh quét thật: phần gần xám lệch từ lục đậm tới tím, từ lam tới vàng, tùy cuộn và tùy máy quét. Năm kiểu dưới đây trải đúng khoảng đó.
        let deep = !mono && deepSkin(s, under: 43), face = p.smooth > 0 && !mono && !deep, roll = p.lk % 5
        if face { p.look = p.lk % 3 == 2 ? "vang200" : "mem160"; p.amt = p.look == "vang200" ? 0.9 : 1; p.sat += 0.36; p.hi += 0.1; p.wh = 0.15 } else if !mono {      // ảnh người, vòng 13: 5/5 bị bắt, tấm nào cũng một màu Mềm 160; thỉnh thoảng Vàng 200 như cuộn film thường
            if deep { p.look = "vang200"; p.amt = 1 }
            else if turn == 0 && (p.look == "hanoi" || p.look == "vang200") {
                // đoán mù vòng 9 và 10: Mềm 160 lừa được 4/7, Vàng 200 vừa, Xanh 400 chỉ 2/20. Cảnh chủ yếu dùng Mềm 160 và Vàng 200, Xanh 400 thỉnh thoảng
                let pick = ["mem160", "vang200", "mem160", "vang200", "xanh400"][p.lk % 5]
                p.look = pick; p.amt = pick == "xanh400" ? 0.85 : pick == "mem160" ? 0.95 : 1
            }
            else if turn == 0 && p.look == "demngoc" { p.look = p.lk % 2 == 0 ? "mem160" : "vang200"; p.amt = 1 }      // đêm: đoán mù 7/7 bị bắt vì đèn ra trắng xanh; film ban ngày chụp đêm cho đèn vàng cam ngả lục
            else if turn == 0 && p.look == "chieu" { p.look = p.lk % 2 == 0 ? "vang200" : "mem160"; p.sat += 0.2 }      // cuộn phim không có màu "chiều": đoán mù vòng 18 bắt cả 2 tấm chieu (tàu điện, lá vàng) như ảnh lọc Instagram; giữ ánh vàng sẵn có của cảnh
            let g: Float = deep ? 0.35 : m == .golden ? 0.2 : 1
            p.sat += (deep ? 0.36 : m == .golden ? 0.1 : 0.52); p.tint -= [0.85, 0.35, -0.2, 0.65, 0.2][roll] * g; p.warm += (deep ? 0 : [-0.05, -0.33, -0.18, -0.4, 0.05][roll]) * g
        }
        // Đo 80 ảnh quét thật: độ sáng giữa ảnh trải rất rộng, trung vị 47, còn nút Tự động kéo tấm nào cũng về khoảng 57. Bớt phần làm sáng, mỗi kiểu phơi sáng lệch một chút.
        // Ảnh vốn đã tối và ảnh có người thì lệch ít, để không mất chi tiết và không tối mặt.
        let person = p.smooth > 0, keep: Float = person ? 0.75 : 0.45
        let under: Float = [-0.05, -0.28, 0.1, -0.2, -0.32, 0, -0.25][p.lk % 7] * (m == .night ? 0 : person ? 0.4 : 1) * max(0.3, min(1, 1 - p.exp * 1.5))
        let low = min(p.exp, person ? -0.2 : -0.35)      // ảnh Tự động đã hạ sáng rồi thì không trừ chồng thêm
        p.exp = max(low, (p.exp > 0 ? p.exp * keep : p.exp) + under); p.bright *= keep; p.sh *= keep; p.hi -= 0.06
        // ảnh quét từ phim dịu hơn ảnh điện thoại: gỡ bớt phần điện thoại làm nổi từng mảng mây, núi, đá
        p.con = p.con * 0.3 + (face ? 0.3 : -0.08); p.depth = person ? min(p.depth, 0.05) : -0.3; p.bk = [0, 0.05, 0.14, 0.02][stock]      // film quét có đen khá sâu (độ sáng 2 tới 6), chỉ cuộn cũ mới bạc
        if !mono && !face { p.wh = 0.18; p.hi += 0.12
            // trời xanh: 174 ảnh quét thật có trời lam đậm vừa (độ màu trung vị 16,5), nút này làm trời gần như trắng xám (9,8; ảnh lạ lượt 411: troixanh0, troixanh1). Màu film đã làm nhạt trời, không cắt thêm mà giữ lại một phần
            if m == .night { p.qk[5] -= 0.18; p.qk[6] -= 0.22 } else { p.qk[4] += 0.1; p.qk[5] += 0.25; p.qk[6] += 0.1 } }      // qk là độ đậm từng dải màu (qs là xoay màu: 1a9b883 xoay trời sang tím hoa cà, lượt 414)
        if p.look == "vang200" { p.warm -= 0.22 }       // máy quét cân lại màu: giữ nắng ấm nhưng không phủ nâu cả tấm
        // đoán mù vòng 11 (32/40), 12 (34/40), 13 (26/40), 14 (24/40): cảnh rộng chụp điện thoại vẫn lộ nhất, phần lớn do ống góc rộng và HDR của máy, màu không gỡ hết được. Cảnh rộng lộ vì chi tiết xa nổi khối, vùng tối được nâng sáng kiểu HDR. Film quét nhìn xa mềm hơn, tương phản chung cao hơn
        // vòng 15: phố, món ăn chụp điện thoại vẫn lộ vì nét gắt, chi tiết nổi khối và màu rực đều khắp ảnh. Bớt nhẹ như cảnh rộng
        if !s.wide && !face && !mono && m != .night { p.depth = min(p.depth, -0.45); p.mem = max(p.mem, 0.24); p.qk[3] -= 0.1; p.qk[5] -= 0.06; p.sh *= 0.8 }
        // vòng 15: ảnh đêm điện thoại sáng sạch, vùng tối được nâng. Film đêm tối hơn hẳn, đen sâu, hạt rõ
        if m == .night && !mono { p.sh *= 0.35; p.bk = min(p.bk, -0.14); p.con += 0.08; p.grain *= 1.3; p.exp -= 0.12 }
        // đèn đêm trên film còn nguyên màu: không kéo trắng, màu đậm, ngả lục vừa, mỗi máy quét lệch một chút
        if m == .night && !mono && !face && !deep && (p.look == "mem160" || p.look == "vang200") {
            p.wh = 0.02; p.sat += 0.28; p.con += 0.1; p.warm = [-0.05, -0.2, -0.12, -0.25, 0][roll]; p.tint = [-0.55, -0.4, -0.3, -0.5, -0.4][roll]
        }
        if s.wide && !person {
            p.depth = -0.7; p.mem = max(p.mem, 0.32); p.con += 0.06; p.sh *= 0.6; p.hi += 0.08
            // vòng 12: trời xanh đậm, mây xám nặng và cỏ cây xanh rực là dấu điện thoại. Film quét: trời nhạt ngả lơ, lá cây ngả ô liu
            p.qk[3] -= 0.22; p.qk[4] -= 0.1; p.qk[5] -= 0.14; p.qk[6] -= 0.1; p.ql[5] += 0.08; p.ql[6] += 0.05; p.qs[3] -= 0.06
        }
        p.ana = 0.4; p.shp = 0.08; p.fringe = mono ? 0 : 0.12
        if !mono { p.qs[0] -= 0.12; p.qs[1] -= person ? 0 : 0.12 }       // đỏ và cam trên film dịu hơn
        if p.look == "xanh400" { p.con -= 0.12 }       // màu này vốn gắt hơn
        if !mono && p.cvs == Params.Curves() {
            let kind = deep ? 4 : p.lk / 2 % 5; p.cvs = base(kind, face)
            if kind == 4 && !deep && !face { p.bk = min(p.bk, -0.12) }      // kiểu này đen sâu hẳn, không ám
        }
        p.toc = person && !mono ? 1 : 0
        p.vig = m == .night ? 0.1 : 0.14
        p.hal = mono ? 0 : m == .night ? 0.45 : max(0.2, p.hal); p.bm = max(p.bm, 0.16)
        // vệt lọt sáng chỉ thỉnh thoảng có, khoảng bốn tấm một lần, như cuộn phim thật. Đen trắng thì không, đêm và hoàng hôn thì nhẹ
        p.lks = mono || p.lk % 4 != 0 ? 0 : m == .night ? 0.12 : m == .golden ? 0.22 : close ? 0.26 : 0.38
        p.dust = mono ? 0.12 : 0.04
        p.date = !mono && src.dated; p.ds = 0; p.day = -1       // ngày chụp thật của ảnh, in cam ở góc; ảnh không ghi ngày thì thôi, in ngày hôm nay là lộ
        if face && m != .golden && m != .night { scan(&p, src, rd, roll) }
        if p.frame == 0 { p.frame = 5 }
    }

    /// Đen và trắng của từng cuộn, từng máy quét: có cuộn đen sâu, có cuộn bạc, vùng tối ngả đỏ, lục hay tím nhẹ, trắng không phải lúc nào cũng tới đỉnh.
    /// Đo 140 ảnh quét thật: điểm đen trải từ 1 tới 11, trắng từ 88 tới 99, vùng tối lệch lục đỏ từ -4 tới 5. Trước đây tấm nào của app cũng đen 4 và xám hẳn.
    /// Có mặt người thì bớt lam ở vùng tối, để tóc đen không phản màu trời.
    private static func base(_ kind: Int, _ face: Bool) -> Params.Curves {
        let k: [Float] = [[-0.006, 0.012, 0.002, 1], [-0.006, 0.002, 0.014, 0.99], [0.012, -0.006, 0.01, 0.975], [0.015, 0.008, -0.004, 0.99], [0, 0, 0, 1]][kind]
        func line(_ d: Float, _ low: Float = 0) -> [Float] { [max(0, d * 0.8), 0.25 + d + low, 0.5 + d * 0.3 + low * 0.3, 0.75, k[3]] }
        var c = Params.Curves()
        if kind < 4 { c.r = line(k[0]); c.g = line(k[1]) }
        if kind < 4 || face { c.b = line(k[2], face ? -0.018 : 0) }
        return c
    }

    /// Cân màu như máy quét phim: phần gần xám ở vùng giữa chỉ còn ấm rất nhẹ. Đo trên 20 chân dung film: vàng chỉ dư khoảng 1 tới 3 phần trăm, ảnh điện thoại dư gấp mấy lần.
    private static func scan(_ p: inout Params, _ src: Source, _ rd: Renderer, _ roll: Int) {
        let w0 = p.warm, t0 = p.tint, goal: Double = [0.02, 0.005, 0.012, 0, 0.034][roll], lean: Double = [0.008, -0.012, -0.039, -0.002, -0.019][roll]
        for _ in 0..<3 {
            var q = p; q.turn = 0; q.flip = false; q.ratio = 0; q.ang = 0; q.cz = 1; q.frame = 0; q.date = false; q.bo = 0; q.lks = 0; q.dust = 0
            guard let t = rd.still(src, q, maxSide: 300, flat: true) else { return }
            let f = t.floats(); var near: [(c: Double, yellow: Double, green: Double)] = [], n = 0
            for i in stride(from: 0, to: f.w * f.h * 4, by: 8) {
                let r = Double(f.px[i]), g = Double(f.px[i + 1]), b = Double(f.px[i + 2]), y = 0.2126 * r + 0.7152 * g + 0.0722 * b, c = max(r, g, b) - min(r, g, b); n += 1
                if y > 0.22 && y < 0.8 && c < 0.3 { near.append((c, (r + g) / 2 - b, g - (r + b) / 2)) }
            }
            if near.count < max(50, n * 3 / 100) { return }
            near.sort { $0.c < $1.c }; let few = near.prefix(near.count * 2 / 5), k = Double(few.count)
            let yellow = few.reduce(0) { $0 + $1.yellow } / k, green = few.reduce(0) { $0 + $1.green } / k
            p.warm = max(w0 - 0.7, min(w0 + 0.12, p.warm - Float(yellow - goal) * 3.5)); p.tint = max(t0 - 0.4, min(t0 + 0.4, p.tint + Float(green - lean) * 6))
        }
    }

    /// Máy ảnh hợp với ảnh này.
    static func suggest(_ s: Scene) -> String {
        let d = s.square, n = Double(d.count / 4); if n == 0 { return "nang" }
        var Y = 0.0, G = 0.0, B = 0.0, W = 0.0, S = 0.0
        for i in stride(from: 0, to: d.count, by: 4) {
            let r = Double(d[i]) / 255, g = Double(d[i + 1]) / 255, b = Double(d[i + 2]) / 255, mx = max(r, g, b), ch = mx - min(r, g, b); Y += 0.2126 * r + 0.7152 * g + 0.0722 * b; S += ch
            if ch > 0.12 { if g == mx && g > r * 1.05 { G += 1 } else if b == mx { B += 1 } else if r == mx && g > b { W += 1 } }
        }
        Y /= n; S /= n
        if Y < 0.22 { return "dem" }; if s.hasPerson { return Y > 0.55 ? "ky" : "nang" }
        return (G + B) / n > 0.35 ? "he98" : W / n > 0.45 && S > 0.25 ? "dung" : S < 0.12 ? "bac" : "nang"
    }
}

import CoreGraphics
import CoreText
import Foundation
import Metal
import simd
#if canImport(UIKit)
import UIKit
private typealias PFont = UIFont
#else
import AppKit
private typealias PFont = NSFont
#endif

/// Khung vẽ CPU nhỏ, trục y hướng xuống như canvas, xuất thành texture 8 bit có alpha.
final class Bitmap {
    let c: CGContext, w: Int, h: Int
    static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    init?(_ w: Int, _ h: Int) {
        guard let c = CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: max(1, w) * 4, space: Bitmap.p3,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        self.c = c; self.w = max(1, w); self.h = max(1, h)
        c.translateBy(x: 0, y: CGFloat(self.h)); c.scaleBy(x: 1, y: -1)
    }
    func texture(_ gpu: GPU) -> MTLTexture? {
        guard let t = gpu.texture(w, h, .bgra8Unorm, usage: .shaderRead, storage: .shared), let d = c.data else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: d, bytesPerRow: c.bytesPerRow); return t
    }
    /// Chữ thẳng đứng đúng chiều dù trục y đã lật. (x, y) là chân chữ.
    func text(_ s: String, font: CTFont, color: CGColor, x: CGFloat, y: CGFloat, align: CGFloat, middle: Bool = false) {
        let l = Bitmap.line(s, font, color), w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        c.saveGState(); c.textMatrix = .identity
        c.translateBy(x: x - w * align, y: y + (middle ? CTFontGetCapHeight(font) / 2 : 0)); c.scaleBy(x: 1, y: -1)
        c.textPosition = .zero; CTLineDraw(l, c); c.restoreGState()
    }
    static func line(_ s: String, _ f: CTFont, _ c: CGColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): c]))
    }
    static func width(_ s: String, _ f: CTFont) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(s, f, CGColor(gray: 1, alpha: 1)), nil, nil, nil)) }
}

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
func hex(_ s: String) -> [Double] {
    var h = s.replacingOccurrences(of: "#", with: ""); if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
    let v = Int(h, radix: 16) ?? 0; return [Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)]
}

enum Overlay {
    static let frames = ["Không", "Viền trắng", "Ảnh lấy liền", "Cuộn film", "Rạp phim", "Viền phim"]

    // MARK: bụi và xước

    /// Số hạt bụi, sợi tóc, vết xước. Hình bụi chỉ đổi khi một trong ba số này đổi, nên kéo chậm không phải vẽ lại mỗi khung.
    static func dustCount(_ v: Float) -> [Int] { let o = Double(v); return [Int((o * 90).rounded()), Int((o * 6).rounded()), o > 0.4 ? Int(((o - 0.4) * 5).rounded()) : 0] }
    static func dust(_ p: Params, _ W: Double, _ H: Double, _ pm: Protect?, _ gpu: GPU) -> MTLTexture? {
        guard let bm = Bitmap(Int(W), Int(H)) else { return nil }
        let c = bm.c, m = min(W, H), o = Double(p.dust); var r = Renderer.rng(p.lk * 97 + 3)
        for _ in 0..<Int((o * 90).rounded()) {
            let px = r() * W, py = r() * H, s = m * (0.0005 + pow(r(), 4) * 0.0013), skip = (pm?.at(px / W, py / H) ?? 0) > 0.25      // bụi trên mặt nhìn như nốt ruồi
            if skip { _ = r(); continue }
            // bụi nằm trên âm bản chắn đèn máy quét, nên trên ảnh nó là chấm trắng li ti, không bao giờ là đốm đen
            c.setFillColor(rgb(255, 252, 246, 0.3 + r() * 0.5))
            let rx = s * (1 + r() * 0.9); c.saveGState(); c.translateBy(x: px, y: py); c.rotate(by: r() * 3.14)
            c.fillEllipse(in: CGRect(x: -rx, y: -s, width: rx * 2, height: s * 2)); c.restoreGState()
        }
        // vết xước đếm riêng: kéo thanh bụi thì thêm bớt từng hạt, các vết đã có không nhảy sang chỗ khác
        r = Renderer.rng(p.lk * 89 + 41)
        c.setLineCap(.round)
        for _ in 0..<Int((o * 6).rounded()) {
            let px = r() * W, py = r() * H, l = m * (0.012 + r() * 0.035), a = r() * 6.283
            if (pm?.at(px / W, py / H) ?? 0) > 0.25 { for _ in 0..<6 { _ = r() }; continue }
            c.setStrokeColor(rgb(255, 252, 246, 0.25 + r() * 0.35))
            c.setLineWidth(m * (0.0005 + r() * 0.0005)); c.move(to: CGPoint(x: px, y: py))
            c.addCurve(to: CGPoint(x: px + cos(a + 0.3) * l, y: py + sin(a + 0.3) * l),
                       control1: CGPoint(x: px + cos(a) * l * 0.4 + r() * l * 0.3, y: py + sin(a) * l * 0.4),
                       control2: CGPoint(x: px + cos(a + 0.6) * l * 0.7, y: py + sin(a + 0.6) * l * 0.7))
            c.strokePath()
        }
        if o > 0.4 {
            r = Renderer.rng(p.lk * 83 + 59)
            for _ in 0..<Int(((o - 0.4) * 5).rounded()) {
                let px = r() * W; c.setStrokeColor(rgb(255, 250, 240, 0.12 + r() * 0.12)); c.setLineWidth(m * 0.0008); let ex = (r() - 0.5) * m * 0.02
                for j in 0..<24 {
                    let ya = H * Double(j) / 24, yb = H * Double(j + 1) / 24, xa = px + ex * Double(j) / 24, xb = px + ex * Double(j + 1) / 24
                    if (pm?.at((xa + xb) / 2 / W, (ya + yb) / 2 / H) ?? 0) > 0.4 { continue }
                    c.move(to: CGPoint(x: xa, y: ya)); c.addLine(to: CGPoint(x: xb, y: yb))
                }
                c.strokePath()
            }
        }
        return bm.texture(gpu)
    }

    // MARK: bản đồ mặt (G: bù sáng, B: có mặt, A: trừ mắt và miệng)

    static func faceMap(_ F: [[Float]], source s: CGSize, gpu: GPU) -> MTLTexture? {
        let k = min(1, 384 / max(s.width, s.height)), w = max(1, Int(s.width * k)), h = max(1, Int(s.height * k))
        var G = [Float](repeating: 128, count: w * h), B = [Float](repeating: 0, count: w * h), A = B
        func blob(_ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float, _ hold: Float, _ f: (Int, Float) -> Void) {
            let x0 = max(0, Int(cx - rx)), x1 = min(w - 1, Int(cx + rx) + 1), y0 = max(0, Int(cy - ry)), y1 = min(h - 1, Int(cy + ry) + 1)
            if x0 > x1 || y0 > y1 || rx <= 0 || ry <= 0 { return }
            for y in y0...y1 { for x in x0...x1 {
                let dx = (Float(x) + 0.5 - cx) / rx, dy = (Float(y) + 0.5 - cy) / ry, d = sqrt(dx * dx + dy * dy); if d >= 1 { continue }
                var a = d < hold ? 1 : (1 - d) / (1 - hold); a = a * a * (3 - 2 * a); f(y * w + x, a)
            } }
        }
        let W = Float(w), H = Float(h)
        for v in F {
            let g = 128 + max(-1.9, min(1.9, v[4])) * 64
            blob(v[0] * W, (v[1] + v[3] * 0.08) * H, v[2] * W * 1.55, v[3] * H * 1.7, 0.5) { i, a in G[i] += (g - G[i]) * a; B[i] += (255 - B[i]) * a }
            if v.count > 10 && v[5] >= 0 {
                let bw = v[2] * 2 * W
                blob(v[5] * W, (v[6] - v[3] * 0.03) * H, bw * 0.2, bw * 0.15, 0.55) { i, a in A[i] += (255 - A[i]) * a }
                blob(v[7] * W, (v[8] - v[3] * 0.03) * H, bw * 0.2, bw * 0.15, 0.55) { i, a in A[i] += (255 - A[i]) * a }
                blob(v[9] * W, v[10] * H, bw * 0.27, bw * 0.14, 0.55) { i, a in A[i] += (255 - A[i]) * a }
            }
        }
        var px = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<w * h { px[i * 4 + 1] = Float16(G[i] / 256); px[i * 4 + 2] = Float16(B[i] / 255); px[i * 4 + 3] = Float16(1 - A[i] / 255) }
        guard let t = gpu.texture(w, h, usage: .shaderRead, storage: .shared) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 8); return t
    }

    // MARK: khung

    static func frame(_ p: Params, _ w: Double, _ h: Double) -> (CGSize, CGRect, SIMD3<Float>) {
        let m = min(w, h); func a(_ v: Double) -> Double { (v * m).rounded() }
        let P: (t: Double, r: Double, b: Double, l: Double)
        switch p.frame {
        case 1: P = (a(0.05), a(0.05), a(0.05), a(0.05))
        case 2: P = (a(0.06), a(0.06), a(0.22), a(0.06))
        case 3: P = w >= h ? (a(0.12), 0, a(0.12), 0) : (0, a(0.12), 0, a(0.12))
        default: P = (0, 0, 0, 0)
        }
        let paper = p.frame == 1 || p.frame == 2 ? SIMD3<Float>(0.992, 0.984, 0.965) : SIMD3<Float>(0.051, 0.043, 0.039)
        return (CGSize(width: w + P.l + P.r, height: h + P.t + P.b), CGRect(x: P.l, y: P.t, width: w, height: h), paper)
    }

    static func topKey(_ p: Params, _ canvas: CGSize, _ s: Source, _ ink: DateInk?) -> String {
        "\(p.date)|\(p.ds)|\(p.frame)|\(p.cap)|\(canvas)|\(p.frame == 3 ? p.look + "\(p.lk)" : p.frame == 5 ? "\(p.lk)" : "")|\(p.date ? dateText(stamp(p, s)) : "")|\(p.date ? ink?.key ?? "-" : "")"
    }

    static func mono(_ s: CGFloat, bold: Bool = false) -> CTFont { PFont.monospacedSystemFont(ofSize: s, weight: bold ? .bold : .semibold) as CTFont }
    static func sans(_ s: CGFloat) -> CTFont { PFont.systemFont(ofSize: s, weight: .medium) as CTFont }

    static func stamp(_ p: Params, _ s: Source) -> Date { p.day == 0 ? Date() : p.day < 0 ? s.date : Date(timeIntervalSince1970: p.day) }
    /// Số bảy đoạn hơi nghiêng như đèn in ngày của máy film. Gốc toạ độ ở chân chữ bên trái, y hướng xuống.
    static func led(_ t: String, _ s: Double) -> (path: CGPath, w: Double) {
        let P = CGMutablePath(), W = s * 0.46, H = s * 0.84, k = s * 0.105, g = s * 0.022, lean = 0.12; var x = s * 0.02
        let on: [Character: String] = ["0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg"]
        func bar(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {     // một đoạn, hai đầu vát nhọn
            let h = k / 2, V = x0 == x1, a = V ? [(x0, y0 + g), (x0 + h, y0 + g + h), (x0 + h, y1 - g - h), (x0, y1 - g), (x0 - h, y1 - g - h), (x0 - h, y0 + g + h)] : [(x0 + g, y0), (x0 + g + h, y0 - h), (x1 - g - h, y0 - h), (x1 - g, y0), (x1 - g - h, y0 + h), (x0 + g + h, y0 + h)]
            P.addLines(between: a.map { CGPoint(x: x + $0.0 - $0.1 * lean, y: $0.1) }); P.closeSubpath()
        }
        for c in t {
            if c == " " { x += s * 0.2; continue }
            if c == "'" { bar(k / 2, -H, k / 2, -H * 0.66); x += s * 0.2; continue }
            let l = k / 2, r = W - k / 2, top = -H + k / 2, mid = -H / 2, bot = -k / 2
            for e in on[c] ?? "" {
                switch e {
                case "a": bar(l, top, r, top); case "b": bar(r, top, r, mid); case "c": bar(r, mid, r, bot); case "d": bar(l, bot, r, bot)
                case "e": bar(l, mid, l, bot); case "f": bar(l, top, l, mid); default: bar(l, mid, r, mid)
                }
            }
            x += W + s * 0.15
        }
        return (P, x - s * 0.15 + H * lean)
    }
    static func dateText(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.day, .month, .year], from: d)
        return String(format: "%02d  %02d  '%02d", c.day ?? 1, c.month ?? 1, (c.year ?? 2000) % 100)
    }

    /// Ô chữ ngày trên ảnh, đơn vị pixel của phần ảnh.
    static func dateBox(_ p: Params, _ W: Double, _ H: Double, _ d: Date) -> (x: Double, y: Double, s: Double, w: Double) {
        let s = min(W, H) * 0.04, w = led(dateText(d), s).w
        return (W - s * 1.2, H - bar(p, W, H) - s * 1.2, s, w)
    }
    static func bar(_ p: Params, _ W: Double, _ H: Double) -> Double {
        p.frame == 4 ? max(0, ((H - min(H, (W >= H ? W / 2.39 : W).rounded())) / 2).rounded()) : 0
    }

    // nhiễu một chiều, cùng số thì ra cùng một viền
    private static func hash(_ i: Double, _ k: Double) -> Double { let v = sin(i * 127.1 + k * 311.7) * 43758.5453; return v - v.rounded(.down) }
    private static func wave(_ x: Double, _ k: Double) -> Double { let i = x.rounded(.down), f = x - i, u = f * f * (3 - 2 * f); return hash(i, k) * (1 - u) + hash(i + 1, k) * u - 0.5 }
    /// Mép phim hơi gợn, bo góc, đi một vòng quanh ảnh cỡ W x H.
    static func filmEdge(_ W: Double, _ H: Double, _ seed: Int) -> [CGPoint] {
        let m = min(W, H), g = m * 0.015, r = m * 0.012, step = m * 0.0035, k = Double(seed)
        func off(_ u: Double) -> Double { m * (0.0032 * wave(u * 6, k) + 0.0014 * wave(u * 34, k + 3) + 0.0009 * wave(u * 100, k + 5)) }
        let sides = [(g + r, g, W - g - r, g), (W - g, g + r, W - g, H - g - r), (W - g - r, H - g, g + r, H - g), (g, H - g - r, g, g + r)]
        let corners = [(W - g - r, g + r), (W - g - r, H - g - r), (g + r, H - g - r), (g + r, g + r)]
        var P: [CGPoint] = [], u = 0.0
        for s in 0..<4 {
            let (x0, y0, x1, y1) = sides[s], d = hypot(x1 - x0, y1 - y0), n = max(8, Int(d / step)), nx = (y1 - y0) / d, ny = -(x1 - x0) / d
            for i in 0..<n { let t = Double(i) / Double(n), z = off(u + t * d / m); P.append(CGPoint(x: x0 + (x1 - x0) * t + nx * z, y: y0 + (y1 - y0) * t + ny * z)) }
            u += d / m
            for i in 0..<8 { let q = Double(i) / 8, t = (Double(s) - 1 + q) * .pi / 2, z = r + off(u + q * r * 1.57 / m); P.append(CGPoint(x: corners[s].0 + cos(t) * z, y: corners[s].1 + sin(t) * z)) }
            u += r * 1.57 / m
        }
        return P
    }

    /// Không có chữ hay viền nào phải vẽ đè lên ảnh.
    static func bare(_ p: Params) -> Bool { !p.date && (p.frame < 2 || (p.frame == 2 && p.cap.isEmpty)) }
    static func top(_ p: Params, canvas: CGSize, rect: CGRect, source: Source, ink: DateInk?, maxSide: CGFloat, gpu: GPU) -> MTLTexture? {
        if bare(p) { return nil }
        let k = min(1, maxSide / max(canvas.width, canvas.height))
        guard let bm = Bitmap(Int((canvas.width * k).rounded()), Int((canvas.height * k).rounded())) else { return nil }
        let c = bm.c, W = Double(rect.width), H = Double(rect.height), m = min(W, H); c.scaleBy(x: k, y: k)
        let b = bar(p, W, H)
        if b > 0 { c.setFillColor(rgb(13, 11, 10)); c.fill(CGRect(x: 0, y: 0, width: W, height: b)); c.fill(CGRect(x: 0, y: H - b, width: W, height: b)) }
        if p.date {
            let day = stamp(p, source), t = dateText(day), q = dateBox(p, W, H, day), I = ink ?? DateInk.plain(p.ds), x = rect.minX + q.x, y = rect.minY + q.y
            if I.shade > 0 {
                let N = 8, cols = (0...N).map { i -> CGColor in let t = Double(i) / Double(N); return rgb(18, 8, 2, I.shade * 0.55 * pow(1 - t, 1.6) * (1 + t * 0.6)) }
                if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cols as CFArray, locations: (0...N).map { CGFloat($0) / CGFloat(N) }) {
                    c.saveGState(); c.translateBy(x: x - q.w / 2, y: y - q.s * 0.36); c.scaleBy(x: q.w / 2 + q.s * 1.5, y: q.s * 1.6)
                    c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: []); c.restoreGState()
                }
            }
            let col = rgb(I.color[0], I.color[1], I.color[2]), glow = rgb(I.glow[0], I.glow[1], I.glow[2])
            if I.shade > 0 {     // viền tối mềm ôm sát nét số: đọc được cả khi nền là sọc áo hay bãi cỏ
                for (blur, a) in [(0.3, 0.8), (0.12, 0.7)] { c.saveGState(); c.setShadow(offset: .zero, blur: q.s * blur * k, color: rgb(18, 8, 2, a)); c.setFillColor(rgb(18, 8, 2, a)); c.translateBy(x: x - q.w, y: y); c.addPath(led(t, q.s).path); c.fillPath(); c.restoreGState() }
            }
            for blur in [I.shade > 0 ? 0.05 : I.blur, 0.08] { c.saveGState(); c.setShadow(offset: .zero, blur: q.s * blur * k, color: glow); c.setFillColor(col); c.translateBy(x: x - q.w, y: y); c.addPath(led(t, q.s).path); c.fillPath(); c.restoreGState() }
        }
        if p.frame == 2 && !p.cap.isEmpty {
            var s = m * 0.075; let w = Double(Bitmap.width(p.cap, sans(s))); if w > canvas.width * 0.88 { s *= canvas.width * 0.88 / w }
            bm.text(p.cap, font: sans(s), color: rgb(43, 36, 34), x: canvas.width / 2, y: rect.maxY + (canvas.height - rect.maxY) / 2, align: 0.5, middle: true)
        }
        if p.frame == 5 {
            // mép phim khi soi cả khung: giấy trắng quanh ảnh, viền gợn không đều, bốn góc bo, vài chỗ mép giấy ửng cam
            let seed = p.lk % 36 + 1, path = CGMutablePath(); path.addLines(between: filmEdge(W, H, seed)); path.closeSubpath()
            c.saveGState(); c.translateBy(x: rect.minX, y: rect.minY)
            c.setStrokeColor(rgb(24, 18, 16)); c.setLineWidth(m * 0.0014); c.setLineJoin(.round); c.addPath(path); c.strokePath()
            c.addRect(CGRect(x: -1, y: -1, width: W + 2, height: H + 2)); c.addPath(path); c.clip(using: .evenOdd)
            c.setFillColor(rgb(254, 253, 249)); c.fill(CGRect(x: -1, y: -1, width: W + 2, height: H + 2))
            let stops = (0...8).map { Double($0) / 8 }
            for side in 0..<2 { for j in 0..<2 {
                let i = Double(j + side * 3), cy = (0.15 + 0.7 * hash(i, Double(seed + 11))) * H, r = (0.08 + 0.14 * hash(i, Double(seed + 17))) * H * 2, a = 0.25 + 0.45 * hash(i, Double(seed + 23))
                let cols = stops.map { rgb(243, 150, 105, a * exp(-4 * $0 * $0) * (1 - $0)) }
                guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cols as CFArray, locations: stops.map { CGFloat($0) }) else { continue }
                c.saveGState(); c.translateBy(x: side == 0 ? 0 : W, y: cy); c.scaleBy(x: m * 0.024, y: r)
                c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: []); c.restoreGState()
            } }
            c.restoreGState()
        }
        if p.frame == 3 {
            let CW = canvas.width, CH = canvas.height, wide = W >= H, len = wide ? CW : CH, s = m * 0.046, n = max(6, Int((len / (s * 2.3)).rounded())), g = len / Double(n)
            c.setFillColor(rgb(243, 234, 217))
            for i in 0..<n { for e in 0..<2 {
                let q = (Double(i) + 0.5) * g - s * 0.6, z = e == 1 ? (wide ? CH - m * 0.083 : CW - m * 0.083) : m * 0.037
                let r = wide ? CGRect(x: q, y: z, width: s * 1.2, height: s) : CGRect(x: z, y: q, width: s, height: s * 1.2)
                c.addPath(CGPath(roundedRect: r, cornerWidth: s * 0.2, cornerHeight: s * 0.2, transform: nil))
            } }
            c.fillPath()
            let fs = m * 0.024, fn = p.lk % 36 + 1, nm = Catalog.look(p.look).title.folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi")).replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D").uppercased()
            let f = mono(fs, bold: true), col = rgb(255, 160, 64, 0.85)
            if wide {
                let y = rect.minY - m * 0.012
                bm.text("NANG \(nm) 400", font: f, color: col, x: m * 0.04, y: y, align: 0, middle: true)
                bm.text("▸ \(fn)", font: f, color: col, x: CW / 2, y: y, align: 0.5, middle: true)
                bm.text("\(fn)A", font: f, color: col, x: CW - m * 0.04, y: y, align: 1, middle: true)
                bm.text("\(fn + 1)", font: f, color: col, x: m * 0.04, y: rect.maxY + m * 0.012, align: 0, middle: true)
            } else {
                c.saveGState(); c.translateBy(x: rect.minX - m * 0.012, y: CH / 2); c.rotate(by: -.pi / 2)
                bm.text("NANG \(nm) 400   ▸ \(fn)   \(fn)A", font: f, color: col, x: 0, y: 0, align: 0.5, middle: true); c.restoreGState()
            }
        }
        return bm.texture(gpu)
    }
}

/// Màu số ngày: màu đèn LED, tự sáng lên hoặc thêm bóng mờ khi nền sáng quá.
struct DateInk: Equatable {
    var color: [Double], glow: [Double], blur: Double, shade: Double
    var key: String { "\(color.map { Int($0) })\(Int(shade * 40))" }
    static let sets = [("#ffa040", "#ff4d0d"), ("#ff5a3c", "#ff1a00"), ("#fff6e0", "#ffd9a0")]
    static func plain(_ ds: Int) -> DateInk { let s = sets[max(0, min(2, ds))]; return DateInk(color: hex(s.0), glow: hex(s.1), blur: 0.35, shade: 0) }
    static func lum(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func f(_ v: Double) -> Double { let v = v / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    static func measure(_ l: Layer, _ p: Params, _ s: Source) -> DateInk? {
        let W = Double(l.photo.width), H = Double(l.photo.height), q = Overlay.dateBox(p, W, H, Overlay.stamp(p, s))
        let x = max(0, Int(q.x - q.w - q.s * 0.35)), y = max(0, Int(q.y - q.s * 1.1)); guard x < l.photo.width, y < l.photo.height else { return nil }
        let r = l.photo.floats(x, y, max(1, Int(q.w + q.s * 0.7)), max(1, Int(q.s * 1.5))); if r.px.isEmpty { return nil }
        var A: [Double] = []; let st = max(1, r.px.count / 4 / 2000) * 4
        for i in stride(from: 0, to: r.px.count - 3, by: st) { A.append(lum(Double(r.px[i]) * 255, Double(r.px[i + 1]) * 255, Double(r.px[i + 2]) * 255)) }
        A.sort(); let Lm = A[A.count * 6 / 10], Lh = A[min(A.count - 1, Int(Double(A.count) * 0.85))]
        var d = plain(p.ds); let c = d.color, L0 = lum(c[0], c[1], c[2])
        func cr(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
        if L0 > Lm && cr(L0, Lm) >= 2.4 && (cr(0.9, Lh) < 2 || cr(L0, Lh) >= 2) { return d }
        // nền rất sáng: đèn in ngày chuyển cam đỏ đậm, đọc được mà không cần mảng tối phía sau
        if Lm > 0.42 { d.color = p.ds == 1 ? [214, 30, 14] : [226, 62, 6]; d.glow = d.color; d.blur = 0.16; return d }
        let yl = [255.0, 232, 178]; var La = L0
        for i in 1...6 {
            let t = (0..<3).map { c[$0] + (yl[$0] - c[$0]) * Double(i) * 0.1 }, Lt = lum(t[0], t[1], t[2]); if Lt > La { d.color = t; La = Lt }
            if La > Lm && cr(La, Lm) >= 2.4 { if cr(La, Lh) < 1.6 { d.shade = 0.14 }; return d }
        }
        let tg = max(0.004, (La + 0.05) / 2.4 - 0.05); d.shade = min(0.42, max(0.12, 1 - tg / max(Lm, 0.01))); d.blur = 0.42; return d
    }
}

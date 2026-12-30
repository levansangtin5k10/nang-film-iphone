import CoreGraphics
import Foundation

/// Phép cắt, xoay, lật, nghiêng, phóng. Giống base() của bản web, thêm kéo khung và chụm để cắt.
struct Geometry: Equatable {
    var width: Int, height: Int
    var m: CGAffineTransform          // uv ảnh nền (0..1) -> uv ảnh gốc (0..1)
    var span = CGSize(width: 1, height: 1), offset = CGPoint.zero   // phần ảnh đang thấy và độ lệch khung, theo cạnh ảnh

    init(_ p: Params, source: CGSize, maxSide: CGFloat) {
        let W = source.width, H = source.height, odd = p.turn % 2 != 0
        let fw = odd ? H : W, fh = odd ? W : H
        var w = fw, h = fh; let q = Ratio.value(p)
        if q > 0 { if w / h > q { w = h * q } else { h = w / q } }
        let cz = CGFloat(max(1, p.cz)), vw = w / cz, vh = h / cz
        let k = min(1, maxSide / max(vw, vh))
        width = max(1, Int((vw * k).rounded())); height = max(1, Int((vh * k).rounded()))
        let an = CGFloat(p.ang) * .pi / 12, tilt = abs(an) > 1e-4
        // nghiêng thì phóng vừa đủ để khung không hở góc, rồi giới hạn độ lệch theo trục của ảnh đã xoay
        let co = cos(abs(an)), si = sin(abs(an)), zz = tilt ? Self.grow(w, h, fw, fh, abs(an)) : 1
        let lx = max(0, (zz * fw - vw * co - vh * si) / 2), ly = max(0, (zz * fh - vw * si - vh * co) / 2)
        let a = p.flip ? -an : an, x = CGFloat(p.cx) * fw, y = CGFloat(p.cy) * fh
        let ux = min(lx, max(-lx, x * cos(a) + y * sin(a))), uy = min(ly, max(-ly, y * cos(a) - x * sin(a)))
        let ox = ux * cos(a) - uy * sin(a), oy = ux * sin(a) + uy * cos(a)
        span = CGSize(width: vw / fw, height: vh / fh); offset = CGPoint(x: ox / fw, y: oy / fh)
        let f = CGAffineTransform(translationX: CGFloat(width) / 2, y: CGFloat(height) / 2)
            .scaledBy(x: k, y: k).translatedBy(x: -ox, y: -oy).scaledBy(x: p.flip ? -1 : 1, y: 1)
            .rotated(by: CGFloat(p.turn) * .pi / 2).rotated(by: an).scaledBy(x: zz, y: zz).translatedBy(x: -W / 2, y: -H / 2)
        // uv nền -> px nền -> px gốc -> uv gốc
        m = CGAffineTransform(scaleX: CGFloat(width), y: CGFloat(height)).concatenating(f.inverted()).concatenating(CGAffineTransform(scaleX: 1 / W, y: 1 / H))
    }

    /// Cùng một khung cắt, chỉ khác cỡ dựng.
    func resized(_ g: Geometry) -> Bool { span == g.span && offset == g.offset && (width != g.width || height != g.height) }

    /// Phóng ảnh `fw` × `fh` bao nhiêu thì khung `w` × `h` nằm giữa không hở góc khi ảnh nghiêng `an`.
    private static func grow(_ w: CGFloat, _ h: CGFloat, _ fw: CGFloat, _ fh: CGFloat, _ an: CGFloat) -> CGFloat { max((w * cos(an) + h * sin(an)) / fw, (w * sin(an) + h * cos(an)) / fh) }

    /// Cắt theo khung con `b` (0..1) của phần ảnh đang thấy, giữ nguyên nội dung nằm trong khung đó.
    static func crop(_ p0: Params, to b: CGRect, source s: CGSize) -> Params {
        var p = p0; let odd = p.turn % 2 != 0, fw = odd ? s.height : s.width, fh = odd ? s.width : s.height, g = Geometry(p, source: s, maxSide: 1000)
        func box(_ r: CGFloat) -> CGSize { fw / fh > r ? CGSize(width: fh * r, height: fh) : CGSize(width: fw, height: fw / r) }
        // mức phóng khi nghiêng tùy tỉ lệ khung, nên đổi khung thì bù lại
        let an = abs(CGFloat(p.ang) * .pi / 12); func zoom(_ r: CGFloat) -> CGFloat { let b = box(r); return an > 1e-4 ? grow(b.width, b.height, fw, fh, an) : 1 }
        let vw = g.span.width * fw, vh = g.span.height * fh, nw = max(1, vw * b.width), nh = max(1, vh * b.height), r = nw / nh, was = vw / vh
        if p.ratio == 0 || p.ratio == Ratio.free { p.ratio = Ratio.free; p.fr = Float(r) }
        let k = zoom(r) / zoom(was)
        p.cz = Float(max(1, min(12, box(r).width / (nw * k))))
        p.cx = Float((g.offset.x * fw + (b.midX - 0.5) * vw) * k / fw); p.cy = Float((g.offset.y * fh + (b.midY - 0.5) * vh) * k / fh)
        let c = Geometry(p, source: s, maxSide: 1000).offset; p.cx = Float(c.x); p.cy = Float(c.y); return p
    }

    static func identityCrop(_ p: Params) -> Bool { p.turn == 0 && !p.flip && p.ratio == 0 && abs(p.ang) < 1e-4 && p.cz <= 1 }
    func toSource(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(m) }
    func fromSource(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(m.inverted()) }
}

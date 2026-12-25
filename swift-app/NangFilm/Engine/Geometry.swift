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
        var w = fw, h = fh; let q = CGFloat(Ratio.all[p.ratio].value)
        if q > 0 { if w / h > q { w = h * q } else { h = w / q } }
        let cz = CGFloat(max(1, p.cz)), vw = w / cz, vh = h / cz
        let k = min(1, maxSide / max(vw, vh))
        width = max(1, Int((vw * k).rounded())); height = max(1, Int((vh * k).rounded()))
        let an = CGFloat(p.ang) * .pi / 12, tilt = abs(an) > 1e-4
        let zz = tilt ? cos(abs(an)) + sin(abs(an)) * max(w / h, h / w) : 1
        let lx = max(0, ((tilt ? w : fw) - vw) / 2), ly = max(0, ((tilt ? h : fh) - vh) / 2)
        let ox = min(lx, max(-lx, CGFloat(p.cx) * fw)), oy = min(ly, max(-ly, CGFloat(p.cy) * fh))
        span = CGSize(width: vw / fw, height: vh / fh); offset = CGPoint(x: ox / fw, y: oy / fh)
        let f = CGAffineTransform(translationX: CGFloat(width) / 2, y: CGFloat(height) / 2)
            .scaledBy(x: k, y: k).translatedBy(x: -ox, y: -oy).scaledBy(x: p.flip ? -1 : 1, y: 1)
            .rotated(by: CGFloat(p.turn) * .pi / 2).rotated(by: an).scaledBy(x: zz, y: zz).translatedBy(x: -W / 2, y: -H / 2)
        // uv nền -> px nền -> px gốc -> uv gốc
        m = CGAffineTransform(scaleX: CGFloat(width), y: CGFloat(height)).concatenating(f.inverted()).concatenating(CGAffineTransform(scaleX: 1 / W, y: 1 / H))
    }

    static func identityCrop(_ p: Params) -> Bool { p.turn == 0 && !p.flip && p.ratio == 0 && abs(p.ang) < 1e-4 && p.cz <= 1 }
    func toSource(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(m) }
    func fromSource(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(m.inverted()) }
}

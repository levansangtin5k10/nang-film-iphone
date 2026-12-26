import CoreGraphics
import Foundation
import simd

/// Các ống kính của mục Xóa phông: mỗi ống cho đốm sáng một hình khác nhau.
struct Lens: Identifiable {
    enum Shape { case disc, hexagon, star, heart, streak }
    /// Cách làm mờ: theo khoảng cách xa gần, chừa một dải ngang nét, hay kéo vệt như lia máy theo chủ thể.
    enum Kind: Float { case lens = 0, band, pan }
    let id: Int, name: String, shape: Shape
    var wide: Float = 1          // bề ngang so với bề cao: ống điện ảnh cho đốm bầu dục đứng
    var rim: Float = 0           // viền đốm sáng hơn lòng đốm, số âm thì lòng sáng hơn viền nên phông mịn như kem
    var eye: Float = 0.55        // ra gần góc đốm dẹt dần như mắt mèo, số lớn thì phông xoáy quanh tâm
    var glow: Float = 1          // độ chói của đèn
    var size: Float = 1
    var haze: Float = 0          // vùng sáng tỏa mờ khi mở hết khẩu
    var fall: Float = 1          // góc ảnh tối dần
    var kind = Kind.lens
    var bend: Float = 0          // mặt nét cong: giữa ảnh mờ ít, càng ra rìa càng mờ nhiều
    // từng ngọn đèn vẽ riêng thành đốm: độ chói, lòng đốm (càng thấp càng trong suốt) và viền sáng mảnh
    var bulb: Float = 0.8, core: Float = 0.5, edging: Float = 0.3

    var foam: Float = 0          // kẽ lá, giọt nắng, chỗ lóe trong phông cũng nở thành đốm mềm, không chỉ đèn
    var warm: Float = 0          // viền đốm ngả vàng như ống kính cổ
    var line: Float = 0.03       // bề dày viền sáng, so với bán kính đốm

    static let all: [Lens] = [
        Lens(id: 0, name: "Tròn mềm", shape: .disc, eye: 0.5, glow: 0.6, bulb: 0.55, core: 0.55, edging: 0.1, foam: 0.35, warm: 0.2, line: 0.1),
        // theo ảnh chụp bằng ống 50 mm khẩu 1.4 đời cũ: lòng đốm phẳng, mép ngả vàng, rìa ảnh hơi mềm
        Lens(id: 11, name: "Ống cổ", shape: .disc, rim: 0.1, eye: 0.85, glow: 0.5, size: 1.15, haze: 0.15, fall: 1.5, bend: 0.12, bulb: 0.75, core: 0.62, edging: 0.08, foam: 0.5, warm: 0.4, line: 0.12),
        Lens(id: 7, name: "Kem mịn", shape: .disc, rim: -0.6, eye: 0.45, glow: 0.35, size: 1.4, haze: 0.12, bulb: 0.5, core: 0.62, edging: 0),
        Lens(id: 8, name: "Mơ màng", shape: .disc, rim: 0.15, eye: 1.2, glow: 0.6, size: 1.55, haze: 0.6, fall: 1.9, bend: 0.15, bulb: 0.7, core: 0.5, edging: 0.14, foam: 0.4, warm: 0.2, line: 0.1),
        Lens(id: 1, name: "Bong bóng", shape: .disc, rim: 0.6, eye: 0.6, glow: 0.2, size: 1.35, bulb: 1, core: 0.5, edging: 0.26, foam: 0.8, warm: 0.2, line: 0.09),
        Lens(id: 2, name: "Xoáy", shape: .disc, rim: 0.6, eye: 2, glow: 0.3, size: 1.5, fall: 1.4, bend: 0.4, bulb: 0.85, core: 0.42, edging: 0.35, foam: 0.5, warm: 0.2, line: 0.07),
        Lens(id: 3, name: "Điện ảnh", shape: .disc, wide: 0.56, rim: 0.3, eye: 0, glow: 0.4, size: 1.3, bulb: 0.85, core: 0.5, edging: 0.3),
        Lens(id: 4, name: "Lục giác", shape: .hexagon, rim: 0.4, eye: 0, glow: 0.3, size: 1.15, bulb: 0.85, core: 0.45, edging: 0.35),
        Lens(id: 5, name: "Trái tim", shape: .heart, eye: 0, glow: 0.4, size: 1.25, bulb: 1, core: 0.7, edging: 0.2),
        Lens(id: 6, name: "Ngôi sao", shape: .star, eye: 0, glow: 0.4, size: 1.4, bulb: 1, core: 0.75, edging: 0.2),
        Lens(id: 9, name: "Dải nét", shape: .disc, eye: 0.2, glow: 0.4, size: 1.1, fall: 0.3, kind: .band, bulb: 0.7, core: 0.5, edging: 0.2),
        Lens(id: 10, name: "Lia máy", shape: .streak, eye: 0, glow: 0.5, size: 2.2, fall: 0.6, kind: .pan, bulb: 0)
    ]
    static func at(_ i: Int) -> Lens { all.first { $0.id == i } ?? all[0] }

    /// Khoảng cách từ tâm ra viền đốm theo góc `t`, trục y hướng xuống.
    private func edge(_ t: Float) -> Float {
        switch shape {
        case .disc, .streak: return 1
        case .hexagon:
            let s = Float.pi / 3, a = (t + 2 * .pi).truncatingRemainder(dividingBy: s) - s / 2
            return cos(s / 2) / cos(a)
        case .star:
            let s = 2 * Float.pi / 5, b = s / 2, up = (t + .pi / 2 + 4 * .pi).truncatingRemainder(dividingBy: s), a = min(up, s - up), i: Float = 0.5
            return i * sin(b) / (sin(a) + i * sin(b - a))
        case .heart:
            let c = cos(t), s = -sin(t); var r: Float = 1      // (x² + y² − 1)³ = x²y³
            for _ in 0..<24 { r = sqrt(max(0.05, 1 + cbrt(pow(r, 5) * c * c * s * s * s))) }
            return r * 0.78
        }
    }
    func point(_ t: Float) -> SIMD2<Float> { SIMD2(cos(t) * wide, sin(t) * (shape == .streak ? 0.2 : 1)) * edge(t) }
    /// Khoảng cách giữa hai điểm lấy mẫu cạnh nhau, so với bán kính vòng mờ.
    func gap(_ n: Int) -> Float { shape == .streak ? 2 / Float(n) : 1.77 / Float(n).squareRoot() }
    /// Đường viền để vẽ hình minh họa.
    var outline: [CGPoint] { (0..<90).map { let p = point(Float($0) / 90 * 2 * .pi); return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) } }

    /// Các điểm lấy mẫu rải đều trong hình đốm: xy là vị trí, z là trọng số.
    /// Ảnh của một ngọn đèn là hình các điểm này lật ngược lại, nên đảo dấu từ đầu.
    func samples() -> [SIMD4<Float>] {
        if shape == .streak {     // vệt ngang, hai đầu nhạt dần
            return (0..<120).map { (i: Int) -> SIMD4<Float> in let x: Float = (Float(i) + 0.5) / 60 - 1; return SIMD4<Float>(x, 0, 1 - 0.7 * x * x, 0) }
        }
        let n = shape == .disc && eye < 1 ? 140 : 200
        return (0..<n).map { (i: Int) -> SIMD4<Float> in
            let f = Float(i) + 0.5, t = (f * 2.39996).truncatingRemainder(dividingBy: 2 * .pi), r = sqrt(f / Float(n)), e = edge(t), p = point(t) * r
            let ring: Float = max(0, min(1, (r - 0.72) / 0.2)), k: Float = e * e * (rim < 0 ? 1 + rim * r * r : 1 + rim * ring)
            return SIMD4<Float>(-p.x, -p.y, k, warm * ring)
        }
    }
}

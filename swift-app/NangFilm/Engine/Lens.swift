import CoreGraphics
import Foundation
import simd

/// Các ống kính của mục Xóa phông: mỗi ống cho đốm sáng một hình khác nhau.
struct Lens: Identifiable {
    enum Shape { case disc, hexagon, star, heart }
    let id: Int, name: String, shape: Shape
    var wide: Float = 1          // bề ngang so với bề cao: ống điện ảnh cho đốm bầu dục đứng
    var rim: Float = 0           // viền đốm sáng hơn lòng đốm
    var eye: Float = 0.55        // ra gần góc đốm dẹt dần như mắt mèo, số lớn thì phông xoáy quanh tâm
    var glow: Float = 1          // độ chói của đèn
    var size: Float = 1
    var bulb: Float = 0          // vẽ riêng từng ngọn đèn theo hình của ống, 0 = chỉ mờ quang học

    static let all: [Lens] = [
        Lens(id: 0, name: "Tròn mềm", shape: .disc),
        Lens(id: 1, name: "Bong bóng", shape: .disc, rim: 1.6, eye: 0.3, glow: 1.2, size: 1.12, bulb: 0.55),
        Lens(id: 2, name: "Xoáy", shape: .disc, rim: 0.3, eye: 1.05, glow: 1.2, size: 1.15),
        Lens(id: 3, name: "Điện ảnh", shape: .disc, wide: 0.56, rim: 0.3, eye: 0.2, glow: 1.2, size: 1.3, bulb: 0.7),
        Lens(id: 4, name: "Lục giác", shape: .hexagon, rim: 0.4, eye: 0, glow: 1, size: 1.15, bulb: 0.8),
        Lens(id: 5, name: "Trái tim", shape: .heart, eye: 0, glow: 0.8, size: 1.25, bulb: 1),
        Lens(id: 6, name: "Ngôi sao", shape: .star, eye: 0, glow: 0.8, size: 1.4, bulb: 1)
    ]
    static func at(_ i: Int) -> Lens { all.indices.contains(i) ? all[i] : all[0] }

    /// Khoảng cách từ tâm ra viền đốm theo góc `t`, trục y hướng xuống.
    private func edge(_ t: Float) -> Float {
        switch shape {
        case .disc: return 1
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
    func point(_ t: Float) -> SIMD2<Float> { SIMD2(cos(t) * wide, sin(t)) * edge(t) }
    /// Đường viền để vẽ hình minh họa.
    var outline: [CGPoint] { (0..<90).map { let p = point(Float($0) / 90 * 2 * .pi); return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) } }

    /// Các điểm lấy mẫu rải đều trong hình đốm: xy là vị trí, z là trọng số.
    /// Ảnh của một ngọn đèn là hình các điểm này lật ngược lại, nên đảo dấu từ đầu.
    func samples() -> [SIMD4<Float>] {
        let n = shape == .disc ? 110 : 200
        return (0..<n).map { (i: Int) -> SIMD4<Float> in
            let f = Float(i) + 0.5, t = (f * 2.39996).truncatingRemainder(dividingBy: 2 * .pi), r = sqrt(f / Float(n)), e = edge(t), p = point(t) * r
            let ring: Float = max(0, min(1, (r - 0.72) / 0.2)), k: Float = e * e * (1 + rim * ring)
            return SIMD4<Float>(-p.x, -p.y, k, 0)
        }
    }
}

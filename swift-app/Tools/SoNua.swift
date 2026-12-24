// Số thực 16 bit cho máy Mac Intel: Swift không cho dùng Float16 ở đó. Chỉ dùng khi dịch công cụ dựng ảnh thử, không nằm trong app.
#if arch(x86_64)
struct Float16: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, Equatable {
    var bits: UInt16
    init(_ f: Float) {
        let b = f.bitPattern, sign = UInt16((b >> 16) & 0x8000), a = b & 0x7fff_ffff
        if a > 0x7f80_0000 { bits = sign | 0x7e00; return }
        if a >= 0x4780_0000 { bits = sign | 0x7c00; return }
        if a < 0x3880_0000 { bits = sign | UInt16((Float(bitPattern: a) * 16_777_216).rounded(.toNearestOrEven)); return }
        let r = a &- 0x3800_0000 &+ 0xfff &+ ((a >> 13) & 1); bits = sign | UInt16(truncatingIfNeeded: r >> 13)
    }
    init(_ d: Double) { self.init(Float(d)) }
    init(floatLiteral v: Float) { self.init(v) }
    init(integerLiteral v: Int) { self.init(Float(v)) }
    var f: Float {
        let s = UInt32(bits & 0x8000) << 16, e = UInt32(bits >> 10) & 31, m = UInt32(bits & 0x3ff)
        if e == 0 { let v = Float(m) / 16_777_216; return s == 0 ? v : -v }
        return Float(bitPattern: s | (e == 31 ? 0x7f80_0000 : (e + 112) << 23) | (m << 13))
    }
    static func *= (a: inout Float16, b: Float16) { a = Float16(a.f * b.f) }
}
extension Float { init(_ v: Float16) { self = v.f } }
extension Double { init(_ v: Float16) { self = Double(v.f) } }
#endif

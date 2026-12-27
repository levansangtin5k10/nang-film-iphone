import SwiftUI

/// Mục Xóa phông: chọn ống kính theo hình đốm sáng, xoay thước để mở khẩu.
struct LensPanel: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let _ = m.rev, sel = m.now.bl
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(m.tools) { t in Button { m.pick(t); Haptic.tick() } label: { Chip(t: t.name, on: t == m.tool) }.buttonStyle(.plain) }
                Spacer(minLength: 0)
                if m.now.bx >= 0 || !m.now.bs.isEmpty { Button { m.focusAuto() } label: { Chip(t: "Tự chọn", on: false, icon: "viewfinder") }.buttonStyle(.plain) }
                else { Text(tr(hint)).font(.system(size: 12, weight: .medium)).opacity(0.85).lineLimit(2).multilineTextAlignment(.trailing).minimumScaleFactor(0.85) }
            }.padding(.horizontal, 14).frame(height: 34)
            Dial()
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Lens.all) { l in Button { m.use(lens: l.id) } label: { LensCell(lens: l, on: l.id == sel && m.now.bo > 0.005) }.buttonStyle(.plain).id(l.id) }
                    }.padding(.horizontal, 14)
                }.onChange(of: sel) { _, v in withAnimation(.snappy) { sv.scrollTo(v, anchor: .center) } }.onAppear { sv.scrollTo(sel, anchor: .center) }
            }.frame(height: 70)
        }
    }
    private var hint: String { m.subject.map { $0.hasSubject ? "Chạm vào ảnh để đổi chỗ nét" : "Chạm vào chỗ muốn giữ nét" } ?? "Đang đo xa gần…" }
}

/// Hình ống kính: vành tối, bên trong là đèn đêm mang đúng hình đốm của ống đó.
struct LensCell: View {
    let lens: Lens, on: Bool
    private static let lights: [(x: CGFloat, y: CGFloat, r: CGFloat, hue: Double)] = [(-0.38, -0.3, 0.3, 0.11), (0.34, -0.36, 0.24, 0.02), (0.02, 0.08, 0.34, 0.09), (-0.44, 0.4, 0.22, 0.55), (0.46, 0.34, 0.28, 0.13)]
    var body: some View {
        VStack(spacing: 2) {
            Canvas { c, size in
                let R = size.width / 2, mid = CGPoint(x: R, y: R)
                func ring(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2)) }
                c.fill(ring(R), with: .linearGradient(Gradient(colors: [Color(white: 0.34), Color(white: 0.1)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                c.stroke(ring(R * 0.88), with: .color(.black.opacity(0.7)), lineWidth: 1.5)
                let glass = R * 0.76
                c.fill(ring(glass), with: .radialGradient(Gradient(colors: [Color(red: 0.2, green: 0.13, blue: 0.1), Color(red: 0.04, green: 0.04, blue: 0.07)]), center: mid, startRadius: 0, endRadius: glass))
                c.drawLayer { g in
                    g.clip(to: ring(glass)); g.blendMode = .screen
                    for l in Self.lights {
                        let o = CGPoint(x: mid.x + l.x * glass, y: mid.y + l.y * glass); var p = Path(), pts = lens.outline
                        if lens.eye > 0.9 {      // ống xoáy: đốm dẹt, xoay quanh tâm
                            let a = atan2(l.y, l.x), ca = cos(a), sa = sin(a)
                            pts = pts.map { (q: CGPoint) -> CGPoint in let u: CGFloat = (q.x * ca + q.y * sa) * 0.5, v: CGFloat = q.y * ca - q.x * sa; return CGPoint(x: u * ca - v * sa, y: u * sa + v * ca) }
                        }
                        let k0 = l.r * glass; p.addLines(pts.map { CGPoint(x: o.x + $0.x * k0, y: o.y + $0.y * k0) }); p.closeSubpath()
                        let k = Color(hue: l.hue, saturation: 0.62, brightness: 1)
                        g.fill(p, with: .color(k.opacity(lens.rim > 1 ? 0.35 : 0.72))); if lens.rim > 0 { g.stroke(p, with: .color(k.opacity(0.9)), lineWidth: lens.rim > 1 ? 1.6 : 0.8) }
                    }
                }
                if lens.kind == .band {      // dải nét ở giữa, trên dưới mờ
                    for y in [-0.3, 0.3] as [CGFloat] { var p = Path(); p.move(to: CGPoint(x: mid.x - glass * 0.92, y: mid.y + y * glass)); p.addLine(to: CGPoint(x: mid.x + glass * 0.92, y: mid.y + y * glass)); c.stroke(p, with: .color(.white.opacity(0.85)), lineWidth: 1.4) }
                }
                var shine = Path(); shine.addArc(center: mid, radius: glass * 0.86, startAngle: .degrees(205), endAngle: .degrees(275), clockwise: false)
                c.stroke(shine, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }.frame(width: 45, height: 45).padding(2.5).overlay { Circle().strokeBorder(on ? Theme.sun : .clear, lineWidth: 2.5) }.overlay(alignment: .bottom) { if ProTag.shows(Store.proLenses.contains(lens.id)) { ProTag().offset(y: 3) } }
            Text(tr(lens.name)).font(.system(size: 11.5, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(on ? Theme.sun : Theme.ink.opacity(0.85))
        }.frame(width: 70).contentShape(Rectangle()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Thước xoay: kéo thước dưới vạch vàng, khựng nhẹ theo từng nấc. Chạm đúp về mặc định.
struct Dial: View {
    @Environment(Editor.self) private var m
    @State private var v0: Float?
    @State private var notch = 0
    @State private var lastTap = Date.distantPast
    private let step: CGFloat = 9, count = 50
    /// Khẩu độ tương ứng để người quen máy ảnh dễ hình dung: f/16 xuống f/1.2.
    static func aperture(_ v: Float) -> String { v < 0.005 ? tr("Tắt") : String(format: "f/%.1f", 16 * pow(1.2 / 16, Double(v))) }
    var body: some View {
        if let t = m.tool {
            let v = m.live, text = t.id == "bo" ? Self.aperture(v) : Editor.text(v, t.lo)
            VStack(spacing: 2) {
                Text(text).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.sun)
                Canvas { c, s in
                    let mid: CGFloat = s.width / 2, at: CGFloat = CGFloat(v) * CGFloat(count)
                    for i in 0...count {
                        let x: CGFloat = mid + (CGFloat(i) - at) * step; if x < 0 || x > s.width { continue }
                        let big = i % 5 == 0, h: CGFloat = big ? 17 : 11, off: CGFloat = (x - mid) / mid, fade: CGFloat = 1 - off * off, ink: CGFloat = (big ? 0.75 : 0.38) * fade
                        c.fill(Path(roundedRect: CGRect(x: x - 0.75, y: (s.height - h) / 2, width: 1.5, height: h), cornerRadius: 0.75), with: .color(Theme.ink.opacity(ink)))
                    }
                    c.fill(Path(roundedRect: CGRect(x: mid - 1.25, y: (s.height - 27) / 2, width: 2.5, height: 27), cornerRadius: 1.25), with: .color(Theme.sun))
                }.frame(height: 26)
            }.frame(height: 43).frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                if v0 == nil { v0 = m.p[keyPath: t.key]; notch = Int((v0! * Float(count)).rounded()) }
                if abs(d.translation.width) < 2 && m.live == v0 { return }
                m.drag(v0! - Float(d.translation.width / (step * CGFloat(count))))
                let n = Int((m.live * Float(count)).rounded()); if n != notch { notch = n; Haptic.tick() }
            }.onEnded { d in
                let tap = abs(d.translation.width) < 4; v0 = nil
                if tap && Date().timeIntervalSince(lastTap) < 0.35 { m.resetTool(); lastTap = .distantPast } else { if tap { lastTap = Date() }; m.commit() }
            })
            .accessibilityElement().accessibilityLabel(tr(t.name)).accessibilityValue(text)
            .accessibilityAdjustableAction { d in m.drag(m.p[keyPath: t.key] + (d == .increment ? 0.05 : -0.05)); m.commit() }
        }
    }
}

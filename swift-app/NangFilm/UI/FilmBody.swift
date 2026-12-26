import AudioToolbox
import AVFoundation
import CoreHaptics
import SwiftUI

// Mặt máy của kiểu chụp "Máy phim": tự vẽ theo tinh thần máy gương lật cơ, không theo mẫu máy của hãng nào.

enum Chrome {
    static let ink = Color(white: 0.115), red = Color(red: 0.77, green: 0.25, blue: 0.06), glow = Color(red: 1, green: 0.81, blue: 0.61)
    static let steel = LinearGradient(stops: [.init(color: Color(white: 0.86), location: 0), .init(color: Color(white: 0.68), location: 0.45), .init(color: Color(white: 0.5), location: 1)], startPoint: .top, endPoint: .bottom)
    static let shine = LinearGradient(colors: [Color(white: 0.98), Color(white: 0.64)], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Viền sáng ở mép trên, tối ở mép dưới: nhìn ra phím nổi lên khỏi thân máy.
    static let bevel = LinearGradient(stops: [.init(color: .white.opacity(0.75), location: 0), .init(color: .white.opacity(0.06), location: 0.5), .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom)
    static func digits(_ s: CGFloat) -> Font { .system(size: s, weight: .semibold).width(.condensed) }
}

/// Vỏ da sần. Vẽ một lần rồi lặp lại, không tốn máy lúc đang ngắm.
struct Leather: View {
    private static let tile: Image = {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 14, height: 14))
        return Image(uiImage: r.image { c in
            UIColor(white: 0.108, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 14, height: 14))
            for (x, y) in [(1.0, 1.5), (8.0, 0.5), (4.5, 5.0), (11.5, 5.5), (0.5, 9.0), (7.5, 9.5), (4.0, 12.0), (11.0, 12.0)] {
                UIColor(white: 0.045, alpha: 1).setFill(); c.cgContext.fillEllipse(in: CGRect(x: x + 0.5, y: y + 0.6, width: 2, height: 2))
                UIColor(white: 0.19, alpha: 1).setFill(); c.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
            }
        })
    }()
    var body: some View { Self.tile.resizable(resizingMode: .tile) }
}

/// Thẻ ghi loại film đang lắp, như mẩu vỏ hộp film cài sau lưng máy.
struct FilmCard: View {
    let name: String, colors: [Color]
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) { ForEach(colors.indices, id: \.self) { colors[$0] } }.frame(width: 18)
            Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Chrome.ink).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.trailing, 6).frame(width: 106, height: 30).background(Color(red: 0.957, green: 0.925, blue: 0.863)).clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(2.5).background(Chrome.steel, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Mặt phím vuông nhỏ, nổi nhẹ.
struct KeyCap: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Chrome.bevel, lineWidth: 1) }
            .frame(width: 34, height: 32).background { RoundedRectangle(cornerRadius: 8).fill(.black).offset(y: 1.5) }.shadow(color: .black.opacity(0.7), radius: 2.5, y: 2.5)
    }
}
/// Phím nhỏ trên thân máy: ấn thì lún xuống.
struct KeyPress: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.background { KeyCap() }.offset(y: c.isPressed ? 1.5 : 0).brightness(c.isPressed ? -0.06 : 0).animation(.easeOut(duration: 0.06), value: c.isPressed)
    }
}

/// Vòng khía nằm ngang: kéo để vặn từng nấc, chạm bên nào thì nhích về bên đó.
struct Knurl: View {
    let name: String, marks: [String], at: Int
    let turn: (Int) -> Void
    @State private var i0: Int?
    @State private var slip: CGFloat = 0
    private static let step: CGFloat = 44
    var body: some View {
        GeometryReader { g in
            let x = g.size.width / 2 - (CGFloat(at) + 0.5) * Self.step + slip
            ZStack(alignment: .topLeading) {
                Chrome.steel
                HStack(spacing: 0) { ForEach(marks.indices, id: \.self) { i in Text(marks[i]).font(Chrome.digits(14)).foregroundStyle(Chrome.ink.opacity(i == at ? 1 : 0.62)).frame(width: Self.step, height: 20) } }.fixedSize().offset(x: x)
                Canvas { c, z in
                    let gap = Self.step / 8; var k = (x + Self.step / 2).truncatingRemainder(dividingBy: Self.step) - Self.step, n = 0      // vạch dài nằm đúng dưới mỗi số
                    while k < z.width { let tall = n % 8 == 0; c.fill(Path(CGRect(x: k - 0.6, y: z.height - (tall ? 15 : 10), width: 1.2, height: tall ? 15 : 10)), with: .color(Chrome.ink.opacity(tall ? 0.85 : 0.6))); k += gap; n += 1 }
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.8), .init(color: .black.opacity(0.6), location: 1)], startPoint: .leading, endPoint: .trailing)
                Color.white.opacity(0.85).frame(height: 1.5)
                Color.black.opacity(0.42).frame(height: 3.5).frame(maxHeight: .infinity, alignment: .bottom)
                Rectangle().fill(Chrome.red).frame(width: 2.5, height: 19).offset(x: g.size.width / 2 - 1.25, y: 19)
            }.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                if i0 == nil { i0 = at }
                let want = min(marks.count - 1, max(0, i0! - Int((d.translation.width / Self.step).rounded())))
                if want != at { Clack.tick(); turn(want) }
                slip = max(-16, min(16, d.translation.width + CGFloat(want - i0!) * Self.step))
            }.onEnded { d in
                if abs(d.translation.width) < 5 { let k = Int(((d.location.x - g.size.width / 2) / Self.step).rounded()), want = min(marks.count - 1, max(0, at + k)); if want != at { Clack.tick(); turn(want) } }
                i0 = nil; withAnimation(.snappy(duration: 0.16)) { slip = 0 }
            })
        }.frame(height: 38).clipShape(RoundedRectangle(cornerRadius: 8)).shadow(color: .black.opacity(0.8), radius: 3.5, y: 4)
            .accessibilityElement().accessibilityLabel(tr(name)).accessibilityValue(marks.indices.contains(at) ? marks[at] : "")
            .accessibilityAdjustableAction { d in let w = at + (d == .increment ? 1 : -1); if marks.indices.contains(w) { turn(w) } }
    }
}

/// Núm tốc độ: xoay quanh tâm. Lúc đang xoay chỉ kêu từng nấc, nhấc tay mới đổi máy ảnh.
struct SpeedDial: View {
    static let marks = ["A", "1000", "500", "250", "125", "60", "30", "3s", "8s", "20s"]
    let at: Int, told: (Int) -> Void, turn: (Int) -> Bool      // turn trả về false: không nhận số này, núm quay về chỗ cũ
    @State private var angle: Double?            // góc mặt số lúc tay đang giữ
    @State private var hand = 0.0
    @State private var began = 0.0
    private let side: CGFloat = 108, bit = 36.0
    private func index(_ a: Double) -> Int { let n = Self.marks.count; return ((Int((-a / bit).rounded()) % n) + n) % n }
    /// Góc nghỉ gần góc đang có nhất, để mặt số không quay ngược cả vòng.
    @State private var rest = 0.0
    var body: some View {
        let a = angle ?? rest
        ZStack {
            Circle().fill(Color(white: 0.04)).overlay { Circle().strokeBorder(Color(white: 0.23), lineWidth: 1) }.offset(y: 4.5).shadow(color: .black.opacity(0.8), radius: 4, y: 4)      // thành núm
            Circle().fill(Color(white: 0.05)).overlay { Circle().strokeBorder(Chrome.shine, lineWidth: 2) }
            Canvas { c, z in
                let m = CGPoint(x: z.width / 2, y: z.height / 2), R = z.width / 2
                for i in 0..<90 { let t = Double(i) * .pi / 45; var p = Path(); p.move(to: CGPoint(x: m.x + cos(t) * (R - 7), y: m.y + sin(t) * (R - 7))); p.addLine(to: CGPoint(x: m.x + cos(t) * (R - 2.5), y: m.y + sin(t) * (R - 2.5))); c.stroke(p, with: .color(Color(white: 0.32)), lineWidth: 1.6) }
            }.rotationEffect(.degrees(a))
            Circle().fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)).overlay { Circle().strokeBorder(Chrome.bevel, lineWidth: 1) }.padding(6)
            ForEach(Self.marks.indices, id: \.self) { i in Text(Self.marks[i]).font(Chrome.digits([15, 15, 15, 13.5, 11.5][min(4, Self.marks[i].count)])).foregroundStyle(i > 6 ? Theme.sun : Theme.ink).fixedSize().offset(y: -38).rotationEffect(.degrees(Double(i) * bit + a)) }
            Circle().fill(.black.opacity(0.7)).frame(width: 44, height: 44).offset(y: 3)
            Circle().fill(AngularGradient(colors: [Color(white: 0.92), Color(white: 0.5), Color(white: 0.88), Color(white: 0.45), Color(white: 0.92)], center: .center)).overlay { Circle().stroke(.black, lineWidth: 1) }.frame(width: 42, height: 42)
        }.frame(width: side, height: side).contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { d in
            let t = atan2(d.location.y - side / 2, d.location.x - side / 2) * 180 / .pi
            if angle == nil { angle = rest; began = rest; hand = atan2(d.startLocation.y - side / 2, d.startLocation.x - side / 2) * 180 / .pi }
            var s = t - hand; if s > 180 { s -= 360 }; if s < -180 { s += 360 }; hand = t
            let was = index(angle!); angle! += s; let now = index(angle!); if now != was { Clack.tick(); told(now) }
        }.onEnded { d in
            var z = angle ?? rest; if abs(z - began) < 4, hypot(d.translation.width, d.translation.height) < 6 { z = began + (d.location.x < side / 2 ? bit : -bit); Clack.tick(); told(index(z)) }      // chỉ chạm: nhích một nấc
            let i = index(z); angle = z; withAnimation(.snappy(duration: 0.18)) { rest = (z / bit).rounded() * bit; angle = nil }; if !turn(i) { withAnimation(.snappy) { rest = -Double(at) * bit } }
        })
        .onAppear { rest = -Double(at) * bit }
        .onChange(of: at) { _, v in if angle == nil, index(rest) != v { withAnimation(.snappy) { rest = -Double(v) * bit } } }
        .accessibilityElement().accessibilityLabel("Tốc độ").accessibilityValue(Self.marks[at])
        .accessibilityAdjustableAction { d in let w = at + (d == .increment ? 1 : -1); if Self.marks.indices.contains(w) { _ = turn(w) } }
    }
}

/// Cần lên phim, trục là ô đếm số tấm còn lại. Buông tay thì cần tự về.
/// Vuốt cong theo cần hay kéo thẳng sang phải, xuống dưới đều được. Gạt dở thì bánh cóc giữ phần đã gạt, gạt tiếp là xong. Chạm một cái thì cần tự gạt.
struct WindLever: View {
    let left: Int, slack: Bool, swing: Int, nudge: Int      // slack: phim đã lên, cần chỉ lỏng. swing tăng: cần tự gạt một vòng. nudge tăng: cần nhích ra nhắc phải lên phim
    let done: () -> Void
    @State private var turn = 0.0
    @State private var hand: Double?
    @State private var kept = 0.0                // phần các lượt gạt dở trước đã lên
    @State private var moved = false
    @State private var click = 0
    @State private var gone = false              // lượt gạt này đã lên phim xong, tay chưa buông
    static let hub = CGPoint(x: 112, y: 60), size = CGSize(width: 176, height: 180), home = 157.0, full = 122.0, enough = 100.0, reach = 100.0, scale: CGFloat = 0.8
    private struct Arm: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                let R: CGFloat = 40; p.addArc(center: .zero, radius: R, startAngle: .degrees(41), endAngle: .degrees(319), clockwise: false)
                p.addQuadCurve(to: CGPoint(x: 54, y: -11), control: CGPoint(x: 40, y: -13)); p.addLine(to: CGPoint(x: 80, y: -10)); p.addLine(to: CGPoint(x: 80, y: 10)); p.addLine(to: CGPoint(x: 54, y: 11)); p.addQuadCurve(to: CGPoint(x: R * cos(41 * .pi / 180), y: R * sin(41 * .pi / 180)), control: CGPoint(x: 40, y: 13)); p.closeSubpath()
            }.applying(CGAffineTransform(translationX: WindLever.hub.x, y: WindLever.hub.y))
        }
    }
    private func at(_ p: CGPoint) -> Double { atan2(p.y - Self.hub.y, p.x - Self.hub.x) * 180 / .pi }
    var body: some View {
        let a = Self.home - turn, mid = UnitPoint(x: Self.hub.x / Self.size.width, y: Self.hub.y / Self.size.height)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Arm().fill(Color(white: 0.36)); RoundedRectangle(cornerRadius: 11).fill(Color(white: 0.02)).frame(width: 44, height: 30).offset(x: Self.hub.x + 70, y: Self.hub.y - 15)
            }.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading).rotationEffect(.degrees(a), anchor: mid).offset(y: 4).shadow(color: .black.opacity(0.75), radius: 4, y: 4)      // thành cần
            ZStack(alignment: .topLeading) {
                Arm().fill(Chrome.shine); Arm().stroke(.white.opacity(0.55), lineWidth: 1)
                RoundedRectangle(cornerRadius: 11).fill(Color(white: 0.17)).strokeBorder(Color(white: 0.42), lineWidth: 1).frame(width: 44, height: 30).overlay { HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(slack ? Color(white: 0.4) : Theme.sun).frame(width: 2, height: 15) } } }.offset(x: Self.hub.x + 70, y: Self.hub.y - 15)
            }.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading).rotationEffect(.degrees(a), anchor: mid)
            VStack(spacing: 0) { Text("\(left)").font(Chrome.digits(27)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText(countsDown: true)).animation(.snappy, value: left) }
                .frame(width: 54, height: 54).background(Color(white: 0.05), in: Circle()).overlay { Circle().strokeBorder(Color(white: 0.9), lineWidth: 2.5) }.offset(x: Self.hub.x - 27, y: Self.hub.y - 27).allowsHitTesting(false)
        }.frame(width: Self.size.width, height: Self.size.height)
        .contentShape(Path(CGRect(x: -24, y: 0, width: Self.size.width + 24, height: Self.size.height)))
        .gesture(DragGesture(minimumDistance: 0).onChanged { d in
            if hand == nil { hand = at(d.startLocation); gone = false; moved = false }
            let x = d.translation.width, y = d.translation.height; if hypot(x, y) > 10 { moved = true }; if gone || !moved { return }
            var s = hand! - at(d.location); if s < -180 { s += 360 }; if s > 180 { s -= 360 }
            if slack { turn = min(9, max(0, s * 0.2)); return }      // phim đã lên rồi thì cần chỉ lỏng một chút
            // lấy số lớn hơn giữa góc quay quanh trục và quãng kéo thẳng, để ngón tay đi lệch đường cong vẫn gạt được. Kéo ngược lên hay sang trái thì không tính.
            let pull = x + y > 0 ? max(x, y, (x + y) * 0.7) / Self.reach * Self.full : 0
            turn = min(Self.full, max(0, min(s, 150), pull)); let sum = kept + turn, k = min(Clack.cogs, Int(sum / Self.enough * Double(Clack.cogs))); if k > click { Clack.cog(k - 1); click = k }
            if sum >= Self.enough { gone = true; kept = 0; click = 0; Clack.locked(); withAnimation(.easeOut(duration: 0.07)) { turn = Self.full }; done() }
        }.onEnded { _ in
            hand = nil
            if gone { Clack.back(); withAnimation(.easeIn(duration: 0.1)) { turn = 0 }; return }      // lên phim xong thì cần bật về, đập chốt đúng lúc có tiếng
            if !moved { if slack { hint() } else { sweep(); done() }; return }
            if !slack { kept += turn }; withAnimation(.spring(duration: 0.28, bounce: 0.12)) { turn = 0 }
        })
        .onChange(of: swing) { _, _ in sweep() }
        .onChange(of: nudge) { _, _ in hint() }
        .accessibilityElement().accessibilityLabel("Lên phim").accessibilityValue(tr("Còn %ld tấm", left)).accessibilityAddTraits(.isButton).accessibilityAction { if !slack { sweep(); done() } }
    }
    /// Cần tự gạt một vòng, dài bằng đúng tiếng gạt thật.
    private func sweep() {
        kept = 0; click = 0; Clack.wind()
        withAnimation(.easeInOut(duration: 0.28)) { turn = Self.full } completion: { withAnimation(.easeIn(duration: 0.1).delay(0.14)) { turn = 0 } }
    }
    private func hint() { withAnimation(.easeOut(duration: 0.09)) { turn = slack ? 6 : 20 } completion: { withAnimation(.spring(duration: 0.3, bounce: 0.35)) { turn = 0 } } }
}

/// Nút chụp mạ crôm có vành khía. Đang phơi sáng thì vành là vòng tiến độ.
/// Ăn ngay lúc ngón tay ấn xuống như nút cơ, nhấc tay thì nút nảy lên.
struct ReleaseButton: View {
    let exposed: Double?, press: () -> Void
    @GestureState private var down = false
    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.43)).offset(y: 4).shadow(color: .black.opacity(0.8), radius: 4, y: 4)      // thành nút
            Circle().fill(Color(white: 0.93))
            Canvas { c, z in
                let m = z.width / 2
                for i in 0..<60 { let t = Double(i) * .pi / 30; var p = Path(); p.move(to: CGPoint(x: m + cos(t) * (m - 7), y: m + sin(t) * (m - 7))); p.addLine(to: CGPoint(x: m + cos(t) * m, y: m + sin(t) * m)); c.stroke(p, with: .color(Color(white: 0.47)), lineWidth: 1.8) }
            }
            Circle().fill(Chrome.shine).padding(7)
            if let exposed { Circle().trim(from: 0, to: exposed).stroke(Theme.sun, lineWidth: 7).rotationEffect(.degrees(-90)).padding(3.5) }
        }.frame(width: 86, height: 86).contentShape(Circle())
        .overlay { Circle().fill(RadialGradient(colors: [Color(white: 1), Color(white: 0.83), Color(white: 0.56)], center: .init(x: 0.6, y: 0.68), startRadius: 0, endRadius: 40)).overlay { Circle().strokeBorder(Chrome.bevel, lineWidth: 1.2) }.frame(width: 56, height: 56).shadow(color: .black.opacity(down ? 0.15 : 0.45), radius: down ? 1 : 3, y: down ? 0 : 2).scaleEffect(down ? 0.93 : 1).animation(.easeOut(duration: 0.06), value: down).allowsHitTesting(false) }
        .gesture(DragGesture(minimumDistance: 0).updating($down) { _, s, _ in s = true })
        .onChange(of: down) { _, d in if d { press() } else { Clack.letGo() } }
        .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityAction { press() }
    }
}

/// Dòng báo dưới ô ngắm: tốc độ, kim đo sáng, số tấm còn lại.
struct Readout: View {
    let speed: String, needle: Double, left: Int
    var body: some View {
        HStack(spacing: 2) {
            Text(speed).frame(maxWidth: .infinity, alignment: .leading)
            Canvas { c, z in
                let m = z.width / 2, y = z.height - 6, s: CGFloat = 21, k = GraphicsContext.Shading.color(Chrome.glow)
                for i in [-2, -1, 1, 2] { c.fill(Path(CGRect(x: m + CGFloat(i) * s - 0.75, y: y - 5, width: 1.5, height: 5)), with: k) }
                c.stroke(Path { p in p.move(to: CGPoint(x: m - 9, y: y)); p.addLine(to: CGPoint(x: m - 9, y: y - 7)); p.addLine(to: CGPoint(x: m + 9, y: y - 7)); p.addLine(to: CGPoint(x: m + 9, y: y)) }, with: k, lineWidth: 1.5)
                c.draw(Text("−").font(.system(size: 14, weight: .semibold)).foregroundStyle(Chrome.glow), at: CGPoint(x: m - 58, y: y - 3)); c.draw(Text("+").font(.system(size: 14, weight: .semibold)).foregroundStyle(Chrome.glow), at: CGPoint(x: m + 58, y: y - 3))
            }.frame(width: 130, height: 26)
            .overlay { Rectangle().fill(Theme.sun).frame(width: 2.5, height: 18).offset(x: min(2.3, max(-2.3, needle)) * 21, y: -3).animation(.spring(duration: 0.35, bounce: 0.3), value: needle) }
            Text("\(left)").frame(maxWidth: .infinity, alignment: .trailing)
        }.font(Chrome.digits(17)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Chrome.glow).padding(.horizontal, 6).frame(height: 28)
    }
}

/// Ô bắt nét ở giữa và các vạch khung ở mép ô ngắm. Hai nửa hình lệch nhau trong ô do khung ngắm tự vẽ theo ống kính thật.
struct FocusScreen: View {
    let sharp: Bool
    static let hole = CGSize(width: 84, height: 56)
    var body: some View {
        ZStack {
            Canvas { c, z in
                let a: CGFloat = 12, L: CGFloat = min(30, z.width * 0.09), r = CGRect(origin: .zero, size: z).insetBy(dx: a, dy: a)
                var p = Path()
                for (x, y, i, j) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] { p.move(to: CGPoint(x: x + i * L, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + j * L)) }
                for x in [r.minX, r.maxX] { p.move(to: CGPoint(x: x, y: r.midY - L)); p.addLine(to: CGPoint(x: x, y: r.midY + L)) }
                c.addFilter(.shadow(color: .black.opacity(0.45), radius: 1.5)); c.stroke(p, with: .color(.white.opacity(0.85)), lineWidth: 2.5)
            }
            RoundedRectangle(cornerRadius: 5).stroke(.black.opacity(0.35), lineWidth: 2.5).frame(width: Self.hole.width, height: Self.hole.height)
            RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(sharp ? 0.8 : 0.45), lineWidth: 1.2).frame(width: Self.hole.width, height: Self.hole.height).animation(.easeOut(duration: 0.3), value: sharp)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Màn trập vải chạy ngang ô ngắm.
struct Curtain: View {
    let run: Int
    @State private var x: CGFloat = -1.05
    var body: some View {
        GeometryReader { g in Color(white: 0.04).offset(x: x * g.size.width) }.clipped().allowsHitTesting(false)
            .onChange(of: run) { _, _ in
                x = -1.05; withAnimation(.linear(duration: 0.06)) { x = 0 } completion: { withAnimation(.linear(duration: 0.07).delay(0.07)) { x = 1.05 } }
            }
    }
}

/// Tiếng và rung của máy cơ. Tiếng cắt từ bản thu một máy ảnh cơ thật (Tools/tieng_may.py), rung đặt đúng các nhịp gõ trong bản thu.
/// Kêu cả khi iPhone đang để im lặng, vì đây là tiếng người dùng tự chọn: muốn im thì tắt "Tiếng máy" trong máy ảnh. Không ngắt nhạc đang phát.
@MainActor enum Clack {
    private static var engine = AVAudioEngine(), nodes = (0..<5).map { _ in AVAudioPlayerNode() }
    private static var watching = false, deaf = false, rings: [String: SystemSoundID] = [:]      // deaf: bộ phát không chạy thật, chuyển sang tiếng hệ thống
    private static var next = 0, wired = false, turn = 0, haptic: CHHapticEngine?, beats: [String: CHHapticPatternPlayer] = [:]
    static var on = true                          // tắt tiếng thì vẫn rung
    static let cogs = 12                          // số nấc bánh cóc trong một lần gạt cần
    /// Vị trí từng tiếng trong tieng_may.wav, Tools/tieng_may.py in ra.
    private static let cuts: [String: (Int, Int)] = [
        "tick0": (0, 2690), "tick1": (2690, 2690), "tick2": (5380, 2690), "tick3": (8070, 2690), "tick4": (10760, 2690), "cog0": (13450, 1111), "cog1": (14561, 1111), "cog2": (15672, 1111),
        "cog3": (16783, 1111), "cog4": (17894, 1111), "cog5": (19005, 1112), "cog6": (20117, 1112), "cog7": (21229, 1112), "cog8": (22341, 1112), "cog9": (23453, 1111), "cog10": (24564, 1111),
        "cog11": (25675, 1111), "lock": (26786, 2779), "stroke": (29565, 27122), "back": (56687, 8379), "fire": (65066, 14288), "open": (79354, 6130), "shut": (85484, 6703)
    ]
    private static let tape: AVAudioPCMBuffer? = {
        guard let u = Bundle.main.url(forResource: "tieng_may", withExtension: "wav"), let f = try? AVAudioFile(forReading: u), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { return nil }
        return b
    }()
    /// Tiếng để sẵn hai kênh trái phải như nhau, để bộ trộn khỏi tự hạ mức khi chia một kênh ra hai loa.
    private static let wide = tape.flatMap { AVAudioFormat(standardFormatWithSampleRate: $0.format.sampleRate, channels: 2) }
    private static let sounds: [String: AVAudioPCMBuffer] = {
        guard let tape, let wide, let s = tape.floatChannelData?[0] else { return [:] }
        // tiếng bánh cóc trong bản thu nhỏ hơn hẳn các phím khác: nâng cho đều
        return Dictionary(uniqueKeysWithValues: cuts.compactMap { name, cut -> (String, AVAudioPCMBuffer)? in
            let (at, n) = cut, up: Float = name.hasPrefix("cog") ? 1.5 : 1
            guard at + n <= Int(tape.frameLength), let b = AVAudioPCMBuffer(pcmFormat: wide, frameCapacity: AVAudioFrameCount(n)), let o = b.floatChannelData else { return nil }
            b.frameLength = AVAudioFrameCount(n); for c in 0..<2 { for i in 0..<n { o[c][i] = s[at + i] * up } }; return (name, b)
        })
    }()
    /// Âm lượng iPhone đang nhỏ. Ở kiểu Máy phim nút âm lượng là nút chụp, nên người dùng khó tự nhận ra.
    static var faint: Bool { on && AVAudioSession.sharedInstance().outputVolume < 0.45 }
    #if DEBUG
    /// Đo mức tiếng thật sự ra khỏi bộ trộn, không cần loa.
    static func gauge() {
        let e = AVAudioEngine(), n = AVAudioPlayerNode(); guard let wide, let f = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2), (try? e.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 4096)) != nil else { return }
        e.attach(n); e.connect(n, to: e.mainMixerNode, format: wide); guard (try? e.start()) != nil, let out = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 4096) else { return }
        n.play()
        for k in ["fire", "back", "tick0"] {
            guard let b = sounds[k] else { continue }; n.scheduleBuffer(b); var top: Float = 0, sum: Float = 0
            for _ in 0..<8 { guard (try? e.renderOffline(4096, to: out)) == .success, let d = out.floatChannelData else { break }; for i in 0..<Int(out.frameLength) { top = max(top, abs(d[0][i])); sum += d[0][i] * d[0][i] } }
            print("NF_TIENG", k, "dinh", top, "nang luong", 10 * log10(sum / 48000))
        }
    }
    #endif
    private static let strokeKnocks: [(Double, Float, Float)] = {
        var k: [(Double, Float, Float)] = []; for i in 0..<9 { k.append((0.02 + Double(i) * 0.029, 0.7, 0.7)) }
        k.append((0.43, 0.7, 0.7)); k.append((0.47, 0.8, 0.6)); k.append((0.529, 1, 0.45)); k.append((0.56, 0.9, 0.45)); return k      // cần trả về đập vào chốt
    }()
    /// Mỗi nhịp gõ: lúc nào (giây), mạnh bao nhiêu, đanh bao nhiêu.
    private static let knocks: [String: [(Double, Float, Float)]] = [
        "tick": [(0, 0.9, 0.8)], "cog": [(0, 0.75, 0.7)], "lock": [(0, 1, 0.5)], "back": [(0.02, 0.7, 0.6), (0.06, 0.8, 0.6), (0.104, 1, 0.45), (0.135, 0.9, 0.45)],
        "stroke": strokeKnocks,
        "fire": [(0.005, 0.9, 0.7), (0.047, 1, 0.45), (0.105, 1, 0.35), (0.2, 1, 0.4), (0.24, 0.8, 0.4)],      // chốt nhả, gương lật lên cùng màn trập, gương sập xuống
        "soft": [(0.005, 0.7, 0.8), (0.069, 0.6, 0.4)],      // tốc độ chậm: rung nhẹ để khỏi nhòe ảnh, phơi xong mới rung mạnh ("drop")
        "drop": [(0, 1, 0.4), (0.05, 1, 0.35), (0.11, 0.8, 0.4)],
        "shut": [(0.02, 1, 0.4), (0.07, 1, 0.4)], "dead": [(0, 0.8, 0.3)], "up": [(0, 0.5, 0.6)]]
    static func start() {
        alive = true; let a = AVAudioSession.sharedInstance(); try? a.setCategory(.playback, options: .mixWithOthers); try? a.setPreferredIOBufferDuration(0.005); try? a.setActive(true)
        if haptic == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics, let h = try? CHHapticEngine() {
            h.playsHapticsOnly = true; h.isAutoShutdownEnabled = true; h.resetHandler = { Task { @MainActor in haptic = nil; beats = [:]; if alive { start() } } }; haptic = h
            beats = knocks.compactMapValues { k in
                var e = k.map { CHHapticEvent(eventType: .hapticTransient, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: $0.1), CHHapticEventParameter(parameterID: .hapticSharpness, value: $0.2)], relativeTime: $0.0) }
                // một nhịp gõ đơn đã hết cỡ thì không mạnh hơn được nữa. Muốn tay cảm thấy mạnh hơn thì phải kéo dài: mỗi cú đập nối thêm một nhịp rung hết cỡ.
                for h in k where h.1 >= 0.9 { e.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: 1), CHHapticEventParameter(parameterID: .hapticSharpness, value: h.2)], relativeTime: h.0, duration: k.count == 1 ? 0.02 : 0.05)) }
                return (try? CHHapticPattern(events: e, parameters: [])).flatMap { try? h.makePlayer(with: $0) }
            }
        }
        try? haptic?.start()
        watch(); guard let wide else { return }
        if !wired { wire(wide) }; if engine.isRunning { return }
        if (try? engine.start()) == nil { wire(wide); try? engine.start() }      // bộ phát hỏng thì dựng cái mới
        guard engine.isRunning else { deaf = true; return }
        nodes.forEach { $0.play() }
        // báo đang chạy chưa chắc có tiếng ra loa: xem đồng hồ của đường ra có nhích không
        let e = engine
        Task { try? await Task.sleep(for: .milliseconds(200)); let t = e.outputNode.lastRenderTime?.sampleTime; try? await Task.sleep(for: .milliseconds(300)); if e === engine, e.isRunning { deaf = t == nil || t == e.outputNode.lastRenderTime?.sampleTime } }
    }
    private static func wire(_ f: AVAudioFormat) {
        if wired { engine.stop(); engine = AVAudioEngine(); nodes = nodes.map { _ in AVAudioPlayerNode() } }
        wired = true; for n in nodes { engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: f) }
    }
    /// Đổi loa, tai nghe, cuộc gọi hay hệ thống dựng lại phần tiếng đều làm bộ phát dừng: dựng lại ngay, khỏi đợi lần bấm sau.
    private static func watch() {
        guard !watching else { return }; watching = true; let c = NotificationCenter.default
        c.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { _ in Task { @MainActor in if alive { start() } } }
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
            let over = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue
            if over { Task { @MainActor in if alive { start() } } }
        }
        c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in Task { @MainActor in haptic = nil; beats = [:]; if let wide { wire(wide) }; if alive { start() } } }
    }
    private static var alive = false              // đang ở kiểu Máy phim
    static func stop() { alive = false; if engine.isRunning { nodes.forEach { $0.stop() }; engine.stop() }; haptic?.stop() }
    /// Nói rõ tiếng đang ra đâu, để biết vì sao không nghe thấy.
    static func report() -> String {
        shutter(); let a = AVAudioSession.sharedInstance(), v = Int((a.outputVolume * 100).rounded()), o = a.currentRoute.outputs.first?.portName ?? "?"
        return tr(!engine.isRunning || deaf ? "Bộ phát tiếng lỗi, đang dùng tiếng hệ thống. Âm lượng %ld%%, ra %@" : "Đang phát tiếng máy. Âm lượng %ld%%, ra %@", v, o)
    }
    private static func play(_ s: String) {
        guard on else { return }; if !engine.isRunning { start() }      // cuộc gọi hay tai nghe có thể đã dừng tiếng
        if !engine.isRunning || deaf || AVAudioSession.sharedInstance().outputVolume < 0.1 { ring(s); return }
        guard let b = sounds[s] else { return }
        let n = nodes[next]; next = (next + 1) % nodes.count; if !n.isPlaying { n.play() }
        n.scheduleBuffer(b, at: nil, options: .interrupts)
    }
    /// Phát bằng tiếng hệ thống: to nhỏ theo âm lượng chuông, giống tiếng chụp của iPhone.
    private static func ring(_ s: String) {
        if rings[s] == nil, let b = sounds[s] {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("may-\(s).wav"); try? FileManager.default.removeItem(at: u)
            let k: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: b.format.sampleRate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false]
            do { let f = try AVAudioFile(forWriting: u, settings: k, commonFormat: .pcmFormatFloat32, interleaved: false); try f.write(from: b) } catch { return }
            var id: SystemSoundID = 0; if AudioServicesCreateSystemSoundID(u as CFURL, &id) == noErr { rings[s] = id }
        }
        if let id = rings[s] { AudioServicesPlaySystemSound(id) }
    }
    private static func knock(_ s: String, or plain: () -> Void = {}) {
        guard let haptic, let b = beats[s] else { plain(); return }
        do { try haptic.start(); try b.start(atTime: CHHapticTimeImmediate) } catch { plain() }
    }
    static func tick() { turn = (turn + 1) % 5; play("tick\(turn)"); knock("tick") { Haptic.tick() } }
    static func cog(_ i: Int) { play("cog\(min(cogs - 1, max(0, i)))"); knock("cog") { Haptic.tick() } }
    static func locked() { play("lock"); knock("lock") { Haptic.done() } }
    static func back() { play("back"); knock("back") }
    static func wind() { play("stroke"); knock("stroke") { Haptic.tap() } }
    static func shutter(sound: Bool = true, soft: Bool = false) { if sound { play("fire") }; knock(soft ? "soft" : "fire") { Haptic.done() } }
    /// Phơi sáng: gương lật lên lúc bắt đầu, sập xuống lúc xong.
    static func open() { play("open"); knock("soft") { Haptic.tap() } }
    static func shut() { play("shut"); knock("shut") { Haptic.done() } }
    /// Phơi xong ở tốc độ chậm: gương sập xuống.
    static func drop() { knock("drop") { Haptic.done() } }
    static func dead() { play("tick0"); knock("dead") { Haptic.tick() } }      // chưa lên phim: nút cứng, kêu một tiếng cạch
    static func letGo() { knock("up") }
}

extension Camera {
    /// Màu vỏ cuộn film, lấy từ bộ màu của từng máy.
    var tones: [Color] {
        let all = k.compactMap { h -> Color? in
            var t = String(h.dropFirst()); if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
            guard let v = Int(t, radix: 16) else { return nil }; return Color(red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
        }
        return all.isEmpty ? [Theme.sun] : all
    }
}

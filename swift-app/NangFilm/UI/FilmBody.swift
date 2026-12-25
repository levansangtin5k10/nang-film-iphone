import AVFoundation
import CoreHaptics
import SwiftUI

// Mặt máy của kiểu chụp "Máy phim": tự vẽ theo tinh thần máy gương lật cơ, không theo mẫu máy của hãng nào.

enum Chrome {
    static let ink = Color(white: 0.115), red = Color(red: 0.77, green: 0.25, blue: 0.06), glow = Color(red: 1, green: 0.81, blue: 0.61)
    static let plate = LinearGradient(stops: [.init(color: Color(white: 0.95), location: 0), .init(color: Color(white: 0.825), location: 0.1), .init(color: Color(white: 0.74), location: 1)], startPoint: .top, endPoint: .bottom)
    static let shine = LinearGradient(colors: [Color(white: 0.98), Color(white: 0.64)], startPoint: .topLeading, endPoint: .bottomTrailing)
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

/// Chóp lăng kính ở giữa mặt trên.
struct Prism: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let k = r.width * 0.15
            p.move(to: CGPoint(x: r.minX + k, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 16)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - 16)); p.closeSubpath()
        }
    }
}

/// Thẻ ghi loại film đang lắp, như mẩu vỏ hộp film cài sau lưng máy.
struct FilmCard: View {
    let name: String, colors: [Color]
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) { ForEach(colors.indices, id: \.self) { colors[$0] } }.frame(width: 24)
            Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Chrome.ink).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.trailing, 6).frame(width: 128, height: 40).background(Color(red: 0.957, green: 0.925, blue: 0.863)).clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(3).background(Color(white: 0.66), in: RoundedRectangle(cornerRadius: 5))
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
                Color(white: 0.82)
                HStack(spacing: 0) { ForEach(marks.indices, id: \.self) { i in Text(marks[i]).font(Chrome.digits(15)).foregroundStyle(Chrome.ink.opacity(i == at ? 1 : 0.5)).frame(width: Self.step, height: 25) } }.fixedSize().offset(x: x)
                Canvas { c, z in
                    var k = x.truncatingRemainder(dividingBy: 7) - 7
                    while k < z.width { for (o, w, v) in [(0.0, 2.2, 0.28), (2.2, 2.0, 0.62), (4.2, 1.0, 0.95), (5.2, 1.8, 0.5)] { c.fill(Path(CGRect(x: k + o, y: 0, width: w, height: z.height)), with: .color(Color(white: v))) }; k += 7 }
                }.padding(.top, 25)
                LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .clear, location: 0.28), .init(color: .clear, location: 0.72), .init(color: .black.opacity(0.85), location: 1)], startPoint: .leading, endPoint: .trailing)
                Path { p in let m = g.size.width / 2; p.move(to: CGPoint(x: m - 5, y: 27)); p.addLine(to: CGPoint(x: m + 5, y: 27)); p.addLine(to: CGPoint(x: m, y: 21)); p.closeSubpath() }.fill(Chrome.red)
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
        }.frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 9)).shadow(color: .black.opacity(0.6), radius: 3, y: 2)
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
            Circle().fill(Color(white: 0.07)).shadow(color: .black.opacity(0.5), radius: 5, y: 4)
            Canvas { c, z in
                let m = CGPoint(x: z.width / 2, y: z.height / 2), R = z.width / 2
                for i in 0..<90 { let t = Double(i) * .pi / 45; var p = Path(); p.move(to: CGPoint(x: m.x + cos(t) * (R - 6), y: m.y + sin(t) * (R - 6))); p.addLine(to: CGPoint(x: m.x + cos(t) * R, y: m.y + sin(t) * R)); c.stroke(p, with: .color(Color(white: 0.32)), lineWidth: 1.6) }
            }.rotationEffect(.degrees(a))
            Circle().fill(Color(white: 0.14)).padding(6)
            ForEach(Self.marks.indices, id: \.self) { i in Text(Self.marks[i]).font(Chrome.digits([13.5, 13.5, 13.5, 12, 10.5][min(4, Self.marks[i].count)])).foregroundStyle(i > 6 ? Theme.sun : Theme.ink).fixedSize().offset(y: -38).rotationEffect(.degrees(Double(i) * bit + a)) }
            Circle().fill(RadialGradient(colors: [Color(white: 0.27), Color(white: 0.18)], center: .init(x: 0.4, y: 0.35), startRadius: 0, endRadius: 24)).overlay { Circle().stroke(.black, lineWidth: 1) }.frame(width: 42, height: 42)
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

/// Cần lên phim, trục là ô đếm số tấm còn lại. Gạt hết hành trình mới lên phim, buông tay thì cần tự về.
struct WindLever: View {
    let left: Int, wound: Bool, free: Bool, swing: Int      // free: cho gạt được. swing tăng: cần tự gạt một vòng
    let done: () -> Void
    @State private var turn = 0.0
    @State private var hand: Double?
    @State private var click = 0
    @State private var gone = false              // lượt gạt này đã lên phim xong, tay chưa buông
    static let hub = CGPoint(x: 112, y: 60), size = CGSize(width: 176, height: 180), home = 157.0, full = 122.0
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
                Arm().fill(Chrome.shine); Arm().stroke(Color(white: 0.42), lineWidth: 0.8)
                RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.085)).frame(width: 36, height: 23).overlay { HStack(spacing: 5) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color(white: 0.33)).frame(width: 1.5, height: 12) } } }.offset(x: Self.hub.x + 74, y: Self.hub.y - 11.5)
            }.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading).rotationEffect(.degrees(a), anchor: mid).shadow(color: .black.opacity(0.4), radius: 4, y: 4)
            VStack(spacing: 0) { Text("\(left)").font(Chrome.digits(27)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText(countsDown: true)).animation(.snappy, value: left) }
                .frame(width: 54, height: 54).background(Color(white: 0.05), in: Circle()).overlay { Circle().strokeBorder(Color(white: 0.9), lineWidth: 2.5) }.offset(x: Self.hub.x - 27, y: Self.hub.y - 27).allowsHitTesting(false)
        }.frame(width: Self.size.width, height: Self.size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2).onChanged { d in
            if hand == nil { hand = at(d.startLocation); click = 0; gone = false }; if gone { return }
            var s = hand! - at(d.location); if s < -180 { s += 360 }; if s > 180 { s -= 360 }
            if wound || !free { turn = min(9, max(0, s * 0.2)); return }      // phim đã lên rồi thì cần chỉ lỏng một chút
            turn = min(Self.full, max(0, s)); let k = Int(turn / (Self.full - 5) * Double(Clack.cogs)); if k > click { Clack.cog(k - 1); click = k }
            if turn >= Self.full - 5 { gone = true; Clack.locked(); done() }
        }.onEnded { _ in hand = nil; if gone { Clack.back(); withAnimation(.easeIn(duration: 0.1)) { turn = 0 } } else { withAnimation(.spring(duration: 0.28, bounce: 0.12)) { turn = 0 } } })      // lên phim xong thì cần bật về, đập chốt đúng lúc có tiếng
        .onChange(of: swing) { _, _ in
            withAnimation(.easeInOut(duration: 0.28)) { turn = Self.full } completion: { withAnimation(.easeIn(duration: 0.1).delay(0.14)) { turn = 0 } }      // bằng đúng tiếng gạt thật
            Clack.wind()
        }
        .accessibilityElement().accessibilityLabel("Lên phim").accessibilityValue(tr("Còn %ld tấm", left)).accessibilityAddTraits(.isButton).accessibilityAction { if !wound && free { Clack.wind(); done() } }
    }
}

/// Nút chụp mạ crôm có vành khía. Đang phơi sáng thì vành là vòng tiến độ.
/// Ăn ngay lúc ngón tay ấn xuống như nút cơ, nhấc tay thì nút nảy lên.
struct ReleaseButton: View {
    let exposed: Double?, press: () -> Void
    @GestureState private var down = false
    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.93)).shadow(color: .black.opacity(0.45), radius: 5, y: 4)
            Canvas { c, z in
                let m = z.width / 2
                for i in 0..<60 { let t = Double(i) * .pi / 30; var p = Path(); p.move(to: CGPoint(x: m + cos(t) * (m - 7), y: m + sin(t) * (m - 7))); p.addLine(to: CGPoint(x: m + cos(t) * m, y: m + sin(t) * m)); c.stroke(p, with: .color(Color(white: 0.47)), lineWidth: 1.8) }
            }
            Circle().fill(Chrome.shine).padding(7)
            if let exposed { Circle().trim(from: 0, to: exposed).stroke(Theme.sun, lineWidth: 7).rotationEffect(.degrees(-90)).padding(3.5) }
        }.frame(width: 86, height: 86).contentShape(Circle())
        .overlay { Circle().fill(RadialGradient(colors: [Color(white: 1), Color(white: 0.83), Color(white: 0.56)], center: .init(x: 0.6, y: 0.68), startRadius: 0, endRadius: 40)).frame(width: 56, height: 56).shadow(color: .black.opacity(down ? 0.15 : 0.45), radius: down ? 1 : 3, y: down ? 0 : 2).scaleEffect(down ? 0.93 : 1).animation(.easeOut(duration: 0.06), value: down).allowsHitTesting(false) }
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
        }.font(Chrome.digits(17)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Chrome.glow).padding(.horizontal, 4).frame(height: 32)
    }
}

/// Vòng bắt nét ở giữa ô ngắm. Hai nửa hình lệch nhau do khung ngắm tự vẽ theo ống kính thật, ở đây chỉ có vành.
struct FocusScreen: View {
    let sharp: Bool
    static let hole: CGFloat = 72
    var body: some View {
        ZStack {
            Canvas { c, z in
                let R = z.width / 2; c.clip(to: Path { p in p.addEllipse(in: CGRect(origin: .zero, size: z)); p.addEllipse(in: CGRect(x: R - Self.hole / 2, y: R - Self.hole / 2, width: Self.hole, height: Self.hole)) }, style: FillStyle(eoFill: true))
                var p = Path(); for i in stride(from: -z.width, through: z.width, by: 4) { p.move(to: CGPoint(x: i, y: 0)); p.addLine(to: CGPoint(x: i + z.width, y: z.height)); p.move(to: CGPoint(x: i + z.width, y: 0)); p.addLine(to: CGPoint(x: i, y: z.height)) }
                c.stroke(p, with: .color(.white.opacity(0.16)), lineWidth: 0.7)
            }.opacity(sharp ? 0.25 : 1).animation(.easeOut(duration: 0.3), value: sharp)
            Circle().stroke(.white.opacity(0.28), lineWidth: 0.7); Circle().stroke(.black.opacity(0.5), lineWidth: 0.7).frame(width: Self.hole, height: Self.hole); Rectangle().fill(.black.opacity(0.35)).frame(width: Self.hole, height: 0.7)
        }.frame(width: 112, height: 112).allowsHitTesting(false).accessibilityHidden(true)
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
/// Theo nút gạt im lặng của iPhone và không ngắt nhạc đang phát.
@MainActor enum Clack {
    private static let engine = AVAudioEngine(), nodes = (0..<5).map { _ in AVAudioPlayerNode() }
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
    private static let sounds: [String: AVAudioPCMBuffer] = {
        guard let tape, let s = tape.floatChannelData?[0] else { return [:] }
        return cuts.compactMapValues { at, n in
            guard at + n <= Int(tape.frameLength), let b = AVAudioPCMBuffer(pcmFormat: tape.format, frameCapacity: AVAudioFrameCount(n)), let o = b.floatChannelData?[0] else { return nil }
            b.frameLength = AVAudioFrameCount(n); o.update(from: s + at, count: n); return b
        }
    }()
    private static let strokeKnocks: [(Double, Float, Float)] = {
        var k: [(Double, Float, Float)] = []; for i in 0..<9 { k.append((0.02 + Double(i) * 0.029, 0.45, 0.8)) }
        k.append((0.43, 0.45, 0.7)); k.append((0.47, 0.55, 0.7)); k.append((0.529, 1, 0.5)); k.append((0.546, 0.8, 0.5)); return k      // cần trả về đập vào chốt
    }()
    /// Mỗi nhịp gõ: lúc nào (giây), mạnh bao nhiêu, đanh bao nhiêu.
    private static let knocks: [String: [(Double, Float, Float)]] = [
        "tick": [(0, 0.72, 0.9)], "cog": [(0, 0.5, 0.8)], "lock": [(0, 0.9, 0.55)], "back": [(0.02, 0.45, 0.7), (0.06, 0.55, 0.7), (0.104, 1, 0.5), (0.121, 0.8, 0.5)],
        "stroke": strokeKnocks,
        "fire": [(0.005, 0.7, 0.85), (0.047, 0.9, 0.5), (0.069, 1, 0.3), (0.102, 0.8, 0.4), (0.2, 0.75, 0.45), (0.227, 0.55, 0.5)],      // chốt nhả, gương lật lên cùng màn trập, gương sập xuống
        "soft": [(0.005, 0.45, 0.9), (0.069, 0.45, 0.4)],      // tốc độ chậm: rung nhẹ để khỏi nhòe ảnh, phơi xong mới rung mạnh ("drop")
        "drop": [(0, 1, 0.3), (0.03, 0.7, 0.45)],
        "shut": [(0.02, 1, 0.3), (0.055, 0.8, 0.45)], "dead": [(0, 0.6, 0.2)], "up": [(0, 0.35, 0.6)]]
    static func start() {
        let a = AVAudioSession.sharedInstance(); try? a.setCategory(.ambient, options: .mixWithOthers); try? a.setPreferredIOBufferDuration(0.005); try? a.setActive(true)
        if haptic == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics, let h = try? CHHapticEngine() {
            h.playsHapticsOnly = true; h.isAutoShutdownEnabled = true; h.resetHandler = { Task { @MainActor in haptic = nil; beats = [:]; if engine.isRunning { start() } } }; haptic = h
            beats = knocks.compactMapValues { k in
                var e = k.map { CHHapticEvent(eventType: .hapticTransient, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: $0.1), CHHapticEventParameter(parameterID: .hapticSharpness, value: $0.2)], relativeTime: $0.0) }
                // cú đập mạnh có thêm một nhịp rung ngắn đi kèm, tay cảm được sức nặng của gương
                for h in k where h.1 >= 0.9 { e.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: h.1 * 0.85), CHHapticEventParameter(parameterID: .hapticSharpness, value: h.2 * 0.7)], relativeTime: h.0, duration: 0.035)) }
                return (try? CHHapticPattern(events: e, parameters: [])).flatMap { try? h.makePlayer(with: $0) }
            }
        }
        try? haptic?.start()
        guard let tape else { return }
        if !wired { wired = true; for n in nodes { engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: tape.format) } }
        guard !engine.isRunning, (try? engine.start()) != nil else { return }; nodes.forEach { $0.play() }
    }
    static func stop() { if engine.isRunning { nodes.forEach { $0.stop() }; engine.stop() }; haptic?.stop() }
    private static func play(_ names: String...) {
        guard on, wired else { return }; if !engine.isRunning { start() }; guard engine.isRunning else { return }      // cuộc gọi hay tai nghe có thể đã dừng tiếng
        let n = nodes[next]; next = (next + 1) % nodes.count; if !n.isPlaying { n.play() }
        for (i, s) in names.enumerated() { if let b = sounds[s] { n.scheduleBuffer(b, at: nil, options: i == 0 ? .interrupts : []) } }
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
    static func dead() { knock("dead") { Haptic.tick() } }      // chưa lên phim: nút cứng, không kêu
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

import SwiftUI

struct Dock: View {
    @Environment(Editor.self) private var m
    var body: some View {
        VStack(spacing: 0) {
            if m.shelf.tabs.count > 1 { PartStrip() }
            Group {
                switch m.tab {
                case .cam, .film: LookPanel()
                case .crop: CropPanel()
                case .frame: FramePanel()
                case .color: ColorPanel()
                case .blur: LensPanel()
                default: ToolPanel()
                }
            }.frame(maxHeight: .infinity, alignment: .center).disabled(!m.hasPhoto || m.busy != nil)
            TabStrip()
        }
    }
}

struct TabStrip: View {
    @Environment(Editor.self) private var m
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Shelf.allCases) { t in
                let on = t == m.shelf
                Button { m.open(shelf: t) } label: {
                    VStack(spacing: 4) { Image(systemName: t.icon).font(.system(size: 18, weight: on ? .semibold : .regular)).frame(height: 22); Text(tr(t.rawValue)).font(.system(size: 11, weight: on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 3) }
                        .foregroundStyle(on ? Theme.sun : Theme.ink.opacity(0.62)).frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tr(t.rawValue)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(.horizontal, 6).frame(height: 56)
    }
}

/// Hàng chữ chọn phần trong một mục lớn, ví dụ Chỉnh màu có Ánh sáng, Màu, Hiệu ứng, Điểm sáng.
struct PartStrip: View {
    @Environment(Editor.self) private var m
    var body: some View {
        HStack(spacing: 0) {
            ForEach(m.shelf.tabs) { t in
                let on = t == m.tab
                Button { m.go(t) } label: {
                    Text(tr(t.rawValue)).font(.system(size: 14, weight: on ? .semibold : .regular)).foregroundStyle(Theme.ink.opacity(on ? 1 : 0.6)).frame(maxWidth: .infinity, minHeight: 34)
                        .overlay(alignment: .bottom) { Capsule().fill(on ? Theme.sun : .clear).frame(width: 22, height: 2.5).offset(y: -2) }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(.horizontal, 10).frame(height: 34)
    }
}

/// Dải ảnh thu nhỏ của chính tấm ảnh đang chỉnh, kèm một hàng công cụ và thanh trượt.
struct LookPanel: View {
    @Environment(Editor.self) private var m
    @State private var naming = false
    @State private var name = ""
    @State private var fine = false      // đang mở phần tinh chỉnh: hàng nút thay chỗ dải ô màu, nên ảnh không phải nhỏ lại
    var body: some View {
        let film = m.tab == .film, sel = film ? m.look : Catalog.cam(m.cam)?.s.look == m.look ? m.cam : "", ids = m.strip
        VStack(spacing: 8) {
            if fine { ToolChips().frame(height: 88) } else {
                ScrollViewReader { sv in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 9) {
                            if !film && m.hasStyle && !m.isSample { Button { m.reuseStyle() } label: { StyleCell(name: "Như trước", icon: "doc.on.doc", label: "Như ảnh trước") }.buttonStyle(.plain) }
                            if !film && !m.isSample {
                                Button { name = ""; naming = true } label: { StyleCell(name: "Giữ kiểu", icon: "plus", label: "Giữ kiểu màu đang dùng") }.buttonStyle(.plain)
                                ForEach(m.styles) { s in
                                    Button { m.wear(s) } label: { LookCell(name: s.name, image: m.thumbs["s" + s.id], wait: m.plain, on: m.wears(s), hint: false, pinned: false) }.buttonStyle(.plain)
                                        .contextMenu { Button(role: .destructive) { withAnimation(.snappy) { m.removeStyle(s) } } label: { Label("Xóa kiểu này", systemImage: "trash") } }
                                }
                            }
                            ForEach(ids, id: \.self) { id in
                                Button { m.choose(id) } label: { LookCell(name: m.name(id), image: m.thumbs[(film ? "l" : "c") + id], wait: m.plain, on: id == sel, hint: film ? m.suits.contains(id) : id == m.suggested, pinned: m.pinned(id), pro: film ? Catalog.look(id).p != 0 : Catalog.cam(id)?.p ?? 0 != 0) }.buttonStyle(.plain).id(id)
                                    .contextMenu { Button { withAnimation(.snappy) { m.pin(id) } } label: { Label(tr(m.pinned(id) ? "Bỏ ghim" : "Ghim lên đầu"), systemImage: m.pinned(id) ? "pin.slash" : "pin") } }
                            }
                        }.padding(.horizontal, 14)
                    }.frame(height: 88)
                    .onChange(of: sel) { _, v in withAnimation(.snappy(duration: 0.3)) { sv.scrollTo(v, anchor: .center) } }
                    .onAppear { sv.scrollTo(sel, anchor: .center) }
                    .id(film ? m.occasion.rawValue : "may")
                }
            }
            HStack(spacing: 0) {
                if film && !fine { OccasionMenu() }
                ToolSlider()
                Button { Haptic.tick(); if fine { close() } else { withAnimation(.snappy(duration: 0.2)) { fine = true } } } label: {
                    Image(systemName: fine ? "checkmark" : "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(fine ? Theme.bg : Theme.ink).frame(width: 38, height: 34).background(fine ? Theme.sun : Theme.up.opacity(0.6), in: Capsule()).frame(width: 46, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.trailing, 10).accessibilityLabel(tr(fine ? "Xong tinh chỉnh" : "Tinh chỉnh"))
            }
        }.onChange(of: m.tab) { _, _ in fine = false }
        .alert("Giữ kiểu màu đang dùng", isPresented: $naming) {
            TextField("Tên kiểu", text: $name)
            Button("Giữ") { withAnimation(.snappy) { m.addStyle(name) } }
            Button("Thôi", role: .cancel) {}
        } message: { Text("Lần sau chạm một cái là ảnh khác có đúng màu, hạt, khung và độ xóa phông này.") }
    }
    /// Đóng lại thì thanh trượt trở về độ đậm film.
    private func close() { withAnimation(.snappy(duration: 0.2)) { fine = false }; m.toolID[m.tab] = nil; m.syncLive() }
}

/// Nút chọn dịp chụp, nằm cạnh thanh độ đậm film.
struct OccasionMenu: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let on = m.occasion != .all
        Menu {
            Picker("Dịp chụp", selection: Bindable(m).occasion) { ForEach(Occasion.allCases) { o in Label(tr(o.rawValue), systemImage: o.icon).tag(o) } }
        } label: {
            HStack(spacing: 5) { Image(systemName: m.occasion.icon).font(.system(size: 14, weight: .semibold)); Text(on ? tr(m.occasion.rawValue) : tr("Dịp chụp")).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                .foregroundStyle(on ? Theme.sun : Theme.ink).padding(.horizontal, 11).frame(height: 34).frame(maxWidth: 132).background(Theme.up.opacity(0.6), in: Capsule()).fixedSize(horizontal: !on, vertical: false).frame(height: 44).contentShape(Rectangle())
        }.padding(.leading, 14).accessibilityLabel("Dịp chụp").accessibilityValue(tr(m.occasion.rawValue))
    }
}

/// Ô có hình vẽ ở đầu dải máy ảnh: lấy lại kiểu của ảnh vừa lưu, giữ kiểu đang dùng.
struct StyleCell: View {
    let name: String, icon: String, label: String
    var body: some View {
        VStack(spacing: 5) {
            ZStack { RoundedRectangle(cornerRadius: 13).fill(Theme.up.opacity(0.7)); Image(systemName: icon).font(.system(size: 20, weight: .medium)) }.frame(width: 64, height: 64)
            Text(tr(name)).font(.system(size: 11.5)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(Theme.ink.opacity(0.85))
        }.frame(width: 72).contentShape(Rectangle()).accessibilityElement(children: .ignore).accessibilityLabel(tr(label))
    }
}

/// Nhãn nhỏ trên thứ thuộc gói Pro. Đã mua rồi thì không hiện nữa.
struct ProTag: View {
    static func shows(_ pro: Bool) -> Bool { pro && !Store.shared.isPro }
    var body: some View {
        Text(verbatim: "PRO").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(Theme.bg).padding(.horizontal, 4.5).padding(.vertical, 1.5).background(Theme.sun, in: Capsule()).fixedSize().accessibilityHidden(true)
    }
}

struct LookCell: View {
    let name: String, image: UIImage?, wait: UIImage?, on: Bool, hint: Bool, pinned: Bool; var pro = false
    var body: some View {
        VStack(spacing: 5) {
            ZStack { RoundedRectangle(cornerRadius: 13).fill(Theme.up.opacity(0.6)); if let image { Image(uiImage: image).resizable().scaledToFill() } else if let wait { Image(uiImage: wait).resizable().scaledToFill().opacity(0.45) } }
                .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(on ? Theme.sun : .clear, lineWidth: 2.5) }
                .overlay(alignment: .topTrailing) { if hint { Circle().fill(Theme.sun).frame(width: 9, height: 9).padding(5) } }
                .overlay(alignment: .topLeading) { if pinned { Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink).padding(4).background(.black.opacity(0.45), in: Circle()).padding(3) } }
                .overlay(alignment: .bottomTrailing) { if ProTag.shows(pro) { ProTag().padding(5) } }
            Text(name).font(.system(size: 11.5, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true).foregroundStyle(on ? Theme.sun : Theme.ink.opacity(0.85))
        }.frame(width: 72)
        // VoiceOver đọc tên màu trước, chấm gợi ý, ghim, Pro nói sau ở phần giá trị
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityValue([hint ? tr("Hợp ảnh này") : nil, pinned ? tr("Đã ghim") : nil, ProTag.shows(pro) ? "Pro" : nil].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Chip: View {
    let t: String, on: Bool; var dot = false, icon: String?, pro = false
    var body: some View {
        HStack(spacing: 6) { if dot { Circle().fill(Theme.sun).frame(width: 5, height: 5) }; if let icon { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }; Text(tr(t)).lineLimit(1); if ProTag.shows(pro) { ProTag() } }
            .font(.system(size: 13.5, weight: on ? .semibold : .regular)).padding(.horizontal, 13).frame(height: 34)
            .background(on ? Theme.up : Theme.up.opacity(0.28), in: Capsule()).contentShape(Rectangle()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ToolChips: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let _ = m.rev, cur = m.tool
        ScrollViewReader { sv in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if m.tab == .light { Button { m.auto() } label: { Chip(t: "Cân sáng", on: false, icon: "wand.and.stars") }.buttonStyle(.plain) }
                    ForEach(m.tools.filter { $0.id != "pop" || m.hasPerson }) { t in
                        Button { m.pick(t); Haptic.tick() } label: { Chip(t: t.name, on: t == cur, dot: abs(m.now[keyPath: t.key]) > 0.005) }.buttonStyle(.plain).id(t.id)
                    }
                    if m.tab == .cam { Button { m.edit { $0.date.toggle() } } label: { Chip(t: "In ngày", on: m.now.date) }.buttonStyle(.plain) }
                }.padding(.horizontal, 14)
            }.onChange(of: cur?.id) { _, v in if let v { withAnimation(.snappy) { sv.scrollTo(v, anchor: .center) } } }
        }.frame(height: 36)
    }
}

/// Thanh trượt: chạm đâu kéo cũng được, đi theo quãng tay kéo chứ không nhảy tới chỗ chạm. Chạm đúp về mặc định.
struct ToolSlider: View {
    @Environment(Editor.self) private var m
    @State private var v0: Float?
    @State private var lastTap = Date.distantPast
    var body: some View {
        if let t = m.tool {
            let v = m.live
            HStack(spacing: 14) {
                GeometryReader { g in
                    let W = g.size.width - 24, x = CGFloat((v - t.lo) / (1 - t.lo)) * W, z = CGFloat(-t.lo / (1 - t.lo)) * W
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.ink.opacity(0.17)).frame(width: W, height: 4)
                        Capsule().fill(Theme.sun).frame(width: abs(x - z), height: 4).offset(x: min(x, z))
                        if t.lo < 0 { Capsule().fill(Theme.ink.opacity(0.5)).frame(width: 2, height: 11).offset(x: z - 1) }
                        Circle().fill(Theme.ink).frame(width: v0 == nil ? 22 : 27, height: v0 == nil ? 22 : 27).shadow(color: .black.opacity(0.4), radius: 3, y: 1).frame(width: 28).offset(x: x - 14).animation(.snappy(duration: 0.18), value: v0 == nil)
                    }.padding(.horizontal, 12).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                        if v0 == nil { v0 = m.p[keyPath: t.key] }; if abs(d.translation.width) < 2 && m.live == v0 { return }
                        m.drag(v0! + Float(d.translation.width / W) * (1 - t.lo)); if t.id == "ang" { m.tilting = true }
                        // ở dải máy ảnh và film không có hàng nút ghi tên, nên báo tên thanh đang kéo ngay trên ảnh
                        if m.tab == .cam || m.tab == .film { m.hud = tr(t.name) + "  " + Editor.text(m.live, t) }
                    }.onEnded { d in
                        let tap = abs(d.translation.width) < 4; v0 = nil; m.tilting = false; m.hud = nil
                        if tap && Date().timeIntervalSince(lastTap) < 0.35 { m.resetTool(); lastTap = .distantPast } else { if tap { lastTap = Date() }; m.commit() }
                    })
                }
                Text(Editor.text(v, t)).font(.system(size: 14, weight: .medium)).monospacedDigit().lineLimit(1).frame(width: t.id == "ang" ? 52 : 40, alignment: .trailing)
            }.padding(.horizontal, 18).frame(height: 42)
            .accessibilityElement().accessibilityLabel(tr(t.name)).accessibilityValue(Editor.text(v, t))
            .accessibilityAdjustableAction { d in m.drag(m.p[keyPath: t.key] + (d == .increment ? 0.05 : -0.05)); m.commit() }
        }
    }
}

struct ToolPanel: View {
    @Environment(Editor.self) private var m
    var body: some View {
        VStack(spacing: m.shelf == .tone ? 2 : 10) {
            Group { ToolChips(); ToolSlider() }.disabled(noSkin).opacity(noSkin ? 0.35 : 1)
            HStack {
                Text(tr(hint)).font(.system(size: 12.5, weight: .medium)).opacity(0.85).lineLimit(m.tab == .spot ? 2 : 1).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                if m.tab == .spot, m.now.rex != 0 || m.now.rwm != 0 || m.now.rsat != 0 {
                    Button { m.edit { $0.rinv.toggle() } } label: { Chip(t: "Bên ngoài", on: m.now.rinv) }.buttonStyle(.plain)
                    Button { m.edit { $0.rex = 0; $0.rwm = 0; $0.rsat = 0; $0.rinv = false } } label: { Chip(t: "Bỏ", on: false) }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 16).frame(height: 32)
        }
    }
    /// Ảnh không có người thì các thanh chỉnh da không làm gì, để mờ đi cho khỏi thử nhầm.
    private var noSkin: Bool { m.tab == .skin && !m.hasPerson && m.source?.scene.faces.isEmpty != false }
    private var hint: String {
        switch m.tab {
        case .spot: "Chạm vào ảnh để đặt vùng sáng, chụm để đổi cỡ."
        case .skin: m.hasPerson || m.source?.scene.faces.isEmpty == false ? "Chỉ tác động lên da, giữ mắt, môi và lỗ chân lông." : "Ảnh này không thấy người."
        default: "Vuốt ngang trên ảnh để chỉnh, vuốt dọc để đổi công cụ."
        }
    }
}

struct ColorPanel: View {
    @Environment(Editor.self) private var m
    private let hues: [(String, Double)] = [("Đỏ", 0), ("Cam", 30), ("Vàng", 60), ("Lục", 120), ("Ngọc", 170), ("Trời", 215), ("Lam", 250), ("Hồng", 310)]
    var body: some View {
        let _ = m.rev
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(hues.indices, id: \.self) { i in
                    Button { m.hue = i; m.syncLive(); Haptic.tick() } label: {
                        Circle().fill(Color(hue: hues[i].1 / 360, saturation: 0.72, brightness: 0.92)).frame(width: 25, height: 25).padding(3).overlay { Circle().strokeBorder(m.hue == i ? Theme.ink : .clear, lineWidth: 2) }
                            .overlay(alignment: .bottom) { if m.now.qk[i] != 0 || m.now.qs[i] != 0 || m.now.ql[i] != 0 { Circle().fill(Theme.sun).frame(width: 5, height: 5).offset(y: 5) } }.frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.plain).accessibilityLabel(tr(hues[i].0)).accessibilityAddTraits(m.hue == i ? .isSelected : [])
                }
            }.padding(.horizontal, 12).frame(height: 37)
            ToolChips(); ToolSlider().frame(height: 40)
        }
    }
}

struct CropPanel: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let _ = m.rev
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) {
                Button { m.edit { $0.turn = ($0.turn + 1) % 4; $0.cx = 0; $0.cy = 0; if $0.fr > 0 { $0.fr = 1 / $0.fr } } } label: { Chip(t: "Xoay", on: false, icon: "rotate.right") }
                Button { m.edit { $0.flip.toggle() } } label: { Chip(t: "Lật", on: m.now.flip, icon: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                Button { m.edit { $0.ang = 0; $0.cz = 1; $0.cx = 0; $0.cy = 0; $0.ratio = 0; $0.turn = 0; $0.flip = false } } label: { Chip(t: "Đặt lại", on: false) }
            }.buttonStyle(.plain).padding(.horizontal, 14) }.frame(height: 36)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) {
                ForEach(Ratio.order, id: \.self) { i in Button { m.edit { if i == Ratio.free { if let s = m.source { var q = $0; if q.ratio != i { q.ratio = i; q.fr = Float(m.photoRect.width / max(1, m.photoRect.height)) }; $0 = Geometry.crop(q, to: CGRect(x: 0, y: 0, width: 1, height: 1), source: s.size) } } else { $0.ratio = i; $0.cx = 0; $0.cy = 0 } } } label: { Chip(t: Ratio.all[i].name, on: m.now.ratio == i) } }
            }.buttonStyle(.plain).padding(.horizontal, 14) }.frame(height: 36)
            ToolSlider().frame(height: 40)
        }
    }
}

/// Khung vẽ thu nhỏ quanh chính tấm ảnh đang chỉnh.
struct FrameCell: View {
    let kind: Int, name: String, image: UIImage?, on: Bool
    var body: some View {
        VStack(spacing: 5) {
            ZStack { RoundedRectangle(cornerRadius: 12).fill(Theme.up.opacity(0.6)); mini }
                .frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Theme.sun : .clear, lineWidth: 2.5) }
            Text(name).font(.system(size: 11.5, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(on ? Theme.sun : Theme.ink.opacity(0.85))
        }.frame(width: 74).contentShape(Rectangle()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func photo(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack { Theme.up; if let image { Image(uiImage: image).resizable().scaledToFill() } }.frame(width: w, height: h).clipped()
    }
    @ViewBuilder private var mini: some View {
        switch kind {
        case 1: photo(36, 36).padding(4).background(.white)
        case 2: photo(32, 32).padding([.top, .horizontal], 4).padding(.bottom, 12).background(.white)
        case 3: VStack(spacing: 3) { holes; photo(40, 30); holes }.padding(.vertical, 3).frame(width: 46).background(.black)
        case 4: photo(60, 26).padding(.vertical, 17).background(.black)
        case 5: photo(42, 42).clipShape(RoundedRectangle(cornerRadius: 3)).padding(2.5).background(.white)
        default: photo(44, 44)
        }
    }
    private var holes: some View { HStack(spacing: 3) { ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 1).fill(Theme.ink.opacity(0.75)).frame(width: 4, height: 3) } } }
}

struct FramePanel: View {
    @Environment(Editor.self) private var m
    @State private var cap = ""
    @FocusState private var typing: Bool
    var body: some View {
        let _ = m.rev
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 9) {
                ForEach(Overlay.frames.indices, id: \.self) { i in Button { m.edit { $0.frame = i } } label: { FrameCell(kind: i, name: tr(Overlay.frames[i]), image: m.thumbs["l" + m.look] ?? m.plain, on: m.now.frame == i) } }
            }.buttonStyle(.plain).padding(.horizontal, 14) }.frame(height: 78)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) {
                if m.now.frame == 2 {
                    TextField("Viết chú thích", text: $cap).focused($typing).submitLabel(.done).font(.system(size: 14)).padding(.horizontal, 13).frame(width: 190, height: 34).background(Theme.up.opacity(0.4), in: Capsule())
                        .onChange(of: cap) { _, v in let c = String(v.prefix(40)); if c != v { cap = c }; if c != m.p.cap { m.write(c) } }
                        .onChange(of: typing) { _, on in if !on { m.wrote() } }.onChange(of: m.rev) { if !typing { cap = m.p.cap } }.onAppear { cap = m.p.cap }.onDisappear { m.wrote() }
                }
                Button { m.edit(fade: false) { $0.date.toggle() } } label: { Chip(t: "In ngày", on: m.now.date, icon: "calendar") }
                if m.now.date { Button { m.dating = true } label: { Chip(t: "Đổi ngày", on: m.now.day != 0) } }
                if m.now.date { ForEach(0..<3, id: \.self) { i in Button { m.edit(fade: false) { $0.ds = i } } label: { Chip(t: ["Cam", "Đỏ", "Trắng"][i], on: m.now.ds == i) } } }
            }.buttonStyle(.plain).padding(.horizontal, 14) }.frame(height: 36)
        }
    }
}

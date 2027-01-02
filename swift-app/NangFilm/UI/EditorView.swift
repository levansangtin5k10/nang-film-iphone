import PhotosUI
import SwiftUI

struct EditorView: View {
    @Environment(Editor.self) private var m
    @State private var library = false
    @State private var films = false
    @State private var files = false
    @State private var share = false
    @State private var shoot = false
    @State private var proof = false       // tờ in thử
    @State private var lastCam: String?    // film chọn trong máy ảnh mà chưa chụp: mở lại máy ảnh vẫn là film đó
    @AppStorage("coach") private var coached = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            header
            Stage().overlay { StageOverlay() }.overlay(alignment: .bottom) { Quiet { cta } }
                .overlay(alignment: .bottomLeading) { if m.tab == .cam || m.tab == .film { FilmButton() } }
                .overlay { if !coached && m.hasPhoto && !m.isSample && m.busy == nil { Coach { withAnimation(.easeOut(duration: 0.25)) { coached = true } } } }
                .overlay(alignment: .topTrailing) { if m.isSample && m.busy == nil { gear } }
                .overlay(alignment: .topLeading) { if m.isSample && m.busy == nil { build } }
                .padding(.horizontal, 6)
            Dock().frame(height: 204)
        }
        .background(Theme.bg.ignoresSafeArea()).foregroundStyle(Theme.ink).tint(Theme.sun)
        .sheet(isPresented: $library) { LibraryPicker { library = false; return m.fetching(film: false) } pick: { m.fetched($0, film: false, $1) } cancel: { library = false }.ignoresSafeArea() }
        .sheet(isPresented: $films) { LibraryPicker(film: true) { films = false; return m.fetching(film: true) } pick: { m.fetched($0, film: true, $1) } cancel: { films = false }.ignoresSafeArea() }
        .fileImporter(isPresented: $files, allowedContentTypes: [.image, .rawImage]) { r in
            guard case .success(let u) = r else { return }
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            if let k = try? Editor.keep(u) { m.open(k) } else { m.flash("Không đọc được file này.") }
        }
        .fullScreenCover(isPresented: $shoot) { CameraScreen(start: lastCam ?? m.cam) { url, cam, portrait in shoot = false; lastCam = url == nil || cam.hasPrefix("l:") ? cam : nil;     // chụp bằng màu film thì mở lại máy vẫn là màu đó
            if let url { m.open(url, camera: cam, portrait: portrait) } } library: { shoot = false; Task { try? await Task.sleep(for: .seconds(0.55)); library = true } } }
        .fullScreenCover(isPresented: $proof) { ProofScreen(start: m.cam) { proof = false } }
        .sheet(isPresented: $share) { if let u = m.saved { ShareSheet(items: [u]).presentationDetents([.medium, .large]) } }
        .sheet(isPresented: Bindable(m).about) { AboutSheet { coached = false } }
        .sheet(isPresented: Binding(get: { Store.shared.showing && !shoot && !proof }, set: { if !shoot && !proof { Store.shared.showing = $0 } })) { ProSheet() }      // màn hình mua Pro, mở khi tính năng cần Pro (Store.need)
        .sheet(isPresented: Bindable(m).dating) { DaySheet().presentationDetents([.height(500)]).presentationDragIndicator(.visible) }
        .onChange(of: m.tab) { if !coached && m.hasPhoto && !m.isSample { withAnimation(.easeOut(duration: 0.25)) { coached = true } } }     // đã tự bấm vào mục khác thì khỏi che ảnh nữa
        .onChange(of: phase) { _, v in if v == .inactive { m.rest() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in Photo.ci.clearCaches(); Grade.forget() }      // máy sắp hết bộ nhớ: trả lại phần đệm
        .onOpenURL { u in
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            if let k = try? Editor.keep(u) { shoot = false; library = false; m.open(k) } else { m.flash("Không đọc được file này.") }
        }
        .onAppear {
            m.start()
            #if DEBUG
            Demo.run(m); if ProcessInfo.processInfo.environment["NF_TO"] != nil { Task { await Demo.settle(m); proof = true; try? await Task.sleep(for: .seconds(12)); print("NF_SAN") } }
            if let v = ProcessInfo.processInfo.environment["NF_LONG"], let n = Int(v) { UserDefaults.standard.set(n, forKey: "phoilau") }
            if ProcessInfo.processInfo.environment["NF_SHOOT"] != nil && ProcessInfo.processInfo.environment["NF_GIU"] == nil {      // NF_GIU: mở lại giữa bài, giữ số tấm còn lại
                let d = UserDefaults.standard; d.set(ProcessInfo.processInfo.environment["NF_PHIM"] != nil, forKey: "mayphim"); d.set(36, forKey: "cuonphim"); d.set(true, forKey: "dalenphim"); d.set(false, forKey: "tulenphim"); d.set(ProcessInfo.processInfo.environment["NF_BURST"] != nil, forKey: "lientiep")      // bài thử trước bật chụp liên tiếp thì bài sau không được thừa hưởng
            }
            if ProcessInfo.processInfo.environment["NF_SHOOT"] != nil { Task { await Demo.settle(m); Demo.source = m.source; shoot = true
                if ProcessInfo.processInfo.environment["NF_BURST"] != nil, let u = m.source?.url {
                    UserDefaults.standard.set(true, forKey: "lientiep"); for _ in 0..<2 { if let k = try? Editor.keep(u) { m.develop(k, camera: "ky", portrait: false) } }
                    print("NF_BURST bắt đầu"); let t = Date(); for _ in 0..<1200 where m.rolling > 0 { try? await Task.sleep(for: .milliseconds(250)) }
                    print("NF_BURST", m.lastShot == nil || m.rolling > 0 ? "LOI" : "xong", String(format: "%.1f giây", Date().timeIntervalSince(t)), m.toast ?? "")
                }
                 try? await Task.sleep(for: .seconds(4)); print("NF_SAN") } }
            #endif
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                Button { library = true } label: { Label("Thư viện Ảnh", systemImage: "photo.on.rectangle") }
                Button { files = true } label: { Label("Tệp, ảnh RAW", systemImage: "folder") }
                Button { films = true } label: { Label("Video thành ảnh phơi sáng", systemImage: "video") }
                Button { proof = true } label: { Label("Tờ in thử, nhiều ảnh trên một tờ", systemImage: "rectangle.grid.3x2") }
                Button { m.about = true } label: { Label("Cài đặt", systemImage: "gearshape") }
            } label: { Image(systemName: "photo.badge.plus").font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44).background(Theme.up.opacity(0.7), in: Circle()) } primaryAction: { library = true }
                .accessibilityLabel("Mở ảnh")
            Button { shoot = true } label: { Image(systemName: "camera.fill").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).background(Theme.up.opacity(0.7), in: Circle()) }.accessibilityLabel("Chụp ảnh")
            Button { m.undo() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 44) }.disabled(!m.canUndo).opacity(m.canUndo ? 1 : 0.3).accessibilityLabel("Hoàn tác")
            if m.canRedo { Button { m.redo() } label: { Image(systemName: "arrow.uturn.forward").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 44) }.accessibilityLabel("Làm lại") }
            Spacer(minLength: 0)
            if m.isRaw && m.saved == nil { Text("RAW").font(.system(size: 11, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 3).overlay { RoundedRectangle(cornerRadius: 5).stroke(Theme.sun, lineWidth: 1) }.foregroundStyle(Theme.sun) }
            // máy nhỏ mà thêm nút làm lại thì hết chỗ: còn mỗi hình đũa thần, không cắt chữ thành "Tự…"
            Button { m.beautify() } label: { ViewThatFits(in: .horizontal) { HStack(spacing: 5) { Image(systemName: "wand.and.stars"); Text("Tự động").lineLimit(1).fixedSize() }.padding(.horizontal, 12); Image(systemName: "wand.and.stars").frame(width: 40) }.font(.system(size: 14.5, weight: .semibold)).frame(height: 40).foregroundStyle(Theme.sun).overlay { Capsule().stroke(Theme.sun, lineWidth: 1.3) }.contentShape(Capsule()) }
                .buttonStyle(.plain).disabled(!m.hasPhoto || m.busy != nil).accessibilityLabel("Tự động").accessibilityHint("Chỉnh cả ảnh cho đẹp bằng một chạm")
            // lưu xong thì nút này thành Chia sẻ, chỉnh tiếp thì trở lại Lưu: khỏi lưu trùng và khỏi thêm một nút nữa
            Menu {
                if m.saved != nil { Button { m.save() } label: { Label("Lưu thêm một bản", systemImage: "square.and.arrow.down") } }
                Picker("Định dạng", selection: Bindable(m).format) { ForEach(Photo.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            } label: { Text(tr(m.saved == nil ? "Lưu" : "Chia sẻ")).font(.system(size: 16, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, m.saved == nil ? 17 : 13).frame(height: 40).foregroundStyle(Theme.bg).background(Theme.sun, in: Capsule()) } primaryAction: { if m.saved == nil { m.save() } else { share = true } }
                .disabled(!m.hasPhoto || m.busy != nil).opacity(!m.hasPhoto || m.busy != nil ? 0.5 : 1).accessibilityHint("Giữ để chọn HEIC hoặc JPEG")      // khóa lúc đang bận thì mờ đi như nút Tự động, khỏi tưởng app đơ
        }.padding(.horizontal, 14).padding(.vertical, 4)
    }
    /// Chỉ hiện ở màn hình chào, lúc chưa mở ảnh nào. Khi đang làm ảnh thì mục này nằm trong nút Mở ảnh, giữ để thấy.
    private var gear: some View {
        Button { m.about = true } label: { Image(systemName: "gearshape").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).background(.black.opacity(0.4), in: Circle()) }.padding(8).accessibilityLabel("Cài đặt")
    }
    /// Số bản nhỏ, mờ ở góc ảnh mẫu: thấy ngay khi mở app, chạm vào mở Cài đặt (có dòng Phiên bản để chép).
    private var build: some View {
        Button { m.about = true } label: {
            Text(tr("Bản %@", Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 10).frame(height: 26).background(.black.opacity(0.35), in: Capsule())
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(8).accessibilityHint("Chạm để mở Cài đặt")
    }
    private var cta: some View {
        Button { library = true } label: { Text("Chọn ảnh của bạn").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 22).frame(height: 46).foregroundStyle(Theme.bg).background(Theme.sun, in: Capsule()) }.padding(.bottom, 14)
    }
}

/// Nút "Chọn ảnh của bạn" trên ảnh mẫu. Đọc `hud` (đổi theo từng nhịp kéo thanh trượt) trong view riêng này, không trong thân EditorView:
/// đọc ở đó thì cả đầu trang, các menu và thanh dưới bị dựng lại mỗi nhịp kéo.
struct Quiet<C: View>: View {
    @Environment(Editor.self) private var m
    @ViewBuilder let content: () -> C
    var body: some View { if m.isSample && m.busy == nil && m.hud == nil && m.menu == nil { content() } }
}

/// Nút bật tắt "Đậm chất film" nổi ở góc ảnh, thấy ngay khi vừa mở ảnh. Tay đang kéo hay đang xem ảnh gốc thì ẩn đi cho khỏi che.
struct FilmButton: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let on = m.isFilmed, shown = m.hasPhoto && !m.isSample && m.hud == nil && m.menu == nil && !m.comparing
        Button { m.filmify() } label: {
            HStack(spacing: 7) { Image(systemName: "film"); Text("Đậm chất film").lineLimit(1) }.font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 38)
                .foregroundStyle(on ? Theme.bg : Theme.sun).background(on ? AnyShapeStyle(Theme.sun) : AnyShapeStyle(.black.opacity(0.7)), in: Capsule()).overlay { if !on { Capsule().strokeBorder(Theme.sun, lineWidth: 1.3) } }
                .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.leading, 10).padding(.bottom, 7).opacity(shown ? 1 : 0).disabled(!shown || m.busy != nil).animation(.easeOut(duration: 0.15), value: shown)
            .accessibilityHint("Một chạm cho ảnh ra chất film, chạm lại để tắt").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Chữ nổi trên ảnh: giá trị đang kéo, bảng chọn công cụ, vòng điểm sáng, lưới cắt.
struct StageOverlay: View {
    @Environment(Editor.self) private var m
    var body: some View {
        ZStack {
            if m.tab == .spot && m.hasPhoto { SpotRing(rev: m.spotRev + m.rev) }
            if m.tab == .blur && m.hasPhoto { FocusMarks().opacity(m.busy == nil && m.hud == nil && m.menu == nil && !m.comparing ? 1 : 0) }
            if m.tab == .crop && m.hasPhoto { CropFrame(rect: m.photoRect, box: m.cropBox) }
            if m.tab == .crop && m.hasPhoto && m.cropBox == nil { CropGrid(parts: m.tilting ? 9 : 3).stroke(.white.opacity(m.tilting ? 0.3 : 0.38), lineWidth: 0.6).frame(width: m.photoRect.width, height: m.photoRect.height).position(x: m.photoRect.midX, y: m.photoRect.midY) }
            if let i = m.menu {
                VStack(spacing: 0) {
                    ForEach(Array(m.tools.enumerated()), id: \.element.id) { n, t in
                        HStack { Text(tr(t.name)); Spacer(); Text(Editor.text(m.p[keyPath: t.key], t.lo)).monospacedDigit().opacity(0.8) }
                            .font(.system(size: 15, weight: n == i ? .semibold : .regular)).foregroundStyle(n == i ? Theme.bg : Theme.ink).padding(.horizontal, 14).frame(height: 32)
                            .background(n == i ? Theme.sun : .clear, in: RoundedRectangle(cornerRadius: 9))
                    }
                }.padding(6).frame(width: 226).background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
            }
            // mọi thông báo nằm ở mép trên, để không che dấu ngày và phần dưới của ảnh
            VStack {
                if let b = m.busy { HStack(spacing: 9) { ProgressView().tint(Theme.ink); Text(tr(b)) }.font(.system(size: 14, weight: .medium)).padding(.horizontal, 16).frame(height: 40).background(.black.opacity(0.66), in: Capsule()) }
                else if let h = m.hud ?? (m.comparing ? tr("Ảnh gốc") : nil) { Pill(h, big: m.hud != nil) }
                else if let t = m.toast { Pill(t) }
                else if m.tab == .blur && m.hasPhoto && !m.isSample && m.menu == nil { FocusTip(ready: m.subject != nil, "danet") { Pill(tr("Chạm vào ảnh để chọn điểm nét")) } }
                else if m.tab == .spot && m.hasPhoto && !m.isSample { FocusTip(ready: true, "davung") { Pill(tr("Chạm vào ảnh để đặt vùng sáng")) } }
                Spacer()
            }.padding(.vertical, 12)
        }.allowsHitTesting(false).animation(.easeOut(duration: 0.15), value: m.toast)
    }
    private struct Pill: View {
        let t: String, big: Bool; init(_ t: String, big: Bool = false) { self.t = t; self.big = big }
        var body: some View { Text(t).font(.system(size: big ? 17 : 14, weight: .semibold)).monospacedDigit().multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 9).background(.black.opacity(0.62), in: Capsule()) }
    }
}

/// Đổi ngày in trên ảnh. Ảnh phía sau cập nhật ngay khi chọn.
struct DaySheet: View {
    @Environment(Editor.self) private var m
    var body: some View {
        let p = m.now
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Button { m.edit(fade: false) { $0.day = 0 } } label: { Chip(t: "Hôm nay", on: p.day == 0) }
                Button { m.edit(fade: false) { $0.day = -1 } } label: { Chip(t: "Ngày chụp", on: p.day < 0) }
                Spacer()
                Button { m.dating = false } label: { Text("Xong").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.sun).padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
            }.buttonStyle(.plain)
            DatePicker("Ngày in trên ảnh", selection: Binding(get: { m.source.map { Overlay.stamp(p, $0) } ?? Date() }, set: { d in m.edit(fade: false) { $0.day = max(1, d.timeIntervalSince1970) } }), displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().environment(\.locale, Locale(identifier: tr("vi_VN")))
            Spacer(minLength: 0)
        }.padding(.horizontal, 18).padding(.top, 22).foregroundStyle(Theme.ink).tint(Theme.sun).presentationBackground(Theme.bg).preferredColorScheme(.dark)
    }
}

/// Khung nhỏ ở đúng chỗ đang nét. Hiện rõ lúc mở mục hay vừa chạm, vài giây sau dịu đi cho dễ nhìn ảnh.
struct FocusMarks: View {
    @Environment(Editor.self) private var m
    @State private var calm = false
    var body: some View {
        let r = m.photoRect, L = m.marks
        GeometryReader { g in
            if let s = m.source, r.width > 1 {
                let geo = Geometry(m.p, source: s.size, maxSide: 1000), all = CGRect(origin: .zero, size: g.size)
                ForEach(L, id: \.debugDescription) { q in
                    let u = geo.fromSource(q.x, q.y), at = CGPoint(x: r.minX + u.x * r.width, y: r.minY + u.y * r.height)
                    if r.contains(at) && all.contains(at) { Mark().position(at) }      // phóng to hay cắt mất chỗ đó thì thôi
                }
            }
        }.opacity(calm ? 0.8 : 1)
        .task(id: L) { calm = false; try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.6)) { calm = true } } }
        .accessibilityHidden(true)
    }
    private struct Mark: View {
        @State private var on = false
        var body: some View {
            ZStack {
                let edge = Path { p in
                    let a: CGFloat = 40, k: CGFloat = 11
                    for (x, y, i, j) in [(0, 0, 1, 1), (a, 0, -1, 1), (0, a, 1, -1), (a, a, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { p.move(to: CGPoint(x: x + i * k, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + j * k)) }
                }
                edge.stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))      // viền tối để nổi trên cả nền sáng lẫn nền vàng
                edge.stroke(Theme.sun, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Circle().fill(Theme.sun).frame(width: 4, height: 4)
            }.frame(width: 40, height: 40).scaleEffect(on ? 1 : 1.5)
            .onAppear { withAnimation(.snappy(duration: 0.22)) { on = true } }
        }
    }
}

/// Dòng nhắc chạm lên ảnh: hiện vài giây mỗi lần mở mục Xóa phông hay Điểm sáng, chạm được một lần rồi thì không nhắc nữa.
struct FocusTip<T: View>: View {
    let ready: Bool      // chưa tìm xong chủ thể thì chưa bắt đầu đếm giây
    @AppStorage private var knows: Bool
    @State private var show = true
    let tip: () -> T
    init(ready: Bool, _ key: String, @ViewBuilder tip: @escaping () -> T) { self.ready = ready; self.tip = tip; _knows = AppStorage(wrappedValue: false, key) }
    var body: some View {
        ZStack { if show && !knows { tip().transition(.opacity) } }
            .task(id: ready) { if !ready { return }; try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { show = false } } }
    }
}

struct SpotRing: View {
    @Environment(Editor.self) private var m
    let rev: Int
    var body: some View {
        let r = m.photoRect, p = m.p, on = p.rex != 0 || p.rwm != 0 || p.rsat != 0
        if r.width > 1 {      // chưa đặt thì vẫn hiện mờ ở giữa, để thấy ngay là có vùng này
            let d = CGFloat(p.rr == 0 ? 0.45 : p.rr) * min(r.width, r.height) * 2
            ZStack { Circle().stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])).frame(width: d, height: d); Circle().fill(Theme.sun).frame(width: 13, height: 13).overlay { Circle().stroke(.white, lineWidth: 2) } }
                .opacity(on ? 1 : 0.6).position(x: r.minX + CGFloat(p.rx) * r.width, y: r.minY + CGFloat(p.ry) * r.height)
        }
    }
}

/// Khung cắt: bốn góc để nắm kéo, phần sẽ bị cắt bỏ thì tối đi.
struct CropFrame: View {
    let rect: CGRect, box: CGRect?
    var body: some View {
        let r = rect, b = box ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let q = CGRect(x: r.minX + b.minX * r.width, y: r.minY + b.minY * r.height, width: b.width * r.width, height: b.height * r.height)
        ZStack {
            if box != nil {
                Path { $0.addRect(r); $0.addRect(q) }.fill(.black.opacity(0.58), style: FillStyle(eoFill: true))
                CropGrid().stroke(.white.opacity(0.5), lineWidth: 0.6).frame(width: q.width, height: q.height).position(x: q.midX, y: q.midY)
            }
            Path { p in
                let n = min(22, q.width / 3, q.height / 3)
                for (x, y, dx, dy) in [(q.minX, q.minY, n, n), (q.maxX, q.minY, -n, n), (q.minX, q.maxY, n, -n), (q.maxX, q.maxY, -n, -n)] {
                    p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy))
                }
            }.stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).shadow(color: .black.opacity(0.4), radius: 2)
        }.allowsHitTesting(false)
    }
}

struct CropGrid: Shape {
    var parts = 3
    func path(in r: CGRect) -> Path {
        var p = Path(r)
        for i in 1..<parts { let t = CGFloat(i) / CGFloat(parts); p.move(to: CGPoint(x: r.width * t, y: 0)); p.addLine(to: CGPoint(x: r.width * t, y: r.height)); p.move(to: CGPoint(x: 0, y: r.height * t)); p.addLine(to: CGPoint(x: r.width, y: r.height * t)) }
        return p
    }
}

/// Hướng dẫn thao tác, hiện một lần sau ảnh đầu tiên.
struct Coach: View {
    let done: () -> Void
    private let rows = [("hand.draw", "Vuốt ngang để đổi máy ảnh"), ("arrow.up.and.down", "Kéo lên xuống để film đậm, nhạt"), ("hand.tap", "Giữ tay để xem ảnh gốc"), ("arrow.up.left.and.arrow.down.right", "Chụm hai ngón để phóng to"), ("arrow.uturn.backward", "Chạm hai ngón để hoàn tác")]
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            ForEach(rows, id: \.1) { r in HStack(spacing: 13) { Image(systemName: r.0).font(.system(size: 18, weight: .medium)).frame(width: 28).foregroundStyle(Theme.sun).accessibilityHidden(true); Text(tr(r.1)).font(.system(size: 15.5, weight: .medium)) } }      // VoiceOver đọc câu hướng dẫn, không đọc tên hình "hand.draw"
            Button(action: done) { Text("Bắt đầu").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 44).foregroundStyle(Theme.bg).background(Theme.sun, in: Capsule()) }.padding(.top, 5)
        }.padding(20).frame(width: 306).background(Theme.bg.opacity(0.96), in: RoundedRectangle(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.ink.opacity(0.14), lineWidth: 1) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg.opacity(0.6))
    }
}

struct LibraryPicker: UIViewControllerRepresentable {
    var film = false       // chọn video để gộp thành ảnh phơi sáng
    let begin: () -> Int, pick: (URL?, Int) -> Void, cancel: () -> Void      // begin: vừa chọn xong, trả về số thứ tự của lần chọn
    func makeCoordinator() -> C { C(self) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var c = PHPickerConfiguration(); c.filter = film ? .videos : .images; c.selectionLimit = 1; c.preferredAssetRepresentationMode = .current     // giữ đúng file gốc, kể cả RAW
        let v = PHPickerViewController(configuration: c); v.delegate = context.coordinator; return v
    }
    func updateUIViewController(_ v: PHPickerViewController, context: Context) {}
    final class C: NSObject, PHPickerViewControllerDelegate {
        let o: LibraryPicker; init(_ o: LibraryPicker) { self.o = o }
        func picker(_ picker: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
            guard let p = r.first?.itemProvider else { o.cancel(); return }
            let id = o.begin()
            if o.film {
                let done = o.pick
                p.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { u, _ in
                    let k = u.flatMap { u -> URL? in let t = FileManager.default.temporaryDirectory.appendingPathComponent("phim-\(UUID().uuidString)").appendingPathExtension(u.pathExtension); return (try? FileManager.default.copyItem(at: u, to: t)) == nil ? nil : t }
                    DispatchQueue.main.async { done(k, id) }
                }
                return
            }
            let t = p.registeredTypeIdentifiers.compactMap { UTType($0) }, type = t.first { $0.conforms(to: .rawImage) } ?? t.first { $0.conforms(to: .image) } ?? .image, done = o.pick
            p.loadFileRepresentation(forTypeIdentifier: type.identifier) { u, _ in let k = u.flatMap { try? Editor.keep($0) }; DispatchQueue.main.async { done(k, id) } }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}

#if DEBUG
/// Cho máy giả lập: NF_TAB, NF_CAM, NF_PHOTO đặt sẵn màn hình cần chụp.
@MainActor enum Demo {
    static var source: Source?
    static let second: Source? = ProcessInfo.processInfo.environment["NF_PHOTO2"].flatMap { try? Photo.open(URL(fileURLWithPath: $0)) }
    /// Chờ ảnh mở xong hẳn. Máy thử chậm nhanh rất khác nhau nên không đặt giờ cứng.
    static func settle(_ m: Editor) async {
        for _ in 0..<360 where m.busy != nil || !m.hasPhoto { try? await Task.sleep(for: .milliseconds(250)) }
        try? await Task.sleep(for: .seconds(2))
    }
    static func run(_ m: Editor) {
        let e = ProcessInfo.processInfo.environment
        if let f = e["NF_PHOTO"] { let u = URL(fileURLWithPath: f); m.open(e["NF_KEEP"] == nil ? u : (try? Editor.keep(u)) ?? u) }      // NF_KEEP: chép vào kho của app như ảnh thật, để thử mở lại bài đang làm
        if let f = e["NF_FILM"] { Task {
            await settle(m); let t = FileManager.default.temporaryDirectory.appendingPathComponent("thu.mov"), old = m.source?.url; try? FileManager.default.removeItem(at: t); try? FileManager.default.copyItem(atPath: f, toPath: t.path)
            m.openFilm(t); await settle(m); print("NF_FILM", m.source?.url == old ? "LOI" : "xong", m.source?.size ?? .zero, m.toast ?? "")
        } }
        // NF_BONHO: báo sắp hết bộ nhớ mỗi 1,5 giây, để thử app trả bộ đệm giữa lúc đang tính, kéo, lưu
        if e["NF_BONHO"] != nil { Task { @MainActor in while true { try? await Task.sleep(for: .milliseconds(1500)); NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared) } } }
        if e["NF_DAQUEN"] != nil { UserDefaults.standard.set(true, forKey: "coach") }      // bỏ bảng hướng dẫn lần đầu
        if let t = e["NF_TAB"], let i = Int(t), Tab.allCases.indices.contains(i) { m.tab = Tab.allCases[i] }
        Task {
            await settle(m)
            if let c = e["NF_CAM"] { m.choose(c) }
            if m.tab == .spot { m.edit { $0.rex = 0.5; $0.rx = 0.4; $0.ry = 0.4; $0.rr = 0.5 } }
            if m.tab == .blur { m.focus(at: CGPoint(x: 0.5, y: 0.4)); try? await Task.sleep(for: .seconds(3)) }
            if e["NF_BEAUTY"] != nil {
                for _ in 0..<40 where m.busy != nil || m.source == nil { try? await Task.sleep(for: .milliseconds(250)) }
                m.beautify(); print("NF_BEAUTY", m.beautyTurn)
            }
            if e["NF_DAY"] != nil { m.edit { $0.day = 946_684_800 }; m.dating = true }
            if e["NF_ABOUT"] != nil { m.about = true }
            if e["NF_PRO"] != nil { Store.shared.showing = true }
            if e["NF_BENCH"] != nil, let s = m.source { Bench.run(s, m.p) }
            if e["NF_NHAY"] != nil { await Blink.run(m) }
            if e["NF_TILT"] != nil { m.p.ang = 0.3; m.tilting = true; m.syncLive(); m.stage?.changed(final: true) }
            if e["NF_RESUME"] != nil { print("NF_RESUME chờ", m.rolling); for _ in 0..<480 where m.rolling > 0 { try? await Task.sleep(for: .milliseconds(250)) }; print("NF_RESUME còn", m.rolling, m.lastShot == nil ? "LOI" : "xong") }
            if e["NF_LOOSE"] != nil, let u = m.source?.url, let a = try? Editor.keep(u) {
                m.open(a, camera: "ky"); await settle(m); if let b = try? Editor.keep(u) { m.open(b) }; await settle(m)      // tấm a chưa lưu, app phải tự lưu
                for _ in 0..<960 where m.rescued == 0 { try? await Task.sleep(for: .milliseconds(250)) }; print("NF_LOOSE", m.rescued == 1 ? "xong" : "LOI", m.toast ?? "")
            }
            if let v = e["NF_CROP"], let src = m.source {
                let b = CGRect(x: 0.3, y: 0.1, width: 0.6, height: 0.6)
                if v == "1" { m.cropBox = b } else {
                    m.edit { if v == "3" { $0.ang = 0.5 }; if v == "4" { $0.ratio = 1 }; $0 = Geometry.crop($0, to: b, source: src.size) }
                }
            }
            if e["NF_MENU"] != nil { m.menu = 3 }
            if e["NF_SAVE"] != nil { do { let r = try Photo.export(m.source!, m.p, .heic); print("NF_SAVED", r.w, r.h, r.url.path) } catch { print("NF_SAVE_ERR", error) } }
            if e["NF_SHOOT"] == nil { try? await Task.sleep(for: .seconds(2)); await settle(m); print("NF_SAN") }     // màn hình đã yên, chụp được
        }
    }
}
#endif

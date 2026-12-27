import Observation
import Photos
import SwiftUI

struct Tool: Identifiable, Equatable {
    let id, name, icon: String
    let key: WritableKeyPath<Params, Float>
    var lo: Float = 0
    static func == (a: Tool, b: Tool) -> Bool { a.id == b.id }
}

enum Tab: String, CaseIterable, Identifiable {
    case cam = "Máy ảnh", film = "Film", light = "Ánh sáng", skin = "Da", blur = "Xóa phông", color = "Màu", fx = "Hiệu ứng", spot = "Điểm sáng", crop = "Cắt", frame = "Khung"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .cam: "camera"; case .film: "film"; case .light: "sun.max"; case .skin: "face.smiling"; case .color: "paintpalette"
        case .blur: "person.and.background.dotted"; case .fx: "sparkles"; case .spot: "smallcircle.filled.circle"; case .crop: "crop.rotate"; case .frame: "square.on.square.dashed"
        }
    }
    var tools: [Tool] {
        switch self {
        case .cam: [Tool(id: "amt", name: "Độ đậm film", icon: "circle.lefthalf.filled", key: \.amt), Tool(id: "lks", name: "Vệt sáng", icon: "sun.haze", key: \.lks), Tool(id: "dust", name: "Bụi, xước", icon: "aqi.medium", key: \.dust),
                    Tool(id: "flash", name: "Đèn flash", icon: "bolt", key: \.flash), Tool(id: "fe", name: "Mắt cá", icon: "circle.circle", key: \.fe), Tool(id: "pr", name: "Lăng kính", icon: "triangle", key: \.pr)]
        case .film: [Tool(id: "amt", name: "Độ đậm film", icon: "circle.lefthalf.filled", key: \.amt), Tool(id: "neg", name: "Chất âm bản", icon: "film.stack", key: \.neg), Tool(id: "ana", name: "Chất máy cơ", icon: "camera.aperture", key: \.ana),
                     Tool(id: "grain", name: "Hạt film", icon: "circle.dotted", key: \.grain), Tool(id: "hal", name: "Quầng sáng đỏ", icon: "light.max", key: \.hal)]
        case .light: [Tool(id: "exp", name: "Độ sáng", icon: "plusminus.circle", key: \.exp, lo: -1), Tool(id: "con", name: "Tương phản", icon: "circle.righthalf.filled", key: \.con, lo: -1), Tool(id: "hi", name: "Vùng sáng", icon: "sun.max", key: \.hi, lo: -1),
                      Tool(id: "sh", name: "Vùng tối", icon: "moon", key: \.sh, lo: -1), Tool(id: "warm", name: "Ấm lạnh", icon: "thermometer.medium", key: \.warm, lo: -1), Tool(id: "tint", name: "Sắc hồng", icon: "drop", key: \.tint, lo: -1),
                      Tool(id: "sat", name: "Độ đậm màu", icon: "paintpalette", key: \.sat, lo: -1), Tool(id: "wh", name: "Điểm trắng", icon: "circle", key: \.wh, lo: -1), Tool(id: "bk", name: "Điểm đen", icon: "circle.fill", key: \.bk, lo: -1),
                      Tool(id: "pop", name: "Nổi chủ thể", icon: "person.and.background.dotted", key: \.pop), Tool(id: "dh", name: "Khử mờ", icon: "cloud.fog", key: \.dh, lo: -1), Tool(id: "nr", name: "Giảm nhiễu", icon: "wand.and.rays", key: \.nr)]
        case .skin: [Tool(id: "heal", name: "Xóa mụn", icon: "bandage", key: \.heal), Tool(id: "smooth", name: "Mịn da", icon: "face.smiling", key: \.smooth), Tool(id: "bright", name: "Sáng da", icon: "sun.min", key: \.bright), Tool(id: "rosy", name: "Hồng hào", icon: "heart", key: \.rosy), Tool(id: "even", name: "Đều màu da", icon: "circle.grid.cross", key: \.even)]
        case .blur: [Tool(id: "bo", name: "Độ xóa", icon: "camera.aperture", key: \.bo), Tool(id: "boh", name: "Đốm sáng", icon: "sparkles", key: \.boh)]
        case .fx: [Tool(id: "shp", name: "Độ nét", icon: "triangle.lefthalf.filled", key: \.shp), Tool(id: "depth", name: "Chiều sâu", icon: "square.3.layers.3d", key: \.depth), Tool(id: "lop", name: "Lớp gần xa", icon: "square.3.layers.3d.down.right", key: \.lop), Tool(id: "grain", name: "Hạt film", icon: "circle.dotted", key: \.grain),
                   Tool(id: "gz", name: "Cỡ hạt", icon: "circle.hexagongrid", key: \.gz), Tool(id: "hal", name: "Quầng sáng đỏ", icon: "light.max", key: \.hal), Tool(id: "bm", name: "Tỏa sáng", icon: "sparkles", key: \.bm),
                   Tool(id: "vig", name: "Tối góc", icon: "circle.dashed", key: \.vig), Tool(id: "fd", name: "Phai màu", icon: "drop.halffull", key: \.fd), Tool(id: "deep", name: "Màu sâu", icon: "drop.fill", key: \.deep),
                   Tool(id: "push", name: "Đẩy, kéo film", icon: "arrow.up.arrow.down", key: \.push, lo: -1), Tool(id: "leak", name: "Lọt sáng", icon: "sun.horizon", key: \.leak)]
        case .spot: [Tool(id: "rex", name: "Sáng", icon: "sun.max", key: \.rex, lo: -1), Tool(id: "rwm", name: "Ấm lạnh", icon: "thermometer.medium", key: \.rwm, lo: -1), Tool(id: "rsat", name: "Đậm màu", icon: "paintpalette", key: \.rsat, lo: -1)]
        case .crop: [Tool(id: "ang", name: "Chỉnh nghiêng", icon: "level", key: \.ang, lo: -1)]
        case .color, .frame: []
        }
    }
}

/// Sáu mục lớn ở thanh dưới cùng, vừa một màn hình. Mục có nhiều phần thì hiện hàng chữ chọn phần ở đầu khu chỉnh.
enum Shelf: String, CaseIterable, Identifiable {
    case cam = "Máy ảnh", film = "Film", tone = "Chỉnh màu", skin = "Da", blur = "Xóa phông", shape = "Cắt, khung"
    var id: String { rawValue }
    var tabs: [Tab] {
        switch self {
        case .cam: [.cam]; case .film: [.film]; case .tone: [.light, .color, .fx, .spot]; case .skin: [.skin]; case .blur: [.blur]; case .shape: [.crop, .frame]
        }
    }
    var icon: String { self == .tone ? "slider.horizontal.3" : tabs[0].icon }
    static func of(_ t: Tab) -> Shelf { allCases.first { $0.tabs.contains(t) } ?? .cam }
}

/// Nhóm màu film theo dịp chụp, để khỏi phải lướt hết hơn ba mươi màu.
enum Occasion: String, CaseIterable, Identifiable {
    case all = "Mọi màu", daily = "Hàng ngày, du lịch", allDay = "Cả ngày tới chiều muộn", portrait = "Chân dung", street = "Đường phố", cinema = "Điện ảnh, ban đêm", memory = "Hoài niệm"
    var id: String { rawValue }
    var icon: String {
        switch self { case .all: "square.grid.2x2"; case .daily: "sun.max"; case .allDay: "sun.horizon"; case .portrait: "person.crop.circle"; case .street: "building.2"; case .cinema: "movieclapper"; case .memory: "clock.arrow.circlepath" }
    }
    /// Màu hợp nhất đứng đầu.
    var looks: [String] {
        switch self {
        case .all: []
        case .daily: ["vang200", "hanoi", "phoco", "ngay200", "xanh200", "xanh400", "chuan", "thiennhien", "rungngoc", "duongban"]
        case .allDay: ["cangay400", "amban", "hophach", "chieu", "nangtat", "lamchieu"]
        case .portrait: ["hanoi", "chandung", "mem160", "dienanh50", "nauam", "phimtruong", "denmin"]
        case .street: ["phoco", "buipho400", "bac", "denmin", "pho", "dienanh50", "cangay400"]
        case .cinema: ["dienanh50", "dem800", "phimtruong", "demngoc", "dem", "lamchieu"]
        case .memory: ["ngay200", "hn88", "xua", "hethan", "hethanluc", "dayphim", "trangcheo", "phimnguoc", "lien", "he98", "ccd"]
        }
    }
}

/// Trạng thái của màn hình chỉnh ảnh. Thông số `p` không được SwiftUI theo dõi: kéo thanh trượt
/// chỉ vẽ lại ảnh trên GPU, không dựng lại giao diện.
@MainActor @Observable
final class Editor {
    /// `lk` bắt đầu ngẫu nhiên: vệt lọt sáng, bụi và số tấm không lặp lại y hệt ở mỗi lần mở app.
    @ObservationIgnored var p: Params = { var q = Params(); q.lk = .random(in: 1...99_999); return q }()
    @ObservationIgnored private var last = Params()
    @ObservationIgnored private var past: [Params] = []
    @ObservationIgnored private var ahead: [Params] = []      // các bước đã hoàn tác, để làm lại
    @ObservationIgnored weak var stage: StageView?
    @ObservationIgnored private(set) var source: Source?
    @ObservationIgnored private var loadID = 0

    private(set) var cam = "nang"
    private(set) var look = "amban"
    private(set) var rev = 0                          // tăng khi một chỉnh sửa đã chốt
    private(set) var canUndo = false
    private(set) var canRedo = false
    var tab: Tab = .cam { didSet { if tab != oldValue { visited[shelf] = tab; toolID[.cam] = nil; toolID[.film] = nil; stage?.tabChanged(); warm(); if tab == .blur { findSubject() } } } }
    var shelf: Shelf { Shelf.of(tab) }
    @ObservationIgnored private var visited: [Shelf: Tab] = [:]      // phần xem gần nhất trong mỗi mục
    func open(shelf s: Shelf) { if s != shelf { go(visited[s] ?? s.tabs[0]) } }
    func go(_ t: Tab) { Haptic.tick(); tab = t; syncLive() }
    var toolID: [Tab: String] = [:]
    var hue = 0
    private(set) var live: Float = 0                  // giá trị của thanh trượt đang mở
    var hud: String?
    var menu: Int?                                    // bảng chọn công cụ khi vuốt dọc trên ảnh
    var busy: String?
    var toast: String?
    var comparing = false
    var cropBox: CGRect?                              // khung đang kéo góc, 0..1 trong phần ảnh đang thấy
    var tilting = false                               // đang chỉnh nghiêng: lưới dày hơn để dóng thẳng
    var dating = false                                // bảng đổi ngày in trên ảnh
    var about = false                                 // trang Cài đặt
    var hasPhoto = false
    var isSample = false
    var isRaw = false
    var hasPerson = false
    var suggested = ""
    private(set) var suits: [String] = []        // màu film hợp với ảnh đang mở, xếp ngay sau ảnh gốc trên dải film
    var thumbs: [String: UIImage] = [:]
    var plain: UIImage?                               // ảnh gốc thu nhỏ, hiện tạm khi ô màu chưa dựng xong
    var saved: URL?
    var photoRect = CGRect.zero                       // chỗ của ảnh trên màn hình, đơn vị point
    var format = Photo.Format(rawValue: UserDefaults.standard.string(forKey: "format") ?? "") ?? .heic { didSet { UserDefaults.standard.set(format.rawValue, forKey: "format"); if format != oldValue { saved = nil } } }

    /// Bản đọc cho giao diện: nối vào `rev` nên chip và nút tự vẽ lại sau mỗi lần chốt.
    var now: Params { _ = rev; return p }

    // MARK: công cụ đang chọn

    var tools: [Tool] {
        if tab == .color {
            let i = hue; return [Tool(id: "qk", name: "Độ đậm", icon: "drop", key: \.qk[i], lo: -1), Tool(id: "qs", name: "Ngả màu", icon: "arrow.left.and.right", key: \.qs[i], lo: -1), Tool(id: "ql", name: "Sáng tối", icon: "sun.max", key: \.ql[i], lo: -1)]
        }
        return tab.tools
    }
    var tool: Tool? { let t = tools; return t.first { $0.id == toolID[tab] } ?? t.first }
    var toolIndex: Int { tools.firstIndex { $0.id == tool?.id } ?? 0 }
    func pick(_ t: Tool) { toolID[tab] = t.id; syncLive() }
    func syncLive() { if let t = tool { let v = p[keyPath: t.key]; if v != live { live = v } } }

    func drag(_ v0: Float) {
        guard let t = tool else { return }
        var v = min(1, max(t.lo, v0)); if t.lo < 0 && abs(v) < 0.02 { v = 0 }
        let old = p[keyPath: t.key]; if v == old { return }
        if (v == 0 && old != 0) || (v == 1 && old < 1) || (v == t.lo && old > t.lo) { Haptic.tick() }
        p[keyPath: t.key] = v; live = v; stage?.changed()
    }
    func resetTool() {
        guard let t = tool else { return }
        var d = Params(); if let c = Catalog.cam(p.cam), c.s.look == p.look { d.use(camera: c) } else { d.use(look: Catalog.look(p.look)) }
        p[keyPath: t.key] = tab == .light ? 0 : d[keyPath: t.key]; Haptic.tap(); commit()
    }
    /// Con số cạnh thanh trượt. Độ nghiêng ghi bằng độ thật.
    static func text(_ v: Float, _ t: Tool) -> String { t.id == "ang" ? (abs(v) < 0.003 ? "0°" : String(format: "%+.1f°", Double(v) * 15)) : text(v, t.lo) }
    static func text(_ v: Float, _ lo: Float) -> String { let r = Int((v * 100).rounded()); return lo < 0 && r > 0 ? "+\(r)" : "\(r)" }

    /// Đang gõ chú thích: ảnh đổi theo từng chữ, gõ xong mới tính là một bước.
    func write(_ c: String) { p.cap = c; if saved != nil { saved = nil }; stage?.changed(final: true) }
    func wrote() { if p.cap != last.cap { commit() } }

    // MARK: chốt và hoàn tác

    func commit(fade: Bool = false) {
        let other = p.look != last.look || p.cam != last.cam
        if p != last { ahead = []; past.append(last); if past.count > 60 { past.removeFirst() }; last = p; persist() }
        if other { settleSkin() }
        publish(); if fade { stage?.crossfade() }; stage?.changed(final: true)
    }
    /// Đổi máy ảnh hay film xong thì đo lại da ở luồng nền: màu nào làm da cam gắt quá thì dịu bớt.
    private func settleSkin() {
        guard let s = source, !s.scene.faces.isEmpty else { return }
        let q = p
        Task {
            let v = await Task.detached(priority: .userInitiated) { () -> Float in var r = q; Auto.skin(&r, s, Renderer()); return r.sk }.value
            guard s === source, p.look == q.look, p.cam == q.cam, abs(p.sk - v) > 0.02 else { return }
            let still = p == last; p.sk = v; if still { last = p; persist() }; stage?.refresh(); warm()
        }
    }
    private func publish() {
        if cam != p.cam { cam = p.cam }; if look != p.look { look = p.look }
        if canUndo == past.isEmpty { canUndo.toggle() }; if canRedo == ahead.isEmpty { canRedo.toggle() }; rev += 1; syncLive(); warm()
    }
    @ObservationIgnored private var warming: Task<Void, Never>?
    /// Đang ở dải máy ảnh hay film: tính sẵn bảng màu của hai màu hai bên.
    private func warm() {
        warming?.cancel(); guard hasPhoto, tab == .cam || tab == .film else { return }
        let L = strip, i = stripIndex; guard L.count > 1 else { return }
        let q = [1, L.count - 1].map { params(for: L[(i + $0) % L.count]) }
        warming = Task.detached(priority: .utility) { try? await Task.sleep(for: .milliseconds(150)); for p in q where !Task.isCancelled { Grade.warm(p) } }
    }
    func undo() {
        guard let q = past.popLast() else { return }
        ahead.append(p); p = q; last = q; Haptic.tap(); persist(); publish(); stage?.crossfade(); stage?.changed(final: true); flash("Đã hoàn tác")
    }
    func redo() {
        guard let q = ahead.popLast() else { return }
        past.append(p); p = q; last = q; Haptic.tap(); persist(); publish(); stage?.crossfade(); stage?.changed(final: true)
    }

    // MARK: dùng lại kiểu của ảnh trước

    private(set) var hasStyle = UserDefaults.standard.data(forKey: "kieu") != nil
    /// Nhớ kiểu màu của ảnh vừa lưu.
    private func keepStyle(_ q: Params) { if let d = try? JSONEncoder().encode(q) { UserDefaults.standard.set(d, forKey: "kieu"); hasStyle = true } }
    /// Mặc kiểu `s` cho ảnh đang có thông số `q`: màu, hạt, hiệu ứng, khung, độ xóa phông. Phần cân sáng và cắt cúp giữ nguyên.
    nonisolated private static func dress(_ q: inout Params, _ s: Params) {
        q.cam = s.cam; q.look = s.look; q.amt = s.amt; q.neg = s.neg; q.ana = s.ana; q.deep = s.deep; q.shp = s.shp; q.depth = s.depth; q.grain = s.grain; q.vig = s.vig; q.hal = s.hal
        q.push = s.push; q.bm = s.bm; q.fd = s.fd; q.gz = s.gz; q.leak = s.leak; q.dust = s.dust; q.fringe = s.fringe; q.flash = s.flash; q.lks = s.lks; q.fe = s.fe; q.pr = s.pr
        q.date = s.date; q.ds = s.ds; q.frame = s.frame; q.qs = s.qs; q.qk = s.qk; q.ql = s.ql; q.cvs = s.cvs; q.sc = s.sc; q.sa = s.sa; q.hc = s.hc; q.ha2 = s.ha2; q.pw = s.pw; q.mem = s.mem
        q.smooth = s.smooth; q.bright = s.bright; q.rosy = s.rosy; q.even = s.even; q.heal = s.heal; q.bo = s.bo; q.boh = s.boh; q.bl = s.bl
    }
    /// Lấy màu, hạt, hiệu ứng, khung và độ xóa phông của ảnh trước. Phần cân sáng và cắt cúp vẫn theo ảnh này.
    func reuseStyle() {
        guard let d = UserDefaults.standard.data(forKey: "kieu"), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let s = Params.restore(o) else { return }
        edit { Self.dress(&$0, s); $0.phim = 0 }
        Haptic.done(); flash("Đã dùng kiểu của ảnh trước")
    }

    // MARK: kiểu của tôi

    /// Kiểu màu bạn tự đặt tên và giữ lại, nằm đầu dải máy ảnh.
    struct Style: Codable, Identifiable { var id: String, name: String, p: Params }
    private(set) var styles: [Style] = Editor.readStyles()
    nonisolated private static var stylesFile: URL { folder.deletingLastPathComponent().appendingPathComponent("kieu-cua-toi.json") }
    /// Đọc từng kiểu qua `restore` để bản app sau thêm thông số mới vẫn mở được kiểu cũ.
    nonisolated private static func readStyles() -> [Style] {
        guard let d = try? Data(contentsOf: stylesFile), let L = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return L.compactMap { o in
            guard let id = o["id"] as? String, let n = o["name"] as? String, let q = Params.restore(o["p"] as? [String: Any] ?? [:]) else { return nil }
            return Style(id: id, name: n, p: q)
        }
    }
    private func writeStyles() { let L = styles; Task.detached(priority: .utility) { try? JSONEncoder().encode(L).write(to: Self.stylesFile, options: .atomic) } }
    /// Ảnh đang mang đúng kiểu này.
    func wears(_ s: Style) -> Bool { _ = rev; var q = p; Self.dress(&q, s.p); return q == p }
    func wear(_ s: Style) { edit { Self.dress(&$0, s.p); $0.phim = 0 }; Haptic.tap() }
    func addStyle(_ name: String) {
        let t = name.trimmingCharacters(in: .whitespaces); var n = styles.count + 1
        while styles.contains(where: { $0.name == tr("Kiểu %ld", n) }) { n += 1 }
        let s = Style(id: UUID().uuidString, name: String((t.isEmpty ? tr("Kiểu %ld", n) : t).prefix(24)), p: p)
        styles.insert(s, at: 0); writeStyles(); Haptic.done(); flash(tr("Đã giữ kiểu %@", s.name))
        if let src = source { let q = p, id = loadID; Task.detached(priority: .userInitiated) { await self.draw([("s" + s.id, q)], src, id) } }
    }
    func removeStyle(_ s: Style) { styles.removeAll { $0.id == s.id }; writeStyles(); Haptic.tap() }

    private(set) var spotRev = 0
    func spotMoved() { spotRev += 1 }
    func edit(fade: Bool = true, _ f: (inout Params) -> Void) { f(&p); commit(fade: fade) }

    // MARK: xóa phông

    private(set) var subject: Subject?
    private(set) var focusRing: CGPoint?              // vòng báo chỗ vừa chạm, theo ảnh gốc
    @ObservationIgnored private var touched: [Int: CGPoint] = [:]      // vật nào được chọn bằng cách chạm thì dấu nằm đúng chỗ chạm
    /// Các chỗ đang nét, theo ảnh gốc. Rỗng khi chưa tìm xong chủ thể.
    var marks: [CGPoint] {
        if let q = focusRing { return [q] }
        let p = now; if p.bx >= 0 { return [CGPoint(x: CGFloat(p.bx), y: CGFloat(p.by))] }
        return subject.map { s in s.spots(p.bs).prefix(5).map { touched[$0.id] ?? $0.at } } ?? []
    }
    @ObservationIgnored private var finding: Task<Void, Never>?
    /// Việc tính sẵn chủ thể lúc rảnh, chạy ở mức nhường máy. Ai cần kết quả ngay thì `await` nó: hệ thống sẽ đẩy nó lên chạy nhanh.
    @ObservationIgnored private var early: Task<Void, Never>?
    private func findSubject() { if subject == nil { prepareFocus([]) } }
    /// Tách chủ thể ở luồng nền rồi báo màn hình vẽ lại. Màn hình gọi khi cần xóa phông mà chủ thể chưa sẵn sàng.
    func prepareFocus(_ pick: [Int]) {
        guard let s = source, finding == nil else { return }
        finding = Task {
            await early?.value
            let q = await Task.detached(priority: .userInitiated) { () -> Subject in let q = s.focusSubject(); _ = q.matte(pick); return q }.value
            guard s === source else { return }     // đã mở ảnh khác, việc chờ của ảnh đó không liên quan nữa
            finding = nil; subject = q; if p.focus != nil { stage?.refresh() }
        }
    }
    /// Chạm lấy nét. `q` tính theo ảnh gốc.
    func focus(at q: CGPoint) {
        guard let s = source else { return }
        focusRing = q; UserDefaults.standard.set(true, forKey: "danet"); Haptic.tap(); let old = p.bs
        Task {
            await early?.value
            let r = await Task.detached(priority: .userInitiated) { () -> (Subject, [Int]?, Int?) in
                let sub = s.focusSubject()
                guard let i = sub.instance(at: q) else { return (sub, nil, nil) }
                // đang để máy tự chọn: chạm đâu thì nét chuyển hẳn sang đó. Đã tự chọn rồi: chạm thêm vật khác thì giữ nét cả hai, chạm lại vật đang nét thì bỏ ra
                var L = old
                if let k = L.firstIndex(of: i) { if L.count > 1 { L.remove(at: k) } } else { L.append(i) }
                _ = sub.matte(L.sorted()); return (sub, L.sorted(), i)
            }.value
            guard s === source else { return }
            subject = r.0; if let i = r.2 { touched[i] = r.1?.contains(i) == true ? q : nil }
            edit { if let L = r.1 { $0.bs = L == r.0.auto ? [] : L; $0.bx = -1; $0.by = -1 } else { $0.bx = Float(q.x); $0.by = Float(q.y) }; if $0.bo < 0.005 { $0.bo = 0.55 } }
            try? await Task.sleep(for: .seconds(0.7)); if focusRing == q { focusRing = nil }
        }
    }
    func focusAuto() { touched = [:]; edit { $0.bs = []; $0.bx = -1; $0.by = -1; if $0.bo < 0.005 { $0.bo = 0.55 } }; Haptic.tap() }

    func use(lens i: Int) { edit { $0.bl = i; if $0.bo < 0.005 { $0.bo = 0.55 } }; Haptic.tap() }

    // MARK: máy ảnh và film

    /// Máy ảnh và film bạn đã ghim, luôn đứng đầu dải. Nhớ qua các lần mở app.
    private(set) var pins: [String: [String]] = UserDefaults.standard.dictionary(forKey: "ghim") as? [String: [String]] ?? [:]
    private var pinKey: String { tab == .film ? "film" : "may" }
    func pinned(_ id: String) -> Bool { pins[pinKey]?.contains(id) == true }
    func pin(_ id: String) {
        var L = pins[pinKey] ?? []; let had = L.contains(id); if had { L.removeAll { $0 == id } } else { L.append(id) }
        pins[pinKey] = L; UserDefaults.standard.set(pins, forKey: "ghim"); Haptic.tap(); flash(tr(had ? "Đã bỏ ghim %@" : "Đã ghim %@ lên đầu", name(id)))
    }
    var strip: [String] { tab == .film ? films : cameras }
    private var cameras: [String] { let all = Catalog.cams.map(\.id), first = (pins["may"] ?? []).filter { all.contains($0) }; return first + all.filter { !first.contains($0) } }
    /// Dịp chụp đang chọn trên dải film. Chỉ lọc dải ô màu, không đổi màu của ảnh.
    var occasion = Occasion.all { didSet { if occasion != oldValue { Haptic.tick() } } }
    private var films: [String] { occasion == .all ? allFilms : occasion.looks }
    private var allFilms: [String] { var first = [Catalog.looks[0].id]; for id in (pins["film"] ?? []) + suits where !first.contains(id) && Catalog.looks.contains(where: { $0.id == id }) { first.append(id) }; return first + Catalog.looks.map(\.id).filter { !first.contains($0) } }
    var stripIndex: Int { strip.firstIndex(of: tab == .film ? look : cam) ?? 0 }
    func name(_ id: String) -> String { tab == .film ? Catalog.look(id).title : Catalog.cam(id)?.title ?? "" }
    func params(for id: String, reroll: Bool = false) -> Params {
        var q = p
        if tab == .film { q.use(look: Catalog.look(id)) } else if let c = Catalog.cam(id) { q.use(camera: c, reroll: reroll) }
        return q
    }
    func choose(_ id: String) { let same = id == cam && tab == .cam; p = params(for: id, reroll: same); Haptic.tap(); commit(fade: true); tipPin() }
    /// Chỉ mách một lần, sau khi đã thử vài màu.
    private func tipPin() {
        let d = UserDefaults.standard, n = d.integer(forKey: "thumau") + 1; if n > 6 { return }
        d.set(n, forKey: "thumau"); if n == 6 && pins.isEmpty { flash("Thích màu nào thì giữ vào ô màu đó để ghim lên đầu.") }
    }

    // MARK: mở ảnh

    func open(_ url: URL, sample: Bool = false, restore: Params? = nil, camera: String? = nil, portrait: Bool = false, loose fresh: Bool = false) { reopen(url, sample: sample, restore: restore, camera: camera, portrait: portrait, loose: fresh, []) }
    private func reopen(_ url: URL, sample: Bool = false, restore: Params?, camera: String? = nil, portrait: Bool = false, loose fresh: Bool, _ kept: [Filmed]) {
        if loose, let s = source, s.url != url { rescue(s, p) }; loose = false; if lastShot?.url != url { lastShot = nil }
        waitID += 1; dropFilm(); loadID += 1; let id = loadID, began = Date()
        busy = Photo.isRaw(url) ? "Đang rửa file RAW…" : "Đang mở ảnh…"; saved = nil
        Task {
            var peeked = false
            do {
                let work = Task { try await awake(.userInitiated) { try Photo.open(url) } }
                // file RAW và ảnh rất lớn cần thời gian giải nén: hiện bản xem trước có sẵn trong file
                let shot = restore == nil ? nil : Self.shot(of: url)      // mở lại bài đang làm: hiện ngay ảnh đã chỉnh chụp lúc rời app
                if !sample, let q = await Task.detached(priority: .userInitiated, operation: { shot.flatMap { try? Photo.open($0) } ?? Photo.peek(url) }).value, id == loadID { stage?.load(q, peek: true); peeked = true }
                let s = try await work.value
                guard id == loadID else { return }
                if !sample { Self.clean(keeping: held.union([url.lastPathComponent])) }; loose = camera != nil || fresh
                source = s; early = nil; shotOf = nil; beautyTurn = -1; filmed = restore == nil ? [] : kept; subject = nil; touched = [:]; finding?.cancel(); finding = nil; isRaw = s.isRaw; isSample = sample; hasPhoto = true; busy = restore == nil ? "Đang cân sáng và màu…" : peeked ? "Đang mở ảnh…" : nil; let hold = restore != nil && peeked
                var q = restore ?? Params()
                if restore == nil { q.use(camera: Catalog.cam(camera ?? p.cam) ?? Catalog.cams[0]); q.lk = p.lk + 1; if portrait { q.bo = 0.66 } }
                // đặt ngay thông số của ảnh mới, để ảnh không hiện tạm theo khung cắt của ảnh trước
                p = q; last = q; past = []; ahead = []; publish()      // dải máy ảnh và thanh kéo theo ảnh mới ngay, không đợi đọc cảnh xong
                if !hold { stage?.load(s) }
                let base = q
                let r = try await awake(.userInitiated, whole: true) { Self.prepare(s, base, light: restore == nil) }
                guard id == loadID else { return }
                if restore == nil { p = r; last = r; past = []; ahead = [] }; if tab == .blur { findSubject() }; hasPerson = s.scene.hasPerson; suggested = sample ? "" : Auto.suggest(s.scene); suits = sample ? [] : Auto.suits(s.scene); busy = nil
                publish(); if hold { stage?.swapIn(s) } else { stage?.ready() }; Pace.open = Date().timeIntervalSince(began); persist(); makeThumbs(s, r, id)
                // tính sẵn chủ thể và xa gần lúc rảnh, để mở Xóa phông là dùng được ngay
                Task { try? await Task.sleep(for: .seconds(1)); if id == loadID { early = Task.detached(priority: .medium) { _ = s.focusSubject().matte([]) } } }
            } catch {
                if id == loadID { busy = nil; if peeked, let old = source { stage?.load(old); stage?.ready() }; refill(id); flash((error as? LocalizedError)?.errorDescription ?? "Không đọc được ảnh này.") }
            }
        }
    }

    @ObservationIgnored private var waitID = 0
    /// Đã chọn trong thư viện: đóng bảng chọn ngay và báo đang lấy, vì file nằm trên iCloud có thể mất lâu mới tải xong.
    func fetching(film: Bool) -> Int { waitID += 1; busy = film ? "Đang lấy video…" : "Đang lấy ảnh…"; return waitID }
    /// File đã về. Trong lúc chờ mà đã mở ảnh khác thì bỏ file này.
    func fetched(_ url: URL?, film: Bool, _ id: Int) {
        guard id == waitID else { if let url { try? FileManager.default.removeItem(at: url) }; return }
        guard let url else { busy = nil; flash(film ? "Không đọc được video này." : "Không lấy được ảnh từ thư viện."); return }
        if film { openFilm(url) } else { open(url) }
    }

    @ObservationIgnored private var merging: Task<Void, Never>?
    /// Thôi gộp video đang dở, trả lại chế độ tự khóa màn hình.
    private func dropFilm() { if merging == nil { return }; merging?.cancel(); merging = nil; UIApplication.shared.isIdleTimerDisabled = false }
    /// Gộp một video thành ảnh phơi sáng rồi mở ra chỉnh như ảnh thường. `url` là bản chép tạm, làm xong thì xóa.
    func openFilm(_ url: URL) {
        guard Store.shared.need() else { try? FileManager.default.removeItem(at: url); return }      // video thành ảnh phơi sáng thuộc Pro
        waitID += 1; dropFilm(); loadID += 1; let id = loadID; busy = "Đang gộp video…"
        UIApplication.shared.isIdleTimerDisabled = true      // video dài gộp lâu, màn hình tự khóa thì GPU bị dừng
        merging = Task {
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                let work = Task.detached(priority: .userInitiated) { [weak self] in
                    try await LongFilm.merge(url) { v in Task { @MainActor in if let self, id == self.loadID, self.busy != nil { self.busy = tr("Đang gộp video…") + " \(Int(v * 100))%" } } }
                }
                let u = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                defer { try? FileManager.default.removeItem(at: u) }
                guard id == loadID else { return }
                open(try Self.keep(u))
            } catch { if id == loadID { dropFilm(); busy = nil; refill(id); flash((error as? LocalizedError)?.errorDescription ?? "Không đọc được video này.") } }
        }
    }

    /// Đọc cảnh, tách chủ thể nếu cần, rồi cân sáng cho ảnh mới.
    nonisolated private static func prepare(_ s: Source, _ base: Params, light: Bool) -> Params {
        Photo.analyse(s); var q = base; if q.focus != nil { _ = s.focusSubject().matte(q.bs) }
        if light { Auto.light(&q, s.scene); Auto.faces(&q, s, Renderer()); Auto.skin(&q, s, Renderer()) }
        return q
    }

    // MARK: ảnh chụp bằng máy ảnh của app

    /// Ảnh vừa chụp còn chưa lưu lần nào. Mở ảnh khác thì app tự lưu nó, không để mất.
    @ObservationIgnored private var loose = false
    @ObservationIgnored private var line: Task<Void, Never>?
    @ObservationIgnored private var held: Set<String> = []
    @ObservationIgnored private var roll = 0
    @ObservationIgnored private var rests: [String: UIBackgroundTaskIdentifier] = [:]
    /// Chụp liên tiếp: số ảnh đang tráng và ảnh tráng xong gần nhất.
    private(set) var rolling = 0
    @ObservationIgnored private(set) var rescued = 0      // số ảnh app đã tự lưu hộ, cho bài thử
    private(set) var lastShot: (url: URL, p: Params, thumb: UIImage)?

    /// Chụp liên tiếp: tráng ở phía sau rồi lưu vào Ảnh, từng tấm một để không tốn bộ nhớ.
    func develop(_ u: URL, camera: String, portrait: Bool, tries: Int = 0) {
        var q = Params(); q.use(camera: Catalog.cam(camera) ?? Catalog.cams[0]); roll += 1; q.lk = p.lk + roll; if portrait { q.bo = 0.66 }
        let base = q, f = format, before = line; rolling += 1; held.insert(u.lastPathComponent)
        let n = u.lastPathComponent; Self.queued[n] = [camera, portrait ? "1" : "0", "\(tries)"]; rests[n] = UIApplication.shared.beginBackgroundTask { [weak self] in self?.letGo(n) }      // rời app ngay sau khi chụp thì vẫn lưu nốt
        line = Task {
            await before?.value
            for _ in 0..<80 where busy != nil { try? await Task.sleep(for: .milliseconds(250)) }      // nhường cho ảnh đang mở
            do {
                if tries > 1 { throw PhotoError.save }      // đã hai lần dở dang: thôi tráng, lưu ảnh gốc cho chắc
                let r = try await awake(.utility, asleep: { self.letGo(n) }) { () -> (URL, Params, CGImage?) in
                    let s = try Photo.open(u), q = Self.prepare(s, base, light: true)
                    return (try Self.burn(s, q, f), q, Renderer().still(s, q, maxSide: 320).flatMap { Photo.cgImage($0) })
                }
                try await Self.toLibrary(r.0); try? FileManager.default.removeItem(at: r.0)
                if let i = r.2 { lastShot = (u, r.1, UIImage(cgImage: i)) }
            } catch {
                do { try await Self.toLibrary(u); flash("Chưa tráng được ảnh, đã lưu ảnh gốc vào Ảnh.") } catch { flash("Chưa lưu được ảnh vừa chụp.") }
            }
            rolling -= 1; held.remove(n); Self.queued[n] = nil; letGo(n)
        }
    }
    /// Những tấm chụp liên tiếp còn chờ tráng, ghi lại để app bị tắt giữa chừng thì lần mở sau làm nốt.
    private static var queued: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: "chotrang") as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "chotrang") }
    }
    private func resume() {
        for (n, v) in Self.queued.sorted(by: { $0.key < $1.key }) {
            let u = Self.folder.appendingPathComponent(n); guard v.count == 3, FileManager.default.fileExists(atPath: u.path) else { Self.queued[n] = nil; continue }
            develop(u, camera: v[0], portrait: v[1] == "1", tries: (Int(v[2]) ?? 0) + 1)
        }
    }
    /// Trả lại quyền chạy nền, cả khi hệ thống báo hết giờ, nếu không app sẽ bị tắt.
    private func letGo(_ n: String) { if let t = rests.removeValue(forKey: n) { UIApplication.shared.endBackgroundTask(t) } }
    /// Mở tấm vừa chụp để chỉnh tiếp. Tấm này đã nằm trong Ảnh rồi.
    func openLast() { if let l = lastShot { open(l.url, restore: l.p) } }

    private func rescue(_ s: Source, _ q: Params) {
        guard let n = s.url?.lastPathComponent else { return }
        let f = format, before = line, free = Store.shared.unlocked || Store.shared.proParts(q, photo: loadID).isEmpty; held.insert(n)
        line = Task {
            await before?.value
            for _ in 0..<80 where busy != nil { try? await Task.sleep(for: .milliseconds(250)) }      // nhường cho ảnh mới mở xong đã
            let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if !free, ok == .authorized || ok == .limited, let u = s.url {      // ảnh đang thử máy hay màu Pro mà chưa mua: giữ hộ ảnh gốc, không để mất
                if (try? await Self.toLibrary(u)) != nil { rescued += 1; flash("Đã tự lưu ảnh gốc vừa chụp vào Ảnh.") }
            } else if ok == .authorized || ok == .limited, let u = try? await awake(.utility, { try Self.burn(s, q, f) }) {
                if (try? await Self.toLibrary(u)) != nil { rescued += 1; flash("Đã tự lưu ảnh vừa chụp vào Ảnh.") }
                try? FileManager.default.removeItem(at: u)
            }
            held.remove(n)
        }
    }
    /// Tráng ra file có tên riêng, để việc dọn file cũ của nút Lưu không xóa nhầm.
    nonisolated private static func burn(_ s: Source, _ q: Params, _ f: Photo.Format) throws -> URL {
        let r = try Photo.export(s, q, f), out = r.url.deletingLastPathComponent().appendingPathComponent("chup-\(UUID().uuidString)").appendingPathExtension(r.url.pathExtension)
        try FileManager.default.moveItem(at: r.url, to: out); return out
    }

    func auto() {
        guard let s = source else { return }; var q = p; busy = "Đang cân sáng và màu…"
        Task {
            q = await Task.detached { var r = q; Auto.light(&r, s.scene); Auto.faces(&r, s, Renderer()); Auto.skin(&r, s, Renderer()); return r }.value
            busy = nil; let c = p; p = q; p.turn = c.turn; p.flip = c.flip; Haptic.done(); commit(fade: true)
        }
    }

    private(set) var beautyTurn = -1                  // lần bấm "Tự động" thứ mấy trên ảnh này
    /// Một chạm chỉnh cả ảnh cho đẹp. Bấm tiếp để xem kiểu khác cũng hợp với ảnh.
    func beautify() {
        guard let s = source, busy == nil else { return }
        beautyTurn += 1; let n = beautyTurn, old = unfilmed(p), began = Date(); busy = "Đang chỉnh cho đẹp…"; Haptic.tap()
        Task {
            let sooner = early, made = await Task.detached(priority: .userInitiated) { () -> (Params, Subject?) in
                var r = old, found: Subject?
                if n == 0, old.bo < 0.005 { await sooner?.value; found = Self.soften(&r, s, 0.4) }      // Sang chọn mức vừa: nền mờ rõ mà vẫn nhận ra khung cảnh
                Auto.beauty(&r, s, Renderer(), turn: n); return (r, found)
            }.value
            busy = nil; guard s === source else { return }; Pace.auto = Date().timeIntervalSince(began)
            let q = made.0, blurred = q.bo > old.bo; if let k = made.1, subject == nil { subject = k }
            p = q; Store.shared.autoGift = (loadID, q.look); if tab == .cam { tab = .film }; Haptic.done(); commit(fade: true); flash(tr(blurred ? "Màu %@, đã xóa phông. Chạm lần nữa để đổi màu." : "Màu %@. Chạm lần nữa để đổi màu.", Catalog.look(q.look).title))
        }
    }

    // MARK: đậm chất film

    /// Mỗi lần bật thì giữ lại thông số trước đó và thông số máy đặt, để tắt là trả đúng. `Params.phim` chỉ vào đây, nên hoàn tác và làm lại vẫn khớp.
    private struct Filmed: Codable { var old: Params, made: Params }
    @ObservationIgnored private var filmed: [Filmed] = []
    var isFilmed: Bool { now.phim > 0 && now.phim <= filmed.count }
    private func unfilmed(_ q: Params) -> Params { q.phim > 0 && q.phim <= filmed.count ? q.without(filmed[q.phim - 1].made, back: filmed[q.phim - 1].old) : q }
    /// Một chạm cho ảnh ra chất film: màu, hạt, góc tối, lọt sáng, ngày, viền, có chủ thể thì xóa phông nhẹ. Chạm lại là tắt.
    func filmify() {
        guard let s = source, busy == nil else { return }
        if isFilmed { p = unfilmed(p); Haptic.tap(); commit(fade: true); flash("Đã tắt Đậm chất film"); return }
        let old = p; busy = "Đang làm đậm chất film…"; Haptic.tap()
        Task {
            let sooner = early, made = await Task.detached(priority: .userInitiated) { () -> (Params, Subject?) in
                var r = old, found: Subject?
                if old.bo < 0.005 { await sooner?.value; found = Self.soften(&r, s, 0.3) }
                Auto.film(&r, s, Renderer()); return (r, found)
            }.value
            busy = nil; guard s === source else { return }
            var q = made.0; if let k = made.1, subject == nil { subject = k }
            var base = old; base.phim = 0; q.phim = filmed.count + 1; filmed.append(Filmed(old: base, made: q))
            p = q; Store.shared.autoGift = (loadID, q.look); Haptic.done(); commit(fade: true); flash("Đậm chất film. Chạm lại để tắt.")
        }
    }
    /// Chân dung, hoa, thú cưng chụp gần thì xóa phông luôn, như chụp bằng ống kính mở lớn. Ảnh đông người thì để nguyên.
    nonisolated private static func soften(_ r: inout Params, _ s: Source, _ bo: Float) -> Subject? {
        if s.scene.faces.count > 3 { return nil }
        let k = s.focusSubject(); if k.isCloseUp || k.hasSubject { r.bo = bo; _ = k.matte([]) }
        return k
    }

    /// Mở ảnh mới không được, ở lại ảnh cũ: dựng nốt các ô màu của ảnh cũ còn dở lúc nãy.
    private func refill(_ id: Int) { if let s = source, hasPhoto { makeThumbs(s, p, id) } }
    /// Ảnh thu nhỏ cho hai dải máy ảnh và film. Những ô đang nằm trên màn hình làm trước, gấp; phần còn lại làm lúc rảnh.
    private func makeThumbs(_ s: Source, _ base: Params, _ id: Int) {
        thumbs = [:]; plain = nil; let film = tab == .film, cams = cameras, looks = allFilms, mine = styles, near = 6
        Task.detached(priority: .userInitiated) {
            if let g = Photo.cgImage(s.texture, maxSide: 180) { let u = UIImage(cgImage: g); await MainActor.run { if id == self.loadID { self.plain = u } } }
            let C: [(String, Params)] = cams.compactMap { Catalog.cam($0) }.map { c in var q = base; q.use(camera: c); return ("c" + c.id, q) }
            let L: [(String, Params)] = looks.map { Catalog.look($0) }.map { l in var q = base; q.use(look: l); return ("l" + l.id, q) }
            let S: [(String, Params)] = mine.map { k in var q = base; Self.dress(&q, k.p); return ("s" + k.id, q) }
            let a = film ? L : S + C, b = film ? S + C : L, soon = Array(a.prefix(near)) + Array(b.prefix(near)), later = Array(a.dropFirst(near)) + Array(b.dropFirst(near))
            await self.draw(soon, s, id)
            Task.detached(priority: .utility) { await self.draw(later, s, id) }
        }
    }
    nonisolated private func draw(_ jobs: [(String, Params)], _ s: Source, _ id: Int) async {
        let r = Renderer(); r.plainFX = true; var batch: [String: UIImage] = [:]
        for (i, j) in jobs.enumerated() {
            // người dùng vừa bấm Tự động hay Lưu, hoặc tay đang kéo trên ảnh, thì nhường máy, xong việc đó mới vẽ ô tiếp
            while await MainActor.run(body: { id == self.loadID && (self.busy != nil || self.stage?.handling == true) }) { try? await Task.sleep(for: .milliseconds(120)) }
            var q = j.1; q.ratio = 1; q.turn = 0; q.ang = 0; q.cz = 1; q.frame = 0; q.date = false; q.dust = 0; q.bo = 0     // ô nhỏ không cần xóa phông, khỏi phải chờ tách chủ thể
            autoreleasepool { if let t = r.still(s, q, maxSide: 180, flat: true), let g = Photo.cgImage(t) { batch[j.0] = UIImage(cgImage: g) } }
            if i % 3 == 2 || i == jobs.count - 1 {
                let b = batch; batch = [:]
                if !(await MainActor.run { () -> Bool in if id != self.loadID { return false }; self.thumbs.merge(b) { $1 }; return true }) { return }     // đã mở ảnh khác
            }
        }
    }

    // MARK: nhớ bài đang làm

    nonisolated private static let folder: URL = { let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("dang-lam", isDirectory: true); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    /// Chép file gốc vào kho riêng của app để lưu đủ độ phân giải về sau.
    nonisolated static func keep(_ url: URL) throws -> URL {
        let fm = FileManager.default, ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased(), out = folder.appendingPathComponent("anh-\(Int(Date().timeIntervalSince1970 * 1000)).\(ext)")
        try fm.copyItem(at: url, to: out)
        return out
    }
    /// Dọn file gốc của các ảnh trước, chỉ gọi khi ảnh mới đã mở được.
    nonisolated private static func clean(keeping names: Set<String>) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("anh-") && !names.contains(f.lastPathComponent) { try? fm.removeItem(at: f) }
    }
    nonisolated private static func shot(of u: URL) -> URL? { let v = u.appendingPathExtension("xem.jpg"); return FileManager.default.fileExists(atPath: v.path) ? v : nil }
    @ObservationIgnored private var shotOf: Params?
    /// Rời app thì chụp lại ảnh đang chỉnh, để lần sau mở lên là thấy ngay.
    func rest() {
        guard !isSample, busy == nil, let s = source, let u = s.url, u.path.hasPrefix(Self.folder.path), shotOf != p else { return }
        let q = p; shotOf = q
        Task.detached(priority: .userInitiated) {
            guard let t = Renderer().still(s, q, maxSide: 1400), let i = Photo.ciImage(t) else { return }
            try? Photo.ci.writeJPEGRepresentation(of: i, to: u.appendingPathExtension("xem.jpg"), colorSpace: Photo.p3, options: [:])
        }
    }
    private struct Session: Codable { var file: String, p: Params, loose: Bool?, films: [Filmed]? }
    private func persist() {
        if saved != nil { saved = nil }      // ảnh đã đổi: nút chia sẻ không được gửi nhầm bản cũ
        remember()
    }
    private func remember() {
        guard !isSample, let u = source?.url, u.path.hasPrefix(Self.folder.path) else { return }
        let d = Session(file: u.lastPathComponent, p: p, loose: loose, films: filmed), out = Self.folder.appendingPathComponent("bai.json")
        Self.book.async { try? JSONEncoder().encode(d).write(to: out, options: .atomic) }
    }
    /// Ghi lần lượt. Ghi song song thì bản cũ có thể ghi sau, đè lên bản mới.
    private static let book = DispatchQueue(label: "bai", qos: .utility)
    func start() {
        if hasPhoto || busy != nil { return }
        resume()
        if let d = try? Data(contentsOf: Self.folder.appendingPathComponent("bai.json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let file = o["file"] as? String, let q = Params.restore(o["p"] as? [String: Any] ?? [:]) {
            let u = Self.folder.appendingPathComponent(file); if FileManager.default.fileExists(atPath: u.path) {
                let kept = (o["films"] as? [[String: Any]] ?? []).compactMap { f in (f["old"] as? [String: Any]).flatMap(Params.restore).flatMap { a in (f["made"] as? [String: Any]).flatMap(Params.restore).map { Filmed(old: a, made: $0) } } }
                reopen(u, restore: q, loose: o["loose"] as? Bool ?? false, kept); return
            }
        }
        if let u = Bundle.main.url(forResource: "mau", withExtension: "jpg") { open(u, sample: true) }
    }

    // MARK: lưu

    /// Số lần app bị đưa ra nền.
    private static var left = 0
    private static let watchLeaving = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { left += 1 } }
    /// Làm một việc cần GPU. Người dùng rời app giữa chừng thì iOS cắt GPU và việc đó hỏng: đợi họ quay lại rồi làm lại từ đầu, thay vì báo lỗi.
    /// `whole`: việc không báo lỗi khi mất GPU mà chỉ ra kết quả thiếu, nên cứ rời app là làm lại.
    private func awake<T>(_ rank: TaskPriority, whole: Bool = false, asleep: () -> Void = {}, _ work: @escaping () throws -> T) async throws -> T {
        _ = Self.watchLeaving
        while true {
            if UIApplication.shared.applicationState == .background { asleep(); while UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .milliseconds(300)) } }
            let n = Self.left
            do { let r = try await Task.detached(priority: rank) { try work() }.value; if !whole || n == Self.left { return r } } catch { if n == Self.left { throw error } }
        }
    }
    nonisolated private static func toLibrary(_ u: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: u, options: nil) }
    }

    func save() {
        guard let s = source, busy == nil else { return }
        guard Store.shared.allowsSave(p, photo: loadID) else { return }      // ảnh có phần Pro mà chưa mua: mở màn hình mua (khóa đang tắt)
        busy = "Đang tráng ảnh…"; let q = p, f = format, id = loadID, turn = waitID
        // trong lúc lưu mà đã mở ảnh khác thì không đụng vào trạng thái của ảnh mới
        func free() { if turn == waitID { busy = nil } }
        let pass = "luu-\(UUID().uuidString)"; rests[pass] = UIApplication.shared.beginBackgroundTask { [weak self] in self?.letGo(pass) }      // rời app ngay khi vừa tráng xong thì vẫn kịp ghi vào Ảnh
        Task {
            defer { letGo(pass) }
            do {
                // hỏi quyền trước, để không phải chờ tráng ảnh xong mới thấy bảng hỏi
                let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly), began = Date()
                let r = try await awake(.userInitiated, asleep: { self.letGo(pass) }) { let r = try Photo.export(s, q, f); Photo.sweep(keeping: r.url); return r }
                Pace.save = Date().timeIntervalSince(began); keepStyle(q); if id == loadID { if p == q { saved = r.url }; ahead = []; canRedo = false }
                guard ok == .authorized || ok == .limited else { free(); flash("Chưa được phép lưu vào Ảnh. Bấm nút chia sẻ để lưu cách khác."); return }
                try await Self.toLibrary(r.url)
                if s === source { loose = false; remember() }; free(); Haptic.done(); flash(tr("Đã lưu vào Ảnh, %@ × %@", "\(r.w)", "\(r.h)"))
            } catch { free(); flash((error as? PhotoError)?.errorDescription ?? PhotoError.save.errorDescription!) }
        }
    }

    @ObservationIgnored private var toastTask: Task<Void, Never>?
    func flash(_ t: String) {
        toast = tr(t); toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(2.6)); if !Task.isCancelled { toast = nil } }
    }
}

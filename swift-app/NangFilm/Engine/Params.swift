import Foundation
import simd

/// Mọi thông số chỉnh ảnh. Tên trường giữ như bản web để so màu và chuyển dữ liệu dễ dàng.
struct Params: Codable, Equatable {
    var cam = "nang", look = "amban"
    var phim = 0                 // đang bật "Đậm chất film" lần thứ mấy trên ảnh này, 0 = tắt. Không đổi gì tới màu.
    var amt: Float = 0.85, neg: Float = 0.45, ana: Float = 0.45
    // ánh sáng
    var exp: Float = 0, con: Float = 0, hi: Float = 0, sh: Float = 0, wh: Float = 0, bk: Float = 0
    var warm: Float = 0, tint: Float = 0, sat: Float = 0, dh: Float = 0, nr: Float = 0, pop: Float = 0
    var aw: Float = 0
    // da
    var smooth: Float = 0, bright: Float = 0, rosy: Float = 0, even: Float = 0, heal: Float = 0
    // hiệu ứng
    var deep: Float = 0, shp: Float = 0.1, depth: Float = 0.5, grain: Float = 0.18, vig: Float = 0.24, hal: Float = 0.1
    var push: Float = 0, bm: Float = 0, fd: Float = 0, gz: Float = 0.25, leak: Float = 0
    // thân máy
    var dust: Float = 0.2, fringe: Float = 0, flash: Float = 0, lks: Float = 0.25, lk = 1, fe: Float = 0, pr: Float = 0
    var date = true, ds = 0, frame = 0, cap = ""
    var day: Double = 0          // ngày in lên ảnh: 0 = hôm nay, -1 = ngày chụp, còn lại = ngày tự chọn (giây từ 1970)
    // vùng sáng đặt bằng tay
    var rx: Float = 0.5, ry: Float = 0.45, rr: Float = 0, rex: Float = 0, rwm: Float = 0, rsat: Float = 0, rinv = false
    // xóa phông: độ mờ, đốm sáng, vật được chọn, điểm nét theo ảnh gốc (-1 = theo chủ thể)
    var bo: Float = 0, boh: Float = 0.5, bs: [Int] = [], bx: Float = -1, by: Float = -1
    var bl = 0                   // ống kính, xem Lens
    var mem: Float = 0           // ống kính cũ: chi tiết nhỏ mềm đi, do nút Đậm chất film đặt
    var soft: Float = 0          // ống nhựa máy dùng một lần: mềm cả mảng, mạnh ở góc và cảnh xa, do máy ảnh đặt (cams.json "soft")
    var toc: Float = 0           // gỡ ánh lam trên tóc đen, do nút Đậm chất film đặt khi có mặt người
    var lop: Float = 0           // tách lớp gần, giữa, xa bằng sáng tối và màu
    // cắt
    var turn = 0, flip = false, ratio = 0, ang: Float = 0, cz: Float = 1, cx: Float = 0, cy: Float = 0
    var fr: Float = 0            // tỉ lệ ngang trên cao khi cắt tự do, chỉ dùng khi ratio là Ratio.free
    // từng màu, đường cong, tông màu
    var qs = [Float](repeating: 0, count: 8), qk = [Float](repeating: 0, count: 8), ql = [Float](repeating: 0, count: 8)
    var sk: Float = 0            // máy tự hạ độ đậm cam của da cho hợp với màu film, không hiện ở thẻ Màu
    var cvs = Curves()
    var sc: Float = 0.6, sa: Float = 0, hc: Float = 0.1, ha2: Float = 0
    var pw: Float = 0            // độ trắng của giấy ảnh do nút Tự động đặt, 0 = theo film
    // mặt người: tâm, bán kính, bù sáng, mắt và miệng
    var fcg: [[Float]] = []

    var focus: Focus? { bo > 0.005 ? Focus(bo: bo, boh: boh, bs: bs, bx: bx, by: by, bl: bl) : nil }
    struct Focus: Equatable { var bo, boh: Float, bs: [Int], bx, by: Float, bl: Int }

    /// Đọc bài lưu từ bản app cũ hơn: thông số nào chưa có thì lấy mặc định.
    static func restore(_ o: [String: Any]) -> Params? {
        guard let d = try? JSONEncoder().encode(Params()), var all = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        for (k, v) in o where all[k] != nil { all[k] = v }
        return (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(Params.self, from: $0) }
    }

    /// Bỏ một lượt chỉnh tự động: thông số nào vẫn đúng như máy đặt (`made`) thì về mức trước đó (`old`), thông số người dùng đã tự đổi sau đấy thì giữ.
    func without(_ made: Params, back old: Params) -> Params {
        var now = self; now.sk = made.sk; now.phim = made.phim      // sk do máy tự đo lại ở luồng nền, không phải người dùng đổi
        if now == made { return old }
        func dict(_ p: Params) -> [String: Any] { (try? JSONEncoder().encode(p)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:] }
        let n = dict(now), m = dict(made); var r = dict(old)
        for (k, v) in n where (v as? NSObject) != (m[k] as? NSObject) { r[k] = v }
        var q = Params.restore(r) ?? old; q.sk = old.sk; q.phim = 0; return q
    }

    struct Curves: Codable, Equatable {
        static let id: [Float] = [0, 0.25, 0.5, 0.75, 1]
        var m = Curves.id, r = Curves.id, g = Curves.id, b = Curves.id
    }

    /// Chỉ những thông số nằm trong bảng màu 3D.
    var lutKey: LutKey { LutKey(look: look, amt: amt, neg: neg, push: push, deep: deep, qs: qs, qk: qk, ql: ql, sk: sk, cvs: cvs, sc: sc, sa: sa, hc: hc, ha2: ha2, pw: pw) }
    struct LutKey: Equatable {
        var look: String, amt, neg, push, deep: Float, qs, qk, ql: [Float], sk: Float, cvs: Curves, sc, sa, hc, ha2, pw: Float
    }
}

/// Chữ trên màn hình viết bằng tiếng Việt ngay trong code; máy đặt ngôn ngữ khác thì lấy bản tiếng Anh ở en.lproj.
/// Tools/ngon_ngu.py kiểm tra không sót chữ nào. Text("chữ viết thẳng") thì SwiftUI tự tra, chữ đi qua biến mới cần gọi hàm này.
func tr(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: s, table: nil) }
func tr(_ s: String, _ a: CVarArg...) -> String { String(format: tr(s), arguments: a) }

enum Ratio {
    static let all: [(name: String, value: Float)] = [("Gốc", 0), ("1:1", 1), ("4:5", 0.8), ("3:4", 0.75), ("2:3", 2.0 / 3), ("9:16", 0.5625), ("16:9", 16.0 / 9), ("3:2", 1.5), ("Tự do", 0)]
    static let free = 8
    static let order = [0, free] + Array(1..<free)       // thứ tự nút; số của từng tỉ lệ thì giữ nguyên để đọc được bài cũ
    static func value(_ p: Params) -> CGFloat { p.ratio == free ? CGFloat(p.fr) : all.indices.contains(p.ratio) ? CGFloat(all[p.ratio].value) : 0 }
}

struct Look: Decodable, Identifiable {
    let id, n, d: String
    var title: String { tr(n) }
    let p, c: Float
    let l, y, g: [Float]
    let s, m: Float
    let a, h: [Float]
    let bw, gr, v, ha, dp: Float
    let cv, hs, hk, hl: [Float]
    let bn: Float
    let bt: [Float]?
    let skp: Float
    let gz: Float?     // cỡ hạt riêng của film
    let nt: Float?     // gỡ sắc ám ở chỗ xám trắng
    let ph: Int?       // số thứ tự bảng màu dựng từ số liệu film thật, trong phim.bin
}

struct Camera: Decodable, Identifiable {
    let id, n, d: String
    var title: String { tr(n) }
    let k: [String]
    let p: Int
    let s: Settings
    struct Settings: Decodable {
        var look: String
        var amt, neg, grain, vig, hal, ana, dust, fringe, flash, lks, shp, warm, even, gz, mem, soft: Float?
        var date: Bool?
        var ds, frame: Int?
    }
}

enum Catalog {
    static let looks: [Look] = load("looks")
    static let cams: [Camera] = load("cams")
    static var folder: URL?
    private static func load<T: Decodable>(_ name: String) -> [T] {
        let url = folder?.appendingPathComponent(name + ".json") ?? Bundle.main.url(forResource: name, withExtension: "json")!
        return try! JSONDecoder().decode([T].self, from: Data(contentsOf: url))
    }
    /// Bảng màu dựng từ số liệu các hãng phim công bố (độ nhạy từng lớp, đường cong, thuốc nhuộm, giấy in).
    /// Mỗi màu film một bảng 33 x 33 x 33, ba byte một điểm, đỏ chạy nhanh nhất.
    static let film: [UInt8] = {
        guard let url = folder?.appendingPathComponent("phim.bin") ?? Bundle.main.url(forResource: "phim", withExtension: "bin"),
              let d = try? Data(contentsOf: url) else { return [] }
        if d.prefix(4) != Data([0xFD, 0x37, 0x7A, 0x58]) { return [UInt8](d) }      // bảng chưa nén
        guard let p = try? (d as NSData).decompressed(using: .lzma) else { return [] }
        // tệp chỉ ghi phần chênh giữa hai lớp lam liền nhau, cộng dồn lại (tràn số là cố ý)
        var o = [UInt8](p as Data); let layer = 33 * 33 * 3, table = layer * 33
        for i in o.indices where i % table >= layer { o[i] = o[i] &+ o[i - layer] }
        return o
    }()
    static func look(_ id: String) -> Look { looks.first { $0.id == id } ?? looks[0] }
    static func cam(_ id: String) -> Camera? { cams.first { $0.id == id } }
}

extension Params {
    /// Đổi máy ảnh: như useCam() của bản web. Các chỉnh ánh sáng riêng của ảnh được giữ lại.
    mutating func use(camera c: Camera, reroll: Bool = false) {
        let d = Params(), s = c.s
        if reroll { lk += 1 }
        cam = c.id; look = s.look; mem = s.mem ?? 0; soft = s.soft ?? 0      // máy film có mem: hạ nổi khối vùng nhỏ và hạt mịn như nút Đậm chất film (đoán mù vòng 21: máy ảnh bị bắt 30/44)
        amt = s.amt ?? amt; grain = s.grain ?? grain; vig = s.vig ?? vig; hal = s.hal ?? hal; ana = s.ana ?? ana
        dust = s.dust ?? dust; fringe = s.fringe ?? fringe; flash = s.flash ?? flash; lks = s.lks ?? lks
        shp = max(s.shp ?? d.shp, 0.13); neg = s.neg ?? 0; even = s.even ?? 0; gz = s.gz ?? 0.25
        // máy lạnh như CCD cộng thêm độ lạnh vào cân trắng tự động
        warm = s.warm.map { aw + $0 } ?? aw
        date = s.date ?? false; ds = s.ds ?? ds; frame = s.frame ?? 0
        fe = 0; pr = 0; bm = 0; fd = 0; dh = 0; phim = 0; clearAuto()
        depth = Catalog.look(look).dp
    }
    /// Bỏ những thứ chỉ nút Tự động mới đặt, để máy ảnh hay film khác ra đúng màu của nó.
    private mutating func clearAuto() { pw = 0; sa = 0; ha2 = 0; if qs[1] == -0.1 && qs[2] == -0.3 { qs[1] = 0; qs[2] = 0 }; if qk[6] == -0.5 && qs[6] == -0.45 { qk[6] = 0; qs[6] = 0 }; if qk[5] == -0.3 && qs[5] == -0.2 { qk[5] = 0; qs[5] = 0 }; if bk == 0.15 { bk = 0 } }
    mutating func use(look f: Look) {
        if let g = f.gz { gz = g } else if Catalog.look(look).gz != nil { gz = Params().gz }     // rời film hạt to thì trả lại cỡ hạt thường
        look = f.id; grain = f.gr; vig = f.v; hal = f.ha; depth = f.dp; clearAuto()
    }
}

extension Params {
    /// Chụp bằng một máy ("nang") hay bằng một màu film chọn trong máy ảnh ("l:<id>").
    mutating func use(shot id: String) { if id.hasPrefix("l:") { use(look: Catalog.look(String(id.dropFirst(2)))) } else { use(camera: Catalog.cam(id) ?? Catalog.cams[0]) } }
}

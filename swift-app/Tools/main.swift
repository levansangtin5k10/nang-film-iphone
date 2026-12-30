// Công cụ dòng lệnh chạy trên máy Mac để so màu: dựng ảnh bằng đúng lõi Metal của app.
//   render <thư mục NangFilm> <việc.json>
// việc.json: [{"in": ảnh, "out": png, "p": {thông số}, "side": 1200, "auto": bool, "space": "srgb"|"p3"}]
import CoreGraphics
import Foundation
import ImageIO
import AVFoundation
import Metal

struct Job { var i, o: String, p: [String: Any], side: Double, auto: Bool, srgb: Bool }
let args = CommandLine.arguments, root = URL(fileURLWithPath: args[1])
GPU.librarySource = try! String(contentsOf: root.appendingPathComponent("Engine/Shaders.metal"), encoding: .utf8)
Catalog.folder = root.appendingPathComponent("Resources")
let list = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: Any]]
if args.count > 3 { Near.url = URL(fileURLWithPath: args[3]) }
let sw = ContinuousClock()
/// Ảnh thử có kèm bản đồ độ gần như ảnh chân dung iPhone.
func withDepth(_ u: URL, _ turn: Int) throws -> URL {
    let src = CGImageSourceCreateWithURL(u as CFURL, nil)!, img = CGImageSourceCreateImageAtIndex(src, 0, nil)!, w = 300, h = 200
    var d = [Float32](repeating: 0, count: w * h); for y in 0..<h { for x in 0..<w { d[y * w + x] = x < w / 2 ? 2 : 0.3 } }
    let data = d.withUnsafeBytes { Data($0) }, desc: [CFString: Any] = [kCGImagePropertyPixelFormat: kCVPixelFormatType_DisparityFloat32, kCGImagePropertyWidth: w, kCGImagePropertyHeight: h, kCGImagePropertyBytesPerRow: w * 4]
    let depth = try AVDepthData(fromDictionaryRepresentation: [kCGImageAuxiliaryDataInfoData: data, kCGImageAuxiliaryDataInfoDataDescription: desc])
    let out = URL(fileURLWithPath: "/tmp/gan\(turn).heic"), o = CGImageDestinationCreateWithURL(out as CFURL, "public.heic" as CFString, 1, nil)!
    CGImageDestinationAddImage(o, img, [kCGImagePropertyOrientation: turn] as CFDictionary)
    var type: NSString?; if let info = depth.dictionaryRepresentation(forAuxiliaryDataType: &type), let type { CGImageDestinationAddAuxiliaryDataInfo(o, type, info as CFDictionary) }
    CGImageDestinationFinalize(o); return out
}
func ten(_ j: [String: Any]) -> String { ((j["out"] as! String) as NSString).lastPathComponent }
// các việc của cùng một ảnh nằm liền nhau: mở và nhận diện cảnh một lần rồi dùng lại, như app vẫn làm khi đổi màu
var kept: (key: String, s: Source)?
for j in list {
    autoreleasepool {
        let srgb = j["space"] as? String == "srgb"
        Photo.p3 = CGColorSpace(name: srgb ? CGColorSpace.sRGB : CGColorSpace.displayP3)!; Photo.p3x = CGColorSpace(name: srgb ? CGColorSpace.extendedSRGB : CGColorSpace.extendedDisplayP3)!
        do {
            var input = URL(fileURLWithPath: j["in"] as! String); if let r = j["depth"] as? Int { input = try withDepth(input, r) }
            let auto = j["auto"] as? Bool ?? false, look = auto || j["scene"] as? Bool == true, dump = ["_mo0.png", "_ong1.png"].contains { (j["out"] as! String).hasSuffix($0) }     // _mo0 ghi lại mặt nạ lúc tách chủ thể, nên phải tách mới
            let key = "\(input.path) \(srgb) \(look)"; var s: Source! = !dump && kept?.key == key ? kept!.s : nil; let had = s != nil; if !had { kept = nil }
            let t0 = try sw.measure { if !had { s = try Photo.open(input) } }
            let t1 = sw.measure { if look && !had { Photo.analyse(s) } }; kept = (key, s)
            var p = Params(); p.lk = input.lastPathComponent.utf8.reduce(7) { ($0 * 31 + Int($1)) % 99_991 } + 1     // mỗi ảnh thử một vệt sáng riêng, lượt nào cũng như nhau
            if let c = j["cam"] as? String { p.use(camera: Catalog.cam(c)!) }; if let c = j["look"] as? String { p.use(look: Catalog.look(c)) }
            let t2 = sw.measure { if auto { Auto.light(&p, s.scene); Auto.faces(&p, s, Renderer()); Auto.skin(&p, s, Renderer()) } }
            Matting.dump = (j["out"] as? String).flatMap { o in ["_mo0.png", "_ong1.png"].first { o.hasSuffix($0) }.map { o.replacingOccurrences(of: $0, with: ".vien") } }
            if let n = j["film"] as? Int { _ = s.soften(&p, 0.22, people: true); Auto.film(&p, s, Renderer(), turn: n); print("  đậm chất film", Auto.mood(s.scene), p.look, "xóa phông", p.bo, s.scene.wide ? "cảnh rộng" : "", s.scene.tags.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \(Int($0.value * 100))" }.joined(separator: ", ")) }
            if let n = j["beauty"] as? Int { let t = sw.measure { Auto.beauty(&p, s, Renderer(), turn: n) }; print("  tự động", Auto.mood(s.scene), p.look, t) }
            var d = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]; for (k, v) in j["p"] as? [String: Any] ?? [:] where d[k] != nil { d[k] = v }
            p = try JSONDecoder().decode(Params.self, from: JSONSerialization.data(withJSONObject: d))
            if let u = j["nhin"] as? String {     // mặt nạ người và chỗ các khuôn mặt, để tính thử màu trên máy không có GPU
                if !s.scene.mask.isEmpty, let g = GPU.shared.r8(s.scene.mask.map { UInt8(max(0, min(1, $0)) * 255) }, 256, 256).flatMap({ Photo.cgImage($0, maxSide: 256) }), let w = CGImageDestinationCreateWithURL(URL(fileURLWithPath: u) as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w) }
                print("  mat", s.scene.faces.map { f in [f.box.minX, f.box.minY, f.box.width, f.box.height].map(Double.init) }, "loai", Auto.mood(s.scene), "canh", s.scene.tags.sorted { $0.value > $1.value }.map { "\($0.key)=\(($0.value * 100).rounded() / 100)" }.joined(separator: " "))
            }
            if j["scene"] != nil || auto, let d = try? JSONEncoder().encode(p) { print("  thongso", ten(j), String(data: d, encoding: .utf8)!) }
            if p.focus != nil { let t = sw.measure { _ = s.focusSubject().matte(p.bs) }, q = s.focusSubject(); print("  chủ thể", q.auto, "phần người", q.share, "mặt", s.scene.faces.count, "độ gần", q.depth != nil, "chân", q.matte([])?.foot ?? -1, "dải trước", q.matte([])?.lead ?? -1, t) }
            if j["matte"] != nil, let m = s.focusSubject().matte([]) { let q = s.focusSubject(); print("  số mờ d0", m.depth, "far", m.far, "open", m.open, q.open, "lead", m.lead, "foot", m.foot, "sun", q.sun, "room", q.room, "dull", q.dull) }
            if j["matte"] != nil || ten(j).hasSuffix("_mo0.png") { print("  chụp gần", s.focusSubject().isCloseUp, "cảnh", s.scene.tags.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key)=\(($0.value * 100).rounded() / 100)" }.joined(separator: " ")) }
            if let u = j["matte"] as? String, let m = s.focusSubject().matte([]), let g = Photo.cgImage(m.alpha, maxSide: 1200), let w = CGImageDestinationCreateWithURL(URL(fileURLWithPath: u) as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w) }
            // phần sáng bù cho kẽ lá (Subject.findSparks), để thử đốm sáng trên Linux
            if let u = j["matte"] as? String, let g = Photo.pixels(s.texture, maxSide: Matting.side), let t = GPU.shared.r8(Subject.findSparks(g.px, g.w, g.h), g.w, g.h), let c = Photo.cgImage(t), let w = CGImageDestinationCreateWithURL(URL(fileURLWithPath: u.replacingOccurrences(of: "_matte", with: "_tia")) as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(w, c, nil); CGImageDestinationFinalize(w) }
            if let u = j["matte"] as? String, let d = s.focusSubject().depth, let g = Photo.cgImage(d, maxSide: 1200), let w = CGImageDestinationCreateWithURL(URL(fileURLWithPath: u.replacingOccurrences(of: "_matte", with: "_gan")) as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w) }
            let r = Renderer(), side = j["side"] as? Double ?? 1200, out = URL(fileURLWithPath: j["out"] as! String)
            var t: MTLTexture!; let t3 = sw.measure { t = r.still(s, p, maxSide: side) }
            if j["export"] as? Bool == true { let e = try Photo.export(s, p, .heic); print("export", e.w, e.h, (try? Data(contentsOf: e.url).count) ?? 0, sw.measure { _ = try? Photo.export(s, p, .heic) })
                // xem lại chính file đã lưu, để chắc không có vệt nối giữa các dải
                if let q = CGImageSourceCreateWithURL(e.url as CFURL, nil), let g = CGImageSourceCreateThumbnailAtIndex(q, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1800, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary),
                   let w = CGImageDestinationCreateWithURL(out.deletingPathExtension().appendingPathExtension("luu.png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w) }
            }
            var g = Photo.cgImage(t)!
            if let c = j["crop"] as? [Double] { g = g.cropping(to: CGRect(x: (c[0] * Double(g.width)).rounded(), y: (c[1] * Double(g.height)).rounded(), width: 900, height: 700)) ?? g }
            if j["mat"] as? Bool == true { print("  mụn", s.heal?.count ?? 0); if let b = s.scene.faces.max(by: { $0.box.height < $1.box.height })?.box { let W = Double(g.width), H = Double(g.height); g = g.cropping(to: CGRect(x: (b.minX - b.width * 0.2) * W, y: (b.minY - b.height * 0.35) * H, width: b.width * 1.4 * W, height: b.height * 1.5 * H).integral) ?? g } }
            let w = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w)
            print(out.lastPathComponent, t.width, t.height, "mo", t0, "nhin", t1, "auto", t2, "dung", t3, s.isRaw ? "RAW" : "", "nguoi", s.scene.hasPerson, "mat", s.scene.faces.count, String(format: "da %.2f exp %.2f sh %.2f hi %.2f con %.2f warm %.2f tint %.2f sat %.2f nr %.2f", p.sk, p.exp, p.sh, p.hi, p.con, p.warm, p.tint, p.sat, p.nr), p.fcg.map { $0[4] })
        } catch { print("LOI", j["in"]!, error) }
    }
}

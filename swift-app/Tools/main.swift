// Công cụ dòng lệnh chạy trên máy Mac để so màu: dựng ảnh bằng đúng lõi Metal của app.
//   render <thư mục NangFilm> <việc.json>
// việc.json: [{"in": ảnh, "out": png, "p": {thông số}, "side": 1200, "auto": bool, "space": "srgb"|"p3"}]
import CoreGraphics
import Foundation
import ImageIO
import Metal

struct Job { var i, o: String, p: [String: Any], side: Double, auto: Bool, srgb: Bool }
let args = CommandLine.arguments, root = URL(fileURLWithPath: args[1])
GPU.librarySource = try! String(contentsOf: root.appendingPathComponent("Engine/Shaders.metal"), encoding: .utf8)
Catalog.folder = root.appendingPathComponent("Resources")
let list = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: Any]]
let sw = ContinuousClock()
for j in list {
    autoreleasepool {
        let srgb = j["space"] as? String == "srgb"
        Photo.p3 = CGColorSpace(name: srgb ? CGColorSpace.sRGB : CGColorSpace.displayP3)!; Photo.p3x = CGColorSpace(name: srgb ? CGColorSpace.extendedSRGB : CGColorSpace.extendedDisplayP3)!
        do {
            var s: Source!; let t0 = try sw.measure { s = try Photo.open(URL(fileURLWithPath: j["in"] as! String)) }
            let auto = j["auto"] as? Bool ?? false
            let t1 = sw.measure { if auto || j["scene"] as? Bool == true { Photo.analyse(s) } }
            var p = Params(); if let c = j["cam"] as? String { p.use(camera: Catalog.cam(c)!) }; if let c = j["look"] as? String { p.use(look: Catalog.look(c)) }
            let t2 = sw.measure { if auto { Auto.light(&p, s.scene); Auto.faces(&p, s, Renderer()) } }
            var d = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]; for (k, v) in j["p"] as? [String: Any] ?? [:] where d[k] != nil { d[k] = v }
            p = try JSONDecoder().decode(Params.self, from: JSONSerialization.data(withJSONObject: d))
            let r = Renderer(), side = j["side"] as? Double ?? 1200, out = URL(fileURLWithPath: j["out"] as! String)
            var t: MTLTexture!; let t3 = sw.measure { t = r.still(s, p, maxSide: side) }
            if j["export"] as? Bool == true { let e = try Photo.export(s, p, .heic); print("export", e.w, e.h, (try? Data(contentsOf: e.url).count) ?? 0) }
            var g = Photo.cgImage(t)!
            if let c = j["crop"] as? [Double] { g = g.cropping(to: CGRect(x: (c[0] * Double(g.width)).rounded(), y: (c[1] * Double(g.height)).rounded(), width: 900, height: 700)) ?? g }
            let w = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(w, g, nil); CGImageDestinationFinalize(w)
            print(out.lastPathComponent, t.width, t.height, "mo", t0, "nhin", t1, "auto", t2, "dung", t3, s.isRaw ? "RAW" : "", "nguoi", s.scene.hasPerson, "mat", s.scene.faces.count, String(format: "exp %.2f sh %.2f hi %.2f con %.2f warm %.2f tint %.2f sat %.2f nr %.2f", p.exp, p.sh, p.hi, p.con, p.warm, p.tint, p.sat, p.nr), p.fcg.map { $0[4] })
        } catch { print("LOI", j["in"]!, error) }
    }
}

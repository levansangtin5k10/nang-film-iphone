// Đo tốc độ phần lõi ngay trên máy Mac, không qua máy giả lập nên số ổn định hơn:
//   do <thư mục NangFilm> <ảnh>...
import Foundation
import Metal

let args = CommandLine.arguments, folder = URL(fileURLWithPath: args[1])
GPU.librarySource = try! String(contentsOf: folder.appendingPathComponent("Engine/Shaders.metal"), encoding: .utf8)
Catalog.folder = folder.appendingPathComponent("Resources")

func ms(_ n: Int, _ f: (Int) -> Void) -> String {
    var t: [Double] = []; for i in 0..<n { let a = DispatchTime.now().uptimeNanoseconds; f(i); t.append(Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6) }
    let u = t.sorted(); return String(format: "giua %.1f cham nhat %.1f ms", u[n / 2], u[n - 1])
}
var p = Params(); p.use(camera: Catalog.cam("nang")!); _ = Grade.table(p)
print("DO bang mau, do dam film:", ms(80) { var q = p; q.amt = Float($0) / 80; _ = Grade.table(q) })
print("DO bang mau, tung mau:", ms(80) { var q = p; q.qk[1] = Float($0 + 1) / 81; _ = Grade.table(q) })
print("DO bang mau, doi film:", ms(32) { var q = p; q.look = Catalog.looks[$0 % Catalog.looks.count].id; _ = Grade.table(q) })
for f in args.dropFirst(2) {
    guard let s = try? Photo.open(URL(fileURLWithPath: f)), let cg = Photo.cgImage(s.texture, maxSide: 1280) else { print("DO LOI: không mở được", f); continue }
    let n = (f as NSString).lastPathComponent, one = Scene.read(cg, gpu: GPU.shared, together: false).0, all = Scene.read(cg, gpu: GPU.shared).0
    let same = one.mask == all.mask && one.faces.map(\.box) == all.faces.map(\.box) && one.tags == all.tags
    print("DO doc canh", n, same ? "ket qua giong het" : "LOI: ket qua khac", "mat", one.faces.count, "nhan", one.tags.count)
    print("DO doc canh", n, "lan luot:", ms(7) { _ in _ = Scene.read(cg, gpu: GPU.shared, together: false) }, "| cung luc:", ms(7) { _ in _ = Scene.read(cg, gpu: GPU.shared) })
}

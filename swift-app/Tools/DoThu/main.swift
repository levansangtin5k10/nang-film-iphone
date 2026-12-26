// Đo tốc độ phần lõi ngay trên máy Mac, không qua máy giả lập nên số ổn định hơn:
//   do <thư mục NangFilm> <ảnh>...
import Foundation
import Metal
import Vision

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
// từng chặng của mở ảnh và Tự động. Chạy hai vòng: vòng đầu là lần đầu tiên (còn nạp mô hình), vòng sau là lúc app đã chạy quen.
func step<T>(_ n: String, _ f: () -> T) -> T { let a = DispatchTime.now().uptimeNanoseconds, r = f(); print("DO  ", n, String(format: "%.0f ms", Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6)); return r }
for turn in 0..<2 { for f in args.dropFirst(2) {
    print("DO vong", turn, (f as NSString).lastPathComponent)
    guard let s = step("mo file", { try? Photo.open(URL(fileURLWithPath: f)) }), let cg = Photo.cgImage(s.texture, maxSide: 1280), let big = Photo.cgImage(s.texture, maxSide: 2048) else { continue }
    (s.scene, s.maskTexture) = step("doc canh") { Scene.read(cg, gpu: GPU.shared) }; s.heal = step("tim mun") { Heal.make(s.texture, s.scene.faces) }
    var q = p; step("can sang, mat, da") { Auto.light(&q, s.scene); Auto.faces(&q, s, Renderer()); Auto.skin(&q, s, Renderer()) }
    if let g = Photo.pixels(s.texture, maxSide: Matting.side) { _ = step("rieng: dom sang") { Subject.findSparks(g.px, g.w, g.h) } }
    if let g = Photo.pixels(s.texture, maxSide: 768) { let y = (0..<g.w * g.h).map { Float(g.px[$0 * 4 + 1]) / 255 }; _ = step("rieng: xa gan") { Near.read(big, y, g.w, g.h) } }
    let h = VNImageRequestHandler(cgImage: big, options: [:])
    for (n, r) in [("rieng: tach vat", VNGenerateForegroundInstanceMaskRequest()), ("rieng: thu cung", VNRecognizeAnimalsRequest()), ("rieng: tach nguoi", VNGeneratePersonInstanceMaskRequest())] as [(String, VNRequest)] { step(n) { try? h.perform([r]) } }
    let k = step("chu the, ca luot") { s.focusSubject() }; _ = step("vien chu the") { k.matte([]) }
    for bo in [Float(0), 0.4] { let r = Renderer(); for n in 0..<2 { var a = q; a.bo = bo; step("Tu dong bo \(bo) kieu \(n)") { Auto.beauty(&a, s, r, turn: n) } } }
} }
for f in args.dropFirst(2) {
    guard let s = try? Photo.open(URL(fileURLWithPath: f)), let cg = Photo.cgImage(s.texture, maxSide: 1280) else { print("DO LOI: không mở được", f); continue }
    print("DO doc canh", (f as NSString).lastPathComponent, ms(3) { _ in _ = Scene.read(cg, gpu: GPU.shared) })
}

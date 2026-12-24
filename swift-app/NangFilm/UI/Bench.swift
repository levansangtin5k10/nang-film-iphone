#if DEBUG
import Metal
import QuartzCore

/// Đo phần việc của CPU cho mỗi khung hình khi kéo từng loại thanh chỉnh. Đây là phần chạy trên luồng màn hình,
/// nên quá 8 ms là hụt nhịp 120 hình một giây. Chạy trong máy giả lập bằng NF_BENCH=1.
@MainActor enum Bench {
    static func run(_ s: Source, _ base: Params) {
        func go(_ n: String, _ f: (inout Params, Float) -> Void) {
            let r = Renderer(); r.live = true; r.rough = true
            var t: [Double] = [], layer: Layer?
            for i in 0..<48 {
                var q = base; f(&q, Float(i) / 48); guard let cb = GPU.shared.queue.makeCommandBuffer() else { return }
                let a = CACurrentMediaTime(); layer = r.encode(cb, s, q, maxSide: 1500, into: layer, keepBases: 3); t.append((CACurrentMediaTime() - a) * 1000)
                cb.commit(); cb.waitUntilCompleted()
            }
            let u = t.dropFirst(3).sorted(); print("NF_BENCH", n, String(format: "dau %.1f  giua %.1f  cham nhat %.1f ms", t[0], u[u.count / 2], u.last!))
        }
        go("phoi sang") { $0.exp = $1 - 0.5 }
        go("do dam film") { $0.amt = $1 }
        go("tung mau") { $0.qk[1] = $1 - 0.5 }
        go("bui") { $0.dust = $1 }
        go("vet sang") { $0.lks = $1 }
        go("nghieng") { $0.ang = $1 - 0.5 }
        go("keo khung") { $0.cz = 1.5; $0.cx = $1 * 0.2 }
        go("xoa phong") { $0.bo = 0.3 + $1 * 0.6 }
        print("NF_BENCH xong")
    }
}
#endif

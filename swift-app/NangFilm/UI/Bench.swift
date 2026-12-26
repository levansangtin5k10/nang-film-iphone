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
        // lật qua từng máy ảnh như vuốt ngang, trong lúc máy còn đang vẽ các ô màu nhỏ của ảnh vừa mở
        func flips(_ n: String) {
            let a = Renderer(), b = Renderer(); a.live = true; b.live = true; var t: [Double] = []
            if let cb = GPU.shared.queue.makeCommandBuffer() { _ = a.encode(cb, s, base, maxSide: 1500, into: nil, keepBases: 3); cb.commit(); cb.waitUntilCompleted() }
            for _ in 0..<2 { for c in Catalog.cams {
                var q = base; q.use(camera: c); guard let cb = GPU.shared.queue.makeCommandBuffer() else { return }
                let x = CACurrentMediaTime(); b.rough = true; b.borrow(a); Grade.warm(q); let y = CACurrentMediaTime(); _ = b.encode(cb, s, q, maxSide: 1500, into: nil); let v = (CACurrentMediaTime() - y) * 1000; t.append(v); print("NF_BENCH  may", c.id, String(format: "bang mau %.1f  con lai %.1f ms", (y - x) * 1000, v)); cb.commit(); cb.waitUntilCompleted()
            } }
            t.sort(); print("NF_BENCH", n, String(format: "giua %.1f  cham nhat %.1f ms", t[t.count / 2], t.last!))
        }
        flips("lat may")
        // nhấc tay sau khi kéo: khung hình đủ nét đầu tiên
        func release(_ n: String, _ f: (inout Params, Float) -> Void) {
            let r = Renderer(); r.live = true; var t: [Double] = [], layer: Layer?
            for i in 0..<12 { for up in [false, true] {
                var q = base; f(&q, Float(i) / 12); guard let cb = GPU.shared.queue.makeCommandBuffer() else { return }
                r.rough = !up; let x = CACurrentMediaTime(); layer = r.encode(cb, s, q, maxSide: 1500, into: layer, keepBases: 3); if up { t.append((CACurrentMediaTime() - x) * 1000) }; cb.commit(); cb.waitUntilCompleted()
            } }
            let u = t.dropFirst(2).sorted(); print("NF_BENCH", n, String(format: "giua %.1f  cham nhat %.1f ms", u[u.count / 2], u.last!))
        }
        release("tha tay bui") { $0.dust = 0.2 + $1 * 0.8 }
        release("tha tay xoa phong") { $0.bo = 0.3 + $1 * 0.6 }
        // mở và lưu: từng chặng, có và không xóa phông
        for (n, bo) in [("thuong", Float(0)), ("xoa phong", 0.4)] {
            guard let u = s.url else { break }; var q = base; q.bo = bo; q.date = true; var t = [CACurrentMediaTime()]; func mark() { t.append(CACurrentMediaTime()) }
            _ = try? Photo.open(u); mark(); _ = try? Photo.full(of: s, crop: false); mark(); _ = try? Photo.export(s, q, .heic); mark(); _ = try? Photo.export(s, q, .jpeg); mark()
            let d = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }; print("NF_BENCH luu", n, String(format: "mo %.0f  doc du net %.0f  ca luot heic %.0f  ca luot jpeg %.0f ms", d[0], d[1], d[2], d[3]))
        }
        print("NF_BENCH xong")
    }
}
#endif

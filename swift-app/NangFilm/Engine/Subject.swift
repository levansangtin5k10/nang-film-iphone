import CoreGraphics
import CoreImage
import Foundation
import Metal
import Vision

/// Chủ thể cần giữ nét khi xóa phông: người, thú cưng, ly cà phê... kèm chiều sâu nếu iPhone có lưu trong ảnh.
/// Chỉ tính khi người dùng mở mục Xóa phông lần đầu, chạy ngay trên máy.
final class Subject: @unchecked Sendable {
    struct Matte {
        var texture: MTLTexture  // hệ số tính độ phủ theo màu, xem Matting
        var alpha: MTLTexture    // độ phủ, chỉ để xem thử
        var foot: Float          // chỗ chủ thể chạm đất (0..1 từ trên xuống), 2 = bị mép ảnh cắt ngang
        var depth: Float         // độ gần của chủ thể, 0..1
        var lead: Float          // chỗ chân chạm đất gần hơn `depth` bao nhiêu: đất sát chân phải nét như chân
        var open: Float          // 0,55...1: chủ thể càng nhỏ trong khung thì đứng càng xa, ống kính thật cũng chỉ mờ được ít
        var far: Float           // phông ngay sau lưng cách chủ thể bao nhiêu độ gần, tới đó là phải mờ hết cỡ
        var behind: MTLTexture?  // độ gần của phông, đã gỡ phần dính vào chủ thể
    }
    /// Những ngọn đèn và điểm lóe trong ảnh, theo ảnh gốc, để ống kính vẽ thành đốm có hình.
    struct Bulb { var x, y: Float, color: SIMD3<Float>, power: Float }
    private(set) var bulbs: [Bulb] = []
    private(set) var sparks: MTLTexture?      // phần sáng bù cho kẽ lá, giọt nắng, chỗ lóe
    private(set) var auto: [Int] = []
    private(set) var depth: MTLTexture?
    private var depthPx: [Float] = [], dw = 0, dh = 0, shot: [UInt8] = []     // shot: ảnh nhỏ cùng khung với độ gần, chỉ giữ lúc khởi tạo
    private struct Labels {
        var v: [UInt8] = [], w = 0, h = 0
        func at(_ x: CGFloat, _ y: CGFloat) -> Int { v.isEmpty ? 0 : Int(v[min(h - 1, max(0, Int(y * CGFloat(h)))) * w + min(w - 1, max(0, Int(x * CGFloat(w))))]) }
    }
    private(set) var sun: Float = 0               // ảnh ban ngày tới mức nào, 0...1
    var dull: Float { scene.overcast }            // trời âm u tới mức nào (Scene.overcast)
    private var things = Labels(), people = Labels()
    private var handler: VNImageRequestHandler?, found: VNInstanceMaskObservation?, folk: VNInstanceMaskObservation?
    private var whole: [Int: [Int]] = [:]     // vật -> những người mà nó chỉ mới tách được một phần
    private static let human = 100            // số từ 100 trở lên là người trong "folk"
    private var person: [Float]?, guide: (px: [UInt8], w: Int, h: Int)?
    private var mattes: [[Int]: Matte] = [:], tried: Set<[Int]> = []
    private var marks: [[Int]: [(id: Int, at: CGPoint)]] = [:]
    private let quick = NSLock()              // chỉ giữ trong lúc đọc ghi bảng trên, nên màn hình hỏi được ngay cả khi đang tách
    private let lock = NSLock(), source: MTLTexture, scene: Scene, face: CGRect?      // mặt lớn nhất trong ảnh
    var hasSubject: Bool { !auto.isEmpty || person != nil }

    init(_ s: Source) {
        source = s.texture; scene = s.scene; face = s.scene.faces.map(\.box).max { $0.height < $1.height }; readDepth(s); guide = Photo.pixels(s.texture, maxSide: Matting.side)
        // tìm đèn và đốm sáng chạy trên CPU, làm song song với phần nhận diện của hệ thống vốn chạy trên chip riêng
        final class Lights { var bulbs: [Bulb] = [], sun: Float = 0, sparks: MTLTexture? }
        let lights = Lights(), side = DispatchGroup(), small = Photo.pixels(source, maxSide: 800), clear = guide
        DispatchQueue.global(qos: .userInitiated).async(group: side) {
            if let g = small { (lights.bulbs, lights.sun) = Subject.findBulbs(g.px, g.w, g.h) }
            if let g = clear { lights.sparks = GPU.shared.r8(Subject.findSparks(g.px, g.w, g.h), g.w, g.h) }
        }
        if let cg = Photo.cgImage(s.texture, maxSide: 2048) {
            if depth == nil { guess(cg) }
            let h = VNImageRequestHandler(cgImage: cg, options: [:]), q = VNGenerateForegroundInstanceMaskRequest()
            let pq = VNGeneratePersonInstanceMaskRequest(), aq = VNRecognizeAnimalsRequest()
            do { try h.perform([q]) } catch { print("Tách chủ thể:", error.localizedDescription) }
            do { try h.perform([aq]) } catch { print("Tìm thú cưng:", error.localizedDescription) }
            if s.scene.hasPerson { do { try h.perform([pq]) } catch { print("Tách từng người:", error.localizedDescription) } }
            if let o = pq.results?.first, !o.allInstances.isEmpty { handler = h; folk = o; people = Subject.labels(o) }
            if let o = q.results?.first, !o.allInstances.isEmpty {
                handler = h; found = o; things = Subject.labels(o); link()
                auto = choose(o, s.scene, (aq.results ?? []).map { let b = $0.boundingBox; return CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height) })
            }
        }
        side.wait(); bulbs = lights.bulbs; sun = lights.sun; sparks = lights.sparks; settle(); dropGaps()
        // đám đông: Vision chỉ tách được vài người lẻ, giữ nét riêng họ trông như cắt dán. Để ống kính lấy nét theo xa gần thì tự nhiên hơn.
        share = seen(s.scene)
        let crowd = s.scene.faces.count >= 3 && !depthPx.isEmpty && (auto.isEmpty || share < 0.5)     // không thấy vật nào nổi rõ cũng là đám đông
        if crowd { auto = [] } else if auto.isEmpty && s.scene.hasPerson { person = s.scene.mask }
        // tranh vẽ, bản khắc chụp lại: mặt giấy phẳng nên nét đều. Máy đo xa gần vẫn đoán ra nổi khối theo nét vẽ, làm mờ theo đó thì loang lổ (tocxoan1, tocbay0)
        if s.scene.flat { auto = []; person = nil; if !depthPx.isEmpty { depthPx = [Float](repeating: 0.5, count: depthPx.count); depth = GPU.shared.r8(depthPx.map { UInt8($0 * 255) }, dw, dh) } }
        // không có chủ thể để tách thì ảnh nét mờ hoàn toàn theo độ gần, nên ngọn cây và mái nhà phải thật gọn
        if auto.isEmpty && person == nil && !shot.isEmpty && !s.scene.flat { depthPx = Near.crisp(depthPx, shot, dw, dh, upTo: { min($0 * 1.6 + 0.1, $0 + 0.2) }(findMiddle())); depth = GPU.shared.r8(depthPx.map { UInt8($0 * 255) }, dw, dh) }
        shot = []; airy = haze(); middle = findMiddle(); isCloseUp = checkCloseUp()
    }

    /// Ảnh sáng sủa chụp trong phòng, 0...1. Chăn gối, giấy, tường trắng ở đây không phải là đèn, không được nở thành bong bóng.
    private(set) var room: Float = 0
    /// Chủ thể là đồ vật, món ăn, hoa: thứ đặt cạnh nó, gần hay xa hơn một chút, cũng còn nét.
    var still: Bool { !scene.hasPerson && face == nil }
    /// Khẩu độ khi cả ảnh không có người và không tách được chủ thể: xóa nhẹ hơn chân dung, vì mọi thứ trong ảnh đều đáng xem.
    var open: Float { scene.hasPerson || face != nil ? 1 : 1 - 0.25 * sun }
    private func settle() {
        let inside = scene.has("interior_room", "interior_shop", "bedroom", "bed", "bedding", "pillow", "blanket", "living_room", "kitchen", "bathroom", "office", "furniture", "sofa", "couch", "desk", "restaurant")
        let outside = scene.has("outdoor", "sky", "tree", "foliage", "grass")
        // máy không gọi được tên cảnh: không thấy trời, cũng không có mấy lá cây thì coi như đang ở trong phòng
        let bare = (1 - Subject.ramp(0.1, 0.4, outside)) * (1 - Subject.ramp(0.008, 0.03, green()))
        room = sun * max(Subject.ramp(0.15, 0.45, inside - outside * 0.8), 0.9 * bare)
        for k in bulbs.indices { bulbs[k].power *= 1 - 0.85 * room }
        bulbs.removeAll { $0.power < 0.05 }
    }
    /// Phần ảnh có màu lá cây, 0...1.
    private func green() -> Float {
        guard let g = guide else { return 0 }
        var hit = 0, all = 0
        for i in stride(from: 0, to: g.w * g.h, by: 37) {
            let r = Float(g.px[i * 4]), v = Float(g.px[i * 4 + 1]), b = Float(g.px[i * 4 + 2]), top = max(r, v, b), low = min(r, v, b)
            all += 1; if v >= r * 0.97 && v > b * 1.12 && top > 26 && top - low > top * 0.15 { hit += 1 }
        }
        return Float(hit) / Float(max(1, all))
    }

    /// Vùng xa nhất sáng như trời thì có lớp không khí phủ lên cảnh xa, 0...1.
    private(set) var airy: Float = 0
    private func haze() -> Float {
        guard let g = guide, !depthPx.isEmpty else { return 0 }
        var v: [Float] = [], all = 0
        for y in stride(from: 0, to: g.h, by: 4) { for x in stride(from: 0, to: g.w, by: 4) {
            all += 1; if depthPx[min(dh - 1, y * dh / g.h) * dw + min(dw - 1, x * dw / g.w)] >= 0.15 { continue }
            let i = (y * g.w + x) * 4; v.append((Float(g.px[i]) * 0.2126 + Float(g.px[i + 1]) * 0.7152 + Float(g.px[i + 2]) * 0.0722) / 255)
        } }
        if v.count < 20 || Float(v.count) < Float(all) * 0.03 { return 0 }
        v.sort(); return Subject.ramp(0.5, 0.8, v[v.count * 7 / 10])
    }

    /// Phần người trong ảnh nằm trong những vật đã chọn, 0...1.
    private(set) var share: Float = 1
    private func seen(_ s: Scene) -> Float {
        if auto.isEmpty || things.v.isEmpty || !s.hasPerson { return 1 }
        var all = 0, got = 0
        for y in stride(from: 0, to: things.h, by: 2) { for x in stride(from: 0, to: things.w, by: 2) {
            if s.maskAt((CGFloat(x) + 0.5) / CGFloat(things.w), (CGFloat(y) + 0.5) / CGFloat(things.h)) <= 0.5 { continue }
            all += 1; if auto.contains(Int(things.v[y * things.w + x])) { got += 1 }
        } }
        return all == 0 ? 1 : Float(got) / Float(all)
    }

    /// Ban ngày, khoảng nắng lọt giữa tay và thân người trông như ngọn đèn: sáng và có viền tối bao quanh. Đèn thật thì không bị chủ thể vây.
    private func dropGaps() {
        if sun <= 0 || auto.isEmpty || things.v.isEmpty { return }
        let r = Float(max(things.w, things.h)) / 18
        for k in bulbs.indices {
            var n: Float = 0
            for a in 0..<16 {
                let t = Float(a) * Float.pi / 8, q = a % 2 == 0 ? r : r * 0.5
                if auto.contains(things.at(CGFloat(bulbs[k].x + cos(t) * q / Float(things.w)), CGFloat(bulbs[k].y + sin(t) * q / Float(things.h)))) { n += 1 }
            }
            bulbs[k].power *= 1 - sun * Subject.ramp(0.2, 0.45, n / 16)
        }
        bulbs.removeAll { $0.power < 0.05 }
    }

    /// Đèn và điểm lóe, kèm mức ban ngày của ảnh (0...1).
    static func findBulbs(_ px: [UInt8], _ w: Int, _ h: Int) -> (bulbs: [Bulb], sun: Float) {
        let n = w * h, long = max(w, h); var bulbs: [Bulb] = []; if n == 0 { return ([], 0) }
        let rgb = Near.fill(n) { SIMD3<Float>(Float(px[$0 * 4]) / 255, Float(px[$0 * 4 + 1]) / 255, Float(px[$0 * 4 + 2]) / 255) }
        let top = Near.fill(n) { max(rgb[$0].x, rgb[$0].y, rgb[$0].z) }, lum = Near.fill(n) { rgb[$0].x * 0.3 + rgb[$0].y * 0.59 + rgb[$0].z * 0.11 }
        let warm = Near.fill(n) { Subject.ramp(0.62, 0.95, top[$0]) }
        var R = Near.fill(n) { rgb[$0].x * warm[$0] }, G = Near.fill(n) { rgb[$0].y * warm[$0] }, B = Near.fill(n) { rgb[$0].z * warm[$0] }
        let lumA = Near.box(lum, w, h, max(4, long / 45)), soft = Near.box(top, w, h, 1), rim = long / 34 + 1
        // trời ban ngày: mảng sáng, nhạt màu, rộng và liền tới mép trên ảnh. Mẩu trời ló cạnh mái nhà hay ngọn cây không phải là đèn.
        var sky = [Bool](repeating: false, count: n), seen = sky
        func pale(_ i: Int) -> Bool { soft[i] > 0.68 && top[i] - min(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2])) / 255 < 0.35 }
        for x in 0..<w where !seen[x] && pale(x) {
            var area = [x], k = 0; seen[x] = true
            while k < area.count {
                let i = area[k], u = i % w; k += 1
                for j in [u > 0 ? i - 1 : -1, u < w - 1 ? i + 1 : -1, i - w, i + w] where j >= 0 && j < n && !seen[j] && pale(j) { seen[j] = true; area.append(j) }
            }
            if area.count > n * 15 / 1000 { for i in area { sky[i] = true } }
        }
        // ảnh ban ngày: chỉ những điểm lóe gần cháy trắng mới nở thành đốm. Khuôn mặt, áo sáng màu trong đám đông thì không.
        let open = Float(sky.filter { $0 }.count) / Float(n), half = Subject.middle(lum)
        let day = max(Subject.ramp(0.05, 0.12, open), Subject.ramp(0.25, 0.35, half)), lo = 0.6 + 0.35 * day, hi = 0.95 + 0.045 * day
        // đèn thật thì sáng hơn hầu hết các điểm quanh nó; mép áo hay nền cát chỉ sáng hơn một phía
        let rings: [[Int]] = [62, 34].map { (d: Int) -> [Int] in
            let r = Float(long) / Float(d)
            return (0..<12).map { (a: Int) -> Int in let t = Float(a) * Float.pi / 6; return Int((r * sin(t)).rounded()) * w + Int((r * cos(t)).rounded()) }
        }
        func pop(_ i: Int) -> Float {
            var best: Float = 0
            for o in rings {
                var a: Float = -1, b: Float = -1, c: Float = -1      // ba điểm sáng nhất trên vòng, lấy điểm thứ ba
                for k in o { let v = soft[i + k]; if v > a { c = b; b = a; a = v } else if v > b { c = b; b = v } else if v > c { c = v } }
                best = max(best, Subject.ramp(0.1, 0.34, soft[i] - c))
            }
            return best
        }
        // nẹp mái xe, gờ tường, vạch sơn: sáng kéo dài một chiều nên không phải đèn. Ban ngày thì mép của mảng sáng cũng bị loại.
        let near: [[Int]] = [100, 62].map { (d: Int) -> [Int] in
            let r = Float(long) / Float(d)
            return (0..<12).map { (a: Int) -> Int in let t = Float(a) * Float.pi / 6; return Int((r * sin(t)).rounded()) * w + Int((r * cos(t)).rounded()) }
        }
        func line(_ i: Int) -> Float {
            var best: Float = 0
            for o in near { for a in 0..<6 {
                let along = min(soft[i + o[a]], soft[i + o[a + 6]]), s = soft[i + o[a + 3]], t = soft[i + o[(a + 9) % 12]], side = max(s, t) * (1 - day) + (s + t) / 2 * day
                best = max(best, Subject.ramp(0.12, 0.3, along - side) * (1 - Subject.ramp(0.1, 0.25, soft[i] - along)))
            } }
            return best
        }
        // màu lấy theo quầng quanh đèn, vì lõi đèn thường cháy trắng
        let K = Near.box(warm, w, h, 3); R = Near.box(R, w, h, 3); G = Near.box(G, w, h, 3); B = Near.box(B, w, h, 3)
        var pick: [(i: Int, p: Float)] = [], rimmed = [Bool](repeating: false, count: n)
        let blue = sky, wideEnough = w > rim * 3 && h > rim * 3
        let score = Near.fill(n) { i -> Float in
            let x = i % w, y = i / w; if !wideEnough || x < rim || y < rim || x >= w - rim || y >= h - rim || blue[i] { return 0 }
            let bright = Subject.ramp(lo, hi, soft[i]), dark = 1 - Subject.ramp(0.5, 0.85, lumA[i])
            if bright * dark < 0.05 { return 0 }
            var p = bright * dark * pop(i); if p <= 0.05 { return 0 }
            p *= (1 - line(i) * (0.6 + 0.4 * day)) * (1 - 0.6 * day); return p > 0.05 + 0.07 * day ? p : 0
        }
        for i in 0..<n where score[i] > 0 { pick.append((i, score[i])) }
        pick.sort { $0.p > $1.p }
        // đám đông xa dưới nắng có hàng trăm chấm lóe li ti sát nhau: càng dày thì càng dịu, để phông mờ ra là một mảng êm
        if day > 0 {
            let c = max(1, long / 9), gw = w / c + 1; var crowd = [Int](repeating: 0, count: gw * (h / c + 1)), taken = Set<Int>(); let u = max(5, long / 60)
            for q in pick where taken.insert((q.i / w / u) * w + q.i % w / u).inserted { crowd[(q.i / w / c) * gw + q.i % w / c] += 1 }
            for k in pick.indices { let i = pick[k].i, n = Float(crowd[(i / w / c) * gw + i % w / c]); pick[k].p *= 1 - day * 0.75 * Subject.ramp(3, 10, n) }
            pick.removeAll { $0.p < 0.05 + 0.05 * day }; pick.sort { $0.p > $1.p }
        }
        // chụp đèn, bóng đèn to: cả mảng sáng là một ngọn. Hai mép của nó không được nở thành hai vòng tròn riêng.
        var spot = [Bool](repeating: false, count: n)
        for q in pick where !spot[q.i] && soft[q.i] > 0.8 {
            var area = [q.i], k = 0, x0 = w, x1 = 0, y0 = h, y1 = 0; spot[q.i] = true
            while k < area.count {
                let i = area[k], u = i % w, v = i / w; k += 1; x0 = min(x0, u); x1 = max(x1, u); y0 = min(y0, v); y1 = max(y1, v)
                for j in [u > 0 ? i - 1 : -1, u < w - 1 ? i + 1 : -1, i - w, i + w] where j >= 0 && j < n && !spot[j] && soft[j] > 0.8 { spot[j] = true; area.append(j) }
            }
            let big = max(x1 - x0, y1 - y0); if big < long / 16 || area.count < long * long / 1200 { continue }
            for i in area { let dx = Float(2 * (i % w) - x0 - x1), dy = Float(2 * (i / w) - y0 - y1); if dx * dx + dy * dy > Float(big * big) * 0.12 { rimmed[i] = true } }
        }
        if rimmed.contains(true) { let near = Near.box(rimmed.map { $0 ? 1 : 0 }, w, h, max(2, long / 70)); pick.removeAll { near[$0.i] > 1e-4 } }
        // mỗi vùng nhỏ chỉ giữ một đèn sáng nhất
        let gap = max(5, long / 60); var used = [Bool](repeating: false, count: n)
        for q in pick where !used[q.i] {
            let x = q.i % w, y = q.i / w, k = max(1e-3, K[q.i])
            for v in max(0, y - gap)...min(h - 1, y + gap) { for u in max(0, x - gap)...min(w - 1, x + gap) where (u - x) * (u - x) + (v - y) * (v - y) <= gap * gap { used[v * w + u] = true } }
            let c = SIMD3<Float>(R[q.i] / k, G[q.i] / k, B[q.i] / k)
            bulbs.append(Bulb(x: (Float(x) + 0.5) / Float(w), y: (Float(y) + 0.5) / Float(h), color: SIMD3<Float>(powf(c.x, 3.2), powf(c.y, 3.2), powf(c.z, 3.2)), power: q.p))
            if bulbs.count >= 400 { break }
        }
        return (bulbs, day)
    }
    /// Phần tử đứng giữa của mảng, đúng bằng `sorted()[count / 2]` mà không phải xếp cả mảng.
    private static func middle(_ a: [Float]) -> Float {
        var count = [Int](repeating: 0, count: 1024); func bin(_ x: Float) -> Int { max(0, min(1023, Int(x * 1023))) }
        for x in a { count[bin(x)] += 1 }
        var k = 0, below = 0; while below + count[k] <= a.count / 2 { below += count[k]; k += 1 }
        return a.filter { bin($0) == k }.sorted()[a.count / 2 - below]
    }
    /// Kẽ lá, giọt nắng, chỗ lóe: những điểm sáng nhỏ có thật trong ảnh. Máy ảnh số ghi chúng tối hơn ngoài đời nhiều lần.
    /// Trả về phần sáng cần bù (0...255) cho từng điểm; bù xong rồi mới làm mờ thì chúng tự nở thành đốm tròn mềm, đúng chỗ và đúng màu ánh sáng.
    static func findSparks(_ px: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        let n = w * h, mn = min(w, h)
        var gamma = [Float](repeating: 0, count: 256); for i in 0..<256 { gamma[i] = powf(Float(i) / 255, 2.2) }
        let y = Near.fill(n) { i -> Float in
            let r: Float = gamma[Int(px[i * 4])] * 0.3, g: Float = gamma[Int(px[i * 4 + 1])] * 0.59, b: Float = gamma[Int(px[i * 4 + 2])] * 0.11
            return r + g + b
        }
        let v = Near.fill(n) { powf(y[$0], 1 / 2.2) }
        var lr = Near.fill(n) { gamma[Int(px[$0 * 4])] * 0.3 / 0.3 }, lg = Near.fill(n) { gamma[Int(px[$0 * 4 + 1])] * 0.59 / 0.59 }, lb = Near.fill(n) { gamma[Int(px[$0 * 4 + 2])] * 0.11 / 0.11 }
        lr = Near.box(lr, w, h, 1); lg = Near.box(lg, w, h, 1); lb = Near.box(lb, w, h, 1)
        let s = Near.box(v, w, h, 1), r = max(3, Int((Float(mn) * 0.014).rounded()))
        // nền không tính các điểm sáng nhỏ hơn cỡ kẽ lá; mảng sáng rộng như tường, trời thì vẫn là nền nên không bị bù
        let open = slide(slide(s, w, h, r, false), w, h, r, true), wide = Near.box(Near.box(open, w, h, r / 2), w, h, r / 2)
        // sát mảng trời, tường sáng rộng thì là mép của mảng đó, không phải kẽ lá
        let beside = slide(open, w, h, Int(Float(2 * r + 1) * 0.89), true)
        // sáng so với chính bức ảnh: điểm sáng nhất mới thật rực, điểm vừa thì mờ
        var count = [Int](repeating: 0, count: 256); for x in s { count[max(0, min(255, Int(x * 255)))] += 1 }
        var best = 255, above = 0; while best > 1 { above += count[best]; if above * 1000 > n * 7 { break }; best -= 1 }
        let white = Float(best) / 255
        var lit = [Float](repeating: 0, count: n)
        let lead = Near.fill(n) { ramp(0.45, 1, s[$0] / white) }, red3 = (lr, lg, lb)
        let spots = Near.fill(n) { i -> Float in
            let (lr, lg, lb) = red3, up: Float = s[i] - max(open[i], wide[i]); if up <= 0.13 { return 0 }      // khói, mây, nét cọ, sóng chỉ gợn sáng hơn nền một chút: không phải nguồn sáng, nở ra thành sao giả
            let edge: Float = 1 - 0.9 * ramp(0.6, 0.85, beside[i] / (s[i] + 0.01))
            // cánh hoa, vải hồng tím sáng màu không phải là ánh sáng lọt qua kẽ lá
            let red: Float = (lr[i] + lb[i]) / 2 - lg[i], most: Float = max(lr[i], lg[i], lb[i]) + 0.02, petal: Float = 1 - 0.9 * ramp(0.02, 0.12, red / most)
            let bright: Float = ramp(0.13, 0.3, up) * ramp(0.42, 0.85, s[i]), kind: Float = edge * petal
            return bright * kind * powf(lead[i], 1.6)
        }
        // ưu tiên phần đỉnh của mỗi điểm sáng: nguồn sáng càng nhỏ thì đĩa nở ra mép càng gọn
        let crest = slide(s, w, h, max(2, Int((Float(max(w, h)) * 0.005).rounded())), true), soft = slide(s, w, h, 1, true)
        // nẹp cửa, mép bàn, gọng kính sáng kéo dài hai phía: nở ra sẽ thành chuỗi hạt giả nên bỏ
        var steps: [(Int, Int)] = []
        for k in 0..<8 { for d in [Float(0.011), 0.02, 0.03] { let t = Float(k) * Float.pi / 8, q = Float(mn) * d; steps.append((Int((q * cos(t)).rounded()), Int((q * sin(t)).rounded()))) } }
        func at(_ x: Int, _ y: Int) -> Float { soft[min(h - 1, max(0, y)) * w + min(w - 1, max(0, x))] }
        var top = Near.fill(n) { i -> Float in
            var top = spots[i]; if top <= 0 { return top }
            let peak: Float = 1 - (crest[i] - s[i]) / (top * 0.25 + 0.06); top *= 0.08 + 0.92 * ramp(0.65, 1, peak)
            if top < 0.0005 { return 0 }
            let x = i % w, z = i / w, up: Float = max(0.03, s[i] - open[i]); var run: Float = 0
            for k in 0..<8 {
                var low: Float = 9
                for j in 0..<3 { let o = steps[k * 3 + j]; low = min(low, at(x + o.0, z + o.1), at(x - o.0, z - o.1)) }
                run = max(run, (low - open[i]) / up)
            }
            return top * (1 - 0.9 * ramp(0.25, 0.6, run))
        }
        // chỗ dày đặc thì điểm yếu nhường bớt cho điểm mạnh, nhưng vẫn để đốm chồng lên nhau thành cụm như trên film
        let R = max(3, mn / 20), full = Near.box(Near.box(top, w, h, R), w, h, R), rival = slide(s, w, h, max(2, Int(Float(mn) * 0.016)), true)
        for i in 0..<n where top[i] > 0 { let d: Float = 0.85 * ramp(0.015, 0.05, full[i]); top[i] *= 1 - d + d * ramp(0.4, 1, 1 - (rival[i] - s[i]) / 0.12); lit[i] = top[i] * y[i] }
        // dồn ánh sáng của mỗi điểm lóe về đúng đỉnh của nó: nguồn sáng thật nhỏ như một chấm, nên đĩa nở ra tròn và mép gọn
        let near = max(2, Int((Float(mn) * 0.008).rounded())), peaks = slide(s, w, h, near, true), sum = Near.box(lit, w, h, near), side: Float = Float(2 * near + 1)
        var dots = [Float](repeating: 0, count: n)
        for i in 0..<n where top[i] > 0.0005 && s[i] >= peaks[i] - 0.00001 { dots[i] = sum[i] * side * side * 0.785 / 9 }
        dots = slide(dots, w, h, 1, true)
        for i in 0..<n where top[i] > 0 || dots[i] > 0 { top[i] = 0.2 * top[i] + 0.8 * dots[i] / max(y[i], 0.001); lit[i] = top[i] * y[i] }
        // độ sáng mà đĩa sẽ có sau khi nở: không vượt mức ánh sáng thật ở chỗ đó, nguồn yếu thì đĩa mờ, nên mỗi đốm mạnh nhẹ khác nhau
        let q = max(2, Int((Float(mn) * 0.0105).rounded())), disc = Near.box(Near.box(lit, w, h, q / 2), w, h, q - q / 2), base = Near.box(Near.box(y, w, h, R), w, h, R), own = slide(lead, w, h, q, true)
        // mặt đường, tường xám: chỗ lóe là sạn, vết sơn chứ không phải nắng lọt qua lá, nên đĩa mờ hơn hẳn
        let cr = Near.box(Near.box(lr, w, h, R), w, h, R), cg = Near.box(Near.box(lg, w, h, R), w, h, R), cb = Near.box(Near.box(lb, w, h, R), w, h, R)
        let light = top
        return Near.fill(n) { (i: Int) -> UInt8 in
            if light[i] <= 0 { return 0 }
            let around: Float = base[i], rank: Float = 0.03 + 0.97 * own[i] * own[i], room: Float = max(0.1, min(1, 1.2 - 1.2 * around))
            let hi: Float = max(cr[i], cg[i], cb[i]), lo: Float = min(cr[i], cg[i], cb[i]), leafy: Float = 0.12 + 0.88 * ramp(0.2, 0.5, (hi - lo) / (hi + 0.02))
            let most: Float = (0.08 + 7 * around) * rank * room, cap: Float = max(0.001, min(1.8, most * leafy)), over: Float = max(0, disc[i]) * 450 / cap
            let k: Float = powf(1 + powf(over, 1.5), -0.6667)
            return UInt8(max(0, min(255, (light[i] * k).squareRoot() * 255)))      // lưu căn bậc hai để giữ được các mức rất nhỏ
        }
    }
    /// Lớn nhất (hay nhỏ nhất) trong ô vuông bán kính r, số phép tính không phụ thuộc r. Chia cho các nhân của máy, mỗi lượt một dải để máy đọc bộ nhớ liền mạch.
    static func slide(_ a: [Float], _ w: Int, _ h: Int, _ r: Int, _ most: Bool) -> [Float] {
        var o = a; let k = 2 * r + 1, sign: Float = most ? 1 : -1, band = 32
        // `cw` hàng (hay cột) cạnh nhau làm cùng lúc: `step` là khoảng cách giữa hai điểm liền nhau trên một đường, `next` là giữa hai đường
        func lines(_ o: UnsafeMutablePointer<Float>, _ count: Int, _ step: Int, _ next: Int, _ cw: Int) {
            let m = count + 2 * r, room = UnsafeMutablePointer<Float>.allocate(capacity: 2 * m * cw), f = room, g = room + m * cw; defer { room.deallocate() }
            for i in 0..<m {
                let q = o + min(count - 1, max(0, i - r)) * step, F = f + i * cw, G = g + i * cw
                for c in 0..<cw { G[c] = sign * q[c * next] }
                if i % k == 0 { F.update(from: G, count: cw) } else { let p = F - cw; for c in 0..<cw { F[c] = p[c] > G[c] ? p[c] : G[c] } }
            }
            for i in stride(from: m - 2, through: 0, by: -1) where i % k != k - 1 { let G = g + i * cw, p = G + cw; for c in 0..<cw { G[c] = G[c] > p[c] ? G[c] : p[c] } }
            for i in 0..<count { let q = o + i * step, G = g + i * cw, F = f + (i + k - 1) * cw; for c in 0..<cw { q[c * next] = sign * (G[c] > F[c] ? G[c] : F[c]) } }
        }
        o.withUnsafeMutableBufferPointer { b in
            let p = Grade.UnsafeSendable(b.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: (h + 7) / 8) { j in lines(p.p + j * 8 * w, w, 1, w, min(8, h - j * 8)) }
            DispatchQueue.concurrentPerform(iterations: (w + band - 1) / band) { j in lines(p.p + j * band, h, w, 1, min(band, w - j * band)) }
        }
        return o
    }
    private static func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

    private static func labels(_ o: VNInstanceMaskObservation) -> Labels {
        let pb = o.instanceMask; CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), rb = CVPixelBufferGetBytesPerRow(pb)
        var l = Labels(v: [UInt8](repeating: 0, count: w * h), w: w, h: h)
        let d = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h { for x in 0..<w { l.v[y * w + x] = d[y * rb + x] } }
        return l
    }

    /// Mặt nạ vật thể đôi khi chỉ có một phần người (mất thân trên). Ghi lại để ghép cho đủ cả người.
    private func link() {
        if people.v.isEmpty { return }
        var size = [Int: Int](), both = [Int: [Int: Int]]()
        for y in 0..<people.h { for x in 0..<people.w {
            let p = Int(people.v[y * people.w + x]); if p == 0 { continue }
            size[p, default: 0] += 1
            let t = things.at((CGFloat(x) + 0.5) / CGFloat(people.w), (CGFloat(y) + 0.5) / CGFloat(people.h))
            if t > 0 { both[p, default: [:]][t, default: 0] += 1 }
        } }
        for (p, b) in both { for (t, n) in b where (0.25...0.75).contains(Double(n) / Double(size[p] ?? 1)) { whole[t, default: []].append(p) } }
    }

    /// Giữ nét người chính và thú cưng, không có thì vật lớn nhất. Người nhỏ ở xa được làm mờ cùng phông.
    private func choose(_ o: VNInstanceMaskObservation, _ s: Scene, _ pets: [CGRect]) -> [Int] {
        var area = [Int: Double](), alive = [Int: Double](), pet = [Int: Double]()
        for y in 0..<things.h { for x in 0..<things.w {
            let l = Int(things.v[y * things.w + x]); if l == 0 { continue }
            let p = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(things.w), y: (CGFloat(y) + 0.5) / CGFloat(things.h))
            area[l, default: 0] += 1
            if pets.contains(where: { $0.contains(p) }) { pet[l, default: 0] += 1 }
            else if s.hasPerson && s.maskAt(p.x, p.y) > 0.5 { alive[l, default: 0] += 1 }
        } }
        for (l, n) in pet where n > (area[l] ?? 0) * 0.6 { alive[l, default: 0] += n }
        let score = alive.isEmpty ? area : alive, top = score.values.max() ?? 0
        if top < Double(things.w * things.h) * 0.004 { return [] }
        // ảnh chụp đồ trên phông trơn (ảnh hiện vật, đồ bày trên giấy trắng): mọi món cùng một mặt phẳng, món nhỏ cũng phải nét như món to (nenlua1)
        let keep = alive.isEmpty && plain(s) ? 0.04 : 0.35
        return o.allInstances.filter { score[$0, default: 0] > top * keep }.sorted()
    }

    /// Phần phông ngoài mọi vật gần như một màu, không vân: phông giấy, phông chụp đồ. Đo trên ảnh nhỏ: 3/4 phông gần một độ sáng và phẳng
    /// (thước đo, mép khung nhỏ thì được); ảnh thật ngoài đường, quán, phòng chỉ tới .4 đến .6.
    private func plain(_ s: Scene) -> Bool {
        guard s.tw > 8, s.th > 8, s.thumb.count >= s.tw * s.th * 4, !things.v.isEmpty else { return false }
        let L = { (j: Int) -> Float in (0.299 * Float(s.thumb[j]) + 0.587 * Float(s.thumb[j + 1]) + 0.114 * Float(s.thumb[j + 2])) / 255 }
        var v: [Float] = [], flat = 0
        for y in 0..<(s.th - 1) { for x in 0..<(s.tw - 1) {
            if things.v[min(things.h - 1, y * things.h / s.th) * things.w + min(things.w - 1, x * things.w / s.tw)] != 0 { continue }
            let i = (y * s.tw + x) * 4, c = L(i); v.append(c)
            if abs(c - L(i + 4)) + abs(c - L(i + s.tw * 4)) < 0.02 { flat += 1 }
        } }
        if v.count < s.tw * s.th * 3 / 10 { return false }
        let med = v.sorted()[v.count / 2], near = v.reduce(0) { $0 + (abs($1 - med) < 0.06 ? 1 : 0) }
        return near * 4 >= v.count * 3 && flat * 4 >= v.count * 3
    }

    /// Vật nằm dưới điểm chạm, tính theo ảnh gốc. nil = chạm vào phông.
    func instance(at p: CGPoint) -> Int? {
        func near(_ l: Labels) -> Int? {
            if l.v.isEmpty { return nil }
            var n = [Int: Int]()
            for v in -2...2 { for u in -2...2 { let i = l.at(p.x + CGFloat(u) / CGFloat(l.w), p.y + CGFloat(v) / CGFloat(l.h)); if i > 0 { n[i, default: 0] += 1 } } }
            return n.max { $0.value < $1.value }?.key
        }
        if let t = near(things) { return t }
        guard let q = near(people) else { return nil }
        return whole.first { $0.value.contains(q) }?.key ?? q + Subject.human
    }
    /// Chỗ đặt dấu nét của kiểu chọn này, tính theo ảnh gốc: mỗi vật một điểm, có mặt thì đặt ở mặt. Chỉ để vẽ lên màn hình, không đổi gì tới độ mờ.
    func spots(_ pick: [Int]) -> [(id: Int, at: CGPoint)] {
        let ids = pick.isEmpty ? auto : pick
        quick.lock(); let had = marks[ids]; quick.unlock(); if let had { return had }
        var out: [(id: Int, at: CGPoint)] = []
        // mặt nhỏ xíu ở xa không phải chỗ lấy nét (xem findMiddle), khung mặt bị mép ảnh cắt thì có khi nằm ngoài ảnh
        let head = face.flatMap { f -> CGPoint? in let q = CGPoint(x: f.midX, y: f.midY); return f.height > 0.06 && CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.96).contains(q) ? q : nil }
        for i in ids {
            if let head, instance(at: head) == i { out.append((i, head)); continue }
            let l = i > Subject.human ? people : things, n = i > Subject.human ? i - Subject.human : i
            if let q = Subject.heart(l.w, l.h, { Int(l.v[$0]) == n }) { out.append((i, q)) }
        }
        if out.isEmpty, let head { out = [(0, head)] }
        if out.isEmpty, let v = person, let q = Subject.heart(256, 256, { v[$0] > 0.5 }) { out = [(0, q)] }
        if out.isEmpty && depthPx.isEmpty { out = [(0, CGPoint(x: 0.5, y: 0.5))] }      // không đo được xa gần thì ống kính lấy nét ở giữa ảnh
        if out.isEmpty {      // không có chủ thể: chỗ gần giữa ảnh nhất mà nằm đúng lớp đang nét
            var best = Float.infinity, q = CGPoint(x: 0.5, y: 0.5)
            for y in stride(from: 0.1, to: 0.9, by: 0.02) { for x in stride(from: 0.1, to: 0.9, by: 0.02) {
                let p = CGPoint(x: x, y: y), off = abs(depth(at: p) - middle) * 8 + Float(hypot(x - 0.5, y - 0.55)); if off < best { best = off; q = p }
            } }
            out = [(0, q)]
        }
        quick.lock(); marks[ids] = out; quick.unlock(); return out
    }
    /// Điểm nằm chắc trong vật, hơi chếch lên trên. Vật cong hay thủng giữa thì lấy điểm gần nhất còn thuộc vật.
    private static func heart(_ w: Int, _ h: Int, _ has: (Int) -> Bool) -> CGPoint? {
        var xs = [Int](repeating: 0, count: w), ys = [Int](repeating: 0, count: h), n = 0
        for y in 0..<h { for x in 0..<w where has(y * w + x) { xs[x] += 1; ys[y] += 1; n += 1 } }
        if n == 0 { return nil }
        func at(_ a: [Int], _ part: Double) -> Int { var s = 0; for (i, k) in a.enumerated() { s += k; if Double(s) >= Double(n) * part { return i } }; return a.count - 1 }
        let mx = at(xs, 0.5), my = at(ys, 0.4); var best = Int.max, q = (mx, my)
        for y in 0..<h { for x in 0..<w where has(y * w + x) { let d = (x - mx) * (x - mx) + (y - my) * (y - my); if d < best { best = d; q = (x, y) } } }
        return CGPoint(x: (CGFloat(q.0) + 0.5) / CGFloat(w), y: (CGFloat(q.1) + 0.5) / CGFloat(h))
    }
    func depth(at p: CGPoint) -> Float {
        if depthPx.isEmpty { return 0 }
        return depthPx[min(dh - 1, max(0, Int(p.y * CGFloat(dh)))) * dw + min(dw - 1, max(0, Int(p.x * CGFloat(dw))))]
    }
    /// Độ gần để lấy nét tại chỗ người dùng chạm. Máy đo xa gần nhỏ và mịn, chạm trúng vật mảnh ở gần (lưng ghế, cột, cành) thì một điểm ảnh độ gần
    /// thường đã lẫn với phông sau, nét rơi vào khoảng giữa nên cả vật lẫn phông đều mờ (ảnh quán của Sang, bản 405: "ko thấy điểm nét").
    /// Như ô lấy nét của máy ảnh: xét một ô nhỏ quanh chỗ chạm và lấy phần gần nhất trong ô (phân vị 90%, để một điểm lạc không kéo nét).
    func focusDepth(at p: CGPoint) -> Float {
        if depthPx.isEmpty { return 0 }
        let r = max(1, Int((Float(min(dw, dh)) * 0.03).rounded())), cx = Int(p.x * CGFloat(dw)), cy = Int(p.y * CGFloat(dh))
        var v: [Float] = []
        for y in max(0, cy - r)...min(dh - 1, max(0, cy + r)) { for x in max(0, cx - r)...min(dw - 1, max(0, cx + r)) where (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r { v.append(depthPx[y * dw + x]) } }
        if v.isEmpty { return depth(at: p) }
        v.sort(); return v[min(v.count - 1, v.count * 9 / 10)]
    }

    /// Chạm vào chỗ Vision không nhận ra là đồ vật (lưng ghế, ghế quầy, ống hút): trước đây chỉ có độ gần để chia nét mờ, mà độ gần thì nhỏ và mịn,
    /// chân ghế mảnh hay mép ống hút lẫn vào phông nên nhòe. Lấy vùng liền với chỗ chạm có độ gần ngang mặt nét làm khung, rồi giải viền theo màu
    /// như một chủ thể thật (cut), để vật được chạm có mép sắc. Vùng quá to (chạm vào tường, sàn rộng) hay quá vụn thì thôi, giữ cách cũ.
    func pointMatte(at p: CGPoint) -> Matte? {
        if depthPx.isEmpty || dw < 16 || dh < 16 { return nil }
        let key = [-1, Int(p.x * 64), Int(p.y * 64)]
        var had = done(key); if had.0 { return had.1 }
        lock.lock(); defer { lock.unlock() }
        had = done(key); if had.0 { return had.1 }
        let d0 = focusDepth(at: p), lo = d0 - 0.06, r = max(1, Int((Float(min(dw, dh)) * 0.03).rounded()))
        let cx = min(dw - 1, max(0, Int(p.x * CGFloat(dw)))), cy = min(dh - 1, max(0, Int(p.y * CGFloat(dh))))
        var a = [Float](repeating: 0, count: dw * dh), st: [Int] = []
        for y in max(0, cy - r)...min(dh - 1, cy + r) { for x in max(0, cx - r)...min(dw - 1, cx + r) where depthPx[y * dw + x] >= lo { let i = y * dw + x; a[i] = 1; st.append(i) } }
        var n = st.count
        while let i = st.popLast() {
            let x = i % dw, y = i / dw
            for (u, v) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where u >= 0 && v >= 0 && u < dw && v < dh {
                let j = v * dw + u; if a[j] == 0 && depthPx[j] >= lo { a[j] = 1; n += 1; st.append(j) }
            }
        }
        var m: Matte?
        let part = Float(n) / Float(dw * dh)
        if part > 0.002 && part < 0.45 { m = cut(a, dw, dh, d0, nil) }
        quick.lock(); tried.insert(key); mattes[key] = m; quick.unlock()
        return m
    }

    /// Viền của kiểu chọn này đã tính xong chưa. Trả lời ngay, không chờ.
    func ready(_ pick: [Int]) -> Bool { done(pick.isEmpty ? auto : pick).0 }
    private func done(_ ids: [Int]) -> (Bool, Matte?) { quick.lock(); defer { quick.unlock() }; return (tried.contains(ids), mattes[ids]) }
    func matte(_ pick: [Int]) -> Matte? {
        let ids = pick.isEmpty ? auto : pick; var had = done(ids); if had.0 { return had.1 }
        lock.lock(); defer { lock.unlock() }
        had = done(ids); if had.0 { return had.1 }     // luồng khác vừa tính xong trong lúc chờ
        var m: Matte?
        if let hd = handler, !ids.isEmpty {
            var a: [Float] = [], w = 0, h = 0
            func add(_ o: VNInstanceMaskObservation?, _ n: IndexSet, _ lo: Float, _ hi: Float) {
                guard let o, !n.isEmpty, let pb = try? o.generateScaledMaskForImage(forInstances: n, from: hd) else { return }
                CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
                let ww = CVPixelBufferGetWidth(pb), hh = CVPixelBufferGetHeight(pb), rb = CVPixelBufferGetBytesPerRow(pb) / 4
                if a.isEmpty { w = ww; h = hh; a = [Float](repeating: 0, count: w * h) } else if ww != w || hh != h { return }
                let d = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: Float32.self)
                a.withUnsafeMutableBufferPointer { q in for y in 0..<h { for x in 0..<w { q[y * w + x] = max(q[y * w + x], max(0, min(1, (d[y * rb + x] - lo) / (hi - lo)))) } } }
            }
            let t = ids.filter { $0 < Subject.human }
            add(found, IndexSet(t), 0, 1)
            add(folk, IndexSet(ids.filter { $0 > Subject.human }.map { $0 - Subject.human } + t.flatMap { whole[$0] ?? [] }), 0.3, 0.9)     // mặt nạ người có quầng mờ quanh viền, cắt bỏ
            if !a.isEmpty { m = cut(a, w, h, mean(ids), missing(a, w, h, ids)) }
        } else if let p = person { m = cut(p, 256, 256, 1, nil) }
        quick.lock(); tried.insert(ids); mattes[ids] = m; quick.unlock()
        return m
    }

    /// Hoa, thú cưng, ly cà phê chụp sát máy và phông ở xa hẳn: hợp để xóa phông luôn. Nhà cửa, cảnh rộng thì không.
    private(set) var isCloseUp = false
    private func checkCloseUp() -> Bool {
        if auto.isEmpty || depthPx.isEmpty || things.v.isEmpty { return false }
        var a: [Float] = [], b: [Float] = []
        for y in stride(from: 0, to: things.h, by: 2) { for x in stride(from: 0, to: things.w, by: 2) {
            let l = Int(things.v[y * things.w + x]), d = depth(at: CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(things.w), y: (CGFloat(y) + 0.5) / CGFloat(things.h)))
            if auto.contains(l) { a.append(d) } else if l == 0 { b.append(d) }
        } }
        if a.isEmpty || b.isEmpty { return false }
        let part = Float(a.count) / Float(a.count + b.count); a.sort(); b.sort()
        return part > 0.04 && part < 0.65 && a[a.count / 2] > 0.7 && a[a.count / 2] - b[b.count / 2] > 0.35
    }

    /// Phần thân mà Vision bỏ sót, ví dụ người bị ảnh cắt mất đầu chỉ được nhận ra đôi chân.
    private func missing(_ a: [Float], _ w: Int, _ h: Int, _ ids: [Int]) -> (v: [Float], w: Int, h: Int)? {
        if depthPx.isEmpty { return nil }
        let k = min(1, 384 / Float(max(dw, dh))), W = max(8, Int(Float(dw) * k)), H = max(8, Int(Float(dh) * k))
        // người dùng tự chọn thì không lan sang người hay vật khác. Tự động thì lan được, vì Vision hay đánh số nhầm phần thân bị cắt thành người khác.
        let free = ids == auto
        let others = (0..<W * H).map { i -> Bool in
            if free { return false }
            let x = (CGFloat(i % W) + 0.5) / CGFloat(W), y = (CGFloat(i / W) + 0.5) / CGFloat(H), t = things.at(x, y), p = people.at(x, y)
            if t > 0 { return !ids.contains(t) }
            return p > 0 && !ids.contains(p + Subject.human) && !whole.contains { ids.contains($0.key) && $0.value.contains(p) }
        }
        guard let v = Near.complete(Matting.resize(a, w, h, W, H), Matting.resize(depthPx, dw, dh, W, H), others, W, H, body: { [scene] i in scene.hasPerson && scene.maskAt((CGFloat(i % W) + 0.5) / CGFloat(W), (CGFloat(i / W) + 0.5) / CGFloat(H)) > 0.5 }) else { return nil }
        return (v, W, H)
    }

    private func cut(_ a: [Float], _ w: Int, _ h: Int, _ depth: Float, _ more: (v: [Float], w: Int, h: Int)?) -> Matte? {
        guard let g = guide else { return nil }
        func mask(_ W: Int, _ H: Int) -> [Float] {
            var m = Matting.resize(a, w, h, W, H)
            if let q = more { let e = Matting.resize(q.v, q.w, q.h, W, H); for i in m.indices { m[i] = max(m[i], e[i]) } }
            return m
        }
        let foot = Subject.foot(w, h) { a[$0] }, lean = lead(a, w, h, foot, depth)
        // giải viền và gỡ độ gần của phông không phụ thuộc nhau, làm cùng lúc cho nhanh
        var r = Matting.Result(coef: [], alpha: []), rear: [UInt8] = [], far: Float = 1
        DispatchQueue.concurrentPerform(iterations: 2) { k in
            // sợi mảnh chỉ cho thú không có người: ảnh có người ở bộ quen (lượt 364) bị nét nhầm dây lưới, cành rào, vệt tường, sỏi dưới chân
            if k == 0 { r = Matting.refine(g.px, mask(g.w, g.h), g.w, g.h, faces: scene.faces.map(\.box), strands: !scene.hasPerson && scene.has("animal", "mammal", "bird", "cat", "dog") > 0.3) }
            else if !depthPx.isEmpty { let q = mask(dw, dh), d = Near.behind(depthPx, q, dw, dh); far = reach(d, q, depth); rear = loose(d, q, depth, far, foot, lean).map { UInt8($0 * 255) } }
        }
        guard let t = GPU.shared.rgba16(r.coef, g.w, g.h), let v = GPU.shared.r8(r.alpha, g.w, g.h) else { return nil }
        return Matte(texture: t, alpha: v, foot: foot, depth: depth, lead: lean, open: Subject.opening(w, h) { a[$0] }, far: far,
                     behind: rear.isEmpty ? nil : GPU.shared.r8(rear, dw, dh))
    }

    /// Lá cây, cành, đồ vật nằm lửng ngang tầm chủ thể: độ gần của chúng lướt qua mặt nét, nên mở khẩu lớn thì mẩu nét mẩu mờ, trông vỡ vụn.
    /// Càng xa chủ thể thì cho lùi ra sau mặt nét một chút để cả vật cùng mềm đi. Mặt đất ngang chân và người khác trong ảnh để yên.
    private func loose(_ d: [Float], _ m: [Float], _ d0: Float, _ far: Float, _ foot: Float, _ lead: Float) -> [Float] {
        if still && green() < 0.05 { return d }      // khay đồ ăn, bàn làm việc: ly tách đặt ngang chủ thể phải nét như chủ thể
        let away = Matting.distance(dw, dh) { m[$0] > 0.5 }, long = Float(max(dw, dh)), low = min(foot, 1.5); var o = d
        // hỏi trên độ gần đã san phẳng: thân cây sần sùi mà hỏi từng điểm thì hạt đẩy ra sau, hạt để yên, thành đốm đen lấm tấm dọc mép
        let calm = Near.box(d, dw, dh, max(2, Int(long / 110)))
        for y in 0..<dh {
            let v = Float(y) / Float(dh), air = 1 - Subject.ramp(low - 0.14, low - 0.04, v); if air <= 0 { break }
            let step: Float = lead * Subject.ramp(low - 0.3, low - 0.08, v)      // như `lead` trong cocFS
            for x in 0..<dw {
                let i = y * dw + x, off = Subject.ramp(0.03, 0.14, away[i] / long)
                // vật đứng hẳn phía trước, đủ gần máy để tự nó đã mờ: bù phần `lead` để từ ngọn tới gốc mờ như nhau, không có vết cắt ngang thân cây
                if calm[i] - d0 > 0.14 { o[i] = min(1, d[i] + step * air * off); continue }
                let k: Float = 0.42 * air * off; if k <= 0.01 { continue }
                let to: Float = d0 - k * far - min(0.035, far * 0.18); if d[i] <= to { continue }
                if scene.hasPerson && scene.maskAt((CGFloat(x) + 0.5) / CGFloat(dw), (CGFloat(y) + 0.5) / CGFloat(dh)) > 0.5 { continue }
                o[i] = max(0, to)
            }
        }
        return o
    }

    /// Hàng rào, cổng, bức tường ngay sau lưng người chỉ lệch độ gần chút xíu, nhất là khi trong ảnh có vật khác rất gần máy.
    /// Đo phông ở ngang nửa trên của chủ thể (bỏ mặt đất) để phần lớn phông ở đó mờ hẳn, không còn nét ngang với người.
    private func reach(_ d: [Float], _ m: [Float], _ d0: Float) -> Float {
        var y0 = dh, y1 = 0
        for y in 0..<dh { for x in stride(from: 0, to: dw, by: 3) where m[y * dw + x] > 0.6 { y0 = min(y0, y); y1 = max(y1, y); break } }
        if y1 <= y0 { return 1 }
        var v: [Float] = []
        for y in stride(from: 0, to: (y0 + y1) / 2, by: 2) { for x in stride(from: 0, to: dw, by: 2) { let i = y * dw + x; if m[i] < 0.2 && d[i] < d0 + 0.02 { v.append(d[i]) } } }
        if v.count < 200 { return 1 }
        v.sort(); return max(scene.hasPerson ? 0.07 : 0.14, (d0 - v[v.count * 6 / 10]) / 0.8)
    }

    /// Khối nhà hay bụi cây sâu nhiều lớp: chân ở gần hơn phần giữa. Không tính thì mặt đất mờ ngay sát hàng rào còn nét, trông như cắt dán.
    private func lead(_ a: [Float], _ w: Int, _ h: Int, _ foot: Float, _ d0: Float) -> Float {
        if foot > 1 || depthPx.isEmpty { return 0 }
        // phần thấp nhất của chủ thể, 6% bề cao cuối cùng
        var v: [Float] = []; let y1 = min(h - 1, Int(foot * Float(h))), y0 = max(0, y1 - h * 6 / 100)
        for y in y0...y1 { for x in stride(from: 0, to: w, by: max(1, w / 256)) where a[y * w + x] > 0.6 { v.append(depth(at: CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w), y: (CGFloat(y) + 0.5) / CGFloat(h)))) } }
        if v.count < 8 { return 0 }
        v.sort(); return max(0, min(0.35, v[v.count * 3 / 4] - d0 - 0.02))
    }

    private func mean(_ ids: [Int]) -> Float {
        if depthPx.isEmpty { return 1 }
        var v: [Float] = []
        for (l, base) in [(things, 0), (people, Subject.human)] {
            for y in 0..<l.h { for x in 0..<l.w where l.v[y * l.w + x] > 0 && ids.contains(Int(l.v[y * l.w + x]) + base) { v.append(depth(at: CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(l.w), y: (CGFloat(y) + 0.5) / CGFloat(l.h)))) } }
        }
        return v.isEmpty ? 1 : v.sorted()[v.count / 2]
    }

    /// Tìm chân chủ thể để phông gần chân mờ ít, càng xa càng mờ nhiều như ống kính thật.
    private static func foot(_ w: Int, _ h: Int, _ at: (Int) -> Float) -> Float {
        for y in stride(from: h - 1, through: 0, by: -max(1, h / 200)) {
            var n = 0; for x in stride(from: 0, to: w, by: max(1, w / 256)) where at(y * w + x) > 0.6 { n += 1 }
            if n >= 3 { let f = Float(y) / Float(h); return f > 0.96 ? 2 : f }
        }
        return 2
    }

    /// Người đứng xa chỉ cao một phần nhỏ khung hình: mờ mạnh như chụp cận mặt thì cảnh thật trông như mô hình đồ chơi.
    private static func opening(_ w: Int, _ h: Int, _ at: (Int) -> Float) -> Float {
        var x0 = w, x1 = 0, y0 = h, y1 = 0; let dx = max(1, w / 256), dy = max(1, h / 256)
        for y in stride(from: 0, to: h, by: dy) { for x in stride(from: 0, to: w, by: dx) where at(y * w + x) > 0.6 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        if x1 <= x0 || y1 <= y0 { return 1 }
        let part = Float(max(x1 - x0, y1 - y0)) / Float(min(w, h)), t = max(0, min(1, (part - 0.2) / 0.45))
        return 0.55 + 0.45 * t * t * (3 - 2 * t)
    }

    /// Ảnh không kèm độ sâu thì đo bằng mô hình.
    private func guess(_ cg: CGImage) {
        guard let g = Photo.pixels(source, maxSide: 768) else { return }
        var gray = [Float](repeating: 0, count: g.w * g.h)
        for i in 0..<gray.count {
            let r = Float(g.px[i * 4]), v = Float(g.px[i * 4 + 1]), b = Float(g.px[i * 4 + 2])
            gray[i] = (r * 0.3 + v * 0.59 + b * 0.11) / 255
        }
        guard let d = Near.read(cg, gray, g.w, g.h) else { return }
        depthPx = d; dw = g.w; dh = g.h; shot = g.px; depth = GPU.shared.r8(d.map { UInt8($0 * 255) }, dw, dh)
    }
    /// Vật gần nhất phía trước điểm nét mờ tới đâu (0...1), 0 là không có gì đứng trước.
    func front(_ d0: Float, _ calm: Float = 0) -> Float {
        if depthPx.isEmpty { return 0 }
        var v: [Float] = []; for i in stride(from: 0, to: depthPx.count, by: 37) { v.append(depthPx[i]) }
        v.sort(); return max(0, min(1, (v[v.count * 995 / 1000] - d0 - 0.06 - 0.08 * calm) / (0.5 + 0.3 * calm)))
    }
    /// Vật đứng nổi lên khỏi những gì ở hai bên nó: hàng cây, ngôi chùa, người đi trên phố.
    /// So theo chiều ngang nên mặt đất, vốn chỉ gần dần xuống dưới, không bị nhầm là vật. nil = không có gì nổi.
    private func standout() -> Float? {
        if dw < 32 || dh < 32 || depthPx.count != dw * dh { return nil }
        let r = Int(Float(dw) * 0.15), bins = 40; var hist = [Float](repeating: 0, count: bins), sum = hist, total: Float = 0
        for y in stride(from: 0, to: dh, by: 2) {
            let row = y * dw, v = (Float(y) / Float(dh) - 0.5) / 0.34, ky = exp(-v * v)
            var run: Float = 0; for k in -r...r { run += depthPx[row + max(0, min(dw - 1, k))] }
            for x in 0..<dw {
                let d = depthPx[row + x], u = (Float(x) / Float(dw) - 0.5) / 0.32, up = d - run / Float(2 * r + 1)
                run += depthPx[row + min(dw - 1, x + r + 1)] - depthPx[row + max(0, x - r)]
                if up <= 0.03 { continue }
                let k = min(1, (up - 0.03) / 0.12) * ky * exp(-u * u), b = min(bins - 1, Int(d * Float(bins)))
                hist[b] += k; sum[b] += k * d; total += k
            }
        }
        if total < Float(dw * dh / 2) * 0.004 { return nil }
        func near(_ a: [Float], _ b: Int, _ w: [Float]) -> Float { var s: Float = 0; for (j, k) in w.enumerated() { let i = b + j - w.count / 2; if i >= 0 && i < bins { s += a[i] * k } }; return s }
        let top = (0..<bins).max { near(hist, $0, [1, 2, 3, 2, 1]) < near(hist, $1, [1, 2, 3, 2, 1]) } ?? 0
        let flat = [Float](repeating: 1, count: 7), n = near(hist, top, flat); return n > 0 ? near(sum, top, flat) / n : nil
    }
    /// Không rõ chủ thể: lấy nét vào vật nổi bật, không có thì vật gần ở giữa ảnh.
    private(set) var middle: Float = 0
    private func findMiddle() -> Float {
        var v: [Float] = []
        // không tách được người nhưng thấy mặt: lấy nét vào mặt lớn nhất
        if let f = face, f.height > 0.06 {
            for y in stride(from: 0.3, to: 0.7, by: 0.05) { for x in stride(from: 0.3, to: 0.7, by: 0.05) { v.append(depth(at: CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y))) } }
            v.sort(); return min(1, v[v.count / 2] + 0.03)      // nhích về phía trước để vai và tay cũng nét
        }
        let s = standout() ?? notice() ?? center()
        return already(s) ?? s
    }
    /// Món đồ bắt mắt nhất quãng giữa ảnh hơi chếch xuống: màu khác hẳn phần còn lại và nhiều chi tiết. Trả về độ gần của nó; nil = không món nào trội.
    private func notice() -> Float? {
        guard let g = guide, dw > 32, dh > 32, depthPx.count == dw * dh, g.w > 96, g.h > 96 else { return nil }
        let k = 96 / Float(max(g.w, g.h)), w = max(8, Int(Float(g.w) * k)), h = max(8, Int(Float(g.h) * k)), n = w * h
        var red = [Float](repeating: 0, count: n), blue = red, edge = red, near = red, count = red
        func gray(_ i: Int) -> Float { Float(g.px[i * 4]) * 0.3 + Float(g.px[i * 4 + 1]) * 0.59 + Float(g.px[i * 4 + 2]) * 0.11 }
        for y in stride(from: 1, to: g.h, by: 2) { for x in stride(from: 1, to: g.w, by: 2) {
            let i = y * g.w + x, c = min(h - 1, y * h / g.h) * w + min(w - 1, x * w / g.w)
            let r = Float(g.px[i * 4]) / 255, v = Float(g.px[i * 4 + 1]) / 255, b = Float(g.px[i * 4 + 2]) / 255, l = gray(i)
            red[c] += r - v; blue[c] += (r + v) / 2 - b; count[c] += 1
            edge[c] += abs(l - gray(i - 1)) + abs(l - gray(i - g.w))
            near[c] += depthPx[min(dh - 1, y * dh / g.h) * dw + min(dw - 1, x * dw / g.w)]
        } }
        for i in 0..<n { let m = max(1, count[i]); red[i] /= m; blue[i] /= m; edge[i] /= m; near[i] /= m }
        let r0 = red.sorted()[n / 2], b0 = blue.sorted()[n / 2]
        var odd = Near.fill(n) { i -> Float in let a = red[i] - r0, b = blue[i] - b0; return (a * a + b * b).squareRoot() }
        func level(_ a: [Float]) -> Float { a.sorted()[n * 97 / 100] + 0.001 }
        let o1 = level(odd), e1 = level(edge)
        for i in 0..<n { odd[i] = min(1, odd[i] / o1) * (0.25 + min(1, edge[i] / e1)) }
        odd = Near.box(odd, w, h, 2)
        let bins = 40; var hist = [Float](repeating: 0, count: bins), sum = hist, total: Float = 0
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x, u = ((Float(x) + 0.5) / Float(w) - 0.5) / 0.3, v = ((Float(y) + 0.5) / Float(h) - 0.58) / 0.27
            let s = odd[i] * exp(-u * u - v * v), m = s * s, b = min(bins - 1, Int(near[i] * Float(bins)))
            hist[b] += m; sum[b] += m * near[i]; total += m
        } }
        func span(_ a: [Float], _ b: Int, _ w: [Float]) -> Float { var s: Float = 0; for (j, k) in w.enumerated() { let i = b + j - w.count / 2; if i >= 0 && i < bins { s += a[i] * k } }; return s }
        let top = (0..<bins).max { span(hist, $0, [1, 2, 3, 2, 1]) < span(hist, $1, [1, 2, 3, 2, 1]) } ?? 0
        let flat = [Float](repeating: 1, count: 7), got = span(hist, top, flat)
        return got > total * 0.3 && got > 0 ? span(sum, top, flat) / got : nil
    }
    private func center() -> Float {
        var v: [Float] = []
        for y in stride(from: 0.38, to: 0.68, by: 0.01) { for x in stride(from: 0.36, to: 0.64, by: 0.01) { v.append(depth(at: CGPoint(x: x, y: y))) } }
        v.sort(); return v[v.count * 3 / 4]
    }

    /// Ảnh vốn đã xóa phông sẵn từ ống kính: chỗ nào đang nét thì phải giữ chỗ đó, làm mờ nó đi là hỏng ảnh.
    /// So độ gắt của các mép ở từng lớp xa gần. nil = ảnh nét đều, hoặc `d0` vốn đã nằm ở lớp nét.
    private func already(_ d0: Float) -> Float? {
        guard let g = guide, !depthPx.isEmpty, g.w > 64, g.h > 64 else { return nil }
        let w = g.w, h = g.h, n = w * h, bins = 12
        var a = [Float](repeating: 0, count: n); for i in 0..<n { a[i] = Float(g.px[i * 4]) * 0.3 + Float(g.px[i * 4 + 1]) * 0.59 + Float(g.px[i * 4 + 2]) * 0.11 }
        let b = Near.box(a, w, h, 3); var v = [[Float]](repeating: [], count: bins), all = [Int](repeating: 0, count: bins)
        for y in 10..<(h - 10) { for x in 10..<(w - 10) {
            let i = y * w + x, u = b[i + 4] - b[i - 4], t = b[i + 4 * w] - b[i - 4 * w], wide = (u * u + t * t).squareRoot()
            if wide < 40 { continue }
            let p = a[i + 1] - a[i - 1], q = a[i + w] - a[i - w]
            v[min(bins - 1, Int(depthPx[min(dh - 1, y * dh / h) * dw + min(dw - 1, x * dw / w)] * Float(bins)))].append((p * p + q * q).squareRoot() / wide)
        } }
        for k in 0..<bins { all[k] = v[k].count; if all[k] > n / 500 { v[k].sort(); v[k] = [v[k][all[k] * 3 / 4]] } else { v[k] = [] } }
        let have = v.compactMap(\.first).sorted(); if have.count < 4 { return nil }
        guard let top = (0..<bins).max(by: { v[$0].first ?? 0 < v[$1].first ?? 0 }), let best = v[top].first, best > 0.4, have[have.count / 2] < best * 0.7 else { return nil }
        // lớp nét thật thì lớp kề bên cũng còn khá nét. Đột ngột một lớp là hàng rào, chữ, họa tiết.
        if max(top > 0 ? v[top - 1].first ?? 0 : 0, top < bins - 1 ? v[top + 1].first ?? 0 : 0) < best * 0.7 { return nil }
        let mine = v[min(bins - 1, Int(d0 * Float(bins)))].first ?? 0
        return mine < best * 0.7 ? (Float(top) + 0.5) / Float(bins) : nil
    }

    /// Ảnh chân dung của iPhone có kèm bản đồ độ gần.
    private func readDepth(_ s: Source) {
        guard let u = s.url, let i = CIImage(contentsOf: u, options: [.auxiliaryDisparity: true, .applyOrientationProperty: true]), i.extent.width > 16 else { return }
        let k = min(1, 768 / max(i.extent.width, i.extent.height)), w = Int(i.extent.width * k), h = Int(i.extent.height * k)
        let j = i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
        var a = [Float](repeating: 0, count: w * h)
        // CIContext ghi hàng trên cùng trước, khớp với chiều của ảnh trên GPU
        a.withUnsafeMutableBytes { Photo.ci.render(j, toBitmap: $0.baseAddress!, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .Rf, colorSpace: nil) }
        let v = a.filter { $0.isFinite }.sorted(); if v.count < 100 { return }
        let lo = v[v.count / 100], hi = v[v.count * 99 / 100]; if hi - lo < 1e-4 { return }
        depthPx = a.map { $0.isFinite ? max(0, min(1, ($0 - lo) / (hi - lo))) : 0 }; dw = w; dh = h
        depth = GPU.shared.r8(depthPx.map { UInt8($0 * 255) }, w, h)
    }
}

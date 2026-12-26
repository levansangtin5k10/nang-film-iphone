import CoreImage
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import Vision

// Tờ in thử: cả cuộn phim xếp thành các dải trên một tờ, như tờ in tiếp xúc trong phòng tối.

/// Chỗ của từng thứ trên tờ, đơn vị tự chọn: khung ngang 300 x 200. Khung xem trước và ảnh lưu dùng chung.
struct SheetPlan {
    let n: Int, tall: Bool
    static let gap: CGFloat = 10, rim: CGFloat = 46, edge: CGFloat = 44, space: CGFloat = 16
    /// Số cột sao cho tờ hơi cao hơn rộng, vừa màn hình điện thoại cầm dọc nên từng ảnh to nhất.
    var cols: Int { min(max(1, n), max(1, Int((CGFloat(n) * (strip + Self.space) / (cell.width + Self.gap) / 1.3).squareRoot().rounded()))) }
    var rows: Int { max(1, (n + cols - 1) / cols) }
    var cell: CGSize { tall ? CGSize(width: 200, height: 267) : CGSize(width: 300, height: 200) }
    var strip: CGFloat { cell.height + 2 * Self.rim }
    var size: CGSize { CGSize(width: 2 * Self.edge + CGFloat(cols) * (cell.width + Self.gap) + Self.gap, height: 2 * Self.edge + CGFloat(rows) * strip + CGFloat(rows - 1) * Self.space) }
    func frame(_ k: Int) -> CGRect {
        CGRect(x: Self.edge + Self.gap + CGFloat(k % cols) * (cell.width + Self.gap), y: Self.edge + CGFloat(k / cols) * (strip + Self.space) + Self.rim, width: cell.width, height: cell.height)
    }
    /// Vòng bút sáp khoanh quanh một ảnh, hơi méo và chờm nét như vẽ tay.
    func ring(_ k: Int) -> Path {
        let r = frame(k), lean = Double(k % 5) * 0.05
        return Path { p in
            for i in stride(from: 0, through: 430, by: 4) {
                let t = Double(i - 120) * .pi / 180, s = 1 + 0.035 * sin(t * 2.3 + lean * 9) + Double(i) * 0.00016
                let q = CGPoint(x: r.midX + r.width * 0.54 * s * cos(t), y: r.midY + r.height * 0.57 * s * sin(t + 0.04 + lean * 0.4))
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
        }
    }
    static let wax = Color(red: 0.88, green: 0.17, blue: 0.13)

    /// Vẽ cả tờ. `shots`: ảnh đã lên màu, nil là chưa xong thì để khung trống.
    @MainActor func draw(_ shots: [(CGImage?, CGPoint)], film: String, rings: Set<Int>, pixels: CGFloat) -> CGImage? {
        let k = min(3, sqrt(pixels / (size.width * size.height))), W = Int(size.width * k), H = Int(size.height * k)
        guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: Photo.p3, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: k, y: -k)
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { c.setFillColor(red: r, green: g, blue: b, alpha: 1) }
        fill(0.024, 0.02, 0.02); c.fill(CGRect(origin: .zero, size: size))
        let wide = size.width - 2 * Self.edge, holes = Int((wide / 25).rounded()), step = wide / CGFloat(holes)
        for r in 0..<rows {
            let y = Self.edge + CGFloat(r) * (strip + Self.space)
            fill(0.106, 0.087, 0.079); c.fill(CGRect(x: Self.edge, y: y, width: wide, height: strip)); fill(0.016, 0.012, 0.012)
            for i in 0..<holes { for h in [y + 17, y + strip - 37] { c.addPath(CGPath(roundedRect: CGRect(x: Self.edge + (CGFloat(i) + 0.5) * step - 7, y: h, width: 14, height: 20), cornerWidth: 4, cornerHeight: 4, transform: nil)) } }
            c.fillPath()
        }
        for (i, s) in shots.enumerated() {
            let f = frame(i)
            guard let g = s.0 else { fill(0.16, 0.135, 0.125); c.fill(f); continue }
            let w = CGFloat(g.width), h = CGFloat(g.height), z = max(f.width / w, f.height / h), sw = w * z, sh = h * z
            let x = f.minX - min(sw - f.width, max(0, s.1.x * sw - f.width / 2)), y = f.minY - min(sh - f.height, max(0, s.1.y * sh - f.height * 0.45))
            c.saveGState(); c.clip(to: f); c.translateBy(x: x, y: y + sh); c.scaleBy(x: 1, y: -1); c.draw(g, in: CGRect(x: 0, y: 0, width: sw, height: sh)); c.restoreGState()
        }
        // chữ sáng ở mép phim
        UIGraphicsPushContext(c); defer { UIGraphicsPopContext() }
        let look: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10.5, weight: .bold), .foregroundColor: UIColor(red: 0.886, green: 0.549, blue: 0.243, alpha: 1), .kern: 0.4]
        func text(_ s: String, _ x: CGFloat, _ y: CGFloat, mid: Bool) { let t = NSAttributedString(string: s, attributes: look), z = t.size(); t.draw(at: CGPoint(x: mid ? x - z.width / 2 : x, y: y - z.height / 2)) }
        for i in 0..<(rows * cols) {
            let f = frame(i); text("\(i + 1)", f.midX, f.minY - Self.rim + 8.5, mid: true); text("▸ \(i + 1)A", f.midX, f.maxY + Self.rim - 8, mid: true)
            if (i % cols) % 2 == 0 { text(film.uppercased(), f.minX, f.minY - Self.rim + 8.5, mid: false) }
        }
        c.setStrokeColor(red: 0.88, green: 0.17, blue: 0.13, alpha: 0.93); c.setLineWidth(6); c.setLineCap(.round); c.setLineJoin(.round)
        for i in rings where i < shots.count { c.addPath(ring(i).cgPath); c.strokePath() }
        return c.makeImage()
    }
}

@MainActor @Observable final class Proof {
    struct Shot: Identifiable { let id = UUID(); let raw: CGImage, at: CGPoint; var done: CGImage?; var ring = false }
    static let most = 36
    // @Observable chỉ nhận mỗi dòng một biến
    var shots: [Shot] = []
    var cam = "nang"
    var tall: Bool?             // nil: tự chọn theo số ảnh nhiều hơn
    var base: UIImage?
    var loading = 0
    var saved: URL?
    var saving = false
    var note: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var missed = 0      // ảnh hỏng hoặc chưa tải được từ iCloud
    var isTall: Bool { tall ?? (shots.filter { $0.raw.height > $0.raw.width }.count * 2 > shots.count) }
    var plan: SheetPlan { SheetPlan(n: shots.count, tall: isTall) }
    var ready: Bool { !shots.isEmpty && loading == 0 && shots.allSatisfy { $0.done != nil } }
    var film: String { Catalog.cam(cam)?.title ?? "" }
    private var pairs: [(CGImage?, CGPoint)] { shots.map { ($0.done, $0.at) } }

    /// Đọc ảnh cỡ nhỏ vừa đủ cho một khung, tìm mặt người để khung không cắt mất đầu.
    nonisolated static func read(_ u: URL) -> Shot? {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900]
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let g = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { return nil }
        let q = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: g).perform([q])
        let r = (q.results ?? []).map(\.boundingBox).filter { $0.height > 0.04 }.reduce(CGRect.null) { $0.union($1) }
        return Shot(raw: g, at: r.isNull ? CGPoint(x: 0.5, y: 0.42) : CGPoint(x: r.midX, y: 1 - r.midY))
    }
    func add(_ s: Shot?) { 
        loading = max(0, loading - 1); if s == nil { missed += 1 }; if let s, shots.count < Self.most { shots.append(s) }
        if loading == 0 { if missed > 0 { say(tr("Có %ld ảnh không đọc được", missed)); missed = 0 }; tidy(); develop() }
    }
    func remove(_ i: Int) { guard shots.indices.contains(i) else { return }; shots.remove(at: i); tidy() }
    func wear(_ id: String) { cam = id; for i in shots.indices { shots[i].done = nil }; develop() }
    func tidy() { saved = nil; base = shots.isEmpty ? nil : plan.draw(pairs, film: film, rings: [], pixels: 3e6).map { UIImage(cgImage: $0) } }
    /// Lên màu lần lượt từng ảnh. Đổi film giữa chừng thì bỏ lượt cũ.
    func develop() {
        job?.cancel(); var p = Params(); p.use(camera: Catalog.cam(cam) ?? Catalog.cams[0]); p.frame = 0; p.date = false; let look = p, first = Int.random(in: 1...99_999)
        job = Task {
            let todo = shots.filter { $0.done == nil }; var last = Date()
            for (i, s) in todo.enumerated() {
                var worn = look; worn.lk = first + i; let q = worn      // mỗi tấm một vệt sáng, một lớp bụi riêng
                while UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } }      // ở nền thì iOS không cho dùng GPU
                let g = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    guard let t = try? Photo.texture(CIImage(cgImage: s.raw), maxSide: nil, mips: true, raw: false), let o = Renderer().still(Source(texture: t, headroom: 1), q, maxSide: 900) else { return nil }
                    return Photo.cgImage(o)
                }.value
                if Task.isCancelled { return }
                if let i = shots.firstIndex(where: { $0.id == s.id }) { shots[i].done = g ?? s.raw }
                if Date().timeIntervalSince(last) > 0.6 { tidy(); last = Date() }
            }
            tidy()
        }
    }
    func stop() { job?.cancel() }
    func say(_ s: String) { note = s; Task { try? await Task.sleep(for: .seconds(2.4)); if note == s { note = nil } } }

    /// Dựng tờ đủ cỡ rồi ghi vào Ảnh.
    func save() {
        guard ready, !saving else { return }
        if Catalog.cam(cam)?.p ?? 0 != 0, !Store.shared.need() { return }
        saving = true
        Task {
            defer { saving = false }
            let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly), rings = Set(shots.indices.filter { shots[$0].ring })
            guard let g = plan.draw(pairs, film: film, rings: rings, pixels: 16e6) else { say(tr("Chưa lưu được ảnh. Hãy thử lại.")); return }
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("NangFilm-to-\(Int(Date().timeIntervalSince1970)).heic")
            let made = await Task.detached(priority: .userInitiated) { () -> Bool in
                (try? Photo.ci.writeHEIFRepresentation(of: CIImage(cgImage: g), to: u, format: .RGBA8, colorSpace: Photo.p3, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.92])) != nil
            }.value
            guard made else { say(tr("Chưa lưu được ảnh. Hãy thử lại.")); return }
            saved = u
            guard ok == .authorized || ok == .limited else { say(tr("Chưa được phép lưu vào Ảnh. Bấm nút chia sẻ để lưu cách khác.")); return }
            do { try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: u, options: nil) }; Haptic.done(); say(tr("Đã lưu vào Ảnh, %@ × %@", "\(g.width)", "\(g.height)")) } catch { say(tr("Chưa lưu được ảnh. Hãy thử lại.")) }
        }
    }
}

struct ProofScreen: View {
    let start: String, close: () -> Void
    @State private var m = Proof()
    @State private var picking = false
    @State private var share = false
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Tờ in thử").font(.system(size: 17, weight: .semibold))
                HStack {
                    Button { m.stop(); close() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).background(Theme.up.opacity(0.7), in: Circle()) }.accessibilityLabel("Đóng")
                    Spacer()
                    if m.saved != nil { Button { share = true } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).background(Theme.up.opacity(0.7), in: Circle()) }.accessibilityLabel("Chia sẻ") }
                    Button { m.save() } label: { Text("Lưu").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 18).frame(height: 40).foregroundStyle(Theme.bg).background(Theme.sun, in: Capsule()) }.disabled(!m.ready || m.saving).opacity(m.ready && !m.saving ? 1 : 0.45).accessibilityIdentifier("luuto")
                }
            }.padding(.horizontal, 14).padding(.vertical, 5)
            page.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 10).padding(.vertical, 6)
            Text(m.loading > 0 ? tr("Đang mở ảnh, còn %ld", m.loading) : !m.ready && !m.shots.isEmpty ? tr("Đang lên màu film…") : tr("Chạm ảnh để khoanh bút sáp đỏ, giữ để bỏ ra")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(Catalog.cams) { c in Button { Haptic.tick(); m.wear(c.id) } label: { Chip(t: c.n, on: c.id == m.cam, pro: c.p != 0) }.buttonStyle(.plain) } }.padding(.horizontal, 14) }.frame(height: 44).padding(.top, 8)
            HStack(spacing: 7) {
                Button { picking = true } label: { Chip(t: "Thêm ảnh", on: false) }.disabled(m.shots.count >= Proof.most || m.loading > 0)
                Button { Haptic.tick(); m.tall = true; m.tidy() } label: { Chip(t: "Khung dọc", on: m.isTall) }
                Button { Haptic.tick(); m.tall = false; m.tidy() } label: { Chip(t: "Khung ngang", on: !m.isTall) }
            }.buttonStyle(.plain).frame(height: 44).padding(.bottom, 6)
        }
        .background(Theme.bg.ignoresSafeArea()).foregroundStyle(Theme.ink).tint(Theme.sun)
        .sheet(isPresented: $picking) { ManyPicker(limit: Proof.most - m.shots.count, begin: { n in picking = false; if n == 0 { if m.shots.isEmpty { close() } } else { m.loading = n } }, got: { m.add($0) }).ignoresSafeArea() }
        .sheet(isPresented: $share) { if let u = m.saved { ShareSheet(items: [u]).presentationDetents([.medium, .large]) } }
        .sheet(isPresented: Bindable(Store.shared).showing) { ProSheet() }
        .onDisappear { m.stop() }
        .onAppear {
            m.cam = start
            #if DEBUG
            if let v = ProcessInfo.processInfo.environment["NF_TO"], m.shots.isEmpty {
                let f = v.split(separator: ",").map { URL(fileURLWithPath: String($0)) }; m.loading = f.count
                Task { for u in f { m.add(await Task.detached { Proof.read(u) }.value) } }; return
            }
            #endif
            if m.shots.isEmpty { picking = true }
        }
    }
    private var page: some View {
        GeometryReader { g in
            if let b = m.base {
                let z = m.plan.size, k = min(g.size.width / z.width, g.size.height / z.height), plan = m.plan
                ZStack(alignment: .topLeading) {
                    Image(uiImage: b).resizable().accessibilityHidden(true)
                    Canvas { c, _ in
                        c.scaleBy(x: k, y: k)
                        for (i, s) in m.shots.enumerated() where s.ring { c.stroke(plan.ring(i), with: .color(SheetPlan.wax.opacity(0.93)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
                    }.allowsHitTesting(false)
                    ForEach(Array(m.shots.enumerated()), id: \.element.id) { i, s in
                        let f = plan.frame(i)
                        Button { Haptic.tick(); m.shots[i].ring.toggle(); m.saved = nil } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain)
                            .contextMenu { Button(role: .destructive) { withAnimation(.snappy) { m.remove(i) } } label: { Label("Bỏ ảnh này", systemImage: "trash") } }
                            .frame(width: f.width * k, height: f.height * k).offset(x: f.minX * k, y: f.minY * k)
                            .accessibilityLabel(tr("Ảnh %ld", i + 1)).accessibilityValue(tr(s.ring ? "Đã khoanh" : "Chưa khoanh"))
                    }
                }.frame(width: z.width * k, height: z.height * k).position(x: g.size.width / 2, y: g.size.height / 2)
            } else if m.loading > 0 { ProgressView().tint(Theme.ink).position(x: g.size.width / 2, y: g.size.height / 2) }
            if let t = m.note ?? (m.saving ? tr("Đang in tờ phim…") : nil) { Text(t).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 9).background(.black.opacity(0.7), in: Capsule()).frame(maxWidth: .infinity).padding(.top, 10) }
        }
    }
}

/// Chọn nhiều ảnh một lượt, giữ thứ tự chọn.
struct ManyPicker: UIViewControllerRepresentable {
    let limit: Int, begin: (Int) -> Void, got: (Proof.Shot?) -> Void
    func makeCoordinator() -> C { C(self) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var c = PHPickerConfiguration(); c.filter = .images; c.selectionLimit = max(1, limit); c.selection = .ordered; c.preferredAssetRepresentationMode = .current
        let v = PHPickerViewController(configuration: c); v.delegate = context.coordinator; return v
    }
    func updateUIViewController(_ v: PHPickerViewController, context: Context) {}
    final class C: NSObject, PHPickerViewControllerDelegate {
        let o: ManyPicker; init(_ o: ManyPicker) { self.o = o }
        func picker(_ picker: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
            o.begin(r.count); let got = o.got
            Task { @MainActor in      // lần lượt từng ảnh, để đúng thứ tự và không đầy bộ nhớ
                for p in r.map(\.itemProvider) {
                    let s: Proof.Shot? = await withCheckedContinuation { k in
                        let t = p.registeredTypeIdentifiers.compactMap { UTType($0) }, type = t.first { $0.conforms(to: .rawImage) } ?? t.first { $0.conforms(to: .image) } ?? .image
                        p.loadFileRepresentation(forTypeIdentifier: type.identifier) { u, _ in k.resume(returning: u.flatMap { Proof.read($0) }) }
                    }
                    got(s)
                }
            }
        }
    }
}

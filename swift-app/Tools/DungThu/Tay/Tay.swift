import XCTest

/// Dùng app như người thật trên iPhone giả lập: mở ảnh, bấm Tự động, chọn màu film, xóa phông, lưu.
/// Mỗi bước chụp một màn hình vào thư mục NF_OUT.
final class Tay: XCTestCase {
    private var app: XCUIApplication!
    private var out = "/tmp/tay", bai = "", step = 0
    private var extra: [String: String] = [:]      // biến môi trường thêm cho start()

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication(bundleIdentifier: "com.nangfilm.swift")
        out = ProcessInfo.processInfo.environment["NF_OUT"] ?? out
    }

    private func shot(_ t: String) {
        step += 1
        let u = URL(fileURLWithPath: "\(out)/\(bai)_\(step)\(t).png")
        do { try XCUIScreen.main.screenshot().pngRepresentation.write(to: u) } catch { print("TAY LOI ghi", error) }
    }
    private func note(_ s: String) { print("TAY", bai, s); if s.hasPrefix("LOI") { XCTFail(s) } }     // có lỗi thì bài phải báo hỏng, không lẫn với bài đạt

    /// App rảnh khi nút Lưu bấm được.
    private func idle(_ seconds: Double = 240) {
        let b = app.buttons["Lưu"], from = Date(), end = from.addingTimeInterval(seconds)
        while Date() < end { if b.exists && b.isEnabled { break }; usleep(300_000) }
        if Date() >= end { note("LOI: chờ quá \(Int(seconds)) giây, màn hình đang ghi: " + app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).filter { $0.hasPrefix("Đang") }.joined(separator: ", ")) } else if Date().timeIntervalSince(from) > 20 { note("chờ \(Int(Date().timeIntervalSince(from))) giây") }
        usleep(900_000)
    }
    private func press(_ label: String) {
        let b = app.buttons[label].firstMatch
        // ô nằm ngoài dải chưa được dựng: vuốt dải ô màu tới khi thấy
        if !b.waitForExistence(timeout: 3) {
            let row = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
            for i in 0..<30 where !b.exists { let d: CGFloat = i < 15 ? -190 : 190; row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: d, dy: 0))) }
        }
        if !b.exists { note("LOI: không thấy nút \(label)"); return }
        if reveal(b) { b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() } else { note("LOI: không vuốt tới được nút \(label)") }
    }
    /// Nút nằm ngoài màn hình: vuốt dải chứa nó tới khi thấy.
    private func reveal(_ b: XCUIElement) -> Bool {
        func seen() -> Bool { let r = b.frame; return r.width > 1 && r.midX > 24 && r.midX < app.frame.width - 24 }
        let row = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: b.frame.height > 1 ? b.frame.midY : app.frame.height * 0.76))
        for _ in 0..<10 where !seen() {
            let d: CGFloat = b.frame.midX > app.frame.midX ? -170 : 170
            row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: d, dy: 0)))
        }
        return seen()
    }
    private func start(_ photo: String?, keep: Bool = false) {
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = (photo.map { keep ? ["NF_PHOTO": $0, "NF_KEEP": "1"] : ["NF_PHOTO": $0] } ?? [:]).merging(extra) { a, _ in a }
        let t = Date(); app.launch(); note(String(format: "mở app %.1f giây", Date().timeIntervalSince(t))); idle(); note(String(format: "xong ảnh %.1f giây", Date().timeIntervalSince(t)))
        let c = app.buttons["Bắt đầu"]; if c.waitForExistence(timeout: 3) || !app.buttons["Lưu"].isEnabled && c.waitForExistence(timeout: 60) { shot("huongdan"); c.tap() }
    }
    private func dial(_ dx: CGFloat) {
        let d = app.descendants(matching: .any)["Độ xóa"].firstMatch
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND value BEGINSWITH 'f/'", "Độ xóa")).firstMatch
        let e = all.exists ? all : d
        if !e.exists { note("LOI: không thấy thước mở khẩu"); return }
        let c = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0)))
    }

    private func run(_ n: String, photo: String?, auto: Int, look: String?, lens: String, open: CGFloat, focus: CGVector?) {
        // trang ảnh tự do đôi khi bận, không tải được ảnh thử: báo bỏ qua cho rõ, đừng để lẫn với lỗi của app
        if let photo, !FileManager.default.fileExists(atPath: photo) { print("TAY", n, "BO QUA: thiếu ảnh thử", photo); return }
        bai = n; step = 0; start(photo); shot("mo")
        for _ in 0..<auto { press("Tự động"); usleep(400_000); idle() }
        shot("tudong")
        if let look { press("Film"); usleep(700_000); press(look); sleep(1); shot("film") }
        press("Xóa phông"); sleep(1)
        for _ in 0..<40 where app.staticTexts["Đang đo xa gần…"].exists { sleep(1) }
        shot("daunet"); let t0 = Date(); press(lens); sleep(2); note("đổi ống kính \(String(format: "%.1f", Date().timeIntervalSince(t0))) giây")
        shot("ongkinh")
        dial(open); sleep(2); shot("mokhau")
        if let focus { app.coordinate(withNormalizedOffset: focus).tap(); sleep(2); shot("laynet"); sleep(3) }
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: không thấy báo đã lưu") }
        shot("luu")
        // lưu xong nút Lưu thành Chia sẻ, đổi màu thì trở lại Lưu
        if !app.buttons["Chia sẻ"].waitForExistence(timeout: 5) { note("LOI: lưu xong không thấy nút Chia sẻ") }
        press("Hoàn tác"); if !app.buttons["Lưu"].waitForExistence(timeout: 5) { note("LOI: đã chỉnh tiếp mà chưa thấy lại nút Lưu") }
    }

    /// Mở ảnh qua đúng bảng chọn ảnh của iPhone.
    func test1ThuVien() {
        bai = "0thuvien"; step = 0; start(nil); shot("anhmau")
        press("Mở ảnh"); sleep(5)
        // bảng chọn ảnh của máy giả lập có khi tải rất lâu: chờ tới 4 phút, chạm ảnh tới khi bảng đóng lại thật
        let loading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đang tải' OR label BEGINSWITH 'Loading'")).firstMatch
        let from = Date(); while loading.exists && Date().timeIntervalSince(from) < 240 { sleep(2) }
        shot("bangchon"); note("bảng chọn ảnh \(Int(Date().timeIntervalSince(from))) giây")
        let open = app.buttons["Mở ảnh"].firstMatch
        for _ in 0..<3 where !(open.exists && open.isHittable) {
            let img = app.scrollViews.images.firstMatch.exists ? app.scrollViews.images.firstMatch : app.images.matching(NSPredicate(format: "label CONTAINS 'hoto' OR label CONTAINS 'nh,'")).firstMatch
            if img.waitForExistence(timeout: 15) { img.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            sleep(8)
        }
        if open.exists && open.isHittable { idle() } else { note("LOI: chưa chọn được ảnh, bảng chọn vẫn mở") }
        let c = app.buttons["Bắt đầu"]; if c.waitForExistence(timeout: 3) { c.tap() }
        shot("damo")
    }
    func test2CaPhe() { run("1caphe", photo: "/tmp/anh/caphe0.jpg", auto: 1, look: nil, lens: "Tròn mềm", open: -90, focus: nil) }
    func test3PhoDem() { run("2phodem", photo: "/tmp/anh/pho0.jpg", auto: 1, look: "Điện Ảnh 50", lens: "Bong bóng", open: -110, focus: CGVector(dx: 0.33, dy: 0.42)) }
    func test4BeGai() { run("3begai", photo: "/tmp/anh/danglong1.jpg", auto: 1, look: "Chân Dung", lens: "Xoáy", open: -110, focus: CGVector(dx: 0.55, dy: 0.32)) }
    func test5QuyOng() { run("4quyong", photo: "/tmp/anh/caphe1.jpg", auto: 2, look: nil, lens: "Điện ảnh", open: -60, focus: nil) }

    /// Ảnh có mụn: xem trước và sau khi bấm Tự động, phóng to để soi da.
    func test6Da() {
        for (n, f) in [("5mun", "/tmp/anh/selfie0.jpg"), ("6mun", "/tmp/anh/munthat0.jpg"), ("7mat", "/tmp/anh/chandung20.jpg")] where FileManager.default.fileExists(atPath: f) {
            bai = n; step = 0; start(f); shot("mo"); press("Tự động"); usleep(400_000); idle(); sleep(3); shot("tudong")
            press("Da"); sleep(1); shot("da"); press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: không thấy báo đã lưu") }
        }
    }

    /// Đi hết các mục và các thao tác tay trên ảnh.
    func test7DiHet() {
        bai = "8dihet"; step = 0; start("/tmp/anh/treem0.jpg")
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        func swipe(_ dx: CGFloat, _ dy: CGFloat) { mid.press(forDuration: 0.03, thenDragTo: mid.withOffset(CGVector(dx: dx, dy: dy))); sleep(1) }
        swipe(-180, 0); shot("vuot"); swipe(-180, 0); shot("vuot2"); swipe(0, -120); shot("dam")
        mid.doubleTap(); sleep(2); shot("phong"); mid.doubleTap(); sleep(1)
        for t in ["Ánh sáng", "Da", "Màu", "Hiệu ứng", "Điểm sáng", "Cắt", "Khung"] {
            if t == "Ánh sáng" || t == "Màu" { press("Chỉnh màu"); sleep(1) }; if t == "Cắt" { press("Cắt, khung"); sleep(1) }
            press(t); sleep(1); if t == "Ánh sáng" || t == "Hiệu ứng" || t == "Màu" { swipe(110, 0) }
            if t == "Điểm sáng" { shot("diemsang0"); mid.tap(); swipe(90, 0) }
            if t == "Cắt" {
                press("Tự do"); sleep(1); shot("cattudo0")
                // kéo góc trên trái vào trong: ảnh đứng hay ngang thì góc ở chỗ khác nhau, nên kéo thử từ mép trái giữa ảnh trước
                let l = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)); l.press(forDuration: 0.05, thenDragTo: l.withOffset(CGVector(dx: 110, dy: 0))); sleep(1); shot("cattudo1")
                press("4:5")
            }
            if t == "Khung" { press("Cuộn film") }
            sleep(1); shot(t.folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D"))
        }
        // gõ chú thích lên ảnh lấy liền, chạm vào ảnh thì bàn phím phải đóng
        press("Ảnh lấy liền"); sleep(1); let cap = app.textFields["Viết chú thích"].firstMatch
        if cap.waitForExistence(timeout: 15) {
            cap.tap(); sleep(2); app.typeText("Sapa"); sleep(1); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); sleep(2); shot("chuthich")
            print("TAY 8dihet chú thích", cap.value as? String ?? "", app.keyboards.firstMatch.exists ? "LOI: bàn phím còn mở" : "bàn phím đã đóng")
        } else { print("TAY 8dihet LOI: không thấy ô chú thích") }
        press("Hoàn tác"); sleep(1); shot("hoantac")
        // ghim một màu film lên đầu dải
        press("Film"); sleep(1); press("Tinh chỉnh"); sleep(1); shot("tinhchinh"); press("Hạt film"); sleep(1); press("Xong tinh chỉnh"); sleep(1); let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lấy Liền'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 20)); let pin = app.buttons["Ghim lên đầu"].firstMatch
        // dải film còn đang trôi thì lần giữ đầu chỉ thành chạm: giữ lại như người dùng thật, ghi số lần để biết
        var times = 0; while times < 3 && !pin.exists { times += 1; sleep(2); XCTAssertTrue(reveal(cell)); sleep(1); cell.press(forDuration: 1.5); _ = pin.waitForExistence(timeout: 6) }
        print("TAY 8dihet giữ để ghim \(times) lần"); shot("menughim"); XCTAssertTrue(pin.exists); pin.tap(); sleep(2); shot("daghim")
        press("Dịp chụp"); sleep(2); shot("dip"); let street = app.buttons["Đường phố"].firstMatch; XCTAssertTrue(street.waitForExistence(timeout: 15)); street.tap(); sleep(2); shot("duongpho"); press("Bụi Phố 400"); sleep(2); shot("buipho")
        // giữ kiểu đang dùng, sang máy ảnh khác rồi lấy lại
        press("Máy ảnh"); sleep(1); press("Giữ kiểu màu đang dùng"); sleep(2); shot("datten"); let keep = app.alerts.buttons["Giữ"]; XCTAssertTrue(keep.waitForExistence(timeout: 15)); keep.tap(); sleep(3); shot("dagiu")
        press("Hè 98"); sleep(2); press("Kiểu 1"); sleep(2); shot("laylai")
        press("Chụp ảnh"); sleep(4); shot("chup")
    }

    /// Chụp liên tiếp: tráng xong thì ô ảnh nhỏ bấm được, chạm vào là mở đúng tấm đó để chỉnh.
    func test8LienTiep() {
        bai = "9lientiep"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_BURST": "1"]; app.launch()
        let last = app.buttons["Mở ảnh vừa chụp"].firstMatch; XCTAssertTrue(last.waitForExistence(timeout: 120))
        let end = Date().addingTimeInterval(240); while Date() < end && !(last.isEnabled && (last.value as? String ?? "").isEmpty) { sleep(3) }
        XCTAssertTrue(last.isEnabled, "chưa tráng xong tấm nào"); sleep(2); shot("mayanh"); last.tap()
        XCTAssertTrue(app.buttons["Lưu"].waitForExistence(timeout: 60)); idle(); let go = app.buttons["Bắt đầu"]; if go.waitForExistence(timeout: 10) { go.tap(); sleep(1) }; shot("mora")
        let ky = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kỷ Niệm'")).firstMatch      // hai tấm thử chụp bằng máy Kỷ Niệm
        XCTAssertTrue(ky.waitForExistence(timeout: 15)); XCTAssertTrue(ky.isSelected, "mở ra không đúng máy ảnh đã chụp")
        press("Chụp ảnh"); sleep(3); shot("chuptiep"); XCTAssertTrue(app.buttons["Chụp"].waitForExistence(timeout: 15))
    }

    /// Kiểu chụp Máy phim: chụp xong phải gạt cần mới chụp tiếp được, bật tự lên phim thì khỏi.
    func test9MayPhim() {
        bai = "10mayphim"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_PHIM": "1", "NF_LONG": "0"]; app.launch()
        let lever = app.buttons["Lên phim"].firstMatch, shutter = app.buttons["Chụp"].firstMatch; XCTAssertTrue(lever.waitForExistence(timeout: 180)); sleep(3)
        func left() -> String { lever.value as? String ?? "" }
        XCTAssertEqual(left(), "Còn 36 tấm"); shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 35 tấm")
        shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 35 tấm", "chưa lên phim mà vẫn chụp được"); shot("chualen")
        // gạt cần theo hai đoạn thẳng nối nhau không được trong một lần kéo, nên kéo thẳng từ đầu cần xuống dưới rồi sang phải: góc quay vẫn đủ
        let f = lever.frame, o = app.coordinate(withNormalizedOffset: .zero), hub = CGPoint(x: f.maxX - 64 * 0.8, y: f.minY + 60 * 0.8)      // 0.8 = WindLever.scale
        o.withOffset(CGVector(dx: hub.x - 68, dy: hub.y + 28)).press(forDuration: 0.1, thenDragTo: o.withOffset(CGVector(dx: hub.x + 38, dy: hub.y + 18))); sleep(1)
        shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 34 tấm", "gạt cần rồi mà không chụp được"); shot("dalen")
        // chạm một cái: cần tự gạt. Kéo thẳng sang phải, rồi kéo ngắn hai lượt: đều phải lên phim
        let tip = o.withOffset(CGVector(dx: hub.x - 68, dy: hub.y + 28)); tip.tap(); sleep(2); shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 33 tấm", "chạm cần mà không lên phim")
        tip.press(forDuration: 0.1, thenDragTo: tip.withOffset(CGVector(dx: 90, dy: 0))); sleep(1); shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 32 tấm", "kéo thẳng mà không lên phim")
        tip.press(forDuration: 0.1, thenDragTo: tip.withOffset(CGVector(dx: 45, dy: 0))); sleep(1); shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 32 tấm", "gạt một nửa mà đã lên phim"); shot("gatdo")
        tip.press(forDuration: 0.1, thenDragTo: tip.withOffset(CGVector(dx: 50, dy: 0))); sleep(1); shutter.tap(); sleep(2); XCTAssertEqual(left(), "Còn 31 tấm", "gạt hai lượt mà không lên phim")
        press("Tự lên phim"); sleep(1); for _ in 0..<3 { shutter.tap(); sleep(2) }; XCTAssertEqual(left(), "Còn 28 tấm", "tự lên phim không chạy")
        // núm tốc độ: chạm nửa trái là nhích một nấc sang số kế tiếp phía trái
        let dial = app.descendants(matching: .any)["Tốc độ"].firstMatch; let was = dial.value as? String; dial.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap(); sleep(2); XCTAssertNotEqual(dial.value as? String, was); note("tốc độ \(was ?? "") thành \(dial.value as? String ?? "")"); shot("tocdo")
    }

    /// Bấm Lưu rồi rời app ngay: quay lại thì ảnh vẫn phải được lưu, không báo lỗi.
    func test10RoiApp() {
        bai = "11roiapp"; step = 0; start("/tmp/anh/danglong1.jpg"); app.buttons["Lưu"].firstMatch.tap(); usleep(300_000); XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 20) || app.state == .runningBackgroundSuspended, "app chưa ra nền"); sleep(8); app.activate()
        XCTAssertTrue(app.buttons["Chia sẻ"].waitForExistence(timeout: 240), "quay lại mà ảnh chưa được lưu"); shot("quaylai")
        // mở ảnh rồi rời app ngay: quay lại ảnh vẫn mở xong
        app.terminate(); app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/caphe0.jpg"]; app.launch(); usleep(500_000); XCUIDevice.shared.press(.home); sleep(6); app.activate(); idle(); shot("moxong")
    }

    /// Khóa Pro đang bật: ngắm thử máy Pro thì được, bật phơi sáng thì hỏi mua ngay trên màn hình chụp, đóng lại vẫn chụp tiếp được.
    func test11HoiMua() {
        bai = "12hoimua"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_LONG": "0", "NF_LOCK": "1"]; app.launch()
        let long = app.buttons["Phơi sáng dài"].firstMatch, buy = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Khôi phục'")).firstMatch
        XCTAssertTrue(long.waitForExistence(timeout: 180)); sleep(3); shot("mayanh"); app.buttons["Hè 98"].firstMatch.tap(); sleep(2); XCTAssertFalse(buy.exists, "ngắm thử máy Pro mà đã hỏi mua"); shot("mayPro")
        long.tap(); XCTAssertTrue(buy.waitForExistence(timeout: 20), "bật phơi sáng mà không hỏi mua"); shot("hoimua"); XCTAssertEqual(long.value as? String, "Tắt")
        let x = app.buttons.matching(NSPredicate(format: "label == 'Đóng'")).allElementsBoundByIndex.last; if let x, x.isHittable { x.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(2); XCTAssertFalse(buy.exists, "không đóng được màn hình mua"); XCTAssertTrue(app.buttons["Chụp"].firstMatch.isHittable); shot("donglai")
    }

    /// Chụp chồng: tấm đầu giữ lại, bỏ được để chụp lại, đủ hai tấm thì mở ảnh đã ghép.
    /// Nút Đậm chất film: bật, tắt phải ra đúng ảnh cũ, hoàn tác phải đưa nút về đúng trạng thái.
    func test14DamChatFilm() {
        bai = "15film"; step = 0; start("/tmp/anh/danglong1.jpg", keep: true); let b = app.buttons["Đậm chất film"].firstMatch
        if !b.waitForExistence(timeout: 10) { note("LOI: không thấy nút Đậm chất film"); return }
        // đợi dòng báo ở mép trên tắt rồi mới chụp để so, và chỉ so phần ảnh
        func photo() -> Data { sleep(5); let g = XCUIScreen.main.screenshot().image, c = g.cgImage!, h = CGFloat(c.height), w = CGFloat(c.width); return UIImage(cgImage: c.cropping(to: CGRect(x: w * 0.1, y: h * 0.25, width: w * 0.8, height: h * 0.35))!).pngData()! }
        let truoc = photo(); shot("chuabat"); if b.isSelected { note("LOI: chưa chạm mà nút đã bật") }
        b.tap(); usleep(600_000); idle(); let bat = photo(); shot("bat"); if !b.isSelected { note("LOI: chạm rồi mà nút chưa bật") }; if bat == truoc { note("LOI: bật rồi mà ảnh không đổi") }
        b.tap(); usleep(600_000); idle(); let tat = photo(); shot("tat"); if b.isSelected { note("LOI: tắt rồi mà nút còn bật") }; if tat != truoc { note("LOI: tắt rồi mà ảnh khác lúc đầu") }
        press("Hoàn tác"); if photo() != bat { note("LOI: hoàn tác không ra ảnh đang bật") }; if !b.isSelected { note("LOI: hoàn tác xong nút chưa sáng lại") }
        press("Hoàn tác"); if photo() != truoc { note("LOI: hoàn tác hai lần không ra ảnh đầu") }; if b.isSelected { note("LOI: hoàn tác hai lần nút còn bật") }
        // tắt app khi đang bật, mở lại vẫn phải tắt được về đúng ảnh cũ
        press("Làm lại"); if photo() != bat { note("LOI: làm lại không ra ảnh đang bật") }; shot("lamlai")
        start(nil); if !b.waitForExistence(timeout: 10) { note("LOI: mở lại app không thấy nút"); return }
        if !b.isSelected { note("LOI: mở lại app thì nút không còn bật") }; if photo() != bat { note("LOI: mở lại app ảnh khác lúc tắt") }; shot("molai")
        b.tap(); usleep(600_000); idle(); if b.isSelected { note("LOI: mở lại rồi tắt mà nút còn bật") }; if photo() != truoc { note("LOI: mở lại rồi tắt không về ảnh đầu") }; shot("molaitat")
        // rời app như thường rồi mới tắt: lần này mở lại từ ảnh chụp lúc rời app
        XCUIDevice.shared.press(.home); sleep(6); start(nil); if photo() != truoc { note("LOI: rời app rồi mở lại ảnh khác lúc rời") }; if b.isSelected { note("LOI: rời app rồi mở lại nút tự bật") }; shot("roiapp")
    }

    func test12ChupChong() {
        bai = "13chong"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_LONG": "0", "NF_PHOTO": "/tmp/anh/danglong1.jpg", "NF_PHOTO2": "/tmp/anh/neon0.jpg"]; app.launch()
        let two = app.buttons["Hai ảnh trên một tấm"].firstMatch, shutter = app.buttons["Chụp"].firstMatch; XCTAssertTrue(two.waitForExistence(timeout: 180)); sleep(3)
        func stage() -> String { two.value as? String ?? "" }
        func gone() -> Bool { for _ in 0..<120 { if !shutter.exists { return true }; sleep(1) }; return false }      // máy ảnh đóng lại là ảnh ghép đã mở
        func pick(_ s: String) { two.tap(); let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 20), "không thấy mục \(s)"); b.tap(); sleep(2) }
        XCTAssertEqual(stage(), "Tắt"); two.tap(); sleep(2); shot("mucchon"); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chụp chồng")).firstMatch.tap(); sleep(2); XCTAssertEqual(stage(), "Chồng 1/2"); shot("chong1")
        shutter.tap(); sleep(3); XCTAssertEqual(stage(), "Chồng 2/2"); shot("chong2")
        pick("Chụp lại tấm thứ nhất"); XCTAssertEqual(stage(), "Chồng 1/2", "không bỏ được tấm đầu")
        pick("Nửa khung"); XCTAssertEqual(stage(), "Nửa 1/2"); shot("nua1"); shutter.tap(); sleep(3); XCTAssertEqual(stage(), "Nửa 2/2"); shot("nua2")
        shutter.tap(); XCTAssertTrue(gone(), "ghép nửa khung xong mà không mở ảnh"); idle(); sleep(2); shot("nuakhung")
        app.terminate(); app.launch(); XCTAssertTrue(two.waitForExistence(timeout: 180)); sleep(3)
        pick("Chụp chồng"); shutter.tap(); sleep(3); shutter.tap(); XCTAssertTrue(gone(), "ghép chồng xong mà không mở ảnh"); idle(); sleep(2); shot("chong")
    }

    /// Tờ in thử: xếp nhiều ảnh, khoanh, đổi khung, đổi film rồi lưu.
    func test13ToInThu() {
        let f = ["danglong1", "pho0", "caphe0", "neon0", "treem0", "dem0", "danglong0", "caphe1", "pho1", "treem1", "neon1", "dem1"].map { "/tmp/anh/\($0).jpg" }.joined(separator: ",")
        bai = "14to"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_TO": f]; app.launch()
        let save = app.buttons["luuto"].firstMatch; XCTAssertTrue(save.waitForExistence(timeout: 180))
        func ready() { for _ in 0..<120 { if save.isEnabled { return }; sleep(1) }; XCTFail("chờ lên màu quá lâu") }
        ready(); sleep(1); shot("to"); app.buttons["Ảnh 1"].firstMatch.tap(); sleep(1); XCTAssertEqual(app.buttons["Ảnh 1"].firstMatch.value as? String, "Đã khoanh")
        app.buttons["Khung ngang"].firstMatch.tap(); sleep(1); shot("ngang"); app.buttons["Kỷ Niệm"].firstMatch.tap(); sleep(1); ready(); shot("doimau")
        save.tap(); let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cho phép' OR label BEGINSWITH 'Allow' OR label == 'OK'")).firstMatch; if ok.waitForExistence(timeout: 12) { ok.tap() }
        XCTAssertTrue(app.buttons["Chia sẻ"].firstMatch.waitForExistence(timeout: 90), "không lưu được tờ in"); shot("luu")
    }

    // MARK: soi lỗi: dùng như người sốt ruột, bấm dồn dập, đổi mục khi app còn bận

    /// App vẫn sống và cuối cùng về được trạng thái rảnh.
    private func alive(_ s: String) { if app.state != .runningForeground { note("LOI: app đã tắt sau bước \(s)") } }
    private func swipeOn(_ dx: CGFloat, _ dy: CGFloat, fast: Bool = false) {
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        mid.press(forDuration: 0.03, thenDragTo: mid.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: fast ? 2500 : 600, thenHoldForDuration: 0)
    }

    func test15SotRuot() {
        bai = "16sotruot"; step = 0; start("/tmp/anh/danglong1.jpg"); shot("mo")
        // bấm Tự động rồi đổi mục ngay trong lúc app còn đang tính
        let auto = app.buttons["Tự động"].firstMatch; if auto.isEnabled { auto.tap() }
        for t in ["Xóa phông", "Film", "Máy ảnh", "Da", "Xóa phông", "Chỉnh màu"] { press(t); usleep(150_000) }
        idle(); alive("đổi mục khi đang Tự động"); shot("doimuc")
        // bấm Tự động năm lần liền
        var n = 0; for _ in 0..<5 { if auto.isEnabled { auto.tap(); n += 1 }; usleep(200_000) }; note("Tự động nhận \(n) lần chạm"); idle(); alive("Tự động liền tay"); shot("tudong5")
        // bật tắt Đậm chất film liên tục (nút chỉ hiện ở mục Máy ảnh và Film)
        press("Máy ảnh"); usleep(500_000); let f = app.buttons["Đậm chất film"].firstMatch; n = 0; for _ in 0..<6 { if f.exists && f.isHittable && f.isEnabled { f.tap(); n += 1 }; usleep(250_000) }
        note("Đậm chất film nhận \(n) lần chạm"); idle(); alive("Đậm chất film liền tay"); shot("film6")
        // hoàn tác tới hết rồi làm lại tới hết
        let u = app.buttons["Hoàn tác"].firstMatch; n = 0; while u.exists && u.isEnabled && n < 40 { u.tap(); n += 1; usleep(120_000) }; note("hoàn tác \(n) lần"); idle(); alive("hoàn tác dồn dập"); shot("hoantac")
        let r = app.buttons["Làm lại"].firstMatch; var k = 0; while r.exists && k < 40 { r.tap(); k += 1; usleep(120_000) }; note("làm lại \(k) lần"); idle(); alive("làm lại dồn dập"); shot("lamlai")
        if k != n { note("LOI: hoàn tác \(n) lần mà làm lại được \(k) lần") }
        // kéo thanh chỉnh qua lại thật nhanh trên ảnh, đổi thanh bằng vuốt dọc giữa chừng
        press("Chỉnh màu"); usleep(500_000); press("Ánh sáng"); usleep(500_000)
        for i in 0..<10 { swipeOn(i % 2 == 0 ? 220 : -220, 0, fast: true); if i == 4 { swipeOn(0, -120) } }
        usleep(800_000); idle(); alive("kéo thanh nhanh"); shot("keonhanh")
        // phóng to, vuốt khi đang phóng, chạm hai lần trả về
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)); mid.doubleTap(); usleep(300_000); swipeOn(-150, 80); mid.doubleTap(); sleep(1); alive("phóng to"); shot("phong")
        // lưu rồi đổi mục ngay khi đang lưu
        press("Lưu"); usleep(300_000); press("Xóa phông"); press("Film")
        // dòng báo chỉ hiện 2,6 giây mà mỗi lần hỏi màn hình mất gần một giây: lấy nút Chia sẻ làm bằng chứng đã lưu, dòng báo thấy được thì ghi thêm
        let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch, share = app.buttons["Chia sẻ"].firstMatch
        let t0 = Date(); var told = false; while Date().timeIntervalSince(t0) < 240 && !share.exists { if ok.exists { told = true; note(ok.label) }; usleep(300_000) }
        if !share.exists { note("LOI: đổi mục lúc đang lưu thì lưu không xong sau 240 giây") } else { note("lưu xong sau \(Int(Date().timeIntervalSince(t0))) giây" + (told || ok.exists ? "" : ", không kịp thấy dòng báo")) }
        shot("luu")
        // mở máy ảnh rồi đóng ngay, ba lần liền
        for i in 0..<3 {
            app.buttons["Chụp ảnh"].firstMatch.tap(); let x = app.buttons["Đóng"].firstMatch
            if x.waitForExistence(timeout: 20) { usleep(i == 0 ? 1_500_000 : 200_000); x.tap() } else { note("LOI: không mở được máy ảnh lần \(i + 1)") }
            usleep(700_000)
        }
        if !app.buttons["Chụp ảnh"].waitForExistence(timeout: 20) { note("LOI: đóng máy ảnh xong không về màn chỉnh") }; alive("mở đóng máy ảnh"); shot("dongmo")
        // menu Mở ảnh mở rồi đóng, Cài đặt mở rồi vuốt xuống
        let open = app.buttons["Mở ảnh"].firstMatch; open.press(forDuration: 0.8); sleep(1); shot("menumo"); let gear = app.buttons["Cài đặt"].firstMatch
        if gear.waitForExistence(timeout: 5) { gear.tap(); sleep(2); shot("caidat"); app.swipeDown(velocity: .fast); sleep(2) } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        if !app.buttons["Chụp ảnh"].waitForExistence(timeout: 10) { note("LOI: đóng Cài đặt xong không về màn chỉnh") }; alive("Cài đặt"); shot("xong")
    }

    /// Máy ảnh và Máy phim: bấm chụp dồn dập, đổi kiểu chụp qua lại, hẹn giờ rồi đóng ngang.
    func test16MayAnhDonDap() {
        bai = "17mayanh"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_LONG": "0"]; app.launch()
        let shutter = app.buttons["Chụp"].firstMatch; if !shutter.waitForExistence(timeout: 180) { note("LOI: không mở được máy ảnh"); return }; sleep(3); shot("mo")
        // đổi máy ảnh liền tay bằng vuốt ngang trên khung ngắm
        let v = app.descendants(matching: .any)["Khung ngắm"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for i in 0..<6 { v.press(forDuration: 0.03, thenDragTo: v.withOffset(CGVector(dx: i < 4 ? -160 : 160, dy: 0)), withVelocity: 2000, thenHoldForDuration: 0) }; sleep(1); alive("vuốt đổi máy"); shot("vuot")
        // sang Máy phim rồi về, ba lần
        for _ in 0..<3 {
            let fb = app.buttons["Kiểu chụp Máy phim"].firstMatch; if fb.waitForExistence(timeout: 10) { fb.tap() } else { note("LOI: không thấy nút sang Máy phim"); break }
            usleep(800_000); let more = app.buttons["Tùy chọn khác"].firstMatch
            if more.waitForExistence(timeout: 10) { more.tap(); let back = app.buttons.matching(NSPredicate(format: "label CONTAINS 'gọn' OR label CONTAINS 'thường'")).firstMatch; if back.waitForExistence(timeout: 5) { back.tap() } else { shot("menuphim"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); note("không thấy mục trở về chụp gọn"); break } }
            usleep(800_000)
        }
        alive("đổi kiểu chụp"); shot("doikieu")
        // hẹn giờ 3 giây, bấm chụp rồi đóng máy ảnh ngay khi đang đếm
        let timer = app.buttons["Hẹn giờ"].firstMatch
        if timer.waitForExistence(timeout: 5) { timer.tap(); usleep(300_000); if shutter.isEnabled { shutter.tap() }; usleep(800_000); shot("demgio"); app.buttons["Đóng"].firstMatch.tap(); sleep(5); alive("đóng khi đang hẹn giờ"); shot("dongdem")
            if app.buttons["Chụp"].exists && app.buttons["Chụp"].isHittable { note("LOI: đã đóng mà vẫn còn màn chụp") }
            app.buttons["Chụp ảnh"].firstMatch.tap(); if !shutter.waitForExistence(timeout: 30) { note("LOI: mở lại máy ảnh không được") }; sleep(2)
            // đóng mà chưa chụp: mở lại vẫn phải là film đã chọn bằng vuốt ở trên
            if !app.staticTexts["Kỷ Niệm"].exists { note("LOI: mở lại máy ảnh không nhớ film đã chọn") }
            // trả hẹn giờ về tắt
            for _ in 0..<2 where (timer.value as? String ?? "") != "Tắt" { timer.tap(); usleep(300_000) }
        }
        shot("molai"); alive("mở lại máy ảnh")
    }

    /// Ảnh 48 triệu điểm như iPhone chụp cỡ lớn nhất: mở, Tự động, xóa phông, lưu không được văng vì hết bộ nhớ.
    func test17AnhLon() { run("18anhlon", photo: "/tmp/anh/to48.jpg", auto: 1, look: "Chân Dung", lens: "Tròn mềm", open: -90, focus: CGVector(dx: 0.5, dy: 0.35)) }

    /// Tờ in thử đầy 36 ảnh: lên màu hết, đổi khung, đổi film, lưu.
    func test18ToDay() {
        let a = ["danglong1", "pho0", "caphe0", "neon0", "treem0", "dem0", "danglong0", "caphe1", "pho1", "treem1", "neon1", "dem1"].map { "/tmp/anh/\($0).jpg" }.filter { FileManager.default.fileExists(atPath: $0) }
        if a.isEmpty { print("TAY 19to36 BO QUA: thiếu ảnh thử"); return }
        let f = (0..<36).map { a[$0 % a.count] }.joined(separator: ",")
        bai = "19to36"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_TO": f]; let t = Date(); app.launch()
        let save = app.buttons["luuto"].firstMatch; XCTAssertTrue(save.waitForExistence(timeout: 180))
        func ready(_ s: String) { let t0 = Date(); for _ in 0..<300 { if save.isEnabled { note("\(s) \(Int(Date().timeIntervalSince(t0))) giây"); return }; sleep(1) }; note("LOI: \(s) quá 300 giây") }
        ready("lên màu 36 ảnh"); note(String(format: "mở tờ tới lúc xong %.0f giây", Date().timeIntervalSince(t))); shot("to")
        app.buttons["Khung dọc"].firstMatch.tap(); sleep(1); shot("doc"); app.buttons["Kỷ Niệm"].firstMatch.tap(); usleep(500_000); app.buttons["Dùng 1 Lần"].firstMatch.tap(); ready("đổi film hai lần liền"); shot("doimau")
        // vuốt tờ lên xuống trong lúc đang lên màu lại
        app.buttons["Nắng 35"].firstMatch.tap(); for d in [-300.0, 300.0, -300.0] { let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); c.press(forDuration: 0.03, thenDragTo: c.withOffset(CGVector(dx: 0, dy: d))) }
        ready("vuốt khi đang lên màu"); alive("tờ 36 ảnh"); shot("vuot")
        save.tap(); let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cho phép' OR label BEGINSWITH 'Allow' OR label == 'OK'")).firstMatch; if ok.waitForExistence(timeout: 12) { ok.tap() }
        if !app.buttons["Chia sẻ"].firstMatch.waitForExistence(timeout: 180) { note("LOI: không lưu được tờ 36 ảnh") }; alive("lưu tờ 36 ảnh"); shot("luu")
    }

    /// Soát tiếp cận của Apple trên từng màn, hai thứ tiếng: nút thiếu tên, chữ bị cắt, vùng chạm quá nhỏ, chữ không theo cỡ hệ thống, tương phản.
    /// Chỉ ghi lại để đọc, không làm bài đỏ: nhiều mục là chủ ý (chữ cỡ cố định trên ảnh).
    func test19SoatTiepCan() {
        func audit(_ s: String) {
            var n = 0
            do { try app.performAccessibilityAudit(for: .all) { i in
                n += 1; let e = i.element; print("TAY AUDIT", s, i.auditType.rawValue, i.compactDescription, "|", e?.label ?? "", "|", e.map { "\($0.elementType.rawValue)" } ?? "", "|", e.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)),\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? ""); return true } }
            catch { print("TAY AUDIT", s, "loi", error) }
            print("TAY AUDIT", s, "tong", n); shot(s)
        }
        for lang in ["vi", "en"] {
            bai = "20tiepcan_" + lang; step = 0
            app.terminate(); app.launchArguments = ["-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "vi" ? "vi_VN" : "en_US"]; app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg"]; app.launch()
            let save = app.buttons.matching(NSPredicate(format: "label == 'Lưu' OR label == 'Save'")).firstMatch
            let end = Date().addingTimeInterval(240); while Date() < end && !(save.exists && save.isEnabled) { usleep(500_000) }
            let go = app.buttons.matching(NSPredicate(format: "label == 'Bắt đầu' OR label == 'Start' OR label == 'Get started'")).firstMatch; if go.waitForExistence(timeout: 5) { audit("huongdan"); go.tap(); sleep(1) }
            let tabs = lang == "vi" ? ["Máy ảnh", "Film", "Chỉnh màu", "Da", "Xóa phông", "Cắt, khung"] : ["Camera", "Film", "Adjust", "Skin", "Blur", "Crop"]
            for t in tabs { let b = app.buttons[t].firstMatch; if b.waitForExistence(timeout: 5) { b.tap(); sleep(2); audit(t.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")) } else { print("TAY AUDIT không thấy mục", t) } }
            let cam = app.buttons.matching(NSPredicate(format: "label == 'Chụp ảnh' OR label == 'Open camera'")).firstMatch
            if cam.exists { cam.tap(); sleep(4); audit("mayanh"); let x = app.buttons.matching(NSPredicate(format: "label == 'Đóng' OR label == 'Close'")).firstMatch; if x.exists { x.tap(); sleep(2) } }
        }
    }

    /// Rời app ngay giữa lúc app đang tính (Tự động, Đậm chất film, xóa phông, tráng ảnh) rồi quay lại: phải làm xong, không kẹt chữ "Đang…", không báo lỗi.
    func test20RoiGiuaChung() {
        bai = "21roigiua"; step = 0; start("/tmp/anh/danglong1.jpg")
        func away(_ s: String, saving: Bool = false, _ act: () -> Void) {
            act(); usleep(400_000); XCUIDevice.shared.press(.home); sleep(6); app.activate()
            let bad = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Không' OR label CONTAINS 'Chưa' OR label CONTAINS 'lỗi'")).firstMatch
            if saving { _ = app.buttons["Chia sẻ"].waitForExistence(timeout: 240) } else { idle() }      // lưu xong thì nút Lưu thành Chia sẻ
            if bad.exists { note("LOI: \(s): quay lại thấy báo \(bad.label)") }; alive(s); shot(s)
        }
        away("tudong") { app.buttons["Tự động"].firstMatch.tap() }
        away("damchat") { press("Máy ảnh"); app.buttons["Đậm chất film"].firstMatch.tap() }
        away("xoaphong") { press("Xóa phông"); usleep(500_000); press("Tròn mềm") }
        away("luu", saving: true) { press("Lưu") }
        if !app.buttons["Chia sẻ"].waitForExistence(timeout: 60) { note("LOI: rời app lúc đang lưu, quay lại chưa thấy nút Chia sẻ") }
    }

    /// Cắt và xoay tới cực đoan: kéo mép qua cả mép bên kia, nghiêng hết cỡ, xoay bốn lần, lật, rồi lưu. Không được văng hay lưu ra ảnh rỗng.
    func test21CatCucDoan() {
        bai = "22cat"; step = 0; start("/tmp/anh/danglong1.jpg"); press("Cắt, khung"); sleep(1); press("Cắt"); sleep(1); press("Tự do"); sleep(1)
        let c = { (x: CGFloat, y: CGFloat) in self.app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        c(0.02, 0.4).press(forDuration: 0.05, thenDragTo: c(0.98, 0.4)); sleep(1); shot("trai_qua_phai"); alive("kéo mép trái qua mép phải")
        c(0.5, 0.09).press(forDuration: 0.05, thenDragTo: c(0.5, 0.75)); sleep(1); shot("tren_qua_duoi"); alive("kéo mép trên xuống dưới")
        c(0.97, 0.7).press(forDuration: 0.05, thenDragTo: c(0.03, 0.08)); sleep(1); shot("goc_cheo"); alive("kéo góc chéo qua góc kia")
        // thanh nghiêng: kéo hết về hai phía
        let row = c(0.42, 0.873); row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: 600, dy: 0))); sleep(1); shot("nghieng_phai")
        row.press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: -1200, dy: 0))); sleep(1); shot("nghieng_trai"); alive("nghiêng hết cỡ")
        for _ in 0..<4 { press("Xoay"); usleep(400_000) }; press("Lật"); sleep(1); shot("xoay_lat"); alive("xoay lật")
        press("1:1"); sleep(1); press("Tự do"); sleep(1); shot("vuong")
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch, share = app.buttons["Chia sẻ"].firstMatch
        let t0 = Date(); var said = ""; while Date().timeIntervalSince(t0) < 240 && !share.exists { if ok.exists { said = ok.label }; usleep(300_000) }; if ok.exists { said = ok.label }
        if !share.exists { note("LOI: cắt cực đoan rồi lưu không xong") } else { note("lưu: " + (said.isEmpty ? "không kịp đọc cỡ" : said)) }
        // cỡ ảnh phải lớn hơn vài trăm điểm, không phải ảnh rỗng
        if let r = said.range(of: #"(\d+) × (\d+)"#, options: .regularExpression) { let n = said[r].split(separator: " ").compactMap { Int($0) }; if n.count == 2, n.min()! < 100 { note("LOI: ảnh lưu ra quá nhỏ \(n[0])×\(n[1])") } }
        shot("luu"); press("Đặt lại"); sleep(1); shot("datlai"); alive("đặt lại")
    }

    /// Khóa Pro bật: chỉnh bằng máy Pro rồi Lưu thì hỏi mua; đóng lại, đổi về máy thường thì lưu được ngay, không kẹt.
    func test22MuaKhiLuu() {
        bai = "23mualuu"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg", "NF_LOCK": "1"]; app.launch(); idle()
        let go = app.buttons["Bắt đầu"]; if go.waitForExistence(timeout: 3) { go.tap() }
        press("Máy ảnh"); sleep(1); press("Hè 98"); sleep(2); shot("maypro")
        let buy = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Khôi phục'")).firstMatch
        press("Lưu"); if !buy.waitForExistence(timeout: 20) { note("LOI: chỉnh bằng máy Pro mà lưu không hỏi mua") }; shot("hoimua")
        let later = app.buttons["pro.dong"].firstMatch; if later.exists { later.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(2); if buy.exists { note("LOI: không đóng được màn hình mua") }; alive("đóng màn mua")
        press("Dùng 1 Lần"); sleep(2); press("Lưu")
        if !app.buttons["Chia sẻ"].waitForExistence(timeout: 240) { note("LOI: đổi về máy thường mà vẫn không lưu được") }; if buy.exists { note("LOI: máy thường mà vẫn hỏi mua") }; shot("luu")
    }

    /// Ảnh RAW: mở, rời app ngay lúc đang tráng rồi quay lại, chỉnh đủ bước và lưu như ảnh thường.
    func test23Raw() {
        guard let f = (try? FileManager.default.contentsOfDirectory(atPath: "/tmp/anh"))?.sorted().first(where: { $0.hasPrefix("raw0.") }) else { print("TAY 24raw BO QUA: thiếu ảnh RAW"); return }
        let photo = "/tmp/anh/" + f
        bai = "24raw_roi"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_PHOTO": photo]; app.launch()
        sleep(2); XCUIDevice.shared.press(.home); sleep(6); app.activate(); idle(); alive("rời app lúc tráng RAW"); shot("quaylai")
        let bad = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Không' OR label CONTAINS 'lỗi'")).firstMatch; if bad.exists { note("LOI: RAW quay lại thấy báo \(bad.label)") }
        run("24raw", photo: photo, auto: 2, look: "Điện Ảnh 50", lens: "Tròn mềm", open: -90, focus: CGVector(dx: 0.5, dy: 0.45))
    }

    /// Video thành ảnh phơi sáng: đang gộp thì rời app rồi quay lại, gộp phải xong, mở ra chỉnh và lưu được.
    func test24VideoPhoiSang() {
        let v = "/tmp/thu.mov"; if !FileManager.default.fileExists(atPath: v) { print("TAY 25video BO QUA: thiếu video thử"); return }
        bai = "25video"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg", "NF_FILM": v, "NF_DAQUEN": "1"]; app.launch()
        let merging = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đang gộp video'")).firstMatch
        if !merging.waitForExistence(timeout: 200) { note("LOI: không thấy đang gộp video"); return }
        shot("donggop"); let t0 = Date(); usleep(800_000); XCUIDevice.shared.press(.home); sleep(6); app.activate(); shot("quaylai")
        let end = Date().addingTimeInterval(300); while Date() < end && merging.exists { usleep(500_000) }
        if merging.exists { note("LOI: rời app lúc gộp video, quay lại kẹt ở " + merging.label); shot("ket"); return }
        idle(); note(String(format: "gộp video xong sau %.0f giây", Date().timeIntervalSince(t0))); alive("gộp video"); shot("xong")
        let bad = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Không đọc' OR label CONTAINS 'lỗi'")).firstMatch; if bad.exists { note("LOI: gộp video báo \(bad.label)") }
        press("Tự động"); usleep(400_000); idle(); press("Lưu")
        if !app.buttons["Chia sẻ"].waitForExistence(timeout: 240) { note("LOI: ảnh phơi sáng từ video không lưu được") }
        // Chia sẻ hiện ngay khi tráng xong, còn ghi vào Ảnh thì xong sau: chờ báo đã lưu
        let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch; if ok.waitForExistence(timeout: 60) { note(ok.label) } else { note("LOI: không thấy báo đã lưu vào Ảnh") }; alive("lưu ảnh phơi sáng"); shot("luu")
    }

    /// Máy báo sắp hết bộ nhớ liên tục (mỗi 1,5 giây) trong suốt một lượt chỉnh đủ bước, kéo thanh trượt và lưu: không văng, không ảnh trống, lưu được.
    func test26BoNho() {
        extra = ["NF_BONHO": "1"]; defer { extra = [:] }
        run("27bonho", photo: "/tmp/anh/danglong1.jpg", auto: 2, look: "Chân Dung", lens: "Tròn mềm", open: -90, focus: CGVector(dx: 0.55, dy: 0.32))
        alive("lưu khi báo hết bộ nhớ")
        // kéo độ đậm film qua lại giữa những lần báo
        press("Máy ảnh"); sleep(1); let s = app.sliders.firstMatch
        if s.exists { for v in [0.1, 0.9, 0.3, 1.0, 0.5] as [CGFloat] { s.adjust(toNormalizedSliderPosition: v); usleep(700_000) } } else { note("không thấy thanh trượt") }
        sleep(2); alive("kéo khi báo hết bộ nhớ"); shot("keo")
        press("Lưu"); if !app.buttons["Chia sẻ"].waitForExistence(timeout: 240) { note("LOI: báo hết bộ nhớ liên tục thì lưu lần hai không xong") }; shot("luu2")
    }

    /// Trọn luồng bằng tiếng Anh: mở ảnh, Auto, film, xóa phông, lưu. Trên mỗi màn ghi lại mọi chữ còn tiếng Việt (chưa dịch).
    func test25TiengAnh() {
        bai = "26tienganh"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg"]; app.launch()
        let save = app.buttons["Save"].firstMatch
        func ready(_ s: String) { let end = Date().addingTimeInterval(240); while Date() < end && !(save.exists && save.isEnabled) { usleep(300_000) }; if Date() >= end { note("LOI: \(s): chờ quá 240 giây") }; usleep(900_000) }
        let viet = CharacterSet(charactersIn: "ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịĩọỏốồổỗộớờởỡợụủũứừửữựỳỵỷỹĂÂĐÊÔƠƯẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊĨỌỎỐỒỔỖỘỚỜỞỠỢỤỦŨỨỪỬỮỰỲỴỶỸ")
        var seen = Set<String>()
        func scan(_ s: String) {
            // đọc cả cây một lần: đếm từng phần tử thì phần tử biến mất giữa chừng làm bài hỏng
            let d = app.debugDescription, re = try! NSRegularExpression(pattern: "(?:label|value): '([^']*)'")
            let all = re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            for t in all where t.unicodeScalars.contains(where: viet.contains) && !seen.contains(t) { seen.insert(t); note("CHUA DICH [\(s)] \(t)") }
            shot(s)
        }
        ready("mở ảnh"); let go = app.buttons["Start"].firstMatch; if go.waitForExistence(timeout: 3) { scan("huongdan"); go.tap(); sleep(1) }
        scan("mo")
        press("Auto"); usleep(400_000); ready("Auto"); scan("auto")
        for t in ["Camera", "Film", "Adjust", "Skin", "Blur", "Crop"] { press(t); sleep(2); scan(t.lowercased()) }
        press("Film"); sleep(1); press("Cine 50"); sleep(1); press("Blur"); sleep(1); for _ in 0..<40 where app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Measuring'")).firstMatch.exists { sleep(1) }
        press("Soft Round"); sleep(2); scan("ongkinh")
        press("Save"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: không thấy báo Saved") }
        if !app.buttons["Share"].waitForExistence(timeout: 5) { note("LOI: lưu xong không thấy Share") }; scan("luu"); alive("tiếng Anh")
        let cam = app.buttons["Open camera"].firstMatch; if cam.exists { cam.tap(); sleep(4); scan("mayanh") }
        note("tổng chữ chưa dịch: \(seen.count)")
    }

    /// Mở ảnh này khi ảnh trước còn đang tính (Tự động, xóa phông), ba lần liền qua bảng chọn ảnh: ảnh cuối phải là ảnh hiện, không kẹt "Đang…", lưu được.
    func test27MoLien() {
        bai = "28molien"; step = 0; start("/tmp/anh/danglong1.jpg")
        func pick(_ i: Int) -> Bool {
            press("Mở ảnh"); sleep(4)
            let loading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đang tải' OR label BEGINSWITH 'Loading'")).firstMatch
            let from = Date(); while loading.exists && Date().timeIntervalSince(from) < 240 { sleep(2) }
            // chỉ chạm các ô ở nửa trên của bảng chọn: dải máy ảnh của app phía sau nằm dưới 600 điểm
            // đọc khung các ô ảnh từ một ảnh chụp cây giao diện (đếm từng phần tử thì bảng chọn đổi giữa chừng làm bài hỏng);
            // chỉ lấy hàng ô đầu (320 tới 600 điểm): trên đó là biểu tượng Ảnh của bảng báo quyền riêng tư, dưới là dải máy ảnh của app phía sau
            func cells() -> [CGRect] {
                let d = app.debugDescription, re = try! NSRegularExpression(pattern: #"Image, 0x[0-9a-f]+, \{\{([\d.]+), ([\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}"#)
                return re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { m in
                    let v = (1...4).compactMap { Range(m.range(at: $0), in: d).flatMap { Double(d[$0]) } }; guard v.count == 4 else { return nil }
                    let r = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]); return r.width > 30 && r.width < 300 && r.minY > 320 && r.maxY < 600 ? r : nil
                }
            }
            var c: [CGRect] = []; let t0 = Date(); while Date().timeIntervalSince(t0) < 30 { c = cells(); if !c.isEmpty { break }; sleep(1) }
            if c.isEmpty { note("LOI: bảng chọn không có ảnh"); return false }
            let open = app.buttons["Mở ảnh"].firstMatch, zero = app.coordinate(withNormalizedOffset: .zero)
            for _ in 0..<3 {
                let now = cells(); if now.isEmpty { break }; let r = now[i % now.count]
                zero.withOffset(CGVector(dx: r.midX, dy: r.midY)).tap()
                let end = Date().addingTimeInterval(10); while Date() < end && !(open.exists && open.isHittable) { usleep(500_000) }
                if open.exists && open.isHittable { return true }
            }
            return false
        }
        var last = ""
        for (k, act) in [("tudong", { self.app.buttons["Tự động"].firstMatch.tap() }), ("xoaphong", { self.press("Xóa phông"); usleep(400_000); self.press("Tròn mềm") }), ("damchat", { self.press("Máy ảnh"); self.app.buttons["Đậm chất film"].firstMatch.tap() })] as [(String, () -> Void)] {
            act(); usleep(300_000)
            if !pick(step) { note("LOI: \(k): bảng chọn ảnh không đóng"); shot(k + "_bangchon"); app.swipeDown(velocity: .fast); sleep(2) }
            idle(); alive("mở ảnh khi đang \(k)"); shot(k)
            let bad = app.staticTexts.matching(NSPredicate(format: "(label BEGINSWITH 'Đang' AND NOT label BEGINSWITH 'Đang đo xa gần') OR label CONTAINS 'Không' OR label CONTAINS 'lỗi'")).firstMatch      // đo xa gần chạy nền khi ở mục Xóa phông, là bình thường
            if bad.exists { note("LOI: \(k): mở ảnh mới mà còn thấy \(bad.label)") }
            let size = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '×'")).firstMatch; last = size.exists ? size.label : last
        }
        press("Lưu"); if !app.buttons["Chia sẻ"].waitForExistence(timeout: 240) { note("LOI: mở ảnh liền rồi lưu không xong") }
        let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch; if ok.waitForExistence(timeout: 60) { note(ok.label) }; shot("luu")
    }

    /// Nhãn VoiceOver của mọi nút trên từng màn: nút không tên, hoặc tên là mã biểu tượng (kiểu "wand.and.stars"), thì người khiếm thị không biết nút làm gì.
    func test28NhanNut() {
        bai = "29nhan"; step = 0; start("/tmp/anh/danglong1.jpg")
        let re = try! NSRegularExpression(pattern: #"(Button|Slider|Switch|Adjustable), 0x[0-9a-f]+, \{\{([-\d.]+), ([-\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}(.*)"#)
        var bad = Set<String>()
        func scan(_ s: String) {
            let d = app.debugDescription
            for line in d.split(separator: "\n").map(String.init) {
                guard let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let r = Range(m.range(at: 6), in: line) else { continue }
                let rest = String(line[r]), label = rest.range(of: #"label: '([^']*)'"#, options: .regularExpression).map { String(rest[$0].dropFirst(8).dropLast()) } ?? ""
                let symbol = label.range(of: #"^[a-z0-9]+(\.[a-z0-9]+)+$"#, options: .regularExpression) != nil
                if label.isEmpty || symbol {
                    // phần tử khác cùng khung mà có tên (vỏ của Menu thường thế): VoiceOver đọc tên đó, ghi riêng để khỏi lẫn
                    let frame = line[line.range(of: "{{")!.lowerBound..<line.range(of: "}}")!.upperBound], twin = d.split(separator: "\n").first { $0.contains(frame) && $0.contains("label: '") && !$0.contains("label: ''") }
                    let k = "\(s): \(line.trimmingCharacters(in: .whitespaces).prefix(110))" + (twin.map { " | cung khung: " + $0.trimmingCharacters(in: .whitespaces).prefix(120) } ?? " | KHONG TEN")
                    if bad.insert(k).inserted { note("NHAN " + k) }
                }
            }
            shot(s)
        }
        scan("mo")
        for t in ["Máy ảnh", "Film", "Chỉnh màu", "Da", "Xóa phông", "Cắt, khung"] { press(t); sleep(2); scan(t.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")) }
        press("Xóa phông"); sleep(1); press("Tròn mềm"); sleep(2); scan("ongkinh")
        let cam = app.buttons["Chụp ảnh"].firstMatch; if cam.exists { cam.tap(); sleep(4); scan("mayanh"); let x = app.buttons["Đóng"].firstMatch; if x.exists { x.tap(); sleep(2) } }
        app.buttons["Mở ảnh"].firstMatch.press(forDuration: 1.2); sleep(2); scan("menu_moanh")
        note("tổng nút thiếu tên: \(bad.count)")
    }

    /// Chữ cỡ lớn nhất của hệ thống (người lớn tuổi hay bật): mọi mục vẫn chạm được, nút Lưu không bị đẩy ra ngoài màn, lưu được.
    func test29ChuTo() {
        bai = "30chuto"; step = 0; app.terminate()
        app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg"]; app.launch(); idle()
        let go = app.buttons["Bắt đầu"]; if go.waitForExistence(timeout: 3) { shot("huongdan"); if go.isHittable { go.tap() } else { note("LOI: chữ to: nút Bắt đầu ra ngoài màn") } }
        shot("mo")
        func reach(_ s: String) { let b = app.buttons[s].firstMatch; if !b.exists { note("LOI: chữ to: không thấy \(s)") } else if !b.isHittable || b.frame.maxX > app.frame.width + 1 || b.frame.minX < -1 { note("LOI: chữ to: \(s) ra ngoài màn \(b.frame)") } }
        for s in ["Mở ảnh", "Tự động", "Lưu"] { reach(s) }
        for t in ["Máy ảnh", "Film", "Chỉnh màu", "Da", "Xóa phông", "Cắt, khung"] { reach(t); press(t); sleep(2); shot(t.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")) }
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: chữ to: không thấy báo đã lưu") }; shot("luu"); alive("chữ to")
        let cam = app.buttons["Chụp ảnh"].firstMatch; if cam.exists { cam.tap(); sleep(4); shot("mayanh"); for s in ["Đóng"] { reach(s) } }
    }

    /// Trọn luồng trên máy nhỏ (iPhone SE, màn 4,7 inch, không tai thỏ): mọi nút nằm trong màn, Tự động, film, xóa phông, lưu, máy ảnh.
    func test30MaySE() {
        run("31se", photo: "/tmp/anh/danglong1.jpg", auto: 1, look: "Chân Dung", lens: "Tròn mềm", open: -90, focus: CGVector(dx: 0.55, dy: 0.32))
        bai = "31se_muc"; step = 0; note("màn \(Int(app.frame.width))×\(Int(app.frame.height))")
        func reach(_ s: String) { let b = app.buttons[s].firstMatch; if !b.exists { note("LOI: máy nhỏ: không thấy \(s)") } else if !b.isHittable || b.frame.maxX > app.frame.width + 1 || b.frame.minX < -1 || b.frame.maxY > app.frame.height + 1 { note("LOI: máy nhỏ: \(s) ra ngoài màn \(b.frame)") } }
        for s in ["Mở ảnh", "Tự động", "Lưu"] { reach(s) }      // run() kết thúc bằng Hoàn tác nên nút đã về Lưu
        for t in ["Máy ảnh", "Film", "Chỉnh màu", "Da", "Xóa phông", "Cắt, khung"] { reach(t); press(t); sleep(2); shot(t.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "")) }
        let cam = app.buttons["Chụp ảnh"].firstMatch; if cam.exists { cam.tap(); sleep(4); shot("mayanh"); reach("Đóng") }
        alive("máy nhỏ")
    }

    /// Chỉnh thật nhiều bước liền (80 lần vuốt trên ảnh qua các mục), hoàn tác hết, làm lại một nửa, rồi lưu; đo bộ nhớ app trước và sau để thấy có phình mãi không.
    func test31NhieuBuoc() {
        bai = "32nhieubuoc"; step = 0; start("/tmp/anh/danglong1.jpg")
        // bộ nhớ: đọc "Physical footprint" trong các mẫu app_N.txt mà giao_dien.sh ghi mỗi 100 giây
        let photo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        var n = 0; let t0 = Date()
        for tab in ["Máy ảnh", "Chỉnh màu", "Da"] {
            press(tab); sleep(1)
            for k in 0..<27 { let dx: CGFloat = k % 2 == 0 ? 90 : -60; photo.press(forDuration: 0.03, thenDragTo: photo.withOffset(CGVector(dx: dx, dy: 0))); n += 1; usleep(150_000) }
        }
        idle(); alive("80 lần chỉnh"); shot("chinh"); note(String(format: "%d lần vuốt chỉnh trong %.0f giây", n, Date().timeIntervalSince(t0)))
        let undo = app.buttons["Hoàn tác"].firstMatch, redo = app.buttons["Làm lại"].firstMatch
        var u = 0; while undo.isEnabled && u < 200 { undo.tap(); u += 1; usleep(120_000) }
        idle(); alive("hoàn tác hết"); shot("hoantac"); note("hoàn tác được \(u) bước")
        if u < 10 { note("LOI: chỉnh 80 lần mà chỉ hoàn tác được \(u) bước") }
        var r = 0; while redo.exists && r < u / 2 { redo.tap(); r += 1; usleep(120_000) }
        idle(); alive("làm lại"); shot("lamlai"); note("làm lại \(r) bước")
        press("Lưu"); if !app.buttons["Chia sẻ"].waitForExistence(timeout: 240) { note("LOI: sau nhiều bước không lưu được") }
        let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch; if ok.waitForExistence(timeout: 60) { note(ok.label) }; shot("luu")
    }

    /// Ảnh lạ: rất nhỏ (40×30) và dải rất dài (1920×240). Mở, Tự động, film, xóa phông, lưu: không văng, không kẹt, ảnh lưu ra đúng tỉ lệ.
    func test32AnhLa() {
        run("33tihon", photo: "/tmp/anh/tihon.jpg", auto: 1, look: "Chân Dung", lens: "Tròn mềm", open: -90, focus: nil)
        alive("ảnh 40×30")
        run("33dai", photo: "/tmp/anh/dai.jpg", auto: 1, look: "Chân Dung", lens: "Tròn mềm", open: -90, focus: CGVector(dx: 0.5, dy: 0.45))
        alive("ảnh dải dài")
    }

    /// Tắt hẳn app ngay sau thao tác cuối (như vuốt bỏ app), mở lại không kèm ảnh: phải trở lại đúng ảnh và đúng các chỉnh đã làm (film, cắt vuông, ống kính).
    func test33MoLai() {
        bai = "34molai"; step = 0; start("/tmp/anh/danglong1.jpg", keep: true)
        press("Film"); sleep(1); press("Chân Dung"); sleep(1)
        press("Cắt, khung"); sleep(1); press("Cắt"); sleep(1); press("1:1"); sleep(1)
        press("Xóa phông"); sleep(1); for _ in 0..<40 where app.staticTexts["Đang đo xa gần…"].exists { sleep(1) }
        press("Tròn mềm"); usleep(600_000); shot("truoc")
        app.terminate(); sleep(2)
        app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = [:]; app.launch(); idle(); shot("sau")
        let go = app.buttons["Bắt đầu"]; if go.waitForExistence(timeout: 3) { go.tap() }
        if !app.buttons["Hoàn tác"].firstMatch.exists { note("LOI: mở lại không thấy bài đang làm (về màn chào?)") }
        press("Film"); sleep(1); let look = app.buttons["Chân Dung"].firstMatch
        if !(look.exists && look.isSelected) { note("LOI: mở lại mất film Chân Dung") }; shot("film")
        press("Xóa phông"); sleep(1); let lens = app.buttons["Tròn mềm"].firstMatch
        if !(lens.exists && lens.isSelected) { note("mở lại: ống kính Tròn mềm không còn chọn (có thể vì chưa kịp ghi)") }; shot("ongkinh")
        press("Cắt, khung"); sleep(1); press("Cắt"); sleep(1); let sq = app.buttons["1:1"].firstMatch
        if !(sq.exists && sq.isSelected) { note("LOI: mở lại mất khung cắt 1:1") }; shot("cat")
        alive("mở lại bài")
    }

    /// Ngày in trên ảnh: chạm vào số ngày trên ảnh mở bảng đổi ngày, chọn Ngày chụp, chọn một ngày trên lịch, Xong, lưu. Bảng phải mở được, đóng được, ảnh lưu được.
    func test34NgayIn() {
        bai = "35ngay"; step = 0; start("/tmp/anh/danglong1.jpg")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.695)).tap(); sleep(2)
        let done = app.buttons["Xong"].firstMatch
        if !done.waitForExistence(timeout: 5) {      // chạm trúng chữ ngày thì mở bảng; nếu trượt thì đi đường nút Đổi ngày
            note("chạm vào ngày trên ảnh không mở bảng, thử nút Đổi ngày"); press("Cắt, khung"); sleep(1); press("Khung"); sleep(1); press("Đổi ngày"); sleep(2)
        }
        if !done.waitForExistence(timeout: 5) { note("LOI: không mở được bảng đổi ngày"); shot("khongmo"); return }
        shot("bang"); press("Ngày chụp"); sleep(1); shot("ngaychup")
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS '15'")).firstMatch
        if day.exists { day.tap(); sleep(1); note("chọn ngày: " + day.label) } else { note("lịch không có ngày 15 để chạm") }
        shot("chonngay"); done.tap(); sleep(2)
        if done.exists { note("LOI: bấm Xong mà bảng đổi ngày không đóng") }
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: đổi ngày rồi không lưu được") }; shot("luu"); alive("đổi ngày in")
    }

    /// Vuốt đổi máy ảnh thật nhanh 40 lần liền (qua lại), rồi dừng: màn hình phải đứng yên ở đúng máy đang chọn, không kẹt, lưu được; đo thời gian tới lúc yên.
    func test35VuotMay() {
        bai = "36vuot"; step = 0; start("/tmp/anh/danglong1.jpg"); press("Máy ảnh"); sleep(1)
        let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        let t0 = Date()
        for k in 0..<40 { let dx: CGFloat = (k / 5) % 2 == 0 ? -160 : 160; c.press(forDuration: 0.02, thenDragTo: c.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .fast, thenHoldForDuration: 0) }
        note(String(format: "40 lần vuốt trong %.1f giây", Date().timeIntervalSince(t0)))
        let t1 = Date(); idle(); note(String(format: "yên sau %.1f giây", Date().timeIntervalSince(t1))); alive("vuốt máy ảnh"); shot("sau")
        let sel = app.buttons.allElementsBoundByIndex.filter { $0.isSelected }.map(\.label); note("đang chọn: " + sel.joined(separator: ", "))
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: vuốt máy ảnh nhiều rồi không lưu được") }; shot("luu")
    }

    /// Tờ in thử trộn ảnh lạ: RAW, ảnh tí hon 40×30, dải rất dài, ảnh 48 triệu điểm, ảnh thường. Lên màu hết, đổi khung, lưu: không văng, không ô trống.
    func test36ToLa() {
        let raw = (try? FileManager.default.contentsOfDirectory(atPath: "/tmp/anh"))?.sorted().first { $0.hasPrefix("raw0.") }.map { "/tmp/anh/" + $0 }
        let a = ([raw] + ["/tmp/anh/tihon.jpg", "/tmp/anh/dai.jpg", "/tmp/anh/to48.jpg", "/tmp/anh/danglong1.jpg", "/tmp/anh/caphe0.jpg"]).compactMap { $0 }.filter { FileManager.default.fileExists(atPath: $0) }
        if a.count < 3 { print("TAY 37tola BO QUA: thiếu ảnh thử"); return }
        bai = "37tola"; step = 0; note("ảnh: " + a.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_TO": a.joined(separator: ",")]; let t = Date(); app.launch()
        let save = app.buttons["luuto"].firstMatch; if !save.waitForExistence(timeout: 180) { note("LOI: không mở được tờ in thử"); return }
        func ready(_ s: String) { let t0 = Date(); for _ in 0..<300 { if save.isEnabled { note("\(s) \(Int(Date().timeIntervalSince(t0))) giây"); return }; sleep(1) }; note("LOI: \(s) quá 300 giây") }
        ready("lên màu tờ ảnh lạ"); note(String(format: "mở tới lúc xong %.0f giây", Date().timeIntervalSince(t))); alive("tờ ảnh lạ"); shot("to")
        app.buttons["Khung dọc"].firstMatch.tap(); ready("đổi khung dọc"); shot("doc")
        save.tap(); let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cho phép' OR label BEGINSWITH 'Allow' OR label == 'OK'")).firstMatch; if ok.waitForExistence(timeout: 12) { ok.tap() }
        if !app.buttons["Chia sẻ"].firstMatch.waitForExistence(timeout: 240) { note("LOI: không lưu được tờ ảnh lạ") }; alive("lưu tờ ảnh lạ"); shot("luu")
    }

    /// Chụp chồng và nửa khung với hai ảnh lệch hẳn nhau (dải 1920×240 và ảnh tí hon 40×30): ghép phải xong, mở ảnh ghép, lưu được.
    func test37ChongLa() {
        for f in ["/tmp/anh/dai.jpg", "/tmp/anh/tihon.jpg"] where !FileManager.default.fileExists(atPath: f) { print("TAY 38chongla BO QUA: thiếu", f); return }
        bai = "38chongla"; step = 0
        for (k, mode) in ["Chụp chồng", "Nửa khung"].enumerated() {
            app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_LONG": "0", "NF_PHOTO": "/tmp/anh/dai.jpg", "NF_PHOTO2": "/tmp/anh/tihon.jpg"]; app.launch()
            let two = app.buttons["Hai ảnh trên một tấm"].firstMatch, shutter = app.buttons["Chụp"].firstMatch
            if !two.waitForExistence(timeout: 180) { note("LOI: không mở được máy ảnh"); return }; sleep(3)
            two.tap(); let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mode)).firstMatch
            if !b.waitForExistence(timeout: 20) { note("LOI: không thấy mục \(mode)"); continue }; b.tap(); sleep(2)
            shutter.tap(); sleep(3); shutter.tap()
            var gone = false; for _ in 0..<120 { if !shutter.exists { gone = true; break }; sleep(1) }
            if !gone { note("LOI: \(mode) với ảnh lệch cỡ: ghép xong mà không mở ảnh"); shot("ket\(k)"); continue }
            idle(); alive(mode); shot("ghep\(k)")
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 240) { note("\(mode): " + ok.label) } else { note("LOI: \(mode) với ảnh lệch cỡ không lưu được") }; shot("luu\(k)")
        }
    }
    /// Máy phim chụp hết cuộn: đếm lùi đúng từng tấm, tấm cuối báo hết cuộn đủ lâu để đọc, lắp cuộn mới 36 tấm, tắt app mở lại vẫn nhớ số tấm.
    func test38HetCuon() {
        bai = "39hetcuon"; step = 0; app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN", "-tulenphim", "YES"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_PHIM": "1", "NF_LONG": "0"]; app.launch()
        let lever = app.buttons["Lên phim"].firstMatch, shutter = app.buttons["Chụp"].firstMatch
        if !lever.waitForExistence(timeout: 180) { note("LOI: không mở được Máy phim"); return }; sleep(3)
        func left() -> Int { Int((lever.value as? String ?? "").filter(\.isNumber)) ?? -1 }
        var n = left(); note("đầu cuộn còn \(n) tấm"); var miss = 0, t0 = Date()
        while n > 1 && Date().timeIntervalSince(t0) < 600 {
            shutter.tap(); var m = n; for _ in 0..<20 { usleep(250_000); m = left(); if m < n { break } }
            if m != n - 1 { miss += 1; note("LOI: chụp lúc còn \(n) mà thành \(m)") }; n = m
        }
        note("chụp tới tấm cuối mất \(Int(Date().timeIntervalSince(t0))) giây, đếm sai \(miss) lần"); shot("tamcuoi")
        shutter.tap(); let msg = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Hết cuộn'")).firstMatch
        let t1 = Date(); var seen: Date? = nil, last = Date()
        while Date().timeIntervalSince(t1) < 8 { if msg.exists { if seen == nil { seen = Date(); shot("hetcuon") }; last = Date() } else if seen != nil { break }; usleep(100_000) }
        if let s = seen { note(String(format: "báo hết cuộn hiện %.1f giây", last.timeIntervalSince(s))) } else { note("LOI: tấm cuối không báo hết cuộn") }
        sleep(2); note("sau khi hết cuộn còn \(left()) tấm"); if left() != 36 { note("LOI: cuộn mới không phải 36 tấm") }
        shutter.tap(); sleep(3); let k = left(); note("chụp một tấm cuộn mới còn \(k)")
        app.terminate(); app.launchEnvironment["NF_GIU"] = "1"; app.launch(); if !lever.waitForExistence(timeout: 180) { note("LOI: mở lại không thấy Máy phim"); return }; sleep(3)
        if left() != k { note("LOI: mở lại thì số tấm thành \(left()), trước đó \(k)") } else { note("mở lại vẫn còn \(k) tấm") }; shot("molai"); alive("hết cuộn")
    }

    /// Người dùng nghịch loạn 8 phút: chạm, vuốt, kéo, chụm, giữ ngẫu nhiên khắp màn hình (có hạt giống để lặp lại được).
    /// App không được văng, không treo quá 15 giây một thao tác, cuối cùng vẫn lưu được ảnh.
    func test39NghichLoan() {
        let photo = "/tmp/anh/caphe0.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 40loan BO QUA: thiếu ảnh"); return }
        bai = "40loan"; step = 0; start(photo); shot("dau")
        var seed: UInt64 = 20270101; func r() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func home() -> Bool { app.buttons["Tự động"].exists && (app.buttons["Lưu"].exists || app.buttons["Chia sẻ"].exists) && !app.buttons["Chụp"].exists && !app.buttons["Lên phim"].exists }      // máy ảnh phủ lên trên, nút của màn chỉnh vẫn còn bên dưới
        func back() -> Bool {
            for _ in 0..<4 {
                if home() { return true }
                if app.state == .runningBackground || app.state == .runningBackgroundSuspended { app.activate(); sleep(2); continue }
                var hit = false
                for l in ["Xong", "Đóng", "Hủy", "Cancel", "Bắt đầu", "Để sau", "Không"] { let b = app.buttons[l].firstMatch; if b.exists && b.isHittable { b.tap(); hit = true; sleep(1); break } }
                if !hit { at(0.5, 0.12).press(forDuration: 0.05, thenDragTo: at(0.5, 0.9)); sleep(1) }
            }
            return home()
        }
        var log: [String] = [], n = 0, lost = 0, slow = 0, worst = 0.0; let t0 = Date()
        while Date().timeIntervalSince(t0) < 480 {
            let k = r(), x = 0.06 + r() * 0.88, y = r(), t = Date(); var a = ""
            switch k {
            case ..<0.35: let yy = 0.56 + y * 0.42; a = String(format: "chạm %.2f %.2f", x, yy); at(x, yy).tap()
            case ..<0.45: let yy = 0.15 + y * 0.35; a = String(format: "chạm ảnh %.2f %.2f", x, yy); at(x, yy).tap()
            case ..<0.60: let d = (r() - 0.5) * 0.8; a = String(format: "vuốt ngang %.2f", d); at(0.5, 0.33).press(forDuration: 0.05, thenDragTo: at(0.5 + d, 0.33))
            case ..<0.75: let d = (r() - 0.5) * 0.5; a = String(format: "kéo dọc %.2f", d); at(x, 0.33).press(forDuration: 0.05, thenDragTo: at(x, 0.33 + d))
            case ..<0.85: let yy = 0.15 + y * 0.35; a = String(format: "chạm đúp ảnh %.2f %.2f", x, yy); at(x, yy).doubleTap()      // cử chỉ hai ngón gắn vào cửa sổ hay hỏng vì lớp phủ trong suốt, nên dùng chạm đúp theo tọa độ
            case ..<0.90: a = "giữ ảnh"; at(x, 0.33).press(forDuration: 0.6)
            case ..<0.97: let d = (r() - 0.5) * 0.9; a = String(format: "vuốt dải ô %.2f", d); at(0.5, 0.76).press(forDuration: 0.05, thenDragTo: at(0.5 + d, 0.76))
            default: a = String(format: "chạm trên cùng %.2f", x); at(x, 0.09).tap()
            }
            n += 1; log.append(a); if log.count > 8 { log.removeFirst() }
            let dt = Date().timeIntervalSince(t); worst = max(worst, dt); if dt > 15 { slow += 1; note("chậm \(Int(dt)) giây sau: " + a) }
            if app.state == .notRunning { note("LOI: app văng sau \(n) thao tác, các bước cuối: " + log.joined(separator: " | ")); shot("vang"); return }
            if n % 12 == 0 && !home() { if !back() { lost += 1; note("lạc màn hình sau: " + log.joined(separator: " | ")); shot("lac\(lost)"); start(photo) } }
            if n % 60 == 0 { note("\(n) thao tác, \(Int(Date().timeIntervalSince(t0))) giây"); shot("giua") }
        }
        note(String(format: "xong %d thao tác, lạc %d lần, chậm %d lần, lâu nhất %.1f giây", n, lost, slow, worst))
        if !back() { start(photo) }; idle(); alive("nghịch loạn"); shot("cuoi")
        if app.buttons["Lưu"].exists { press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: nghịch xong không lưu được") } } else { note("cuối bài đã lưu sẵn") }
        shot("luu")
    }

    /// Không cho app lưu vào Ảnh (giao_dien.sh thu quyền): bấm Lưu phải báo rõ và còn đường chia sẻ; chụp liên tiếp phải báo cần quyền.
    func test40KhongQuyen() {
        let photo = "/tmp/anh/caphe0.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 41khongquyen BO QUA: thiếu ảnh"); return }
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func texts() -> [String] { let d = app.debugDescription, re = try! NSRegularExpression(pattern: "StaticText.*?label: '([^']*)'"); return re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } } }      // đọc một lượt, tránh chạy đua khi danh sách chữ đổi giữa chừng
        bai = "41khongquyen"; step = 0; start(photo)
        press("Lưu"); let t = Date(); var said = ""
        while Date().timeIntervalSince(t) < 240 { if let l = texts().first(where: { $0.hasPrefix("Chưa được phép") || $0.hasPrefix("Đã lưu") || $0.contains("lỗi") }) { said = l; break }; usleep(300_000) }
        shot("luu"); note("bấm Lưu khi không có quyền: " + (said.isEmpty ? "không báo gì" : said))
        if said.hasPrefix("Đã lưu") { note("LOI: không có quyền mà vẫn báo đã lưu") } else if said.isEmpty { note("LOI: không có quyền mà không báo gì") }
        let share = app.buttons["Chia sẻ"].firstMatch
        if share.waitForExistence(timeout: 5) { share.tap(); sleep(3); shot("chiase"); let sheet = app.otherElements["ActivityListView"].firstMatch
            note(sheet.waitForExistence(timeout: 10) ? "bảng chia sẻ mở được" : "LOI: không mở được bảng chia sẻ")
            let c = app.buttons.matching(NSPredicate(format: "label IN {'Đóng', 'Close'}")).firstMatch; if c.exists { c.tap() } else { at(0.5, 0.1).tap() }; sleep(2)
        } else { note("LOI: báo bấm nút chia sẻ mà không thấy nút Chia sẻ") }
        alive("lưu không quyền")
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_SHOOT": "1", "NF_LONG": "0", "NF_PHOTO": photo]; app.launch()
        let burst = app.buttons["Chụp liên tiếp"].firstMatch
        if !burst.waitForExistence(timeout: 180) { note("LOI: không mở được máy ảnh"); return }; sleep(3); burst.tap()
        let m = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Cần cho phép'")).firstMatch
        let tb = Date(); var on: Date? = nil, off = Date(); while Date().timeIntervalSince(tb) < 6 { if m.exists { if on == nil { on = Date(); shot("lientiep") }; off = Date() } else if on != nil { break }; usleep(80_000) }
        if let on { note(String(format: "chụp liên tiếp báo cần quyền, hiện %.1f giây", off.timeIntervalSince(on))) } else { note("LOI: bật chụp liên tiếp khi không có quyền mà không báo"); shot("lientiep") }
        if (burst.value as? String) == "Bật" { note("LOI: không có quyền mà vẫn bật chụp liên tiếp") }
        app.buttons["Chụp"].firstMatch.tap(); var opened = false; for _ in 0..<60 { if !app.buttons["Chụp"].exists { opened = true; break }; sleep(1) }; note(opened ? "chụp xong mở ảnh ra chỉnh" : "chụp xong vẫn ở máy ảnh (máy giả lập không chụp thật được, chỉ ghi lại)"); shot("chup"); alive("chụp không quyền")
    }

    /// Máy ảnh và Máy phim bằng tiếng Anh: mọi chữ, nhãn VoiceOver, các bảng chọn, lời báo hết cuộn không được sót tiếng Việt.
    func test41TiengAnhMay() {
        bai = "42anhmay"; step = 0
        let viet = CharacterSet(charactersIn: "ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịĩọỏốồổỗộớờởỡợụủũứừửữựỳỵỷỹĂÂĐÊÔƠƯẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊĨỌỎỐỒỔỖỘỚỜỞỠỢỤỦŨỨỪỬỮỰỲỴỶỸàáèéìíòóùúýÀÁÈÉÌÍÒÓÙÚÝãõÃÕ")
        var seen = Set<String>()
        func scan(_ s: String) {
            let d = app.debugDescription, re = try! NSRegularExpression(pattern: "(?:label|value|placeholderValue): '([^']*)'")
            let all = re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            for t in all where t.unicodeScalars.contains(where: viet.contains) && !seen.contains(t) { seen.insert(t); note("CHUA DICH [\(s)] \(t)") }
            shot(s)
        }
        func tapIf(_ l: String) -> Bool { let b = app.buttons[l].firstMatch; if b.waitForExistence(timeout: 4) && b.isHittable { b.tap(); sleep(2); return true }; note("không thấy nút \(l)"); return false }
        func closeMenu() { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap(); sleep(1) }
        for film in [false, true] {
            app.terminate(); app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launchEnvironment = film ? ["NF_SHOOT": "1", "NF_PHIM": "1", "NF_LONG": "0", "NF_PHOTO": "/tmp/anh/caphe0.jpg"] : ["NF_SHOOT": "1", "NF_LONG": "0", "NF_PHOTO": "/tmp/anh/caphe0.jpg"]; app.launch()
            let shutter = app.buttons["Take photo"].firstMatch; if !shutter.waitForExistence(timeout: 180) { note("LOI: không mở được máy ảnh tiếng Anh (máy phim: \(film))"); scan("kemo"); continue }; sleep(3)
            let k = film ? "mayphim" : "mayanh"; scan(k)
            if tapIf("More options") { scan(k + "_menu"); closeMenu() }
            if !film { if tapIf("Two shots, one frame") { scan(k + "_haianh"); closeMenu() }; if tapIf("Keep shooting") { scan(k + "_lientiep") } }
            else { for _ in 0..<2 { shutter.tap(); sleep(2) }; scan(k + "_chup") }
            alive("tiếng Anh máy ảnh")
        }
        note("tổng chữ chưa dịch trên máy ảnh: \(seen.count)")
    }

    /// Các bảng phụ bằng tiếng Anh: Cài đặt (kéo hết), màn mua Pro, bảng ngày in, tờ in thử. Không được sót tiếng Việt.
    func test42TiengAnhBang() {
        bai = "43anhbang"; step = 0
        let viet = CharacterSet(charactersIn: "ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịĩọỏốồổỗộớờởỡợụủũứừửữựỳỵỷỹĂÂĐÊÔƠƯẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊĨỌỎỐỒỔỖỘỚỜỞỠỢỤỦŨỨỪỬỮỰỲỴỶỸàáèéìíòóùúýÀÁÈÉÌÍÒÓÙÚÝãõÃÕ")
        var seen = Set<String>(["Nắng Film 2"])
        func scan(_ s: String) {
            let d = app.debugDescription, re = try! NSRegularExpression(pattern: "(?:label|value|placeholderValue): '([^']*)'")
            let all = re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            for t in all where t.unicodeScalars.contains(where: viet.contains) && !seen.contains(t) { seen.insert(t); note("CHUA DICH [\(s)] \(t)") }
            shot(s)
        }
        let photo = "/tmp/anh/caphe0.jpg"
        let cases: [(String, [String: String], String)] = [("caidat", ["NF_ABOUT": "1"], "Settings"), ("pro", ["NF_PRO": "1"], "Restore purchases"), ("ngay", ["NF_DAY": "1"], "Done"), ("toin", ["NF_TO": [photo, "/tmp/anh/danglong1.jpg", "/tmp/anh/neon0.jpg"].filter { FileManager.default.fileExists(atPath: $0) }.joined(separator: ",")], "Save")]
        for (k, env, mark) in cases {
            app.terminate(); app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launchEnvironment = env.merging(["NF_PHOTO": photo]) { a, _ in a }; app.launch()
            if !mark.isEmpty { let m = app.descendants(matching: .any)[mark].firstMatch; if !m.waitForExistence(timeout: 240) { note("LOI: bảng \(k) không hiện (chờ '\(mark)')"); scan(k + "_kemo"); continue } }
            sleep(k == "toin" ? 45 : 8); scan(k)
            for i in 1...4 { app.swipeUp(); sleep(1); scan("\(k)_keo\(i)") }
            alive("bảng " + k)
        }
        note("tổng chữ chưa dịch trên các bảng: \(seen.count - 1)")
    }

    /// Bấm dồn không chờ: Tự động, đổi film, Xóa phông, chọn ống kính, chạm lấy nét, Tự động lần nữa, cắt khung, hoàn tác, làm lại, tất cả nối nhau trong vài giây.
    /// Các việc nặng chạy đè nhau không được làm app kẹt ở "Đang…", văng, hay lưu ra ảnh hỏng.
    func test43BamDon() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 44bamdon BO QUA: thiếu ảnh"); return }
        bai = "44bamdon"; step = 0; start(photo)
        func tapNow(_ l: String) { let b = app.buttons[l].firstMatch; if b.exists && b.isHittable { b.tap() } else { note("lúc bấm dồn không thấy nút \(l)") } }
        let spot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.35))
        for round in 1...3 {
            let t = Date()
            tapNow("Tự động"); tapNow("Film"); sleep(1); let look = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mềm 160")).firstMatch; if look.waitForExistence(timeout: 5) { note("nhãn ô màu đúng: " + (look.label == "Mềm 160" ? "có" : "không")); if look.label != "Mềm 160" { note("LOI: VoiceOver đọc ô màu là '\(look.label)', phải là đúng tên màu") }; if look.isHittable { look.tap() } } else { note("lúc bấm dồn chưa mở kịp thẻ Film") }; tapNow("Xóa phông"); spot.tap(); tapNow("Tự động"); tapNow("Cắt, khung"); tapNow("Hoàn tác"); tapNow("Hoàn tác"); tapNow("Máy ảnh"); spot.doubleTap(); tapNow("Tự động")
            // không chạm Làm lại ở đây: nút hiện rồi biến theo từng bước hoàn tác, truy vấn nó giữa chừng làm bài thử tự hỏng
            note(String(format: "lượt %d: bấm dồn 14 thao tác trong %.1f giây", round, Date().timeIntervalSince(t)))
            let t2 = Date(); idle(300); alive("bấm dồn lượt \(round)"); note(String(format: "lượt %d: app rảnh lại sau %.1f giây", round, Date().timeIntervalSince(t2))); shot("luot\(round)")
            let d = app.debugDescription; if d.contains("label: 'Đang") && !d.contains("Đang đo xa gần") { note("còn chữ Đang… sau khi rảnh: " + (d.components(separatedBy: "label: 'Đang").dropFirst().first?.prefix(40).description ?? "")) }
        }
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 240) { note(ok.label) } else { note("LOI: bấm dồn xong không lưu được") }; shot("luu")
        let u = app.buttons["Hoàn tác"].firstMatch; var n = 0; while u.isEnabled && n < 100 { u.tap(); n += 1; usleep(100_000) }
        idle(); alive("hoàn tác hết"); note("hoàn tác về đầu được \(n) bước"); shot("vedau")
    }

    /// Soát tiếp cận của Apple (nhãn, cỡ chữ, tương phản, vùng chạm) trên các màn chưa soát: Máy phim, tờ in thử, Cài đặt, mua Pro, ngày in.
    func test44SoatBang() {
        bai = "45soatbang"; step = 0
        func audit(_ s: String) {
            var n = 0
            do { try app.performAccessibilityAudit(for: .all) { i in
                n += 1; let e = i.element; print("TAY AUDIT", s, i.auditType.rawValue, i.compactDescription, "|", e?.label ?? "", "|", e.map { "\($0.elementType.rawValue)" } ?? "", "|", e.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)),\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? ""); return true } }
            catch { print("TAY AUDIT", s, "loi", error) }
            print("TAY AUDIT", s, "tong", n); shot(s)
        }
        let photo = "/tmp/anh/caphe0.jpg", to = [photo, "/tmp/anh/danglong1.jpg"].filter { FileManager.default.fileExists(atPath: $0) }.joined(separator: ",")
        let cases: [(String, [String: String], String)] = [
            ("mayphim", ["NF_SHOOT": "1", "NF_PHIM": "1", "NF_LONG": "0"], "Lên phim"), ("toin", ["NF_TO": to], "Thêm ảnh"),
            ("caidat", ["NF_ABOUT": "1"], "Cài đặt"), ("pro", ["NF_PRO": "1"], "Khôi phục giao dịch"), ("ngay", ["NF_DAY": "1"], "Xong")]
        for (k, env, mark) in cases {
            app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = env.merging(["NF_PHOTO": photo]) { a, _ in a }; app.launch()
            if !app.descendants(matching: .any)[mark].firstMatch.waitForExistence(timeout: 240) { note("LOI: màn \(k) không hiện (chờ '\(mark)')"); shot(k + "_kemo"); continue }
            sleep(k == "toin" ? 40 : 5); audit(k); alive("soát " + k)
        }
    }

    /// Video thành ảnh phơi sáng bằng tiếng Anh: chữ tiến độ, lời báo, nút đều phải tiếng Anh; gộp xong, Tự động, lưu được.
    func test45PhoiSangAnh() {
        let v = "/tmp/thu.mov"; if !FileManager.default.fileExists(atPath: v) { print("TAY 46videoanh BO QUA: thiếu video thử"); return }
        bai = "46videoanh"; step = 0
        let viet = CharacterSet(charactersIn: "ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịĩọỏốồổỗộớờởỡợụủũứừửữựỳỵỷỹĂÂĐÊÔƠƯẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊĨỌỎỐỒỔỖỘỚỜỞỠỢỤỦŨỨỪỬỮỰỲỴỶỸàáèéìíòóùúýÀÁÈÉÌÍÒÓÙÚÝãõÃÕ")
        var seen = Set<String>(["Nắng Film 2"])
        func scan(_ s: String) {
            let d = app.debugDescription, re = try! NSRegularExpression(pattern: "(?:label|value|placeholderValue): '([^']*)'")
            let all = re.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            for t in all where t.unicodeScalars.contains(where: viet.contains) && !seen.contains(t) { seen.insert(t); note("CHUA DICH [\(s)] \(t)") }
        }
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launchEnvironment = ["NF_PHOTO": "/tmp/anh/danglong1.jpg", "NF_FILM": v, "NF_DAQUEN": "1"]; app.launch()
        let merging = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Merging video'")).firstMatch
        let t0 = Date(); var saw = false
        while Date().timeIntervalSince(t0) < 400 { scan("gop"); if merging.exists { if !saw { saw = true; shot("gop") } } else if saw { break }; usleep(700_000) }
        if !saw { note("LOI: không thấy chữ 'Merging video' khi gộp video bằng tiếng Anh"); shot("khongthay") }
        let save = app.buttons["Save"].firstMatch; let end = Date().addingTimeInterval(240); while Date() < end && !(save.exists && save.isEnabled) { scan("cho"); usleep(500_000) }
        note(String(format: "gộp video và mở ảnh xong sau %.0f giây", Date().timeIntervalSince(t0))); shot("xong"); scan("xong")
        let go = app.buttons["Start"].firstMatch; if go.exists { go.tap(); sleep(1) }
        let auto = app.buttons["Auto"].firstMatch; if auto.exists { auto.tap(); sleep(1); let e2 = Date().addingTimeInterval(240); while Date() < e2 && !(save.exists && save.isEnabled) { scan("auto"); usleep(500_000) } }
        save.tap(); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved'")).firstMatch
        let e3 = Date().addingTimeInterval(240); while Date() < e3 && !ok.exists { scan("luu"); usleep(500_000) }
        if ok.exists { note(ok.label) } else { note("LOI: không thấy báo Saved") }; shot("luu"); alive("video tiếng Anh")
        note("tổng chữ chưa dịch: \(seen.count - 1)")
    }

    /// Ảnh định dạng lạ: HEIC, PNG, ảnh xám, TIFF, ảnh dọc lưu bằng cờ xoay EXIF. Phải mở đúng chiều, Tự động, lưu được, không văng.
    func test46DinhDang() {
        bai = "47dinhdang"; step = 0
        for (k, f) in [("heic", "/tmp/anh/dd_heic.heic"), ("png", "/tmp/anh/dd_png.png"), ("xam", "/tmp/anh/dd_xam.jpg"), ("tiff", "/tmp/anh/dd_tiff.tiff"), ("xoay", "/tmp/anh/dd_xoay.jpg")] {
            if !FileManager.default.fileExists(atPath: f) { note("BO QUA \(k): thiếu \(f)"); continue }
            start(f); alive("mở " + k); shot(k + "_mo")
            let img = app.otherElements.matching(NSPredicate(format: "label == 'Ảnh' OR identifier == 'anh'")).firstMatch
            press("Tự động"); usleep(400_000); idle(); shot(k + "_tudong")
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 240) {
                note(k + ": " + ok.label)
                // ảnh gốc danglong1 là ảnh dọc (cao hơn rộng): ảnh xoay bằng cờ EXIF cũng phải lưu ra dọc
                let n = ok.label.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
                if k == "xoay", n.count >= 2, n[0] > n[1] { note("LOI: ảnh dọc gắn cờ xoay EXIF lưu ra nằm ngang \(n[0])×\(n[1])") }
            } else { note("LOI: \(k) không lưu được") }
            shot(k + "_luu"); _ = img
        }
    }

    /// Tờ in thử với ảnh định dạng lạ: ảnh dọc bằng cờ xoay EXIF phải đứng như ảnh gốc, HEIC, PNG, xám, TIFF đều lên màu, lưu được.
    func test47ToDinhDang() {
        let a = ["/tmp/anh/danglong1.jpg", "/tmp/anh/dd_xoay.jpg", "/tmp/anh/dd_heic.heic", "/tmp/anh/dd_png.png", "/tmp/anh/dd_xam.jpg", "/tmp/anh/dd_tiff.tiff"].filter { FileManager.default.fileExists(atPath: $0) }
        if a.count < 3 { print("TAY 48todd BO QUA: thiếu ảnh thử"); return }
        bai = "48todd"; step = 0; note("ảnh: " + a.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ") + " (ô 1 là ảnh gốc, ô 2 là ảnh xoay bằng cờ EXIF: hai ô phải giống nhau)")
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_TO": a.joined(separator: ",")]; app.launch()
        let save = app.buttons["luuto"].firstMatch; if !save.waitForExistence(timeout: 180) { note("LOI: không mở được tờ in thử"); return }
        var ok = false; let t0 = Date(); for _ in 0..<300 { if save.isEnabled { ok = true; break }; sleep(1) }
        note(ok ? "lên màu \(Int(Date().timeIntervalSince(t0))) giây" : "LOI: tờ định dạng lạ lên màu quá 300 giây"); sleep(3); shot("to")
        app.buttons["Khung dọc"].firstMatch.tap(); sleep(5); shot("doc")
        save.tap(); let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cho phép' OR label BEGINSWITH 'Allow' OR label == 'OK'")).firstMatch; if allow.waitForExistence(timeout: 12) { allow.tap() }
        if !app.buttons["Chia sẻ"].firstMatch.waitForExistence(timeout: 240) { note("LOI: không lưu được tờ định dạng lạ") }; alive("tờ định dạng lạ"); shot("luu")
    }

    /// Rời app ngay sau khi bấm Lưu tờ in thử (và lúc đang lên màu): quay lại thì tờ vẫn phải lưu xong, không kẹt, không văng.
    func test48RoiTo() {
        let a = ["/tmp/anh/danglong1.jpg", "/tmp/anh/caphe0.jpg", "/tmp/anh/to48.jpg", "/tmp/anh/neon0.jpg"].filter { FileManager.default.fileExists(atPath: $0) }
        if a.count < 2 { print("TAY 49roito BO QUA: thiếu ảnh thử"); return }
        bai = "49roito"; step = 0
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_TO": a.joined(separator: ",")]; app.launch()
        let save = app.buttons["luuto"].firstMatch; if !save.waitForExistence(timeout: 180) { note("LOI: không mở được tờ in thử"); return }
        sleep(2); XCUIDevice.shared.press(.home); sleep(8); app.activate(); shot("quaylai_lenmau")
        var ok = false; let t0 = Date(); for _ in 0..<300 { if save.isEnabled { ok = true; break }; sleep(1) }
        note(ok ? "rời app lúc lên màu, quay lại xong sau \(Int(Date().timeIntervalSince(t0))) giây" : "LOI: rời app lúc lên màu, quay lại kẹt quá 300 giây"); alive("rời lúc lên màu")
        save.tap(); let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cho phép' OR label BEGINSWITH 'Allow' OR label == 'OK'")).firstMatch; if allow.waitForExistence(timeout: 5) { allow.tap() }
        usleep(500_000); XCUIDevice.shared.press(.home); sleep(10); app.activate(); shot("quaylai_luu")
        let share = app.buttons["Chia sẻ"].firstMatch
        if share.waitForExistence(timeout: 240) { note("rời app lúc lưu tờ, quay lại vẫn lưu xong") } else {
            let d = app.debugDescription; let hint = d.components(separatedBy: "label: '").dropFirst().map { $0.prefix(while: { $0 != "'" }) }.filter { $0.hasPrefix("Đang") || $0.contains("lỗi") || $0.contains("Không") }.prefix(3).joined(separator: " | ")
            note("LOI: rời app lúc lưu tờ in thử, quay lại không lưu xong. Màn hình: " + hint)
        }
        alive("rời lúc lưu tờ"); shot("cuoi")
    }

    /// Kiểu màu riêng: đặt tên dài có biểu tượng, tên trống, mở ảnh khác sau khi tắt app thì kiểu còn và áp đúng màu, "Như trước" dùng được, xóa kiểu thì mất hẳn.
    func test49KieuRieng() {
        let p1 = "/tmp/anh/danglong1.jpg", p2 = "/tmp/anh/caphe0.jpg"; if !FileManager.default.fileExists(atPath: p2) { print("TAY 50kieu BO QUA: thiếu ảnh"); return }
        bai = "50kieu"; step = 0; start(p1)
        let long = "Kiểu của tôi 🌅 rất dài để xem tên có tràn ô không"
        press("Film"); sleep(1); press("Mềm 160"); idle()
        press("Máy ảnh"); sleep(1)
        func keep(_ name: String) {
            press("Giữ kiểu màu đang dùng"); let f = app.alerts.textFields.firstMatch
            if !f.waitForExistence(timeout: 15) { note("LOI: không hiện ô đặt tên kiểu"); return }
            if !name.isEmpty { f.tap(); f.typeText(name) }; shot("datten"); app.alerts.buttons["Giữ"].tap(); sleep(2)
        }
        keep(long); keep(""); shot("hai_kieu")
        // lưu một lần để ảnh sau có ô "Như trước" (app chỉ nhớ kiểu của ảnh đã lưu)
        press("Lưu"); _ = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch.waitForExistence(timeout: 240)
        let d = app.debugDescription; let names = d.components(separatedBy: "label: '").dropFirst().map { String($0.prefix(while: { $0 != "'" })) }.filter { $0.hasPrefix("Kiểu") }
        note("các ô kiểu: " + names.joined(separator: " | "))
        if !names.contains(where: { $0.hasPrefix("Kiểu của tôi") }) { note("LOI: không thấy kiểu tên dài vừa giữ") }; if let t = names.first(where: { $0.hasPrefix("Kiểu của tôi") }), !t.hasSuffix("…") || t.hasSuffix(" …") { note("LOI: tên dài bị cắt không gọn: '\(t)'") }
        // tắt app, mở ảnh khác
        app.terminate(); start(p2); press("Máy ảnh"); sleep(1); shot("anh2")
        let mine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kiểu của tôi'")).firstMatch
        if mine.waitForExistence(timeout: 10) && reveal(mine) { mine.tap(); idle(); shot("ap_kieu")
            press("Film"); sleep(1); let on = app.buttons.matching(NSPredicate(format: "label == 'Mềm 160'")).firstMatch
            if on.waitForExistence(timeout: 10) { note(on.isSelected ? "ảnh khác mặc kiểu riêng: đúng màu Mềm 160" : "LOI: mặc kiểu riêng mà màu không phải Mềm 160") }
            press("Máy ảnh"); sleep(1)
        } else { note("LOI: tắt app mở lại không còn kiểu riêng") }
        let same = app.buttons["Như ảnh trước"].firstMatch; note(same.exists ? "có ô Như ảnh trước" : "LOI: đã lưu ảnh trước mà không thấy ô Như ảnh trước")
        // xóa kiểu tên dài bằng giữ tay
        if mine.exists && reveal(mine) {
            let del = app.buttons["Xóa kiểu này"].firstMatch; var n = 0
            while n < 3 && !del.exists { n += 1; mine.press(forDuration: 1.5); _ = del.waitForExistence(timeout: 5) }
            if del.exists { del.tap(); sleep(2); shot("da_xoa") } else { note("LOI: giữ tay không hiện Xóa kiểu này") }
        }
        app.terminate(); start(p2); press("Máy ảnh"); sleep(2)
        note(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kiểu của tôi'")).firstMatch.exists ? "LOI: đã xóa kiểu mà mở lại vẫn còn" : "xóa kiểu xong mở lại không còn"); shot("cuoi"); alive("kiểu riêng")
    }

    /// Cắt theo tỉ lệ: mỗi tỉ lệ lưu ra ảnh đúng tỉ lệ đó (sai dưới 1%), xoay 90 độ thì "Gốc" đổi chiều, tỉ lệ vẫn đúng sau khi xoay và lật.
    func test50CatTiLe() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 51tile BO QUA: thiếu ảnh"); return }
        bai = "51tile"; step = 0; start(photo)
        press("Cắt, khung"); sleep(1); press("Cắt"); sleep(1)
        func save(_ k: String) -> (Int, Int)? {
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            guard ok.waitForExistence(timeout: 240) else { note("LOI: \(k) không lưu được"); return nil }
            let n = ok.label.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }; shot(k)
            usleep(2_800_000); return n.count >= 2 ? (n[0], n[1]) : nil
        }
        guard let g = save("goc") else { return }; note("gốc \(g.0)×\(g.1)")
        for (name, want) in [("1:1", 1.0), ("4:5", 0.8), ("9:16", 0.5625), ("16:9", 16.0 / 9), ("3:2", 1.5)] {
            press(name); idle()
            if let d = save("tl_" + name.replacingOccurrences(of: ":", with: "_")) { let r = Double(d.0) / Double(d.1); note(String(format: "%@: %d×%d, tỉ lệ %.4f", name, d.0, d.1, r)); if abs(r / want - 1) > 0.01 { note("LOI: chọn \(name) mà ảnh lưu ra \(d.0)×\(d.1)") } }
        }
        press("Gốc"); idle(); press("Xoay"); idle()
        if let d = save("xoay_goc") { note("xoay 90 độ, Gốc: \(d.0)×\(d.1)"); if !(d.0 == g.1 && d.1 == g.0) { note("LOI: xoay 90 độ mà ảnh Gốc lưu ra \(d.0)×\(d.1), mong \(g.1)×\(g.0)") } }
        press("4:5"); idle(); press("Lật"); idle()
        if let d = save("xoay_45_lat") { let r = Double(d.0) / Double(d.1); note(String(format: "xoay + 4:5 + lật: %d×%d, tỉ lệ %.4f", d.0, d.1, r)); if abs(r / 0.8 - 1) > 0.01 { note("LOI: xoay rồi chọn 4:5 mà ảnh lưu ra \(d.0)×\(d.1)") } }
        alive("cắt tỉ lệ")
    }

    /// Đang sửa ảnh bằng tiếng Việt, tắt app, đổi máy sang tiếng Anh rồi mở lại: bài đang làm còn nguyên (film, cắt 1:1, ống kính), chữ đổi hết sang tiếng Anh.
    func test51DoiTiengMoLai() {
        bai = "52doitieng"; step = 0; start("/tmp/anh/danglong1.jpg", keep: true)
        press("Film"); sleep(1); press("Chân Dung"); sleep(1)
        press("Cắt, khung"); sleep(1); press("Cắt"); sleep(1); press("1:1"); sleep(1)
        press("Xóa phông"); sleep(1); for _ in 0..<40 where app.staticTexts["Đang đo xa gần…"].exists { sleep(1) }
        press("Tròn mềm"); usleep(600_000); idle(); shot("truoc")
        app.terminate(); sleep(2)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launchEnvironment = [:]; app.launch()
        let save = app.buttons["Save"].firstMatch; let end = Date().addingTimeInterval(240); while Date() < end && !(save.exists && save.isEnabled) { usleep(500_000) }
        let go = app.buttons["Start"]; if go.waitForExistence(timeout: 3) { go.tap() }; shot("sau")
        if !app.buttons["Undo"].firstMatch.exists { note("LOI: đổi sang tiếng Anh mở lại không thấy bài đang làm") }
        let film = app.buttons["Film"].firstMatch; if film.exists { film.tap(); sleep(1) }
        let look = app.buttons["Portrait"].firstMatch; note(look.exists && look.isSelected ? "film Chân Dung còn, tên thành Portrait" : "LOI: đổi tiếng mở lại mất film Chân Dung (Portrait)"); shot("film")
        let blur = app.buttons["Blur"].firstMatch; if blur.exists { blur.tap(); sleep(2) }
        let lens = app.buttons["Soft Round"].firstMatch; note(lens.exists && lens.isSelected ? "ống kính Tròn mềm còn" : "LOI: đổi tiếng mở lại mất ống kính Tròn mềm (Soft Round)"); shot("ongkinh")
        save.tap(); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved'")).firstMatch
        if ok.waitForExistence(timeout: 240) { let n = ok.label.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }; note(ok.label); if n.count >= 2 && n[0] != n[1] { note("LOI: mở lại mất cắt 1:1, lưu ra \(n[0])×\(n[1])") } } else { note("LOI: không lưu được sau khi đổi tiếng") }
        alive("đổi tiếng mở lại")
    }

    /// Mọi thanh chỉnh kéo hết cỡ về một phía (tối đa rồi tối thiểu): ảnh không được đen kịt, trắng xóa hay ra màu lạ vì tràn số, lưu vẫn được, không văng.
    func test52CucTri() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 53cuctri BO QUA: thiếu ảnh"); return }
        bai = "53cuctri"; step = 0; start(photo)
        func mean() -> (Double, Double, Double) {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return (-1, -1, -1) }
            let r = CGRect(x: 0, y: Double(cg.height) * 0.16, width: Double(cg.width), height: Double(cg.height) * 0.42)
            guard let c = cg.cropping(to: r) else { return (-1, -1, -1) }
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .medium; ctx.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return (Double(px[0]), Double(px[1]), Double(px[2]))
        }
        let names = ["Độ sáng", "Tương phản", "Vùng sáng", "Vùng tối", "Ấm lạnh", "Sắc hồng", "Độ đậm màu", "Điểm trắng", "Điểm đen", "Nổi chủ thể", "Khử mờ", "Giảm nhiễu",
                     "Độ nét", "Chiều sâu", "Lớp gần xa", "Hạt film", "Cỡ hạt", "Quầng sáng đỏ", "Tỏa sáng", "Tối góc", "Phai màu", "Màu sâu", "Đẩy, kéo film", "Lọt sáng"]
        let base = mean(); note(String(format: "màu trung bình ảnh gốc %.0f %.0f %.0f", base.0, base.1, base.2))
        for (dir, k) in [(1.0, "max"), (-1.0, "min")] {
            press("Chỉnh màu"); sleep(1); var done: [String] = []
            for n in names {
                let chip = app.buttons[n].firstMatch; if !chip.exists { continue }
                if !reveal(chip) { continue }; chip.tap(); usleep(400_000)
                let sl = app.otherElements[n].firstMatch; if !sl.exists { continue }
                for _ in 0..<2 { let c = sl.coordinate(withNormalizedOffset: CGVector(dx: dir > 0 ? 0.05 : 0.78, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.72 * dir, dy: 0))); usleep(200_000) }      // thanh đi theo quãng kéo: kéo hai lượt dài gần hết thanh, không kéo ra ngoài màn hình; phía phải của thanh là chữ số, không nhận kéo
                done.append(n + "=" + ((sl.value as? String) ?? "?")); usleep(300_000)
            }
            idle(); alive("kéo hết cỡ " + k); shot("cuctri_" + k)
            let m = mean(); note("kéo \(done.count) thanh về \(k): " + done.joined(separator: ", ")); note(String(format: "màu trung bình sau khi kéo về %@: %.0f %.0f %.0f", k, m.0, m.1, m.2))
            if m.0 + m.1 + m.2 < 6 { note("LOI: kéo hết cỡ về \(k) thì ảnh đen kịt") }
            if m.0 > 252 && m.1 > 252 && m.2 > 252 { note("LOI: kéo hết cỡ về \(k) thì ảnh trắng xóa") }
            if done.count < 8 { note("LOI: chỉ tìm được \(done.count) thanh chỉnh") }
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 240) { note(k + ": " + ok.label) } else { note("LOI: kéo hết cỡ về \(k) rồi không lưu được") }; shot("luu_" + k)
            sleep(3)
        }
    }

    /// Như bài cực trị nhưng cho các mục còn lại: Hiệu ứng, Màu, Điểm sáng trong Chỉnh màu, và thẻ Da. Kéo mọi thanh về hết cỡ hai phía, ảnh vẫn ra hình, lưu được.
    func test53CucTri2() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 54cuctri2 BO QUA: thiếu ảnh"); return }
        bai = "54cuctri2"; step = 0; start(photo)
        func mean() -> Double {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage, let c = cg.cropping(to: CGRect(x: 0, y: Double(cg.height) * 0.16, width: Double(cg.width), height: Double(cg.height) * 0.42)) else { return -1 }
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return (Double(px[0]) + Double(px[1]) + Double(px[2])) / 3
        }
        let names = ["Độ nét", "Chiều sâu", "Lớp gần xa", "Hạt film", "Cỡ hạt", "Quầng sáng đỏ", "Tỏa sáng", "Tối góc", "Phai màu", "Màu sâu", "Đẩy, kéo film", "Lọt sáng",
                     "Độ đậm", "Ngả màu", "Độ sáng", "Sáng", "Ấm lạnh", "Đậm màu", "Xóa mụn", "Mịn da", "Sáng da", "Hồng hào", "Đều màu da"]
        let places: [(String, String?)] = [("Chỉnh màu", "Hiệu ứng"), ("Chỉnh màu", "Màu"), ("Chỉnh màu", "Điểm sáng"), ("Da", nil)]
        for (dir, k) in [(1.0, "max"), (-1.0, "min")] {
            var done: [String] = []
            for (tab, sub) in places {
                press(tab); sleep(1); if let sub { let b = app.buttons[sub].firstMatch; if b.waitForExistence(timeout: 4) { b.tap(); sleep(1) } else { note("không thấy mục \(sub)"); continue } }
                for n in names {
                    let chip = app.buttons[n].firstMatch; if !chip.exists || !reveal(chip) { continue }; chip.tap(); usleep(400_000)
                    let sl = app.otherElements[n].firstMatch; if !sl.exists { continue }
                    for _ in 0..<2 { let c = sl.coordinate(withNormalizedOffset: CGVector(dx: dir > 0 ? 0.05 : 0.78, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.72 * dir, dy: 0))); usleep(200_000) }
                    done.append((sub ?? tab) + "/" + n + "=" + ((sl.value as? String) ?? "?"))
                }
                idle(); alive(k + " " + (sub ?? tab)); shot(k + "_" + (sub ?? tab).replacingOccurrences(of: " ", with: ""))
            }
            let m = mean(); note("kéo \(done.count) thanh về \(k): " + done.joined(separator: ", ")); note(String(format: "độ sáng trung bình sau khi kéo về %@: %.0f", k, m))
            if m < 3 { note("LOI: kéo hết cỡ về \(k) thì ảnh đen kịt") }; if m > 252 { note("LOI: kéo hết cỡ về \(k) thì ảnh trắng xóa") }
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 300) { note(k + ": " + ok.label) } else { note("LOI: kéo hết cỡ về \(k) rồi không lưu được") }; shot("luu_" + k); sleep(3)
        }
    }

    /// Điểm sáng: chạm đặt vùng thì chỗ đó sáng lên còn chỗ xa không đổi; Bên ngoài thì ngược lại; kéo vùng đi thì chỗ sáng đi theo; Bỏ thì về như cũ; hoàn tác được; lưu được.
    func test54DiemSang() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 55diemsang BO QUA: thiếu ảnh"); return }
        bai = "55diemsang"; step = 0; start(photo)
        func box(_ x: Double, _ y: Double) -> Double {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage, let c = cg.cropping(to: CGRect(x: Double(cg.width) * (x - 0.06), y: Double(cg.height) * (y - 0.03), width: Double(cg.width) * 0.12, height: Double(cg.height) * 0.06)) else { return -1 }
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return (Double(px[0]) + Double(px[1]) + Double(px[2])) / 3
        }
        let A = (0.3, 0.3), B = (0.7, 0.62)
        func both(_ k: String) -> (Double, Double) { idle(); usleep(600_000); let r = (box(A.0, A.1), box(B.0, B.1)); note(String(format: "%@: gần %.0f, xa %.0f", k, r.0, r.1)); return r }
        press("Chỉnh màu"); sleep(1); let sub = app.buttons["Điểm sáng"].firstMatch
        guard sub.waitForExistence(timeout: 5) else { note("LOI: không thấy mục Điểm sáng"); return }; sub.tap(); sleep(1)
        let o = both("trước khi chạm")
        app.coordinate(withNormalizedOffset: CGVector(dx: A.0, dy: A.1)).tap(); sleep(1)
        if !app.buttons["Bỏ"].firstMatch.waitForExistence(timeout: 4) { note("LOI: chạm lên ảnh mà không đặt vùng sáng (không hiện nút Bỏ)") }
        let sl = app.otherElements["Sáng"].firstMatch
        if sl.exists { let c = sl.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.6, dy: 0))); note("thanh Sáng = " + ((sl.value as? String) ?? "?")) } else { note("LOI: không thấy thanh Sáng") }
        let on = both("vùng sáng ở chỗ gần"); shot("dat")
        if on.0 < o.0 + 12 { note("LOI: đặt vùng sáng mà chỗ chạm không sáng lên") }; if abs(on.1 - o.1) > 10 { note("LOI: đặt vùng sáng mà chỗ xa cũng đổi") }
        let out = app.buttons["Bên ngoài"].firstMatch
        if out.exists { out.tap(); let v = both("Bên ngoài"); shot("benngoai"); if v.1 < o.1 + 12 { note("LOI: bấm Bên ngoài mà chỗ xa không sáng lên") }; if abs(v.0 - o.0) > 12 { note("LOI: bấm Bên ngoài mà chỗ chạm vẫn đổi") }; out.tap(); usleep(500_000) } else { note("LOI: không thấy nút Bên ngoài") }
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: A.0, dy: A.1)); from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: B.0, dy: B.1)))
        let mv = both("kéo vùng sang chỗ xa"); shot("keo")
        if mv.1 < o.1 + 12 { note("LOI: kéo vùng sáng đi mà chỗ mới không sáng") }; if mv.0 > o.0 + 10 { note("LOI: kéo vùng sáng đi mà chỗ cũ vẫn sáng") }
        let undo = app.buttons["Hoàn tác"].firstMatch
        if undo.exists && undo.isEnabled { undo.tap(); let u = both("hoàn tác bước kéo"); if u.0 < o.0 + 12 { note("LOI: hoàn tác bước kéo mà vùng sáng không về chỗ cũ") } } else { note("không thấy nút Hoàn tác") }
        if app.buttons["Bỏ"].firstMatch.exists { app.buttons["Bỏ"].firstMatch.tap(); let b = both("bấm Bỏ"); shot("bo"); if abs(b.0 - o.0) > 8 || abs(b.1 - o.1) > 8 { note("LOI: bấm Bỏ mà ảnh không về như trước") }; if app.buttons["Bỏ"].firstMatch.exists { note("LOI: bấm Bỏ rồi nút Bỏ vẫn còn") } }
        app.coordinate(withNormalizedOffset: CGVector(dx: B.0, dy: B.1)).tap(); sleep(1); _ = both("đặt lại ở chỗ xa rồi lưu")
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 300) { note(ok.label) } else { note("LOI: có vùng sáng rồi không lưu được") }; shot("luu"); alive("lưu")
    }

    /// Mọi khung ảnh: chọn từng khung rồi lưu, ghi cỡ ảnh lưu ra; chú thích Ảnh lấy liền gõ dài thì cắt ở 40 chữ, có dấu tiếng Việt; in ngày ba màu; về Không thì cỡ như ảnh gốc.
    func test55Khung() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 56khung BO QUA: thiếu ảnh"); return }
        bai = "56khung"; step = 0; start(photo)
        func save(_ k: String) -> String {
            press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 300) { note(k + ": " + ok.label); let l = ok.label; sleep(3); return l }; note("LOI: khung \(k) không lưu được"); return ""
        }
        let base = save("trước khi chọn khung")
        press("Cắt, khung"); sleep(1); let kb = app.buttons["Khung"].firstMatch; if kb.waitForExistence(timeout: 4) { kb.tap(); sleep(1) }
        for n in ["Viền trắng", "Ảnh lấy liền", "Cuộn film", "Rạp phim", "Viền phim", "Không"] {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch
            guard b.waitForExistence(timeout: 4), reveal(b) else { note("LOI: không thấy khung \(n)"); continue }
            b.tap(); idle(); alive(n)
            if !b.isSelected { note("LOI: bấm khung \(n) mà khung chưa được chọn") }
            if n == "Ảnh lấy liền" {
                let f = app.textFields.firstMatch
                if f.waitForExistence(timeout: 4) { f.tap(); f.typeText("Chiều Hà Nội, phố cổ đông vui quá trời ơi là vui luôn"); app.keyboards.buttons.element(boundBy: app.keyboards.buttons.count - 1).tap(); usleep(600_000)
                    let v = (f.value as? String) ?? ""; note("chú thích: \(v) (\(v.count) chữ)"); if v.count > 40 { note("LOI: chú thích dài hơn 40 chữ") }; if !v.hasPrefix("Chiều Hà Nội") { note("LOI: chú thích mất dấu tiếng Việt") }
                    if app.keyboards.count > 0 { note("LOI: bấm Xong mà bàn phím không đóng") }
                } else { note("LOI: khung Ảnh lấy liền không có ô viết chú thích") }
            }
            shot(n.replacingOccurrences(of: " ", with: ""))
            let l = save(n); if n == "Không", !base.isEmpty, l != base { note("LOI: về khung Không mà cỡ ảnh khác ban đầu: \(l) / \(base)") }
            press("Cắt, khung"); if kb.exists { kb.tap() }; usleep(500_000)
        }
        let d = app.buttons["In ngày"].firstMatch
        if d.waitForExistence(timeout: 4) { if !d.isSelected { d.tap(); usleep(500_000) }
            for c in ["Đỏ", "Trắng", "Cam"] { let b = app.buttons[c].firstMatch; if b.waitForExistence(timeout: 3) { b.tap(); idle(); if !b.isSelected { note("LOI: màu ngày \(c) bấm không nhận") }; shot("ngay" + c) } else { note("LOI: không thấy màu ngày \(c)") } }
            _ = save("ngày màu cam") } else { note("LOI: không thấy nút In ngày") }
    }

    /// Xóa phông: đủ 11 ống kính bấm được, ảnh có đổi; Độ xóa và Đốm sáng hết cỡ; chạm đổi chỗ nét rồi Tự chọn; lưu ba ống kính khác nhau, đo thời gian lưu.
    func test56XoaPhong() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 57xoaphong BO QUA: thiếu ảnh"); return }
        bai = "57xoaphong"; step = 0; start(photo)
        func grab() -> [UInt8] {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage, let c = cg.cropping(to: CGRect(x: 0, y: Double(cg.height) * 0.14, width: Double(cg.width), height: Double(cg.height) * 0.56)) else { return [] }
            var px = [UInt8](repeating: 0, count: 64 * 64)
            let ctx = CGContext(data: &px, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 64, height: 64)); return px
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { guard a.count == b.count, !a.isEmpty else { return -1 }; return zip(a, b).map { abs(Double($0) - Double($1)) }.reduce(0, +) / Double(a.count) }
        let plain = grab()
        press("Xóa phông"); let t0 = Date(); let busy = app.staticTexts["Đang đo xa gần…"]
        while busy.exists && Date().timeIntervalSince(t0) < 240 { usleep(300_000) }; note(String(format: "đo xa gần xong sau %.1f giây", Date().timeIntervalSince(t0))); idle()
        var last = grab(), shots = 0
        for n in ["Tròn mềm", "Kem mịn", "Mơ màng", "Bong bóng", "Xoáy", "Điện ảnh", "Lục giác", "Trái tim", "Ngôi sao", "Dải nét", "Lia máy"] {
            let b = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", n)).firstMatch
            guard b.waitForExistence(timeout: 4), reveal(b) else { note("LOI: không thấy ống kính \(n)"); continue }
            b.tap(); idle(); alive(n); let g = grab(); note(String(format: "%@: khác ảnh gốc %.1f, khác ống trước %.1f", n, diff(g, plain), diff(g, last)))
            if diff(g, plain) < 0.5 { note("LOI: bấm ống kính \(n) mà ảnh không xóa phông") }; last = g
            if ["Tròn mềm", "Trái tim", "Lia máy"].contains(n) { shot(n.replacingOccurrences(of: " ", with: "")); shots += 1
                let s0 = Date(); press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
                if ok.waitForExistence(timeout: 300) { note(String(format: "%@ lưu sau %.1f giây: %@", n, Date().timeIntervalSince(s0), ok.label)) } else { note("LOI: ống kính \(n) không lưu được") }; sleep(3) }
        }
        for t in ["Độ xóa", "Đốm sáng"] {
            let chip = app.buttons[t].firstMatch; if chip.exists { chip.tap(); usleep(400_000) }
            let sl = app.otherElements[t].firstMatch; guard sl.exists else { note("LOI: không thấy thanh \(t)"); continue }
            for (dir, k) in [(1.0, "max"), (-1.0, "min")] {
                for _ in 0..<2 { let c = sl.coordinate(withNormalizedOffset: CGVector(dx: dir > 0 ? 0.05 : 0.78, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.72 * dir, dy: 0))); usleep(200_000) }
                idle(); alive(t + k); note("\(t) \(k) = " + ((sl.value as? String) ?? "?") + String(format: ", khác ảnh gốc %.1f", diff(grab(), plain))); shot(t.replacingOccurrences(of: " ", with: "") + k)
                if t == "Độ xóa", k == "min", diff(grab(), plain) > 6 { note("độ xóa về 0 mà ảnh vẫn khác gốc nhiều") }
            }
            let c = sl.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.5, dy: 0))); idle()
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.2)).tap(); idle()
        let auto = app.buttons["Tự chọn"].firstMatch
        if auto.waitForExistence(timeout: 5) { note("chạm đổi chỗ nét: hiện nút Tự chọn"); shot("donet"); auto.tap(); idle(); if auto.exists { note("LOI: bấm Tự chọn rồi nút vẫn còn") } } else { note("LOI: chạm lên ảnh mà không đổi chỗ nét (không hiện Tự chọn)") }
        press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
        if ok.waitForExistence(timeout: 300) { note("cuối: " + ok.label) } else { note("LOI: không lưu được sau khi đổi chỗ nét") }; alive("lưu")
    }


    /// Đủ 40 màu film: bấm từng màu, ảnh không đen kịt hay trắng xóa, app không tắt, mỗi màu ra ảnh khác màu trước; thanh đậm nhạt hết cỡ; lưu ba màu.
    func test57MoiFilm() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 58moifilm BO QUA: thiếu ảnh"); return }
        bai = "58moifilm"; step = 0; start(photo)
        func grab() -> [UInt8] {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage, let c = cg.cropping(to: CGRect(x: 0, y: Double(cg.height) * 0.14, width: Double(cg.width), height: Double(cg.height) * 0.56)) else { return [] }
            var px = [UInt8](repeating: 0, count: 32 * 32 * 4)
            let ctx = CGContext(data: &px, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 32, height: 32)); return px
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { guard a.count == b.count, !a.isEmpty else { return -1 }; return zip(a, b).map { abs(Double($0) - Double($1)) }.reduce(0, +) / Double(a.count) * 4 / 3 }
        func mean(_ a: [UInt8]) -> Double { a.isEmpty ? -1 : a.enumerated().filter { $0.offset % 4 != 3 }.map { Double($0.element) }.reduce(0, +) / Double(a.count * 3 / 4) }
        let names = ["Gốc", "Chuẩn", "Mềm 160", "Sớm Hà Nội", "Nắng Phố Cổ", "Vàng 200", "Ngày Thường 200", "Xanh 400", "Cả Ngày 400", "Lá Non 200", "Trời Thu", "Âm Bản", "Chân Dung", "Thiên Nhiên", "Phố Cũ", "Nâu Ấm", "Hổ Phách", "Nắng Chiều", "Nắng Tắt", "Rừng Ngọc", "Lam Chiều", "Đêm Ngọc", "Phim Trường", "Đen Mịn", "Lấy Liền", "Hè 98", "Phố Đêm", "CCD", "Ngày Xưa", "Hết Hạn Tím", "Hết Hạn Lục", "Đẩy Phim", "Tráng Chéo", "Phim Ngược", "Hà Nội 88", "Bạc Đen", "Bụi Phố 400", "Dương Bản", "Điện Ảnh 50", "Đêm 800"]
        press("Film"); sleep(1); var last = grab(), same: [String] = [], miss: [String] = [], out: [String] = []
        for n in names {
            let b = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", n, n + ",")).firstMatch
            guard b.waitForExistence(timeout: 3), reveal(b) else { miss.append(n); continue }
            b.tap(); idle(60); alive(n); let g = grab(), m = mean(g), d = diff(g, last); last = g
            out.append(String(format: "%@ %.0f/%.1f", n, m, d)); if d < 0.4, n != "Gốc" { same.append(n) }
            if m < 12 { note("LOI: màu \(n) làm ảnh đen kịt") }; if m > 245 { note("LOI: màu \(n) làm ảnh trắng xóa") }
            if ["Sớm Hà Nội", "Hà Nội 88", "Đêm 800"].contains(n) { shot(n.replacingOccurrences(of: " ", with: "")) }
        }
        note("độ sáng/khác màu trước: " + out.joined(separator: ", "))
        if !miss.isEmpty { note("LOI: không thấy màu: " + miss.joined(separator: ", ")) }; if !same.isEmpty { note("LOI: bấm mà ảnh không đổi: " + same.joined(separator: ", ")) }
        let sl = app.otherElements["Độ đậm film"].firstMatch
        if sl.exists { for (dir, k) in [(1.0, "đậm nhất"), (-1.0, "nhạt nhất")] { for _ in 0..<2 { let c = sl.coordinate(withNormalizedOffset: CGVector(dx: dir > 0 ? 0.05 : 0.78, dy: 0.5)); c.press(forDuration: 0.05, thenDragTo: c.withOffset(CGVector(dx: sl.frame.width * 0.72 * dir, dy: 0))); usleep(200_000) }; idle(); alive(k); let m = mean(grab()); note(String(format: "%@: %@, độ sáng %.0f", k, (sl.value as? String) ?? "?", m)); shot(k == "đậm nhất" ? "damnhat" : "nhatnhat") } } else { note("LOI: không thấy thanh Độ đậm film") }
        for n in ["Bạc Đen", "Hết Hạn Tím", "Nắng Phố Cổ"] {
            let b = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", n, n + ",")).firstMatch
            guard b.exists, reveal(b) else { continue }; b.tap(); idle()
            let s0 = Date(); press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 300) { note(String(format: "%@ lưu sau %.1f giây: %@", n, Date().timeIntervalSince(s0), ok.label)) } else { note("LOI: màu \(n) không lưu được") }; sleep(3)
        }
    }


    /// Bài máy ảnh (nhóm as). Đủ 10 máy ảnh: bấm từng máy, ảnh đổi, app không tắt, lưu được từng máy, ghi thời gian lưu.
    func test58MoiMay() {
        let photo = "/tmp/anh/danglong1.jpg"; if !FileManager.default.fileExists(atPath: photo) { print("TAY 59moimay BO QUA: thiếu ảnh"); return }
        bai = "59moimay"; step = 0; start(photo)
        func grab() -> [UInt8] {
            guard let cg = XCUIScreen.main.screenshot().image.cgImage, let c = cg.cropping(to: CGRect(x: 0, y: Double(cg.height) * 0.14, width: Double(cg.width), height: Double(cg.height) * 0.56)) else { return [] }
            var px = [UInt8](repeating: 0, count: 32 * 32 * 4)
            let ctx = CGContext(data: &px, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 32, height: 32)); return px
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { guard a.count == b.count, !a.isEmpty else { return -1 }; return zip(a, b).map { abs(Double($0) - Double($1)) }.reduce(0, +) / Double(a.count) * 4 / 3 }
        press("Máy ảnh"); sleep(1); var last = grab(), times: [Double] = []
        for n in ["Dùng 1 Lần", "Kỷ Niệm", "Hè 98", "Phố Đêm", "Bạc Đen", "CCD 2003", "Hà Nội 88", "Ngày Xưa", "Rạp Chiếu", "Nắng 35"] {
            let b = app.buttons[n].firstMatch
            guard b.waitForExistence(timeout: 3), reveal(b) else { note("LOI: không thấy máy \(n)"); continue }
            b.tap(); idle(); alive(n); let g = grab(), d = diff(g, last); last = g
            if !b.isSelected { note("LOI: bấm máy \(n) mà chưa được chọn") }; if d < 0.4 { note("LOI: bấm máy \(n) mà ảnh không đổi") }
            let s0 = Date(); press("Lưu"); let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Đã lưu'")).firstMatch
            if ok.waitForExistence(timeout: 300) { let t = Date().timeIntervalSince(s0); times.append(t); note(String(format: "%@: khác máy trước %.1f, lưu sau %.1f giây: %@", n, d, t, ok.label)) } else { note("LOI: máy \(n) không lưu được") }
            shot(n.replacingOccurrences(of: " ", with: "")); sleep(2)
        }
        if let mx = times.max() { note(String(format: "lưu chậm nhất %.1f giây, trung bình %.1f", mx, times.reduce(0, +) / Double(times.count))) }
    }
}

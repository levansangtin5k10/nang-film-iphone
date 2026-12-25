import XCTest
import StoreKitTest
@testable import NangFilm

/// Thử mua Pro ngay trong app (máy giả lập) bằng NangFilm.storekit: không cần tài khoản Apple, không mất tiền.
/// Chạy: xcodebuild test -scheme ThuMua ... ENABLE_TESTABILITY=YES
@MainActor final class ThuMua: XCTestCase {
    private var s: SKTestSession!
    private var out: String { ProcessInfo.processInfo.environment["NF_OUT"] ?? NSTemporaryDirectory() }

    override func setUp() async throws {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../NangFilm.storekit").standardizedFileURL
        s = try SKTestSession(contentsOf: f)
        s.disableDialogs = true; s.clearTransactions(); s.storefront = "VNM"; s.locale = Locale(identifier: "vi_VN")
        await Store.shared.refresh()
    }
    override func tearDown() async throws { s.clearTransactions() }

    private func shot(_ t: String) async {
        try? await Task.sleep(for: .seconds(2))
        // chụp ngay trong app (bài chạy trong app không được dùng XCUIScreen)
        let ws = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let w = ws.first(where: \.isKeyWindow) ?? ws.first else { return }
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in for v in ws where !v.isHidden { v.drawHierarchy(in: v.frame, afterScreenUpdates: true) } }
        try? img.pngData()?.write(to: URL(fileURLWithPath: "\(out)/mua_\(t).png"))
    }

    /// Màu Pro do Tự động chọn thì lưu miễn phí trên chính ảnh đó; tự chọn màu, máy, ống kính Pro thì phải mua.
    func testTuDongKhongGai() {
        let st = Store.shared
        var p = Params(); p.cam = "nang"; p.look = "bac"; p.bo = 0; p.bl = 0
        st.autoGift = (7, "bac")
        XCTAssertTrue(st.proParts(p, photo: 7).isEmpty, "MUA LOI: màu Pro do Tự động chọn vẫn bị tính Pro")
        XCTAssertFalse(st.proParts(p, photo: 8).isEmpty, "MUA LOI: màu Pro tự chọn trên ảnh khác không bị tính Pro")
        p.look = "dienanh50"; XCTAssertFalse(st.proParts(p, photo: 7).isEmpty, "MUA LOI: đổi sang màu Pro khác không bị tính Pro")
        p.look = "hanoi"; p.bo = 0.6; p.bl = 2; XCTAssertEqual(st.proParts(p, photo: 7).count, 1, "MUA LOI: ống kính Xoáy không bị tính Pro")
        p.bl = 0; p.cam = "dem"; XCTAssertEqual(st.proParts(p, photo: 7).count, 1, "MUA LOI: máy Phố Đêm không bị tính Pro")
        // mọi màu Tự động có thể chọn đều phải có trong danh sách màu
        for m in [Auto.Mood.night, .golden, .person, .sky, .green, .indoor, .grey, .day] {
            for r in Auto.recipes(m) + Auto.recipes(m, warm: true) { XCTAssertNotNil(Catalog.looks.first { $0.id == r.look }, "MUA LOI: Tự động dùng màu lạ \(r.look)") }
        }
        st.autoGift = nil
        print("MUA Tự động không gài: xong")
    }

    func testMua() async throws {
        let st = Store.shared
        await st.load()
        for k in ProPlan.allCases { print("MUA giá", k.rawValue, st.products[k]?.displayPrice ?? "LOI không có") }
        XCTAssertEqual(st.products.count, 3, "MUA LOI: không tải đủ 3 gói")
        XCTAssertEqual(st.trial[.year], true, "MUA LOI: gói năm không có dùng thử")
        XCTAssertFalse(st.isPro)
        st.showing = true; await shot("1_manhinh")

        await st.buy(.life)
        print("MUA trọn đời:", st.isPro, st.note ?? "")
        XCTAssertTrue(st.isPro, "MUA LOI: mua trọn đời chưa mở Pro"); await shot("2_damua")

        s.clearTransactions(); await st.refresh()
        XCTAssertFalse(st.isPro, "MUA LOI: xóa giao dịch mà vẫn còn Pro")

        await st.buy(.year)
        print("MUA năm:", st.isPro, st.owned)
        XCTAssertTrue(st.isPro, "MUA LOI: đăng ký năm chưa mở Pro")

        // gói năm hết hạn (đẩy nhanh thời gian) thì mất Pro
        try s.expireSubscription(productIdentifier: ProPlan.year.rawValue); try? await Task.sleep(for: .seconds(2)); await st.refresh()
        print("MUA năm hết hạn:", st.isPro)
        XCTAssertFalse(st.isPro, "MUA LOI: gói hết hạn mà vẫn còn Pro")

        // hoàn tiền thì mất Pro
        await st.buy(.month); XCTAssertTrue(st.isPro, "MUA LOI: gói tháng chưa mở Pro")
        if let t = s.allTransactions().last(where: { $0.productIdentifier == ProPlan.month.rawValue }) {
            try s.refundTransaction(identifier: t.identifier); try? await Task.sleep(for: .seconds(2)); await st.refresh()
            print("MUA hoàn tiền:", st.isPro); XCTAssertFalse(st.isPro, "MUA LOI: hoàn tiền mà vẫn còn Pro")
        }
        st.showing = false
    }
}

import XCTest
import StoreKitTest

/// Thử mua Pro trong máy giả lập bằng NangFilm.storekit: không cần tài khoản Apple, không mất tiền.
/// NF_STOREKIT = đường dẫn tới NangFilm.storekit trên máy Mac (đặt bằng TEST_RUNNER_NF_STOREKIT).
final class Mua: XCTestCase {
    private var out = "/tmp/tay", step = 0
    private func shot(_ t: String) {
        step += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/mua_\(step)\(t).png"))
    }

    func testMuaPro() throws {
        let env = ProcessInfo.processInfo.environment
        out = env["NF_OUT"] ?? out
        let s = try SKTestSession(contentsOf: URL(fileURLWithPath: env["NF_STOREKIT"] ?? "NangFilm.storekit"))
        s.disableDialogs = true; s.clearTransactions(); s.storefront = "VNM"

        let app = XCUIApplication(bundleIdentifier: "com.nangfilm.swift")
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(vi)", "-AppleLocale", "vi_VN"]; app.launchEnvironment = ["NF_PRO": "1"]
        app.launch()
        let buy = app.buttons["pro.mua"]
        guard buy.waitForExistence(timeout: 150) else { shot("khongthaygia"); XCTFail("TAY mua LOI: không tải được giá"); return }
        shot("manhinhmua")
        print("TAY mua nút:", buy.label)

        // mua một lần
        app.buttons["pro.goi.nangfilm.pro.lifetime"].tap(); shot("chontrondoi"); buy.tap()
        let done = app.descendants(matching: .any)["pro.daco"]
        XCTAssertTrue(done.waitForExistence(timeout: 30), "TAY mua LOI: mua xong mà chưa mở Pro"); shot("damua")

        // xóa giao dịch, mở lại app: phải hết Pro; rồi thử gói năm có dùng thử
        s.clearTransactions(); app.terminate(); app.launch()
        XCTAssertTrue(buy.waitForExistence(timeout: 150), "TAY mua LOI: xóa giao dịch mà vẫn còn Pro")
        app.buttons["pro.goi.nangfilm.pro.yearly"].tap(); print("TAY mua nút năm:", buy.label); buy.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 30), "TAY mua LOI: đăng ký năm chưa mở Pro"); shot("dangkynam")

        // khôi phục: cài lại (mở lại) app vẫn còn Pro
        app.terminate(); app.launch()
        XCTAssertTrue(done.waitForExistence(timeout: 150), "TAY mua LOI: mở lại app mất Pro")
        app.buttons["pro.khoiphuc"].tap(); sleep(3); shot("khoiphuc")
        s.clearTransactions()
    }
}

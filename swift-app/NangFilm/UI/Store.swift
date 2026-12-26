import StoreKit
import SwiftUI

/// Các gói Nắng Film Pro. Mã sản phẩm phải khớp đúng với App Store Connect và với NangFilm.storekit.
/// Đổi giá: sửa trong App Store Connect (và NangFilm.storekit để thử), không cần sửa code.
enum ProPlan: String, CaseIterable, Identifiable {
    case year = "nangfilm.pro.yearly"       // tự gia hạn mỗi năm, có dùng thử miễn phí
    case month = "nangfilm.pro.monthly"     // tự gia hạn mỗi tháng
    case life = "nangfilm.pro.lifetime"     // mua một lần, dùng mãi
    var id: String { rawValue }
    var name: String {
        switch self { case .year: tr("Theo năm"); case .month: tr("Theo tháng"); case .life: tr("Mua một lần") }
    }
}

/// Mua trong app bằng StoreKit 2: tải giá, mua, khôi phục, theo dõi gia hạn và hoàn tiền.
/// Không có máy chủ riêng: Apple ký từng giao dịch và StoreKit tự kiểm chữ ký ngay trên máy.
@MainActor @Observable final class Store {
    static let shared = Store()

    /// Khóa các tính năng Pro khi chưa mua. Đang TẮT vì Sang còn thử app: mọi tính năng đều mở,
    /// màn hình mua vẫn xem và thử mua được. Bật lên (true) trước khi gửi Apple duyệt.
    #if DEBUG
    static let lock = ProcessInfo.processInfo.environment["NF_LOCK"] != nil      // cho bài thử xem lúc khóa đã bật
    #else
    static let lock = false
    #endif

    /// Link bắt buộc trên màn hình mua (Apple 3.1.2). Điều khoản dùng EULA chuẩn của Apple.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://nangfilm.app/privacy")!      // TODO: đổi sang trang chính sách thật trước khi nộp

    private(set) var products: [ProPlan: Product] = [:]
    private(set) var owned: Set<String> = []          // mã các gói đang có hiệu lực
    private(set) var trial: [ProPlan: Bool] = [:]     // còn được dùng thử miễn phí không
    private(set) var loading = false
    private(set) var failed = false
    private(set) var busy = false
    var note: String?                                 // báo kết quả mua / khôi phục trên màn hình mua
    var showing = false                               // màn hình mua đang mở

    /// Đã mua Pro (gói còn hạn hoặc mua một lần).
    var isPro: Bool { !owned.isEmpty }
    /// Được dùng tính năng Pro: đã mua, hoặc đang tắt khóa.
    var unlocked: Bool { isPro || !Self.lock }

    private var listener: Task<Void, Never>?

    private init() {
        // Giao dịch đến ngoài lúc bấm mua: gia hạn, mua từ máy khác, hoàn tiền, "Hỏi mua" của Chia sẻ trong gia đình.
        listener = Task { [weak self] in
            for await r in StoreKit.Transaction.updates { await self?.handle(r) }
        }
        Task { await refresh(); await load() }
    }

    /// Mở màn hình mua nếu tính năng cần Pro. Trả về true nếu được dùng ngay.
    @discardableResult func need() -> Bool {
        if unlocked { return true }
        showing = true; return false
    }
    /// Ống kính xóa phông thuộc Pro (id trong Lens.all). Miễn phí: 0 Tròn mềm, 3 Điện ảnh.
    static let proLenses: Set<Int> = [1, 2, 4, 5, 6, 7, 8, 9, 10, 11]
    /// Màu film do nút Tự động chọn cho ảnh nào (Editor.loadID). Tự động là miễn phí, nên màu Pro nó chọn
    /// vẫn được lưu miễn phí trên chính ảnh đó; người dùng tự chọn màu Pro khác thì mới hỏi mua.
    var autoGift: (photo: Int, look: String)?
    /// Những phần Pro mà ảnh đang dùng: máy, màu film, ống kính. Rỗng = ảnh miễn phí.
    func proParts(_ p: Params, photo: Int = -1) -> [String] {
        var r: [String] = []
        if let c = Catalog.cam(p.cam), c.p != 0 { r.append(c.title) }
        let gift = autoGift.map { $0.photo == photo && $0.look == p.look } ?? false
        if !gift, let l = Catalog.looks.first(where: { $0.id == p.look }), l.p != 0 { r.append(l.title) }
        if p.bo > 0.005, Self.proLenses.contains(p.bl) { r.append(tr(Lens.at(p.bl).name)) }
        return r
    }
    /// Chặn lưu khi ảnh dùng phần Pro mà chưa mua: thử thoải mái, chỉ hỏi mua lúc lưu.
    func allowsSave(_ p: Params, photo: Int) -> Bool {
        if unlocked || proParts(p, photo: photo).isEmpty { return true }
        showing = true; return false
    }
    /// Máy ảnh và màu film có đánh dấu Pro trong cams.json / looks.json.
    func allows(camera c: Camera) -> Bool { c.p == 0 || unlocked }
    func allows(look l: Look) -> Bool { l.p == 0 || unlocked }

    func load() async {
        if loading || products.count == ProPlan.allCases.count { return }
        loading = true; failed = false
        defer { loading = false }
        do {
            for p in try await Product.products(for: ProPlan.allCases.map(\.rawValue)) {
                guard let k = ProPlan(rawValue: p.id) else { continue }
                products[k] = p
                if let s = p.subscription, s.introductoryOffer?.paymentMode == .freeTrial { trial[k] = await s.isEligibleForIntroOffer }
            }
            failed = products.isEmpty
        } catch { failed = true; print("NF_STORE tải giá lỗi", error) }
    }

    /// Đọc lại các quyền đang có từ StoreKit (chạy được cả khi không có mạng).
    func refresh() async {
        var s = Set<String>()
        for await r in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let t) = r, t.revocationDate == nil, ProPlan(rawValue: t.productID) != nil else { continue }
            if let e = t.expirationDate, e < .now { continue }
            s.insert(t.productID)
        }
        owned = s
    }

    private func handle(_ r: VerificationResult<StoreKit.Transaction>) async {
        if case .verified(let t) = r { await t.finish() }
        await refresh()
    }

    func buy(_ k: ProPlan) async {
        guard let p = products[k], !busy else { return }
        busy = true; note = nil
        defer { busy = false }
        do {
            switch try await p.purchase() {
            case .success(let v):
                guard case .verified(let t) = v else { note = tr("Apple chưa xác nhận được giao dịch này."); return }
                await t.finish(); await refresh()
                if isPro { note = tr("Cảm ơn bạn! Đã mở Nắng Film Pro."); Haptic.done(); print("NF_STORE mua xong", k.rawValue) }
            case .pending: note = tr("Giao dịch đang chờ duyệt. Pro sẽ tự mở khi được duyệt.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch { note = tr("Chưa mua được: %@", error.localizedDescription); print("NF_STORE mua lỗi", error) }
    }

    /// Nút Khôi phục giao dịch (bắt buộc với Apple). Có thể hỏi mật khẩu Apple ID.
    func restore() async {
        guard !busy else { return }
        busy = true; note = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch {
            if let e = error as? StoreKitError, case .userCancelled = e { return }
            note = tr("Chưa khôi phục được: %@", error.localizedDescription); return
        }
        await refresh()
        note = isPro ? tr("Đã khôi phục Nắng Film Pro.") : tr("Không tìm thấy giao dịch Pro nào của Apple ID này.")
        print("NF_STORE khôi phục", isPro)
    }
}

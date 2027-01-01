import StoreKit
import SwiftUI

/// Màn hình mua Nắng Film Pro. Giá, tiền tệ và thời gian dùng thử lấy thẳng từ App Store theo từng nước,
/// nên đổi giá không phải sửa code. Có đủ những thứ Apple đòi: giá, kỳ gia hạn, dòng tự gia hạn,
/// Điều khoản, Quyền riêng tư, Khôi phục giao dịch.
struct ProSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = Store.shared
    @State private var plan: ProPlan = .year
    @State private var manage = false
    @State private var redeem = false

    /// Những gì Pro mở thêm. Sửa ở đây khi Sang chốt danh sách.
    private var perks: [(String, String)] {
        let cams = Catalog.cams.filter { $0.p != 0 }.count, looks = Catalog.looks.filter { $0.p != 0 }.count
        return [
            ("camera.aperture", tr("Thêm %ld máy ảnh và %ld màu film Pro", cams, looks)),
            ("camera.filters", tr("Xóa phông theo các ống kính film nổi tiếng")),
            ("moon.stars", tr("Phơi sáng đêm và video thành ảnh phơi sáng")),
            ("sparkles", tr("Màu film mới được thêm thường xuyên")),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    if store.isPro { owned } else { offer }
                    footer
                }.padding(.horizontal, 20).padding(.bottom, 24)
            }
            .background(Theme.bg)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Để sau") { dismiss() }.accessibilityIdentifier("pro.dong") } }
            .task { await store.load() }
            .manageSubscriptionsSheet(isPresented: $manage)
            .offerCodeRedemption(isPresented: $redeem) { _ in Task { await store.refresh() } }
        }.tint(Theme.sun).preferredColorScheme(.dark).presentationBackground(Theme.bg)
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "sun.max.fill").font(.system(size: 44)).foregroundStyle(Theme.sun).padding(.top, 12)
            Text("Nắng Film Pro").font(.title.bold()).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(perks, id: \.1) { p in
                    Label { Text(p.1).foregroundStyle(Theme.ink) } icon: { Image(systemName: p.0).foregroundStyle(Theme.sun) }
                }
            }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
    }

    private var owned: some View {
        VStack(spacing: 12) {
            Label("Bạn đang dùng Nắng Film Pro", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(Theme.sun)
                .accessibilityIdentifier("pro.daco")
            if store.owned.contains(where: { $0 != ProPlan.life.rawValue }) {
                Button("Quản lý gói đăng ký") { manage = true }
            }
            if let n = store.note { Text(n).font(.footnote).foregroundStyle(Theme.ink.opacity(0.8)).multilineTextAlignment(.center) }
        }.padding(.vertical, 8)
    }

    @ViewBuilder private var offer: some View {
        if store.products.isEmpty {
            VStack(spacing: 10) {
                if store.loading { ProgressView() } else {
                    Text("Chưa kết nối được App Store. Kiểm tra mạng rồi thử lại.").font(.footnote).foregroundStyle(Theme.ink.opacity(0.8)).multilineTextAlignment(.center)
                    Button("Thử lại") { Task { await store.load() } }
                }
            }.frame(minHeight: 160)
        } else {
            VStack(spacing: 10) {
                ForEach(ProPlan.allCases.filter { store.products[$0] != nil }) { k in row(k) }
            }
            Button { Task { await store.buy(plan) } } label: {
                Group { if store.busy { ProgressView().tint(Theme.bg) } else { Text(buyText).font(.headline) } }
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.plain).background(Theme.sun, in: RoundedRectangle(cornerRadius: 26)).foregroundStyle(Theme.bg)
            .disabled(store.busy).accessibilityIdentifier("pro.mua")
            if let n = store.note { Text(n).font(.footnote).foregroundStyle(Theme.ink).multilineTextAlignment(.center).accessibilityIdentifier("pro.baotin") }
            Text(fine).font(.caption2).foregroundStyle(Theme.ink.opacity(0.6)).multilineTextAlignment(.center)
        }
    }

    private func row(_ k: ProPlan) -> some View {
        let p = store.products[k]!, on = plan == k
        return Button { plan = k; Haptic.tick() } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.sun : Theme.ink.opacity(0.5))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(k.name).font(.headline)
                        if k == .year, let s = save { Text(s).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.sun, in: Capsule()).foregroundStyle(Theme.bg) }
                    }
                    Text(detail(k, p)).font(.caption).opacity(0.75)
                }
                Spacer()
                Text(p.displayPrice).font(.headline).monospacedDigit()
            }
            .foregroundStyle(Theme.ink).padding(14).frame(maxWidth: .infinity)
            .background(Theme.up.opacity(on ? 0.9 : 0.45), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Theme.sun : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain).accessibilityIdentifier("pro.goi.\(k.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private var footer: some View {
        // chữ nhỏ nhưng vùng chạm đủ 44 điểm (Apple khuyên), người duyệt hay bấm thử "Khôi phục giao dịch"
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { Task { await store.restore() } } label: { Text("Khôi phục giao dịch").tappable }.accessibilityIdentifier("pro.khoiphuc")
                Button { redeem = true } label: { Text("Nhập mã tặng").tappable }.accessibilityIdentifier("pro.nhapma")
            }.font(.footnote).disabled(store.busy)
            HStack(spacing: 10) {
                Link(destination: Store.terms) { Text("Điều khoản").tappable }
                Link(destination: Store.privacy) { Text("Quyền riêng tư").tappable }
            }.font(.caption)
            if !Store.lock { Text("Bản thử: mọi tính năng đang mở, chưa cần mua.").font(.caption2).foregroundStyle(Theme.ink.opacity(0.5)) }
        }.padding(.top, 4)
    }

    // MARK: chữ theo gói

    private func trialDays(_ k: ProPlan) -> String? {
        guard store.trial[k] == true, let o = store.products[k]?.subscription?.introductoryOffer, o.paymentMode == .freeTrial else { return nil }
        return period(o.period)
    }
    private func period(_ p: Product.SubscriptionPeriod) -> String {
        switch p.unit {
        case .day: tr("%ld ngày", p.value)
        case .week: tr("%ld ngày", p.value * 7)
        case .month: tr("%ld tháng", p.value)
        case .year: tr("%ld năm", p.value)
        @unknown default: tr("%ld ngày", p.value)
        }
    }
    private func detail(_ k: ProPlan, _ p: Product) -> String {
        switch k {
        case .year:
            let m = (p.price / 12).formatted(p.priceFormatStyle)
            return trialDays(k).map { tr("Dùng thử %@, sau đó %@/tháng, trả theo năm", $0, m) } ?? tr("Chỉ %@/tháng, trả theo năm", m)
        case .month: return trialDays(k).map { tr("Dùng thử %@, hủy lúc nào cũng được", $0) } ?? tr("Hủy lúc nào cũng được")
        case .life: return tr("Trả một lần, dùng mãi, không gia hạn")
        }
    }
    /// Phần trăm rẻ hơn của gói năm so với trả theo tháng cả năm.
    private var save: String? {
        guard let y = store.products[.year]?.price, let m = store.products[.month]?.price, m > 0 else { return nil }
        let pct = Int((NSDecimalNumber(decimal: 1 - y / (m * 12)).doubleValue * 100).rounded())
        return pct >= 10 ? tr("Rẻ hơn %ld%%", pct) : nil
    }
    private var buyText: String {
        if let d = trialDays(plan) { return tr("Dùng thử miễn phí %@", d) }
        return plan == .life ? tr("Mua một lần") : tr("Đăng ký")
    }
    /// Dòng điều khoản tự gia hạn Apple bắt buộc ngay cạnh nút mua.
    private var fine: String {
        guard let p = store.products[plan] else { return "" }
        if plan == .life { return tr("Thanh toán %@ một lần qua Apple ID. Không tự gia hạn.", p.displayPrice) }
        let per = plan == .year ? tr("năm") : tr("tháng")
        let cancel = tr("Hủy trong Cài đặt > Apple ID > Đăng ký, chậm nhất 24 giờ trước kỳ gia hạn.")
        if let d = trialDays(plan) { return tr("Sau %@ dùng thử, tự gia hạn %@/%@ qua Apple ID cho tới khi hủy.", d, p.displayPrice, per) + " " + cancel }
        return tr("Tự gia hạn %@/%@ qua Apple ID cho tới khi hủy.", p.displayPrice, per) + " " + cancel
    }
}

private extension Text {
    /// Giữ cỡ chữ, nới vùng chạm ra ít nhất 44 điểm mỗi chiều.
    var tappable: some View { padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}

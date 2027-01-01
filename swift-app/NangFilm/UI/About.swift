import SwiftUI

/// Tốc độ thật trên máy đang dùng, đo trong lúc làm việc bình thường và chỉ nằm trên máy. Xem ở trang Cài đặt.
@MainActor enum Pace {
    // giây, lần gần nhất. Nhớ qua các lần mở app, để lúc nào vào xem cũng có số.
    static var open: Double? { get { last("mo") } set { keep("mo", newValue) } }
    static var auto: Double? { get { last("tudong") } set { keep("tudong", newValue) } }
    static var save: Double? { get { last("luu") } set { keep("luu", newValue) } }
    private static func last(_ k: String) -> Double? { UserDefaults.standard.object(forKey: "nhip-" + k) as? Double }
    private static func keep(_ k: String, _ v: Double?) { UserDefaults.standard.set(v, forKey: "nhip-" + k) }
    private static var gaps: [Double] = []                       // quãng cách giữa hai khung hình khi tay đang kéo
    static func frame(_ gap: Double) { gaps.append(gap); if gaps.count > 1200 { gaps.removeFirst(600) } }
    /// Số khung hình mỗi giây: bình thường, và ở 5% lúc chậm nhất.
    static var drag: (usual: Int, slow: Int)? {
        if gaps.count < 30 { return nil }
        let s = gaps.sorted(); return (Int((1 / s[s.count / 2]).rounded()), Int((1 / s[s.count * 95 / 100]).rounded()))
    }
}

/// Trang Cài đặt: kiểu file lưu, ngôn ngữ, quyền riêng tư, tốc độ, giấy phép.
struct AboutSheet: View {
    @Environment(Editor.self) private var m
    @Environment(\.dismiss) private var dismiss
    let guide: () -> Void
    @State private var pro = false
    @State private var copied = false
    @AppStorage("motkhung") private var plain = true      // như trong menu Máy phim, xem Shooter.plain
    private var version: String {
        let i = Bundle.main.infoDictionary ?? [:]; return "\(i["CFBundleShortVersionString"] as? String ?? "") (\(i["CFBundleVersion"] as? String ?? ""))"
    }
    var body: some View {
        NavigationStack {
            List { Group {
                // đầu trang cho dễ tìm: bấm vào là chép số bản, gửi kèm khi báo lỗi
                Section {
                    Button { UIPasteboard.general.string = "\(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "") \(version)"; Haptic.tap(); copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false } } label: {
                        LabeledContent("Phiên bản") { Text(copied ? tr("Đã chép") : version).monospacedDigit().foregroundStyle(copied ? Theme.sun : Theme.ink.opacity(0.7)) }.foregroundStyle(Theme.ink)
                    }.accessibilityHint("Chạm để chép số bản")
                }
                Section {
                    Picker("Định dạng khi lưu", selection: Bindable(m).format) { ForEach(Photo.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Button { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } label: { row("Ngôn ngữ và quyền truy cập", "arrow.up.forward") }
                    Button { dismiss(); guide() } label: { row("Xem lại hướng dẫn thao tác", "hand.draw") }
                } footer: { Text("HEIC nhẹ hơn mà vẫn giữ dải màu rộng. JPEG mở được ở mọi nơi.") }
                Section {
                    Toggle("Sáng tối tự nhiên", isOn: $plain).tint(Theme.sun)
                } header: { Text("Máy ảnh") } footer: { Text("Cả khung hình dùng chung một mức sáng tối, nên trời và bóng tối gần với phim hơn. Tắt thì để iPhone tự cân từng vùng.") }
                Section {
                    Button { pro = true } label: { row(Store.shared.isPro ? "Nắng Film Pro: đang dùng" : "Nắng Film Pro", "sun.max") }
                    Button { pro = true } label: { row("Nhập mã tặng", "gift") }
                }
                Section("Quyền riêng tư") {
                    Text("Mọi việc chỉnh ảnh đều làm ngay trên iPhone của bạn. Nắng Film không gửi ảnh đi đâu, không cần tài khoản, không quảng cáo và không theo dõi bạn.")
                }
                Section("Tốc độ trên máy này") {
                    speed("Mở ảnh", Pace.open); speed("Tự động", Pace.auto); speed("Lưu", Pace.save)
                    LabeledContent("Khi kéo trên ảnh") { Text(Pace.drag.map { tr("%ld hình/giây, chậm nhất %ld", $0.usual, $0.slow) } ?? tr("Chưa đo")) }
                }
                Section("Giấy phép") {
                    Text("Đo xa gần dùng mô hình Depth Anything V2 Small (Lihe Yang và cộng sự, 2024), bản Core ML của Apple, giấy phép Apache 2.0.").font(.footnote)
                    Link("Apache License 2.0", destination: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!).font(.footnote)
                }
            }.listRowBackground(Theme.up.opacity(0.4)) }
            .scrollContentBackground(.hidden).background(Theme.bg)
            .navigationTitle("Cài đặt").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .sheet(isPresented: $pro) { ProSheet() }
        }.tint(Theme.sun).preferredColorScheme(.dark).presentationBackground(Theme.bg)
    }
    private func row(_ t: String, _ icon: String) -> some View { HStack { Text(tr(t)).foregroundStyle(Theme.ink); Spacer(); Image(systemName: icon) } }
    private func speed(_ t: String, _ v: Double?) -> some View { LabeledContent(tr(t)) { Text(v.map { tr("%.1f giây", $0) } ?? tr("Chưa đo")) } }
}

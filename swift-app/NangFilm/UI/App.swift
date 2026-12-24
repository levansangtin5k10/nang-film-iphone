import SwiftUI

@main
struct NangFilmApp: App {
    @State private var model = Editor()
    init() { Task.detached(priority: .userInitiated) { _ = GPU.shared } }     // chuẩn bị GPU ngay từ đầu, không giữ màn hình lại
    var body: some SwiftUI.Scene {
        WindowGroup { EditorView().environment(model).preferredColorScheme(.dark).statusBarHidden(false) }
    }
}

enum Theme {
    static let bg = Color(red: 0.063, green: 0.049, blue: 0.043)
    static let up = Color(red: 0.231, green: 0.180, blue: 0.161)
    static let ink = Color(red: 0.980, green: 0.941, blue: 0.890)
    static let sun = Color(red: 1.0, green: 0.541, blue: 0.310)
}

@MainActor enum Haptic {
    private static let sel = UISelectionFeedbackGenerator(), hit = UIImpactFeedbackGenerator(style: .light), hard = UIImpactFeedbackGenerator(style: .medium)
    static func tick() { sel.selectionChanged(); sel.prepare() }
    static func tap() { hit.impactOccurred(); hit.prepare() }
    static func done() { hard.impactOccurred() }
}

import SwiftUI

@main
struct PluginManagerApp: App {
    @StateObject private var model = LibraryModel()
    var body: some Scene {
        Window("MyPluginManager", id: "library") {
            LibraryView(model: model)
                .frame(minWidth: 970, minHeight: 540)
        }
        .defaultSize(width: 1210, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("再スキャン") { Task { await model.scan() } }
                    .keyboardShortcut("r").disabled(model.scanning)
                Button("公式版を今すぐ確認") { Task { await model.check(force: true) } }
                    .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(model.checking)
            }
        }
    }
}

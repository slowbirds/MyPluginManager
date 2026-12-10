import SwiftUI

@main
enum MyPluginManagerMain {
    @MainActor static func main() throws {
        if CommandLine.arguments.dropFirst().elementsEqual(["--list-unregistered"]) {
            let entries = Inventory.scan().filter { $0.entry == nil }.flatMap { product in
                product.bundles.map { bundle in
                    ["name": product.name, "vendor": product.vendor, "format": bundle.format.rawValue,
                     "bundleID": bundle.bundleID, "version": bundle.version ?? "", "path": bundle.url.path]
                }
            }.sorted { $0["path", default: ""] < $1["path", default: ""] }
            let json = try JSONSerialization.data(withJSONObject: entries, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            print(String(decoding: json, as: UTF8.self))
            return
        }
        PluginManagerApp.main()
    }
}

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

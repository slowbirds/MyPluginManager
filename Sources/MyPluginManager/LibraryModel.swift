import AppKit
import SwiftUI

enum SectionID: String, CaseIterable {
    case updates = "更新あり", all = "すべての製品", review = "要確認", managers = "管理アプリ"
    var icon: String {
        switch self {
        case .updates: "arrow.up.circle"
        case .all: "square.stack.3d.up"
        case .review: "questionmark.circle"
        case .managers: "macwindow"
        }
    }
}

enum VersionState: Equatable {
    case update, same, review
    var label: String {
        switch self { case .update: "更新あり"; case .same: "一致"; case .review: "要確認" }
    }
}

struct Comparison {
    var state: VersionState
    var latest: String?
    var note: String
    var matchedDistribution = false

    static func distribution(matchesExecutable: Bool, verifiedArchive: Bool) -> Comparison {
        guard verifiedArchive else {
            return Comparison(state: .review, latest: nil, note: "照合用データが現在の公式配布物に対応することを確認できません。")
        }
        return matchesExecutable
            ? Comparison(state: .same, latest: nil, note: "この形式の実行ファイルが公式配布物と一致しています。", matchedDistribution: true)
            : Comparison(state: .review, latest: nil, note: "実行ファイルが公式配布物と異なり、版の前後を判定できません。")
    }

    static func compare(local: String?, latest: String?, arturiaAU: Bool = false) -> Comparison {
        guard let local, let latest, var a = digits(local), var b = digits(latest) else {
            return Comparison(state: .review, latest: latest, note: local == nil ? "手元の版を取得できません。" : "比較できる公式版がありません。")
        }
        if arturiaAU, a.count == 3, b.count == 4 { b.removeLast() }
        let count = max(a.count, b.count)
        a += repeatElement(0, count: count - a.count)
        b += repeatElement(0, count: count - b.count)
        if a == b { return .init(state: .same, latest: latest, note: arturiaAU ? "AUに記録された版数で比較" : "") }
        return a.lexicographicallyPrecedes(b)
            ? .init(state: .update, latest: latest, note: "")
            : .init(state: .review, latest: latest, note: "手元の版が公式掲載版を上回っています。")
    }

    private static func digits(_ s: String) -> [Int]? {
        let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.range(of: #"^[vV]?[0-9]+(?:\.[0-9]+)*$"#, options: .regularExpression) != nil else { return nil }
        let fields = text.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".")
        let numbers = fields.compactMap { Int($0) }
        return numbers.count == fields.count ? numbers : nil
    }
}

struct LibraryRow: Identifiable {
    var product: Product
    var states: [String: Comparison]
    var release: ReleaseInfo?
    var id: String { product.id }
    var updateFormats: [PluginFormat] {
        PluginFormat.allCases.filter { f in product.bundles.contains { $0.format == f && states[$0.id]?.state == .update } }
    }
    var hasReview: Bool { states.values.contains { $0.state == .review } }
    func appears(in section: SectionID, format: PluginFormat?) -> Bool {
        if section == .managers { return product.isManager }
        guard !product.isManager else { return false }
        return product.bundles.contains { b in
            guard format == nil || format == b.format else { return false }
            switch section {
            case .updates: return states[b.id]?.state == .update
            case .review: return states[b.id]?.state == .review
            default: return true
            }
        }
    }
}

@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var rows: [LibraryRow] = []
    @Published private(set) var scanning = false
    @Published private(set) var checking = false
    @Published private(set) var scanned: Date?
    @Published var message: String?
    private var products: [Product] = []
    private var releases: [String: ReleaseInfo] = [:]
    private var verifiedAirwindowsArchives: [PluginFormat: Bool] = [:]
    private var started = false
    private var rescanRequested = false
    private var managerApps: [String: URL] = [:]

    func start() async {
        guard !started else { return }
        started = true
        releases = Catalog.cached()
        await scan()
        await check(force: false)
    }

    func scan() async {
        guard !scanning else { rescanRequested = true; return }
        scanning = true
        repeat {
            rescanRequested = false
            products = await Task.detached(priority: .userInitiated) { Inventory.scan() }.value
            managerApps = [:]
            for p in products where p.isManager {
                if let name = p.entry?.managerName, let app = p.bundles.first?.url {
                    managerApps[name] = app
                }
            }
            rebuild()
            scanned = Date()
        } while rescanRequested
        scanning = false
    }

    func check(force: Bool) async {
        guard !checking, !products.isEmpty else { return }
        checking = true
        let checkArchives = products.contains { $0.bundles.contains { $0.airwindowsReference != nil } }
        async let archives: [PluginFormat: Bool] = checkArchives ? AirwindowsReference.refresh(force: force) : [:]
        releases = await Catalog.refresh(ids: Set(products.compactMap { $0.entry?.id }), force: force) { part in
            await MainActor.run {
                self.releases.merge(part) { _, current in current }
                self.rebuild()
            }
        }
        verifiedAirwindowsArchives = await archives
        rebuild()
        checking = false
    }

    private func rebuild() {
        rows = products.map { p in
            let r = p.entry.flatMap { releases[$0.id] }
            var states: [String: Comparison] = [:]
            for b in p.bundles {
                if let reference = b.airwindowsReference {
                    if reference.state == .notChecked {
                        states[b.id] = Comparison(state: .review, latest: nil, note: reference.note)
                    } else {
                        states[b.id] = Comparison.distribution(matchesExecutable: reference.state == .same,
                                                               verifiedArchive: verifiedAirwindowsArchives[b.format] == true)
                    }
                    continue
                }
                guard let entry = p.entry else {
                    states[b.id] = .init(state: .review, latest: nil, note: "カタログ未登録の製品です。")
                    continue
                }
                if !entry.supportsReleaseComparison(format: b.format.rawValue) {
                    states[b.id] = .init(state: .review, latest: nil,
                                         note: "\(b.format.rawValue)の版番号とメーカーの公式版との対応が未確認です。")
                    continue
                }
                let latest = r.flatMap { Catalog.version(for: entry, format: b.format.rawValue, release: $0) }
                states[b.id] = Comparison.compare(local: b.version, latest: latest,
                    arturiaAU: p.vendor.caseInsensitiveCompare("Arturia") == .orderedSame && b.format == .au)
            }
            return LibraryRow(product: p, states: states, release: r)
        }.sorted { $0.product.name.localizedStandardCompare($1.product.name) == .orderedAscending }
    }

    func destination(_ p: Product) -> (label: String, url: URL)? {
        p.entry.flatMap { Self.destination(for: $0, managerApps: managerApps) }
    }

    static func destination(for entry: CatalogEntry, managerApps: [String: URL]) -> (label: String, url: URL)? {
        if let manager = entry.managerName, let url = managerApps[manager] {
            return (manager + "を開く", url)
        }
        if let url = entry.actionURL, url.scheme == "https" { return ("公式ページを開く", url) }
        return nil
    }

    func open(_ p: Product) {
        guard let dest = destination(p) else { return }
        if dest.url.isFileURL {
            NSWorkspace.shared.openApplication(at: dest.url, configuration: .init()) { _, error in
                if let error {
                    Task { @MainActor in
                        if let url = p.entry?.actionURL, url.scheme == "https", NSWorkspace.shared.open(url) { return }
                        self.message = error.localizedDescription
                    }
                }
            }
        } else if !NSWorkspace.shared.open(dest.url) { message = "公式ページを開けませんでした。" }
    }
}

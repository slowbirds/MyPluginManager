import SwiftUI

struct RemovalPreview: Identifiable {
    struct Group: Identifiable {
        let product: Product
        let files: [InstalledBundle]
        let remaining: [InstalledBundle]
        var id: String { product.id }
    }
    let id = UUID()
    let groups: [Group]
    let targets: [TrashTarget]

    init(rows: [LibraryRow], selected: Set<String>) {
        var groups = [Group]()
        var targets = [TrashTarget]()
        for row in rows where !row.product.isManager {
            let files = row.product.bundles.filter { selected.contains($0.id) }
            guard !files.isEmpty else { continue }
            groups.append(Group(product: row.product, files: files, remaining: row.product.bundles.filter { !selected.contains($0.id) }))
            targets += files.map { TrashTarget(url: $0.url, format: $0.format, identity: $0.identity, block: $0.removalBlock) }
        }
        self.groups = groups
        self.targets = targets
    }
}

struct RemovalSheet: View {
    let plan: RemovalPreview
    let didFinish: ([TrashResult]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var results: [TrashResult]?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(results == nil ? "ゴミ箱に移す項目を確認" : "削除の結果").font(.title2.bold())
            if let results {
                let moved = results.filter { $0.status == .moved }.count
                Text("\(moved) 件を移動 · その他 \(results.count - moved) 件")
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(results) { r in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.status.rawValue + "  " + r.target.url.lastPathComponent).bold()
                                Text(r.target.url.path).textSelection(.enabled)
                                if r.status != .moved { Text(r.detail).foregroundStyle(.secondary) }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("戻す場合はFinderのゴミ箱で「戻す」を選ぶか、表示された元の場所に戻してください。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack { Spacer(); Button("閉じる") { dismiss() }.keyboardShortcut(.defaultAction) }
            } else {
                let counts = PluginFormat.allCases.compactMap { format -> String? in
                    let n = plan.targets.filter { $0.format == format }.count
                    return n > 0 ? "\(format.rawValue) \(n)件" : nil
                }
                Text("\(plan.groups.count) 製品 · " + counts.joined(separator: " / "))
                if plan.targets.contains(where: { $0.format == .aax }) {
                    Text("選択した .aaxplugin ファイルに含まれるすべてのAAXがPro Toolsから外れます。")
                        .font(.callout)
                }
                Label("この形式を使うDAWプロジェクトは、次に開いたときプラグインを読み込めない場合があります。", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        ForEach(plan.groups) { group in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(group.product.name).font(.headline)
                                ForEach(group.files) { file in
                                    Text(file.format.rawValue + "  " + file.url.path).textSelection(.enabled)
                                    if file.members.count > 1 {
                                        Text("一緒に外れるプラグイン  " + file.members.joined(separator: "、")).foregroundStyle(.orange)
                                    }
                                }
                                let remaining = PluginFormat.allCases.filter { f in group.remaining.contains { $0.format == f } }
                                Text("残る形式  " + (remaining.isEmpty ? "なし" : remaining.map(\.rawValue).joined(separator: "・")))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                HStack {
                    Text("プリセット・音源・ライセンスは保持します。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("キャンセル") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("ゴミ箱に移す", role: .destructive) {
                        guard !busy else { return }
                        busy = true
                        Task { @MainActor in
                            let outcome = Removal.execute(plan.targets, roots: Inventory.roots)
                            results = outcome
                            busy = false
                            didFinish(outcome)
                        }
                    }.disabled(busy || plan.targets.isEmpty)
                }
            }
        }.padding(24).frame(width: 700, height: 480).interactiveDismissDisabled(busy)
    }
}

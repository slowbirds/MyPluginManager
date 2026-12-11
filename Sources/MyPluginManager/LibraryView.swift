import Combine
import SwiftUI

private let pluginFormats = PluginFormat.allCases.filter { $0 != .app }

struct LibraryView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.scenePhase) private var phase
    @State private var section: SectionID? = .updates
    @State private var format: PluginFormat?
    @State private var search = ""
    @State private var expanded = Set<String>()
    @State private var selected = Set<String>()
    @State private var deleting = false
    @AppStorage("collapsedVendors.v1") private var folds = VendorFolds()
    @StateObject private var history = TrashHistory()
    @State private var showingHistory = false
    @State private var preview: RemovalPreview?
    @State private var started = false
    private let clock = Timer.publish(every: 1800, on: .main, in: .common).autoconnect()

    private var mode: SectionID { section ?? .updates }
    private var canDelete: Bool { mode != .managers }
    private var shownFormats: [PluginFormat] {
        if mode == .managers { return [.app] }
        if let format { return [format] }
        return pluginFormats
    }
    private var formatColumnWidth: CGFloat { shownFormats.count > 1 ? 76 : 96 }
    private var visible: [LibraryRow] {
        model.rows.filter { row in
            row.appears(in: mode, format: format) &&
            (search.isEmpty || (row.product.name + " " + row.product.vendor).localizedCaseInsensitiveContains(search))
        }
    }
    private var vendorGroups: [VendorGroup] {
        VendorGroup.make(rows: model.rows, section: mode, format: format, search: search, selected: selected)
    }
    var body: some View {
        let groups = vendorGroups
        let itemCount = mode == .review ? groups.reduce(0) { $0 + $1.reviewItemCount } : visible.count
        NavigationSplitView {
            List(selection: $section) {
                Section("ライブラリ") {
                    ForEach([SectionID.updates, .review, .all], id: \.self) { navItem($0) }
                }
                Section("ツール") {
                    navItem(.managers)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 185, max: 220)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(model.scanning ? "読み取り中…" : "このMac", systemImage: "desktopcomputer")
                    if let date = model.scanned {
                        Text("スキャン " + date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mode.rawValue).font(.largeTitle.bold())
                    Text("\(itemCount) " + (mode == .review ? "確認項目" : "製品")).font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    if canDelete { groupControls(groups: groups) }
                    if model.checking || model.scanning { ProgressView().controlSize(.small) }
                    if model.checking { Text("公式版を確認中…").font(.caption).foregroundStyle(.secondary) }
                }.padding(.horizontal, 22).padding(.top, 16)
                HStack(spacing: 12) {
                    if canDelete {
                        Picker("形式", selection: $format) {
                            Text("全形式").tag(nil as PluginFormat?)
                            ForEach(pluginFormats, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    Spacer()
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("製品名・メーカー名", text: $search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                        }
                    }.padding(6).frame(maxWidth: 240).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                }.padding(.horizontal, 22).padding(.vertical, 14)
                if deleting { selectionBar(groups: groups) }
                header
                Divider()
                if visible.isEmpty { emptyState } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if mode == .managers {
                                ForEach(visible) { row in
                                    rowView(row)
                                    Divider().padding(.leading, 18)
                                }
                            } else {
                                ForEach(groups) { group in
                                    vendorGroup(group)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("MyPluginManager")
            .toolbar {
                ToolbarItemGroup {
                    if canDelete {
                        Button(deleting ? "削除モードを終了" : "削除モード") {
                            deleting.toggle()
                            if !deleting { selected.removeAll() }
                        }
                    }
                    Button { Task { await model.scan() } } label: { Label("再スキャン", systemImage: "internaldrive") }
                        .disabled(model.scanning || preview != nil).help("インストール済みの形式と版を読み直す")
                    Button { Task { await model.check(force: true) } } label: { Label("今すぐ確認", systemImage: "arrow.clockwise") }
                        .disabled(model.checking || model.scanned == nil).help("メーカーの公式版を今すぐ確認")
                }
            }
        }
        .task { await model.start(); started = true }
        .onReceive(clock) { _ in Task { await model.check(force: false) } }
        .onChange(of: phase) { _, new in
            if new == .active, started, preview == nil {
                Task { await model.scan(); await model.check(force: false) }
            }
        }
        .onChange(of: section) { _, _ in
            format = nil
            deleting = false
            selected.removeAll()
            expanded.removeAll()
        }
        .onChange(of: model.scanned) { _, _ in selected.removeAll() }
        .sheet(item: $preview) { plan in RemovalSheet(plan: plan, didFinish: { results in history.remember(results); Task { await model.scan() } }) }
        .sheet(isPresented: $showingHistory) { TrashHistorySheet(records: history.records) }
        .alert("操作を完了できませんでした", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("閉じる") { model.message = nil }
        } message: { Text(model.message ?? "") }
    }

    private func navItem(_ item: SectionID) -> some View {
        let count = item == .review
            ? VendorGroup.make(rows: model.rows, section: item, format: nil, search: "", selected: []).reduce(0) { $0 + $1.reviewItemCount }
            : model.rows.filter { $0.appears(in: item, format: nil) }.count
        return Label(item.rawValue, systemImage: item.icon).badge(count).tag(item)
    }

    private var emptyState: some View {
        let title = model.scanning ? "プラグインを読み取り中…" : !search.isEmpty || format != nil ? "条件に一致する製品がありません" : mode == .updates ? "確認済みの更新はありません" : "該当する製品がありません"
        return ContentUnavailableView {
            Label(title, systemImage: mode.icon)
        } actions: {
            if mode == .updates, !model.rows.isEmpty { Button("すべての製品を見る") { section = .all } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func selectionBar(groups: [VendorGroup]) -> some View {
        let selectable = groups
            .filter { folds.isExpanded($0.id, in: mode, search: search) }
            .reduce(into: Set<String>()) { $0.formUnion($1.selectableIDs(format: format)) }
        HStack {
            if mode == .all, format == .aax, search.isEmpty {
                Button("AAXだけをすべて選択") {
                    selected = groups.reduce(into: Set<String>()) { $0.formUnion($1.selectableIDs(format: .aax)) }
                }
                .disabled(groups.isEmpty)
                .help("閉じているメーカーも含めて、選択をこのMacのAAXだけに切り替えます")
            }
            Button("表示中をすべて選択") { selected.formUnion(selectable) }.disabled(selectable.isEmpty)
            Button("選択解除") { selected.removeAll() }.disabled(selected.isEmpty)
            Spacer()
            if !history.records.isEmpty { Button("元の場所") { showingHistory = true } }
            Text("\(selected.count) 件選択").foregroundStyle(.secondary)
            Button("ゴミ箱に移す…") {
                preview = RemovalPreview(rows: model.rows, selected: selected)
            }.disabled(selected.isEmpty).buttonStyle(.borderedProminent)
        }.padding(.horizontal, 22).padding(.bottom, 12)
    }

    @ViewBuilder private func groupControls(groups: [VendorGroup]) -> some View {
        HStack(spacing: 6) {
            Button("メーカーをすべて閉じる") { folds.setExpanded(groups.map(\.id), in: mode, expanded: false) }
            Button("すべて開く") { folds.setExpanded(groups.map(\.id), in: mode, expanded: true) }
        }
        .controlSize(.small)
        .disabled(groups.isEmpty || !search.isEmpty)
        .help(search.isEmpty ? "この一覧のメーカー見出しをまとめて開閉" : "検索中は一致する製品を表示します")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("製品 / メーカー").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(shownFormats, id: \.self) { f in Text(f == .app ? "アプリの版" : f.rawValue).frame(width: formatColumnWidth, alignment: .leading) }
            Text(deleting ? "選択" : "更新先").frame(width: 134, alignment: .leading)
        }.font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.vertical, 7).background(.quaternary.opacity(0.35))
    }

    private func rowView(_ row: LibraryRow, showVendor: Bool = true) -> some View {
        let p = row.product
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: expanded.contains(row.id) ? "chevron.down" : "chevron.right")
                            .font(.caption2).foregroundStyle(.secondary).frame(width: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(.headline).lineLimit(2)
                            if showVendor { Text(p.vendor).font(.caption).foregroundStyle(.secondary) }
                            if !row.updateFormats.isEmpty {
                                Text(row.updateFormats.map(\.rawValue).joined(separator: "・") + " 更新あり")
                                    .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                ForEach(shownFormats, id: \.self) { f in
                    formatCell(row, f).frame(width: formatColumnWidth, alignment: .leading)
                }
                Group {
                    if deleting {
                        let ids = Set(p.bundles.filter { shownFormats.contains($0.format) && $0.removalBlock == nil && $0.identity != nil }.map(\.id))
                        Button(ids.isSubset(of: selected) && !ids.isEmpty ? "選択を外す" : (format == nil ? "全形式を選択" : "この形式を選択")) { toggle(ids) }.disabled(ids.isEmpty)
                    } else if let dest = model.destination(p) {
                        Button { model.open(p) } label: { Text(dest.label).lineLimit(2) }.help(dest.label)
                    } else { Text("更新先未登録").foregroundStyle(.secondary) }
                }.font(.caption).controlSize(.small).frame(width: 134, alignment: .leading)
            }.padding(.leading, showVendor ? 18 : 42).padding(.trailing, 18).padding(.vertical, 10)
            if expanded.contains(row.id) { details(row) }
        }
    }

    private func toggle(_ ids: Set<String>) {
        if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
    }

    @ViewBuilder private func vendorGroup(_ group: VendorGroup) -> some View {
        let isExpanded = folds.isExpanded(group.id, in: mode, search: search)
        let showReviewAction = group.isManagerReview && !deleting
        HStack(spacing: 8) {
            Button {
                folds.toggle(group.id, in: mode)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Text(showReviewAction ? (group.reviewActionTitle ?? group.name) : (group.rows.first?.product.vendor ?? group.name)).font(.headline)
                    if !showReviewAction {
                        Text("\(group.rows.count) 製品").font(.caption).foregroundStyle(.secondary)
                    }
                    if group.updateCount > 0 {
                        Text("更新あり \(group.updateCount)件")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                    if deleting, group.selectedCount > 0 {
                        Text("選択中 \(group.selectedCount)件")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!search.isEmpty)
            .help(search.isEmpty ? "メーカーを展開または折りたたむ" : "検索中はすべて展開しています")
            if showReviewAction, let product = group.rows.first?.product, let dest = model.destination(product) {
                Button(dest.label) { model.open(product) }.controlSize(.small)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(showReviewAction ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.14))
        .opacity(search.isEmpty ? 1 : 0.9)
        Divider().padding(.leading, 18)
        if isExpanded {
            if showReviewAction {
                managerReviewDetails(group)
            } else {
                ForEach(group.rows) { row in
                    rowView(row, showVendor: false)
                    Divider().padding(.leading, 36)
                }
            }
        }
    }

    private func managerReviewDetails(_ group: VendorGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("UA Connect で各製品の更新状況を確認してください。").foregroundStyle(.secondary)
            ForEach(group.rows) { row in
                let formats = pluginFormats.filter { f in
                    row.product.bundles.contains { $0.format == f && row.states[$0.id]?.state == .review }
                }.map(\.rawValue).joined(separator: "・")
                HStack(alignment: .firstTextBaseline) {
                    Text(row.product.name)
                    Text(formats).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption).padding(.leading, 42).padding(.trailing, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func formatCell(_ row: LibraryRow, _ f: PluginFormat) -> some View {
        let items = row.product.bundles.filter { $0.format == f }
        if items.isEmpty {
            Text("未導入").font(.caption).foregroundStyle(.tertiary)
        } else {
            let states = items.compactMap { row.states[$0.id] }
            let state: VersionState = states.contains { $0.state == .update } ? .update : states.contains { $0.state == .review } ? .review : .same
            let versions = Set(items.map { $0.version ?? "不明" }).sorted().joined(separator: " / ")
            VStack(alignment: .leading, spacing: 2) {
                if deleting {
                    let ids = Set(items.filter { $0.removalBlock == nil && $0.identity != nil }.map(\.id))
                    Toggle(f.rawValue, isOn: Binding(get: { !ids.isEmpty && ids.isSubset(of: selected) }, set: { _ in toggle(ids) }))
                        .toggleStyle(.checkbox).disabled(ids.isEmpty)
                }
                Text(versions).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                if state == .update {
                    Text("→ " + (states.first { $0.state == .update }?.latest ?? "")).font(.caption.bold()).foregroundStyle(Color.accentColor)
                    if states.contains(where: { $0.state == .review }) { Text("一部要確認").font(.caption2) }
                } else {
                    Text(state == .same && states.contains(where: \.matchedDistribution) ? "配布物と一致" : state.label)
                        .font(.caption2).foregroundStyle(state == .review ? .orange : .secondary)
                }
                if row.release?.stale == true { Text("前回確認").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }

    private func details(_ row: LibraryRow) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(row.product.bundles) { b in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        if deleting && shownFormats.contains(b.format) {
                            Toggle("選択", isOn: Binding(get: { selected.contains(b.id) }, set: { _ in toggle([b.id]) }))
                                .toggleStyle(.checkbox).labelsHidden().disabled(b.removalBlock != nil || b.identity == nil)
                        }
                        Text(b.format.rawValue + "  " + (b.version ?? "不明")).bold()
                        if let state = row.states[b.id] { Text(state.state.label + (state.note.isEmpty ? "" : " · " + state.note)) }
                    }
                    Text(b.url.path).textSelection(.enabled).foregroundStyle(.secondary)
                    if b.members.count > 1 { Text("収録プラグイン  " + b.members.joined(separator: "、")) }
                    if let reason = b.removalBlock, deleting { Text("保留  " + reason).foregroundStyle(.orange) }
                }
            }
            if let url = row.product.entry?.sourceURL { Link("メーカーの公式情報", destination: url) }
            if let date = row.release?.checked { Text("最終確認  " + date.formatted()) }
            if let reason = row.release?.reason { Text(reason) }
            if row.product.vendor == "iZotope" {
                Text("Boris FX Hubは将来の統合管理先です。ライセンス移行までは現在の更新先と認証を維持します。")
                    .foregroundStyle(.secondary)
            }
            if row.product.entry == nil { Text("この製品の公式配布元は未登録です。") }
        }.font(.caption).padding(.horizontal, 36).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

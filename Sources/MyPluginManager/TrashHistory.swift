import Foundation
import SwiftUI

struct TrashRecord: Codable, Identifiable {
    let date: Date
    let path: String
    var id: String { path }
}

@MainActor
final class TrashHistory: ObservableObject {
    @Published private(set) var records: [TrashRecord]
    private let defaults: UserDefaults
    private let key = "trashedPluginLocations"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        records = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([TrashRecord].self, from: $0) } ?? []
    }

    func remember(_ results: [TrashResult]) {
        let moved = results.filter { $0.status == .moved }.map { TrashRecord(date: Date(), path: $0.target.id) }
        guard !moved.isEmpty else { return }
        let paths = Set(moved.map(\.path))
        records = moved + records.filter { !paths.contains($0.path) }
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: key) }
    }
}

struct TrashHistorySheet: View {
    let records: [TrashRecord]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ゴミ箱に移した項目の元の場所").font(.title2.bold())
            Text("Finderのゴミ箱から戻すときに参照できます。").foregroundStyle(.secondary)
            List(records) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(URL(fileURLWithPath: record.path).lastPathComponent).bold()
                    Text(record.path).textSelection(.enabled)
                    Text(record.date.formatted()).font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 4)
            }
            HStack { Spacer(); Button("閉じる") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(20).frame(width: 650, height: 420)
    }
}

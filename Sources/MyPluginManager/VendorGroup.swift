import Foundation

struct VendorGroup: Identifiable {
    let id: String
    let name: String
    let rows: [LibraryRow]
    let updateCount: Int
    let selectedCount: Int
    let managerReviewName: String?

    var isManagerReview: Bool { managerReviewName != nil }
    var reviewItemCount: Int { isManagerReview ? 1 : rows.count }
    var reviewActionTitle: String? {
        managerReviewName.map { "\($0)で\(rows.count)製品を確認" }
    }

    static func make(rows: [LibraryRow], section: SectionID, format: PluginFormat?,
                     search: String, selected: Set<String>) -> [VendorGroup] {
        let matchingRows = rows.filter { row in
            row.appears(in: section, format: format) &&
            (search.isEmpty || (row.product.name + " " + row.product.vendor).localizedCaseInsensitiveContains(search))
        }
        let uaManagerRows = section == .review
            ? matchingRows.filter { $0.product.entry?.managerName == "UA Connect" && $0.product.entry?.parser == nil }
            : []
        let normalIDs = Set(matchingRows.map(\.id)).subtracting(uaManagerRows.map(\.id))
        let vendors = Dictionary(grouping: rows.filter { !$0.product.isManager }) {
            $0.product.vendor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let vendorGroups = vendors.compactMap { id, products -> VendorGroup? in
            let matching = products.filter { row in
                normalIDs.contains(row.id)
            }
            guard let first = matching.first else { return nil }
            let updates = matching.filter { $0.appears(in: .updates, format: format) }
            let chosen = selected.isEmpty ? 0 : selected.intersection(products.flatMap { $0.product.bundles.map(\.id) }).count
            return VendorGroup(id: id, name: first.product.vendor, rows: matching,
                               updateCount: updates.count, selectedCount: chosen, managerReviewName: nil)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !uaManagerRows.isEmpty else { return vendorGroups }
        let allUARows = rows.filter { $0.product.entry?.managerName == "UA Connect" && $0.product.entry?.parser == nil && !$0.product.isManager }
        let chosen = selected.isEmpty ? 0 : selected.intersection(allUARows.flatMap { $0.product.bundles.map(\.id) }).count
        let uaGroup = VendorGroup(id: "manager-review:ua-connect", name: "UA Connect", rows: uaManagerRows,
                                  updateCount: 0, selectedCount: chosen, managerReviewName: "UA Connect")
        return [uaGroup] + vendorGroups
    }

    func selectableIDs(format: PluginFormat?) -> Set<String> {
        let bundles = rows.flatMap { $0.product.bundles }
        let eligible = bundles.filter { bundle in
            (format == nil || bundle.format == format) && bundle.removalBlock == nil && bundle.identity != nil
        }
        return Set(eligible.map(\.id))
    }
}

struct VendorFolds: RawRepresentable {
    private var collapsed: [String: Set<String>] = [:]

    init() {}

    init?(rawValue: String) {
        guard let values = try? JSONDecoder().decode([String: Set<String>].self, from: Data(rawValue.utf8)) else { return nil }
        collapsed = values
    }

    var rawValue: String {
        guard let data = try? JSONEncoder().encode(collapsed) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    func isExpanded(_ vendorID: String, in section: SectionID, search: String) -> Bool {
        guard search.isEmpty else { return true }
        if vendorID == "manager-review:ua-connect" {
            return collapsed[section.rawValue]?.contains(vendorID) == true
        }
        return collapsed[section.rawValue]?.contains(vendorID) != true
    }

    mutating func toggle(_ vendorID: String, in section: SectionID) {
        if !collapsed[section.rawValue, default: []].insert(vendorID).inserted {
            collapsed[section.rawValue]?.remove(vendorID)
        }
    }

    mutating func setExpanded(_ vendorIDs: some Sequence<String>, in section: SectionID, expanded: Bool) {
        var values = collapsed[section.rawValue, default: []]
        for vendorID in vendorIDs {
            if vendorID == "manager-review:ua-connect" {
                if expanded { values.insert(vendorID) } else { values.remove(vendorID) }
            } else if expanded { values.remove(vendorID) } else { values.insert(vendorID) }
        }
        collapsed[section.rawValue] = values
    }
}

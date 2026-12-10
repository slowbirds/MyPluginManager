import XCTest
@testable import MyPluginManager

final class VendorGroupTests: XCTestCase {
    private func row(_ name: String, vendor: String, bundles: [(PluginFormat, VersionState)], manager: Bool = false) -> LibraryRow {
        let installed = bundles.enumerated().map { index, pair in
            InstalledBundle(
                url: URL(fileURLWithPath: "/sample/\(name)-\(index).\(pair.0.rawValue.lowercased())"),
                format: pair.0,
                version: "1.0.0",
                bundleID: "\(name).\(index)",
                members: [name],
                removalBlock: nil,
                identity: FileIdentity(device: 1, inode: ino_t(index + 1), created: 1, createdNS: 1,
                                       changed: 1, changedNS: 1, plistInode: ino_t(index + 11),
                                       plistChanged: 1, plistChangedNS: 1)
            )
        }
        return LibraryRow(
            product: Product(id: name, name: name, vendor: vendor, entry: nil, bundles: installed, isManager: manager),
            states: Dictionary(uniqueKeysWithValues: zip(installed, bundles).map { bundle, pair in
                (bundle.id, Comparison(state: pair.1, latest: "1.1.0", note: ""))
            }),
            release: nil
        )
    }

    func testMakeGroupsByVendorAndCountsOnlyMatchingRowsAndFormats() throws {
        let alpha = row("Alpha", vendor: "Acme", bundles: [(.au, .update), (.vst3, .same)])
        let beta = row("Beta", vendor: "Acme", bundles: [(.vst3, .update)])
        let gamma = row("Gamma", vendor: "Bravo", bundles: [(.au, .update)])
        let selected = Set([alpha.product.bundles[0].id, gamma.product.bundles[0].id])

        let groups = VendorGroup.make(rows: [alpha, beta, gamma], section: .all, format: .vst3,
                                      search: "acme", selected: selected)

        let acme = try XCTUnwrap(groups.first)
        XCTAssertEqual(acme.name, "Acme")
        XCTAssertEqual(acme.rows.map(\.product.name), ["Alpha", "Beta"])
        XCTAssertEqual(acme.updateCount, 1)
        XCTAssertEqual(acme.selectedCount, 1)
        XCTAssertEqual(acme.selectableIDs(format: .vst3), Set([alpha.product.bundles[1].id, beta.product.bundles[0].id]))
    }

    func testVendorSelectionIsScopedToRequestedFormat() throws {
        let product = row("Dual", vendor: "Acme", bundles: [(.au, .update), (.vst3, .same)])
        let group = try XCTUnwrap(VendorGroup.make(rows: [product], section: .all, format: nil,
                                                   search: "", selected: []).first)

        XCTAssertEqual(group.selectableIDs(format: .au), Set([product.product.bundles[0].id]))
        XCTAssertEqual(group.selectableIDs(format: .vst3), Set([product.product.bundles[1].id]))
        XCTAssertEqual(group.selectableIDs(format: nil), Set(product.product.bundles.map(\.id)))
    }

    func testAAXAndCLAPSelectionsLeaveOtherInstalledFormatsInPlace() throws {
        let product = row("Instrument", vendor: "Acme", bundles: [(.au, .same), (.aax, .review), (.clap, .update)])
        XCTAssertEqual(product.updateFormats, [.clap])
        XCTAssertTrue(product.appears(in: .review, format: .aax))
        XCTAssertFalse(product.appears(in: .updates, format: .aax))
        for format in [PluginFormat.aax, .clap] {
            let group = try XCTUnwrap(VendorGroup.make(rows: [product], section: .all, format: format,
                                                       search: "", selected: []).first)
            let preview = RemovalPreview(rows: [product], selected: group.selectableIDs(format: format))
            XCTAssertEqual(preview.targets.map(\.format), [format])
            XCTAssertEqual(preview.groups.first?.remaining.map(\.format), [.au, .aax, .clap].filter { $0 != format })
        }
    }

    func testVendorFoldsPersistPerScreenButExpandTemporarilyWhileSearching() throws {
        var folds = VendorFolds()
        let vendor = "acme"
        XCTAssertTrue(folds.isExpanded(vendor, in: .updates, search: ""))
        XCTAssertTrue(folds.isExpanded(vendor, in: .all, search: ""))
        folds.toggle(vendor, in: .updates)

        XCTAssertFalse(folds.isExpanded(vendor, in: .updates, search: ""))
        XCTAssertTrue(folds.isExpanded(vendor, in: .all, search: ""))
        folds.toggle(vendor, in: .all)
        XCTAssertFalse(folds.isExpanded(vendor, in: .all, search: ""))
        XCTAssertTrue(folds.isExpanded(vendor, in: .updates, search: "needle"))

        let restored = try XCTUnwrap(VendorFolds(rawValue: folds.rawValue))
        XCTAssertFalse(restored.isExpanded(vendor, in: .all, search: ""))
        XCTAssertFalse(restored.isExpanded(vendor, in: .updates, search: ""))
    }

    func testReviewGroupsUAConnectAsOneActionAndSearchKeepsMatchingProducts() throws {
        let fairchild = uaRow("Fairchild", format: .au)
        let la2a = uaRow("LA-2A", format: .vst3)
        let other = row("Other", vendor: "Other", bundles: [(.au, .review)])
        let groups = VendorGroup.make(rows: [fairchild, la2a, other], section: .review, format: nil, search: "", selected: [])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.reviewActionTitle, "UA Connectで2製品を確認")
        XCTAssertEqual(groups.first?.rows.map(\.product.name), ["Fairchild", "LA-2A"])

        let searched = VendorGroup.make(rows: [fairchild, la2a], section: .review, format: nil, search: "LA-2A",
                                       selected: [fairchild.product.bundles[0].id])
        XCTAssertEqual(searched.first?.selectedCount, 1)
        XCTAssertEqual(searched.first?.reviewActionTitle, "UA Connectで1製品を確認")
        XCTAssertEqual(searched.first?.rows.map(\.product.name), ["LA-2A"])
    }

    func testSetExpandedChangesOnlyTheCurrentScreen() {
        var folds = VendorFolds()
        folds.setExpanded(["acme", "bravo"], in: .all, expanded: false)
        XCTAssertFalse(folds.isExpanded("acme", in: .all, search: ""))
        XCTAssertFalse(folds.isExpanded("bravo", in: .all, search: ""))
        XCTAssertTrue(folds.isExpanded("acme", in: .updates, search: ""))
        folds.setExpanded(["acme"], in: .all, expanded: true)
        XCTAssertTrue(folds.isExpanded("acme", in: .all, search: ""))
        XCTAssertFalse(folds.isExpanded("bravo", in: .all, search: ""))
    }

    func testUAManagerReviewStartsCollapsedButSearchTemporarilyExpandsIt() {
        var folds = VendorFolds()
        let ua = "manager-review:ua-connect"
        XCTAssertFalse(folds.isExpanded(ua, in: .review, search: ""))
        XCTAssertTrue(folds.isExpanded(ua, in: .review, search: "Fairchild"))
        folds.toggle(ua, in: .review)
        XCTAssertTrue(folds.isExpanded(ua, in: .review, search: ""))
        folds.setExpanded([ua], in: .review, expanded: false)
        XCTAssertFalse(folds.isExpanded(ua, in: .review, search: ""))
    }

    private func uaRow(_ name: String, format: PluginFormat) -> LibraryRow {
        let base = row(name, vendor: "Universal Audio", bundles: [(format, .review)])
        let entry = CatalogEntry(id: name, name: name, vendor: "Universal Audio", sourceURL: nil,
                                 actionURL: nil, managerName: "UA Connect", bundleIDAliases: [],
                                 stemAliases: [], parser: nil, vst2Maximum: nil, confirmedComparableFormats: nil)
        let product = Product(id: name, name: name, vendor: "Universal Audio", entry: entry,
                              bundles: base.product.bundles, isManager: false)
        return LibraryRow(product: product, states: base.states, release: nil)
    }

    func testRemovalPreviewRetainsSelectionsHiddenByFilters() {
        let acme = row("Alpha", vendor: "Acme", bundles: [(.au, .same)])
        let bravo = row("Bravo", vendor: "Bravo", bundles: [(.vst3, .same)])
        let selected = Set([acme.product.bundles[0].id, bravo.product.bundles[0].id])

        let visible = VendorGroup.make(rows: [acme, bravo], section: .all, format: .au,
                                       search: "Acme", selected: selected)
        XCTAssertEqual(visible.map(\.name), ["Acme"])
        XCTAssertEqual(visible.first?.selectedCount, 1)

        let plan = RemovalPreview(rows: [acme, bravo], selected: selected)
        XCTAssertEqual(Set(plan.targets.map(\.id)), selected)
        XCTAssertEqual(Set(plan.groups.map(\.product.name)), Set(["Alpha", "Bravo"]))
    }
}

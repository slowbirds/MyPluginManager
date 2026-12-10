import XCTest
@testable import MyPluginManager

final class LibraryTests: XCTestCase {
    func testDistributionEqualityRequiresCurrentArchiveAndMatchingExecutable() {
        XCTAssertEqual(Comparison.distribution(matchesExecutable: true, verifiedArchive: true).state, .same)
        XCTAssertEqual(Comparison.distribution(matchesExecutable: false, verifiedArchive: true).state, .review)
        XCTAssertEqual(Comparison.distribution(matchesExecutable: true, verifiedArchive: false).state, .review)
    }

    func testUpdatesFilterAndMultiProductSelectionRespectFormat() {
        func example(_ name: String) -> LibraryRow {
            let bundles = [PluginFormat.au, .vst2, .vst3].map { format in
                InstalledBundle(url: URL(fileURLWithPath: "/sample/\(name).\(format.rawValue)"), format: format,
                                version: format == .vst2 ? "1.4.7" : "1.4.8", bundleID: name,
                                members: [name], removalBlock: nil, identity: nil)
            }
            let p = Product(id: name, name: name, vendor: "u-he", entry: nil, bundles: bundles, isManager: false)
            return LibraryRow(product: p, states: Dictionary(uniqueKeysWithValues: bundles.map {
                ($0.id, Comparison.compare(local: $0.version, latest: "1.4.8"))
            }), release: nil)
        }
        let rows = [example("Diva"), example("Repro")]
        XCTAssertTrue(rows.allSatisfy { $0.appears(in: .updates, format: .vst2) })
        XCTAssertFalse(rows[0].appears(in: .updates, format: .au))
        XCTAssertEqual(rows[0].updateFormats, [.vst2])
        let selected = Set(rows.flatMap { $0.product.bundles }.filter { $0.format == .vst2 }.map(\.id))
        let plan = RemovalPreview(rows: rows, selected: selected)
        XCTAssertEqual(plan.targets.map(\.format), [.vst2, .vst2])
        XCTAssertTrue(plan.groups.allSatisfy { $0.remaining.map(\.format) == [.au, .vst3] })
    }

    func testOfficialRulesRequireTheCorrectProductAndPlatform() throws {
        let url = try XCTUnwrap(URL(string: "https://pulsar.audio/mp-eq/"))
        let page = "Installer for Windows Pulsar MP-EQ 8.1.0 Windows <b>Installer for Mac</b> Pulsar MP-EQ 2.0.11 Mac"
        XCTAssertEqual(AuditParsers.version(html: page, name: "Pulsar MP-EQ", url: url), "2.0.11")
        XCTAssertNil(AuditParsers.version(html: page, name: "Pulsar VM-Comp", url: url))
        XCTAssertNil(AuditParsers.version(html: "Installer for Windows Pulsar MP-EQ 8.1.0 Windows", name: "Pulsar MP-EQ", url: url))
    }
}

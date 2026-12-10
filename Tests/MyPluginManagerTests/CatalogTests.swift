import XCTest
@testable import MyPluginManager

final class CatalogTests: XCTestCase {
    func testAliases() {
        XCTAssertEqual(Catalog.match(bundleID: "com.u-he.Repro-1", stem: "Repro-1", vendor: "u-he")?.id, "uhe:repro")
        XCTAssertEqual(Catalog.match(bundleID: "", stem: "Acid V", vendor: "Arturia")?.id, "arturia:acidv")
    }

    func testCompleteAuditAndManagerCoverage() {
        XCTAssertEqual(Catalog.entries.filter { !$0.id.hasPrefix("manager:") }.count, 153)
        XCTAssertEqual(Catalog.match(bundleID: "com.plugin-alliance.plugins.PAInstallationManager", stem: "PA-InstallationManager", vendor: "Plugin Alliance")?.id, "manager:plugin-alliance-installation-manager")
        XCTAssertEqual(Catalog.match(bundleID: "com.presonus.presonushub", stem: "PreSonus Hub", vendor: "PreSonus")?.id, "manager:presonus-hub")
        XCTAssertEqual(Catalog.match(bundleID: "com.TribeInstruments.TribeHub", stem: "TRIBE Hub", vendor: "Tribe Instruments")?.id, "manager:tribe-hub")
    }
    func testFixtureParsersAndFormatRules() throws {
        let diva = try XCTUnwrap(Catalog.entries.first { $0.id == "uhe:diva" })
        let q3 = try XCTUnwrap(Catalog.entries.first { $0.id == "fabfilter:pro-q-3" })
        let acid = try XCTUnwrap(Catalog.entries.first { $0.id == "arturia:acidv" })
        XCTAssertEqual(Catalog.parse(html: "<article id=prod:diva>Downloads (v1.4.8):</article>", entry: diva), "1.4.8")
        XCTAssertEqual(Catalog.parse(html: "id=\"Pro-Q-3.29\"", entry: q3), "3.29")
        XCTAssertEqual(Catalog.version(for: diva, format: "VST2", release: ReleaseInfo(version: "1.5.0")), "1.4.8")
        XCTAssertEqual(Catalog.version(for: acid, format: "AU", release: ReleaseInfo(version: "1.1.5.6367")), "1.1.5")
    }

    func testOnlyMatchingMacPackageAndGenerationCanSupplyVersion() throws {
        func entry(_ name: String) throws -> CatalogEntry {
            try XCTUnwrap(Catalog.entries.first { $0.name == name })
        }
        let page = """
            <a href="/soft/SEM_V3__3_0_1_6366.pkg"></a>
            <a href="/soft/Acid_V__1_1_5_6367.pkg"></a>
            <script>["SEM_V2__2_13_0_5000.pkg","SEM_V2__2_13_2_5305.pkg"]</script>
            """
        XCTAssertEqual(Catalog.parse(html: page, entry: try entry("Acid V")), "1.1.5.6367")
        XCTAssertEqual(Catalog.parse(html: page, entry: try entry("SEM V2")), "2.13.2.5305")
        XCTAssertNil(Catalog.parse(html: page, entry: try entry("Pigments")))
        let ssl = #"{"article":{"body":"<td>360 Link Bus Comp v1.3.9</td><td>360 Link v1.4.8</td>"}}"#
        XCTAssertEqual(Catalog.parse(html: ssl, entry: try entry("SSL 360 Link")), "1.4.8")
        XCTAssertNil(Catalog.parse(html: ssl, entry: try entry("SSL Meter")))
        XCTAssertNil(Catalog.match(bundleID: "", stem: "Diva", vendor: "Different developer"))
    }

    func testConsolidatedVersionUsesMacAssetBuildDate() throws {
        let entry = try XCTUnwrap(Catalog.entries.first { $0.name == "Airwindows Consolidated" })
        func version(_ name: String, tag: String = "DAWPlugin") -> String? {
            let json = #"{"tag_name":"\#(tag)","draft":false,"assets":[{"name":"\#(name)"}]}"#
            return Catalog.parse(html: json, entry: entry)
        }
        XCTAssertEqual(version("airwindows-consolidated-macOS-2026-12-06-d5f0b93.dmg"), "1.2026.341")
        XCTAssertEqual(version("airwindows-consolidated-macOS-2024-02-29-abcdef0.dmg"), "1.2024.61")
        XCTAssertNil(version("airwindows-consolidated-macOS-2026-02-29-abcdef0.dmg"))
        XCTAssertNil(version("AirwindowsConsolidated-2026-12-06-d5f0b93-Windows-64bit-setup.exe"))
        XCTAssertNil(version("airwindows-consolidated-macOS-2026-12-06-d5f0b93.dmg", tag: "RackPlugin"))
    }

    func testAvalonVersionIsFromItsProductHistory() throws {
        let entry = try XCTUnwrap(Catalog.entries.first { $0.name == "Avalon VT-747SP" })
        let history = "<h1>Avalon VT-747SP - Version History</h1><p>Last updated on 24 Mar, 2026</p><strong>Version 1.0.8 - March 24, 2026</strong><p>Version 1.0.7 - October 25, 2025</p>"
        XCTAssertEqual(Catalog.parse(html: history, entry: entry), "1.0.8")
        XCTAssertNil(Catalog.parse(html: history.replacingOccurrences(of: "VT-747SP", with: "AD2055"), entry: entry))
    }
}

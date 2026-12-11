import XCTest
@testable import MyPluginManager

final class CatalogTests: XCTestCase {
    func testAliases() {
        XCTAssertEqual(Catalog.match(bundleID: "com.u-he.Repro-1", stem: "Repro-1", vendor: "u-he")?.id, "uhe:repro")
        XCTAssertEqual(Catalog.match(bundleID: "", stem: "Acid V", vendor: "Arturia")?.id, "arturia:acidv")
    }

    func testCompleteAuditAndManagerCoverage() {
        let ids = Catalog.entries.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ["arturia:acidv", "audit:avalonvt747sp", "fabfilter:pro-q-3", "uhe:diva"] {
            XCTAssertTrue(ids.contains(id), "Missing representative catalog entry: \(id)")
        }
        XCTAssertEqual(Catalog.match(bundleID: "com.plugin-alliance.plugins.PAInstallationManager", stem: "PA-InstallationManager", vendor: "Plugin Alliance")?.id, "manager:plugin-alliance-installation-manager")
        XCTAssertEqual(Catalog.match(bundleID: "com.presonus.presonushub", stem: "PreSonus Hub", vendor: "PreSonus")?.id, "manager:presonus-hub")
        XCTAssertEqual(Catalog.match(bundleID: "com.TribeInstruments.TribeHub", stem: "TRIBE Hub", vendor: "Tribe Instruments")?.id, "manager:tribe-hub")
        XCTAssertEqual(Catalog.match(bundleID: "com.Kazrog.KazrogPluginManager", stem: "Kazrog Plugin Manager", vendor: "Kazrog")?.id, "manager:kazrog-plugin-manager")
        XCTAssertEqual(Catalog.match(bundleID: "com.borisfx.hub", stem: "Boris FX Hub", vendor: "Boris FX")?.id, "manager:boris-fx-hub")
        XCTAssertNil(Catalog.match(bundleID: "com.borisfx.hub.uninstaller", stem: "Uninstall Boris FX Hub", vendor: "Boris FX"))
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

    func testNewFormatsRequirePerProductComparableReleaseEvidence() throws {
        let q3 = try XCTUnwrap(Catalog.entries.first { $0.id == "fabfilter:pro-q-3" })
        let q4 = try XCTUnwrap(Catalog.entries.first { $0.id == "fabfilter:pro-q-4" })
        let diva = try XCTUnwrap(Catalog.entries.first { $0.id == "uhe:diva" })
        let acid = try XCTUnwrap(Catalog.entries.first { $0.id == "arturia:acidv" })
        let release = ReleaseInfo(version: "3.29")

        XCTAssertEqual(Catalog.version(for: q3, format: "AAX", release: release), "3.29")
        XCTAssertEqual(Catalog.version(for: q3, format: "CLAP", release: release), "3.29")
        XCTAssertEqual(Catalog.version(for: q4, format: "AAX", release: ReleaseInfo(version: "4.13")), "4.13")
        // Both installed u-he AAX bundles report V1.0, independently of their product versions.
        XCTAssertNil(Catalog.version(for: diva, format: "AAX", release: ReleaseInfo(version: "1.4.8")))
        XCTAssertEqual(Catalog.version(for: diva, format: "CLAP", release: ReleaseInfo(version: "1.4.8")), "1.4.8")
        let repro = try XCTUnwrap(Catalog.entries.first { $0.id == "uhe:repro" })
        XCTAssertNil(Catalog.version(for: repro, format: "AAX", release: ReleaseInfo(version: "1.1.3")))
        XCTAssertEqual(Catalog.version(for: repro, format: "CLAP", release: ReleaseInfo(version: "1.1.3")), "1.1.3")
        XCTAssertTrue(acid.supportsReleaseComparison(format: "VST3"))
        XCTAssertFalse(acid.supportsReleaseComparison(format: "AAX"))
        XCTAssertNil(Catalog.version(for: acid, format: "AAX", release: ReleaseInfo(version: "1.4.6")))
        XCTAssertNil(Catalog.version(for: acid, format: "CLAP", release: ReleaseInfo(version: "1.4.6")))
    }

    func testAAXAndCLAPBundleIdentifiersMatchOnlyConfirmedProducts() {
        XCTAssertEqual(Catalog.match(bundleID: "com.fabfilter.Pro-Q.AAX.3", stem: "FabFilter Pro-Q 3", vendor: "FabFilter")?.id,
                       "fabfilter:pro-q-3")
        XCTAssertEqual(Catalog.match(bundleID: "com.fabfilter.Pro-Q.Clap.3", stem: "FabFilter Pro-Q 3", vendor: "FabFilter")?.id,
                       "fabfilter:pro-q-3")
        XCTAssertEqual(Catalog.match(bundleID: "com.fabfilter.Pro-Q.AAX.4", stem: "FabFilter Pro-Q 4", vendor: "FabFilter")?.id,
                       "fabfilter:pro-q-4")
        XCTAssertEqual(Catalog.match(bundleID: "com.u-he.Diva.aax", stem: "Diva", vendor: "u-he")?.id, "uhe:diva")
        XCTAssertEqual(Catalog.match(bundleID: "com.u-he.Repro-1.aax", stem: "Repro-1", vendor: "u-he")?.id, "uhe:repro")
    }

    func testVerifiedAAXProductsUseTheirOfficialProductRelease() throws {
        func entry(_ id: String) throws -> CatalogEntry {
            try XCTUnwrap(Catalog.entries.first { $0.id == id })
        }
        for (id, version, bundleID, stem, vendor) in [
            ("audit:echoboy", "5.5.5", "com.soundtoys.aax.EchoBoy", "EchoBoy", "Soundtoys"),
            ("audit:echoboyjr", "5.5.5", "com.soundtoys.aax.EchoBoyJr", "EchoBoyJr", "Soundtoys"),
            ("audit:mvmeter2", "2.7.2", "com.TBProAudio.aax.mvMeter2", "mvMeter2", "TBProAudio"),
            ("audit:limitless", "1.19", "com.DMGAudio.Limitless.AAX", "Limitless", "DMGAudio")
        ] {
            let product = try entry(id)
            XCTAssertEqual(Catalog.version(for: product, format: "AAX", release: ReleaseInfo(version: version)), version)
            XCTAssertEqual(Catalog.match(bundleID: bundleID, stem: stem, vendor: vendor)?.id, id)
        }
        XCTAssertEqual(Catalog.parse(html: "Release Log Soundtoys 5.5.5 Update", entry: try entry("audit:echoboy")), "5.5.5")
        XCTAssertEqual(Catalog.parse(html: "Details Version: 2.7.2 Last update", entry: try entry("audit:mvmeter2")), "2.7.2")
        XCTAssertEqual(Catalog.parse(html: "Current version: v1.19", entry: try entry("audit:limitless")), "1.19")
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

    func testAvalonRoutesToKazrogPluginManagerWhenInstalled() throws {
        let entry = try XCTUnwrap(Catalog.entries.first { $0.id == "audit:avalonvt747sp" })
        XCTAssertEqual(entry.managerName, "Kazrog Plugin Manager")
        XCTAssertEqual(entry.actionURL, URL(string: "https://kazrog.com/pages/kazrog-plugin-manager"))
        XCTAssertEqual(entry.parser, "audit")
    }

    @MainActor
    func testManagerRoutingUsesKazrogAndKeepsIZotopeOnItsCurrentPage() throws {
        let avalon = try XCTUnwrap(Catalog.entries.first { $0.id == "audit:avalonvt747sp" })
        let insight = try XCTUnwrap(Catalog.entries.first { $0.id == "audit:insight2" })
        let kazrog = URL(fileURLWithPath: "/Applications/Kazrog Plugin Manager.app")
        let borisHub = URL(fileURLWithPath: "/Applications/BorisFX/Boris FX Hub/Boris FX Hub.app")

        XCTAssertEqual(LibraryModel.destination(for: avalon, managerApps: [:])?.url, avalon.actionURL)
        XCTAssertEqual(LibraryModel.destination(for: avalon, managerApps: ["Kazrog Plugin Manager": kazrog])?.url, kazrog)
        XCTAssertEqual(LibraryModel.destination(for: insight, managerApps: ["Boris FX Hub": borisHub])?.url, insight.actionURL)
        XCTAssertEqual(insight.managerName, nil)
    }
}

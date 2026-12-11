import Foundation
import XCTest
@testable import MyPluginManager

final class InventoryTests: XCTestCase {
    private var temporaryRoot: URL!

    override func setUpWithError() throws {
        temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyPluginManager-Inventory-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporaryRoot)
    }

    func testUnknownBundlesAreFormatScopedAndReadVersion() throws {
        try makeBundle("Example.component", id: "org.example.effect", version: "2.4.1")
        try makeBundle("Example.vst3", id: "org.example.effect", version: "2.4.1")

        let products = Inventory.scan(roots: [temporaryRoot])

        XCTAssertEqual(products.count, 2)
        XCTAssertEqual(Set(products.flatMap(\.bundles).map(\.format)), [.au, .vst3])
        XCTAssertTrue(products.allSatisfy { $0.bundles[0].version == "2.4.1" })
        XCTAssertTrue(products.allSatisfy { $0.id.hasPrefix("unknown:") })
        XCTAssertTrue(products.allSatisfy { $0.bundles[0].removalBlock == nil })
    }

    func testAppleManufacturedAudioUnitsAreExcludedBeforeGrouping() throws {
        let apple = try makeBundle(
            "ASAF Object Renderer.component",
            id: "com.Apple.ObjectRenderer",
            version: "1.0",
            audioComponents: ["Apple: ASAF Object Renderer"],
            componentManufacturers: ["Appl"]
        )
        let lowercaseApple = try makeBundle(
            "Apple Candidate.component",
            id: "example.apple.candidate",
            version: "1.0",
            audioComponents: ["Apple: Candidate"],
            componentManufacturers: ["appl"]
        )
        let thirdParty = try makeBundle(
            "Example.component",
            id: "org.example.effect",
            version: "1.0",
            audioComponents: ["Example: Effect"],
            componentManufacturers: ["Exam"]
        )

        let products = Inventory.scan(roots: [temporaryRoot])
        let bundles = products.flatMap(\.bundles)

        XCTAssertFalse(bundles.contains { $0.bundleID == "com.Apple.ObjectRenderer" })
        XCTAssertFalse(bundles.contains { $0.bundleID == "example.apple.candidate" })
        XCTAssertTrue(bundles.contains { $0.bundleID == "org.example.effect" })
        XCTAssertTrue(products.contains { $0.id.hasPrefix("unknown:AU:org.example.effect:") })
        XCTAssertTrue(FileManager.default.fileExists(atPath: apple.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: lowercaseApple.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thirdParty.path))
    }

    func testAmbiguousAndMixedAudioUnitManufacturersRemainVisible() throws {
        _ = try makeBundle(
            "Ambiguous.component",
            id: "com.apple.ambiguous",
            version: "1.0",
            audioComponents: ["Apple: Named But Undeclared"]
        )
        _ = try makeBundle(
            "Mixed.component",
            id: "org.example.mixed",
            version: "1.0",
            audioComponents: ["Apple: AUBandpass", "Example: Effect"],
            componentManufacturers: ["Appl", "Exam"]
        )
        _ = try makeBundle(
            "Apple Named.vst3",
            id: "com.apple.example.vst3",
            version: "1.0",
            audioComponents: ["Apple: Effect"],
            componentManufacturers: ["Appl"]
        )

        let bundles = Inventory.scan(roots: [temporaryRoot]).flatMap(\.bundles)

        XCTAssertTrue(bundles.contains { $0.bundleID == "com.apple.ambiguous" })
        XCTAssertTrue(bundles.contains { $0.bundleID == "org.example.mixed" })
        XCTAssertTrue(bundles.contains { $0.bundleID == "com.apple.example.vst3" })
    }

    func testAAXBundlesAreRemovableAtPhysicalBundleGranularity() throws {
        try makeBundle("FabFilter Pro-Q 3.aaxplugin", id: "com.fabfilter.Pro-Q.AAX.3", version: "3.21")
        try makeBundle("Repro-1.aaxplugin", id: "com.u-he.Repro-1.aax", version: "V1.0")
        try makeBundle("Unknown Vendor Shell.aaxplugin", id: "org.example.shell", version: "1.0")
        try makeBundle("FabFilter Pro-Q 3.clap", id: "com.fabfilter.Pro-Q.Clap.3", version: "3.27",
                       audioComponents: [])
        try makeBundle("Example.clap", id: "org.example.effect.clap", version: "2.4.1")

        let bundles = Inventory.scan(roots: [temporaryRoot]).flatMap(\.bundles)

        let proQAAX = try XCTUnwrap(bundles.first { $0.bundleID == "com.fabfilter.Pro-Q.AAX.3" })
        let repro = try XCTUnwrap(bundles.first { $0.bundleID == "com.u-he.Repro-1.aax" })
        let unknownShell = try XCTUnwrap(bundles.first { $0.bundleID == "org.example.shell" })
        let proQCLAP = try XCTUnwrap(bundles.first { $0.bundleID == "com.fabfilter.Pro-Q.Clap.3" })
        let unknownCLAP = try XCTUnwrap(bundles.first { $0.bundleID == "org.example.effect.clap" })
        XCTAssertNil(proQAAX.removalBlock)
        XCTAssertNil(repro.removalBlock)
        XCTAssertNil(unknownShell.removalBlock)
        XCTAssertNil(proQCLAP.removalBlock)
        XCTAssertNotNil(unknownCLAP.removalBlock)
    }

    func testStandardRootsIncludeSystemAAXAndSystemAndUserCLAP() {
        let systemLibrary = URL(fileURLWithPath: "/Library")
        let userLibrary = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")

        let avid = systemLibrary.appendingPathComponent("Application Support/Avid/Audio/Plug-Ins")
        let clap = systemLibrary.appendingPathComponent("Audio/Plug-Ins/CLAP")
        XCTAssertTrue(Inventory.roots.contains(avid))
        XCTAssertTrue(Inventory.accepts(.aax, in: avid))
        XCTAssertFalse(Inventory.accepts(.aax, in: clap))
        XCTAssertFalse(Inventory.accepts(.clap, in: avid))
        XCTAssertTrue(Inventory.roots.contains(systemLibrary.appendingPathComponent("Audio/Plug-Ins/CLAP")))
        XCTAssertTrue(Inventory.roots.contains(userLibrary.appendingPathComponent("Audio/Plug-Ins/CLAP")))
    }

    func testDuplicateRootAndSymlinkDoNotCreateExtraBundles() throws {
        let bundle = try makeBundle("Safe.vst3", id: "org.example.safe", version: "1.0")
        let linked = temporaryRoot.appendingPathComponent("Linked.vst3")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: bundle)

        let products = Inventory.scan(roots: [temporaryRoot, temporaryRoot])

        XCTAssertEqual(products.count, 1)
        XCTAssertEqual(products[0].bundles.count, 1)
        XCTAssertEqual(products[0].bundles[0].url.lastPathComponent, "Safe.vst3")
    }

    func testDeclaredMembersAreShownTogetherAndOpaqueShellIsHeld() throws {
        try makeBundle(
            "Shell.component",
            id: "org.example.shell",
            version: "1",
            audioComponents: ["One", "Two"]
        )

        let bundle = try XCTUnwrap(Inventory.scan(roots: [temporaryRoot]).first?.bundles.first)
        XCTAssertEqual(bundle.members, ["One", "Two"])
        XCTAssertNil(bundle.removalBlock)
        try makeBundle("OpaqueShell.vst3", id: "org.example.opaque-shell", version: "1.0")
        let opaque = Inventory.scan(roots: [temporaryRoot]).flatMap(\.bundles).first { $0.bundleID == "org.example.opaque-shell" }
        XCTAssertNotNil(opaque?.removalBlock)
    }

    func testNormalizesRealBundleVersionConventions() throws {
        try makeBundle("ARP 2600 V3.component", id: "com.arturia.component.ARP-2600-V3", version: "199940")
        try makeBundle("Repro-1.vst", id: "com.u-he.Repro-1.vst", version: "V1.1.2")
        try makeBundle("EchoBoy.component", id: "com.soundtoys.audiounit.EchoBoy", version: "5.5.5.19885 Authorization: EchoBoy")
        try makeBundle("Sonnox ListenHub.vst3", id: "com.sonnox.listenhub", version: "1.00.8[573]")

        let bundles = Inventory.scan(roots: [temporaryRoot]).flatMap(\.bundles)
        XCTAssertEqual(bundles.first { $0.bundleID == "com.arturia.component.ARP-2600-V3" }?.version, "3.13.4")
        XCTAssertEqual(bundles.first { $0.bundleID == "com.u-he.Repro-1.vst" }?.version, "1.1.2")
        XCTAssertEqual(bundles.first { $0.bundleID == "com.soundtoys.audiounit.EchoBoy" }?.version, "5.5.5")
        XCTAssertEqual(bundles.first { $0.bundleID == "com.sonnox.listenhub" }?.version, "1.00.8")
    }

    @discardableResult
    private func makeBundle(
        _ name: String,
        id: String,
        version: String,
        audioComponents: [String] = [],
        componentManufacturers: [String] = []
    ) throws -> URL {
        let bundle = temporaryRoot.appendingPathComponent(name, isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = [
            "CFBundleIdentifier": id,
            "CFBundleName": bundle.deletingPathExtension().lastPathComponent,
            "CFBundleShortVersionString": version
        ]
        if !audioComponents.isEmpty {
            info["AudioComponents"] = audioComponents.enumerated().map { index, name in
                var component: [String: String] = ["name": name]
                if componentManufacturers.indices.contains(index) {
                    component["manufacturer"] = componentManufacturers[index]
                }
                return component
            }
        }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return bundle
    }
}

import XCTest
@testable import MyPluginManager

final class SafetyTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func file(_ name: String, _ format: PluginFormat = .vst2) throws -> TrashTarget {
        let bundle = root.appendingPathComponent(name)
        let contents = bundle.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data("<plist/>".utf8).write(to: contents.appendingPathComponent("Info.plist"))
        return TrashTarget(url: bundle, format: format, identity: FileIdentity.read(bundle), block: nil)
    }

    @MainActor func testSelectedFormatOnlyAndPartialFailure() throws {
        let selected = try file("Diva.vst"), retained = try file("Diva.vst3", .vst3), denied = try file("Repro.vst")
        let tempTrash = root.appendingPathComponent("FixtureTrash")
        try FileManager.default.createDirectory(at: tempTrash, withIntermediateDirectories: false)
        let result = Removal.execute([selected, denied, selected], roots: [root], move: { url in
            if url == denied.url { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.moveItem(at: url, to: tempTrash.appendingPathComponent(url.lastPathComponent))
        }, protectedMove: { _ in XCTFail("Unexpected authorization") })
        XCTAssertEqual(result.map(\.status), [.moved, .failed])
        XCTAssertTrue(FileManager.default.fileExists(atPath: retained.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: denied.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: selected.id))
    }

    @MainActor func testReplacedSymlinkSharedAndCancelled() throws {
        let original = try file("Old.vst")
        try FileManager.default.moveItem(at: original.url, to: root.appendingPathComponent("moved"))
        _ = try file("Old.vst")
        let linked = root.appendingPathComponent("Alias.vst")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: original.url)
        let alias = TrashTarget(url: linked, format: .vst2, identity: FileIdentity.read(original.url), block: nil)
        let shared = TrashTarget(url: original.url, format: .vst2, identity: original.identity, block: "共有範囲不明")
        let auth = try file("Protected.vst"), after = try file("Untouched.vst")
        let result = Removal.execute([original, alias, shared, auth, after], roots: [root], move: { url in
            XCTAssertEqual(url, auth.url)
            throw CocoaError(.fileWriteNoPermission)
        }, protectedMove: { _ in throw NSError(domain: NSOSStatusErrorDomain, code: -128) })
        XCTAssertEqual(result.map(\.status), [.skipped, .skipped, .cancelled, .skipped])
        XCTAssertNotNil(Removal.issue(shared, roots: [root]))
        XCTAssertNotNil(Removal.issue(auth, roots: [root.appendingPathComponent("elsewhere")]))
    }

    func testVersionComparisons() {
        XCTAssertEqual(Comparison.compare(local: "1.4.7", latest: "1.4.8").state, .update)
        XCTAssertEqual(Comparison.compare(local: "1.10", latest: "1.9").state, .review)
        XCTAssertEqual(Comparison.compare(local: "3.13.4", latest: "3.13.4.6366", arturiaAU: true).state, .same)
        XCTAssertEqual(Comparison.compare(local: "4.2", latest: "4.02.0").state, .same)
        XCTAssertEqual(Comparison.compare(local: "4.2b2", latest: "4.2").state, .review)
    }
}

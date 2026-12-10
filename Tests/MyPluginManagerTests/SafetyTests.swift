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

    @MainActor func testProtectedTargetsUseOneFinderBatchAndKeepOrder() throws {
        let native = try file("Native.vst"), first = try file("First.vst"), second = try file("Second.vst")
        let trash = root.appendingPathComponent("FixtureTrash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        var finderCalls: [[URL]] = []
        let result = Removal.execute([native, first, second, first], roots: [root], move: { url in
            if url == first.url || url == second.url { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        }, protectedMove: { urls in
            finderCalls.append(urls)
            var moved: [URL] = []
            for url in urls {
                let destination = trash.appendingPathComponent(url.lastPathComponent)
                try! FileManager.default.moveItem(at: url, to: destination)
                moved.append(destination)
            }
            return .init(moved: moved, error: nil)
        })
        XCTAssertEqual(finderCalls, [[first.url, second.url]])
        XCTAssertEqual(result.map(\.status), [.moved, .moved, .moved])
        XCTAssertEqual(result.map { $0.target.url }, [native.url, first.url, second.url])
    }

    @MainActor func testSkippedOrReplacedTargetIsExcludedBeforeFinderBatch() throws {
        let stale = try file("Stale.vst"), mutate = try file("Mutate.vst"), protected = try file("Protected.vst")
        var finderCalls: [[URL]] = []
        let result = Removal.execute([stale, mutate, protected], roots: [root], move: { url in
            if url == stale.url || url == protected.url { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: stale.url)
            _ = try self.file("Stale.vst")
        }, protectedMove: { urls in
            finderCalls.append(urls)
            return .init(moved: [], error: nil)
        })
        XCTAssertEqual(finderCalls, [[protected.url]])
        XCTAssertEqual(result.map(\.status), [.skipped, .moved, .failed])
    }

    @MainActor func testFinderCancellationReconcilesPartialSuccess() throws {
        let first = try file("First.vst"), second = try file("Second.vst")
        let trash = root.appendingPathComponent("FixtureTrash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        var finderCalls = 0
        let result = Removal.execute([first, second], roots: [root], move: { _ in
            throw CocoaError(.fileWriteNoPermission)
        }, protectedMove: { urls in
            finderCalls += 1
            let destination = trash.appendingPathComponent(urls[0].lastPathComponent)
            try! FileManager.default.moveItem(at: urls[0], to: destination)
            return .init(moved: [destination], error: NSError(domain: NSOSStatusErrorDomain, code: -128))
        })
        XCTAssertEqual(finderCalls, 1)
        XCTAssertEqual(result.map(\.status), [.moved, .cancelled])
    }

    @MainActor func testReplacedSymlinkAndSharedTargetAreSkipped() throws {
        let original = try file("Old.vst")
        try FileManager.default.moveItem(at: original.url, to: root.appendingPathComponent("moved"))
        _ = try file("Old.vst")
        let linked = root.appendingPathComponent("Alias.vst")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: original.url)
        let alias = TrashTarget(url: linked, format: .vst2, identity: FileIdentity.read(original.url), block: nil)
        let shared = TrashTarget(url: original.url, format: .vst2, identity: original.identity, block: "共有範囲不明")
        let result = Removal.execute([original, alias, shared], roots: [root], move: { _ in XCTFail("Unexpected move") }, protectedMove: { _ in XCTFail("Unexpected Finder authorization"); return .init(moved: [], error: nil) })
        XCTAssertEqual(result.map(\.status), [.skipped, .skipped])
        XCTAssertNotNil(Removal.issue(shared, roots: [root]))
    }

    @MainActor func testVerifiedAAXCanMoveAndUnknownNewFormatsAreHeld() throws {
        let aaxURL = try scopedBundle("FabFilter Pro-Q 3.aaxplugin", id: "com.fabfilter.Pro-Q.AAX.3",
                                      components: [])
        let aax = TrashTarget(url: aaxURL, format: .aax, identity: FileIdentity.read(aaxURL), block: nil)
        let unknownAAX = try file("Unknown.aaxplugin", .aax)
        let unknownCLAP = try file("Unknown.clap", .clap)
        let nestedURL = try scopedBundle("Container.aaxplugin/Nested.aaxplugin", id: "com.fabfilter.Pro-Q.AAX.3",
                                         components: [])
        let nested = TrashTarget(url: nestedURL, format: .aax, identity: FileIdentity.read(nestedURL), block: nil)
        XCTAssertNil(Removal.issue(aax, roots: [root]))
        XCTAssertNotNil(Removal.issue(unknownAAX, roots: [root]))
        XCTAssertNotNil(Removal.issue(unknownCLAP, roots: [root]))
        XCTAssertNotNil(Removal.issue(nested, roots: [root]))

        let trash = root.appendingPathComponent("FixtureTrash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        let result = Removal.execute([aax], roots: [root], move: { url in
            try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
        })
        XCTAssertEqual(result.map(\.status), [.moved])
    }

    private func scopedBundle(_ name: String, id: String, components: [String]) throws -> URL {
        let bundle = root.appendingPathComponent(name)
        let contents = bundle.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": bundle.deletingPathExtension().lastPathComponent,
                                   "CFBundleShortVersionString": "1.0"]
        if !components.isEmpty { info["AudioComponents"] = components.map { ["name": $0] } }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return bundle
    }

    func testVersionComparisons() {
        XCTAssertEqual(Comparison.compare(local: "1.4.7", latest: "1.4.8").state, .update)
        XCTAssertEqual(Comparison.compare(local: "1.10", latest: "1.9").state, .review)
        XCTAssertEqual(Comparison.compare(local: "3.13.4", latest: "3.13.4.6366", arturiaAU: true).state, .same)
        XCTAssertEqual(Comparison.compare(local: "4.2", latest: "4.02.0").state, .same)
        XCTAssertEqual(Comparison.compare(local: "4.2b2", latest: "4.2").state, .review)
    }
}

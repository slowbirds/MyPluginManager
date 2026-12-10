import Foundation
import XCTest
@testable import MyPluginManager

final class AirwindowsReferenceTests: XCTestCase {
    func testKnownOfficialBundleComparesItsDeclaredExecutable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = root.appendingPathComponent("BassDrive.vst")
        let macOS = bundle.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.airwindows.BassDrive",
            "CFBundleExecutable": "BassDrive",
            "CFBundleShortVersionString": "1.0"
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        try Data("not an official binary".utf8).write(to: macOS.appendingPathComponent("BassDrive"))

        let installed = try XCTUnwrap(Inventory.scan(roots: [root]).first?.bundles.first)
        XCTAssertEqual(installed.airwindowsReference?.state, .different)
        XCTAssertEqual(installed.airwindowsReference?.sourceURL.lastPathComponent, "SignedMacVSTs.dmg")
    }
}

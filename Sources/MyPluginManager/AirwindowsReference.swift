import CryptoKit
import Foundation

/// Exact executable digests extracted from Airwindows' signed macOS distributions.
/// A digest is usable only while the distribution validator still matches upstream.
enum AirwindowsReference {
    struct Match: Equatable, Sendable {
        enum State: Equatable, Sendable { case same, different, notChecked }
        let state: State
        let localSHA256: String
        let referenceSHA256: String
        let sourceURL: URL
        let note: String
    }

    private struct Reference: Sendable {
        let bundleID: String
        let format: PluginFormat
        let executable: String
        let sha256: String
        let sourceURL: URL
    }

    /// `true` means the official image still has the pinned distribution’s checksum trailer.
    /// Missing or changed validators deliberately suppress a positive match.
    static func refresh(force: Bool) async -> [PluginFormat: Bool] {
        await Validator.refresh(force: force)
    }

    static func match(bundleID: String, format: PluginFormat, bundleURL: URL) -> Match? {
        guard let reference = references.first(where: {
            $0.format == format && $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame
        }) else { return nil }
        guard let info = try? Data(contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
              plist["CFBundleExecutable"] as? String == reference.executable else {
            return Match(state: .notChecked, localSHA256: "", referenceSHA256: reference.sha256,
                         sourceURL: reference.sourceURL, note: "Info.plistの実行ファイル名が公式配布物と一致しません。")
        }
        let executable = bundleURL.appendingPathComponent("Contents/MacOS/\(reference.executable)")
        guard let local = sha256(at: executable) else {
            return Match(state: .notChecked, localSHA256: "", referenceSHA256: reference.sha256,
                         sourceURL: reference.sourceURL, note: "実行ファイルを読み取れません。")
        }
        return Match(state: local == reference.sha256 ? .same : .different, localSHA256: local,
                     referenceSHA256: reference.sha256, sourceURL: reference.sourceURL,
                     note: "Airwindows公式署名済み配布物の実行ファイルSHA-256")
    }

    private static func sha256(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // Filled from the official aggregate images. Keeping this table in source makes the
    // provenance reviewable and avoids a runtime archive download.
    private static let references: [Reference] = [
        au("com.airwindows.audiounit.BassDrive", "BassDrive", "4050c9903c1a4773c10a3e47976fa4ddfc21028992d29d7a182ba6eae24d3e77"),
        au("com.airwindows.audiounit.Console7Buss", "Console7Buss", "69e6dc1b8a716626bf9d830528df647f7cd4982bf7a75f1e93808d3eaed00a05"),
        au("com.airwindows.audiounit.Console7Cascade", "Console7Cascade", "63d04d77307c080c0e29709b22871fedbbff663c27088e26cc8c7322debbebd7"),
        au("com.airwindows.audiounit.Console7Channel", "Console7Channel", "bdb772e71c4a6c27987e5465762ff05f84245f1e27019d8156d3ac5965aa820b"),
        au("com.airwindows.audiounit.DubCenter", "DubCenter", "0cb048a133cd991cf92552acf3ce1028b36c0368eeae32db3a6ae46150caa5d0"),
        au("com.airwindows.audiounit.DubSub", "DubSub", "8245980949686bab5f66cc03fa68bff4774ddf74dca612a4332aa5a286d8a284"),
        au("com.airwindows.audiounit.Pressure5", "Pressure5", "6a7d55b763244085496cc21da4d4aab872614d6f7ddce409c805b8a54d269d91"),
        au("com.airwindows.audiounit.PurestConsoleBuss", "PurestConsoleBuss", "c81627913b8a373e647cf85edce2785108a30334eb4a2dd41e1ec93017d88cde"),
        au("com.airwindows.audiounit.PurestConsoleChannel", "PurestConsoleChannel", "ac2aaa7da9a3a6fe578c139c9c6b123885d251f8544d8291c4165b532c24e754"),
        au("com.airwindows.audiounit.PurestGain", "PurestGain", "769c563cf424d9a835c14987d417d8ce68179d924f6712ef98c8f4586b825e5f"),
        au("com.airwindows.audiounit.ToTape9", "ToTape9", "9a0497e8b315f35ccb37cdff2ec865c7fc65f074f40a27b8aed2a3ad2d520ab3"),
        au("com.airwindows.audiounit.ToTape9Mono", "ToTape9Mono", "a6b526cc052378174b3d4b79b767bb1615ec04d77eae9c92e2a48e52ced66d1b"),
        reference("com.airwindows.BassDrive", "BassDrive", "2254a8877568a6724b4dd3615e800afeef944f40c97f134cb79214db1ebfbd07"),
        reference("com.airwindows.Console7Buss", "Console7Buss", "4a230cad0596f7db4ba67187404cb608f5562572d8a6a8a38ae32152e97b5ac0"),
        reference("com.airwindows.Console7Cascade", "Console7Cascade", "ac1aba7d20af7c6aaa009f90dd8ee5ae0642cfd7694b0a4132b45c4e90e5e4a9"),
        reference("com.airwindows.Console7Channel", "Console7Channel", "89a0727ebb0dc293d35eeb496081faf9760ca6352de6fd0cd562879460f8b956"),
        reference("com.airwindows.DubCenter", "DubCenter", "396bf4643ef039787695a4970daedf50094c0cecf2f16164b7bdfa4a587a0f2d"),
        reference("com.airwindows.DubSub", "DubSub", "a887731ab8b408d95a57664b0dcb3b9577cc96991ab1a9e7a8c9de9a42375341"),
        reference("com.airwindows.Pressure5", "Pressure5", "912bd9d6b2011ae242b3ec46692fc3e770a12b2eeb6249903053a5001817c0ef"),
        reference("com.airwindows.PurestConsoleBuss", "PurestConsoleBuss", "3772cb167e66f4dfa697cf60fe70e98ffb5535af7ea3f9f17adb02bf188df063"),
        reference("com.airwindows.PurestConsoleChannel", "PurestConsoleChannel", "b1c62617ad58cd03caf61a6130b6e93f8a479be10ff0a9321fb0187379ab7bd1"),
        reference("com.airwindows.PurestGain", "PurestGain", "4e0bef58f3879b529722d56217f6a0b467d3105c95f80b10fb3e75c4bdf79ca3"),
        reference("com.airwindows.ToTape9", "ToTape9", "4faf9cd2b4d261f010521b01b7d1bc7527c7edc720a8b25619a7266cb6f71ae1")
    ]

    private static func reference(_ bundleID: String, _ executable: String, _ sha256: String) -> Reference {
        Reference(bundleID: bundleID, format: .vst2, executable: executable, sha256: sha256,
                  sourceURL: URL(string: "https://www.airwindows.com/wp-content/uploads/SignedMacVSTs.dmg")!)
    }

    private static func au(_ bundleID: String, _ executable: String, _ sha256: String) -> Reference {
        Reference(bundleID: bundleID, format: .au, executable: executable, sha256: sha256,
                  sourceURL: URL(string: "https://www.airwindows.com/wp-content/uploads/SignedMacAUs.dmg")!)
    }
}

private enum Validator {
    static func refresh(force: Bool) async -> [PluginFormat: Bool] {
        async let au = validate(file: "SignedMacAUs.dmg", length: 64_632_838,
                                trailerHash: "5abe3cb61ad3629ca191da34ffa35da69c7a036e684ef58203f6404be551fd4a", force: force)
        async let vst = validate(file: "SignedMacVSTs.dmg", length: 14_227_450,
                                 trailerHash: "c5c616a7e5d42e1dd2e62ea7fdf362bb3c362ac02f6550bad284d7640beb10bf", force: force)
        return await [.au: au, .vst2: vst]
    }

    // The UDIF trailer includes both the data-fork checksum and the master checksum.
    // Revalidate this pinned distribution without transferring either complete image.
    private static func validate(file: String, length: Int, trailerHash: String, force: Bool) async -> Bool {
        let cacheKey = "AirwindowsReference.validated." + file + "." + trailerHash
        let age = Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: cacheKey)
        if !force, (0..<86_400).contains(age) { return true }

        let url = URL(string: "https://www.airwindows.com/wp-content/uploads/" + file)!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("bytes=-512", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        var valid = false
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            defer { bytes.task.cancel() }
            if let http = response as? HTTPURLResponse, http.statusCode == 206, http.url == url,
               http.value(forHTTPHeaderField: "Content-Range") == "bytes \(length - 512)-\(length - 1)/\(length)",
               http.value(forHTTPHeaderField: "Last-Modified") == "Sun, 06 Dec 2026 01:12:58 GMT" {
                var trailer = Data()
                for try await byte in bytes {
                    trailer.append(byte)
                    if trailer.count > 512 { break }
                }
                valid = trailer.count == 512 && SHA256.hash(data: trailer).map { String(format: "%02x", $0) }.joined() == trailerHash
            }
        } catch { /* An unavailable archive leaves the product in review. */ }
        if valid { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: cacheKey) }
        else { UserDefaults.standard.removeObject(forKey: cacheKey) }
        return valid
    }
}

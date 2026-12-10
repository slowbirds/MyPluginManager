import Foundation

enum PluginFormat: String, CaseIterable, Sendable {
    case au = "AU"
    case vst2 = "VST2"
    case vst3 = "VST3"
    case aax = "AAX"
    case clap = "CLAP"
    case app = "App"
}

struct InstalledBundle: Identifiable {
    let url: URL
    let format: PluginFormat
    let version: String?
    let bundleID: String
    let members: [String]
    let removalBlock: String?
    let identity: FileIdentity?
    var airwindowsReference: AirwindowsReference.Match? = nil

    var id: String { url.path }
}

struct Product: Identifiable {
    let id: String
    let name: String
    let vendor: String
    let entry: CatalogEntry?
    let bundles: [InstalledBundle]
    let isManager: Bool
}

enum Inventory {
    /// Plug-in roots are also the allowlist used by Removal.
    static let roots = pluginRoots()
    private static let appRoots = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    ]

    private static func pluginRoots() -> [URL] {
        let library = URL(fileURLWithPath: "/Library")
        let userLibrary = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return [
            library.appendingPathComponent("Audio/Plug-Ins/Components"),
            library.appendingPathComponent("Audio/Plug-Ins/VST"),
            library.appendingPathComponent("Audio/Plug-Ins/VST3"),
            library.appendingPathComponent("Audio/Plug-Ins/CLAP"),
            library.appendingPathComponent("Application Support/Avid/Audio/Plug-Ins"),
            userLibrary.appendingPathComponent("Audio/Plug-Ins/Components"),
            userLibrary.appendingPathComponent("Audio/Plug-Ins/VST"),
            userLibrary.appendingPathComponent("Audio/Plug-Ins/VST3"),
            userLibrary.appendingPathComponent("Audio/Plug-Ins/CLAP")
        ]
    }

    static func accepts(_ format: PluginFormat, in root: URL) -> Bool {
        guard roots.contains(root) else { return true } // Explicit roots in scanner fixtures.
        switch root.lastPathComponent {
        case "CLAP": return format == .clap
        case "Plug-Ins": return format == .aax // Avid's active Plug-Ins folder.
        default: return format != .aax && format != .clap
        }
    }

    static func scan() -> [Product] {
        scan(roots: roots, appRoots: appRoots)
    }

    /// Scans only the supplied directories, allowing callers to constrain discovery.
    static func scan(roots: [URL]) -> [Product] {
        scan(roots: roots, appRoots: [])
    }

    static func scan(roots: [URL], appRoots: [URL]) -> [Product] {
        var products: [String: Product] = [:]
        var seenPaths = Set<String>()

        for root in roots + appRoots {
            for url in bundleURLs(in: root) {
                let path = url.standardizedFileURL.path
                guard seenPaths.insert(path).inserted, let format = format(for: url) else { continue }

                guard (format == .app) == appRoots.contains(root), accepts(format, in: root) else { continue }
                let info = bundleInfo(at: url)
                let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
                let stem = url.deletingPathExtension().lastPathComponent
                let vendor = vendor(in: info, bundleID: bundleID)
                let entry = Catalog.match(bundleID: bundleID, stem: stem, vendor: vendor)
                let isManager = entry?.id.hasPrefix("manager:") == true
                if format == .app {
                    guard isManager, !bundleID.isEmpty, let entry,
                          entry.bundleIDAliases.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) else { continue }
                } else if isManager { continue }
                let members = declaredMembers(at: url, info: info, format: format)

                let bundle = InstalledBundle(
                    url: url,
                    format: format,
                    version: version(in: info, entry: entry, format: format),
                    bundleID: bundleID,
                    members: members.isEmpty ? [stem] : members,
                    removalBlock: removalBlock(
                        stem: stem,
                        bundleID: bundleID,
                        format: format,
                        info: info,
                        entry: entry,
                        members: members
                    ),
                    identity: FileIdentity.read(url),
                    airwindowsReference: AirwindowsReference.match(bundleID: bundleID, format: format, bundleURL: url)
                )
                let key = entry?.id ?? "unknown:\(format.rawValue):\(bundleID.isEmpty ? path : bundleID + ":" + stem)"
                let old = products[key]
                products[key] = Product(
                    id: key,
                    name: entry?.name ?? stem,
                    vendor: entry?.vendor ?? vendor,
                    entry: entry,
                    bundles: (old?.bundles ?? []) + [bundle],
                    isManager: isManager
                )
            }
        }
        return products.values.sorted {
            $0.isManager != $1.isManager ? !$0.isManager :
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func bundleURLs(in root: URL) -> [URL] {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue,
              !isSymbolicLink(root) else { return [] }
        guard let enumerator = manager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator {
            if isSymbolicLink(url) {
                enumerator.skipDescendants()
                continue
            }
            if format(for: url) != nil {
                result.append(url)
                enumerator.skipDescendants()
            }
        }
        return result
    }

    private static func format(for url: URL) -> PluginFormat? {
        switch url.pathExtension.lowercased() {
        case "component": return .au
        case "vst": return .vst2
        case "vst3": return .vst3
        case "aaxplugin": return .aax
        case "clap": return .clap
        case "app": return .app
        default: return nil
        }
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private static func bundleInfo(at url: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let value = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let info = value as? [String: Any] else { return [:] }
        return info
    }

    private static func version(in info: [String: Any], entry: CatalogEntry?, format: PluginFormat) -> String? {
        let raw = [info["CFBundleShortVersionString"], info["CFBundleVersion"]]
            .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard var version = raw else {
            let versions = Set((info["AudioComponents"] as? [[String: Any]] ?? []).compactMap { $0["version"] as? Int })
            return versions.count == 1 ? versions.first.map(unpackAudioVersion) : nil
        }
        let lowerID = (info["CFBundleIdentifier"] as? String ?? "").lowercased()
        if (entry?.vendor == "Arturia" || lowerID.contains("arturia")), format == .au, let packed = Int(version) {
            return unpackAudioVersion(packed)
        }
        if entry?.name == "Repro" { version = String(version.drop { $0 == "V" || $0 == "v" }) }
        if (entry?.vendor == "Soundtoys" || lowerID.contains("soundtoys")),
           let match = version.range(of: #"^[0-9]+(?:\.[0-9]+){2}"#, options: .regularExpression) {
            return String(version[match])
        }
        if (entry?.vendor == "Sonnox" || lowerID.contains("sonnox")),
           let match = version.range(of: #"^[0-9]+(?:\.[0-9]+)+"#, options: .regularExpression) {
            return String(version[match])
        }
        return version
    }

    private static func unpackAudioVersion(_ value: Int) -> String {
        "\(value >> 16).\((value >> 8) & 0xff).\(value & 0xff)"
    }

    private static func vendor(in info: [String: Any], bundleID: String) -> String {
        if let name = (info["AudioComponents"] as? [[String: Any]])?.first?["name"] as? String,
           let separator = name.firstIndex(of: ":") { return String(name[..<separator]) }
        return bundleID.split(separator: ".").dropFirst().first.map(String.init) ?? "メーカー不明"
    }

    private static func declaredMembers(at url: URL, info: [String: Any], format: PluginFormat) -> [String] {
        if format == .au {
            let entries = info["AudioComponents"] as? [[String: Any]] ?? []
            let names = entries.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
            return names.count == entries.count ? Set(names).sorted() : []
        }
        guard format == .vst3 else { return [] }
        for relative in ["Contents/Resources/moduleinfo.json", "Contents/moduleinfo.json"] {
            let file = url.appendingPathComponent(relative)
            guard let data = try? Data(contentsOf: file),
                  let manifest = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any],
                  let classes = manifest["Classes"] as? [[String: Any]] else { continue }
            let effects = classes.filter { $0["Category"] as? String == "Audio Module Class" }
            let names = effects.compactMap { $0["Name"] as? String }.filter { !$0.isEmpty }
            if names.count == effects.count && !names.isEmpty { return Set(names).sorted() }
        }
        return []
    }

    static func removalBlock(at url: URL, format: PluginFormat) -> String? {
        let info = bundleInfo(at: url)
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
        let stem = url.deletingPathExtension().lastPathComponent
        let entry = Catalog.match(bundleID: bundleID, stem: stem, vendor: vendor(in: info, bundleID: bundleID))
        let members = declaredMembers(at: url, info: info, format: format)
        return removalBlock(stem: stem, bundleID: bundleID, format: format, info: info, entry: entry, members: members)
    }

    private static func removalBlock(stem: String, bundleID: String, format: PluginFormat, info: [String: Any],
                                     entry: CatalogEntry?, members: [String]) -> String? {
        guard !info.isEmpty else { return "Info.plistを読み取れないため、実体を確認できません。" }
        if format == .aax || format == .clap,
           !isVerifiedSingleProduct(stem: stem, bundleID: bundleID, format: format, info: info,
                                    entry: entry) {
            return "バンドルに含まれる製品範囲を確認できないため、メーカーの管理ツールを利用してください。"
        }
        let identifier = (stem + " " + bundleID).lowercased()
        if members.isEmpty && identifier.contains("shell") {
            return "共有シェルが提供する全製品を確認できません。メーカーの管理ツールを利用してください。"
        }
        return nil
    }

    private static func isVerifiedSingleProduct(stem: String, bundleID: String, format: PluginFormat,
                                                info: [String: Any], entry: CatalogEntry?) -> Bool {
        if format == .aax {
            if bundleID == "com.u-he.Diva.aax" && entry?.id == "uhe:diva" { return true }
            if fabFilterAAXIDs.contains(bundleID), normalized(stem) == normalized(info["CFBundleName"] as? String ?? "") {
                return true
            }
            let executable = info["CFBundleExecutable"] as? String ?? ""
            return entry?.vendor.caseInsensitiveCompare("Arturia") == .orderedSame
                && normalized(bundleID) == normalized("com.arturia.aax." + stem)
                && normalized(stem) == normalized(executable)
        }
        return format == .clap && verifiedCLAPIDs.contains(bundleID)
    }

    private static func normalized(_ value: String) -> String {
        value.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined().lowercased()
    }

    /// Locally identified FabFilter AAX bundles that package a single product and generation.
    private static let fabFilterAAXIDs: Set<String> = [
        "com.fabfilter.Micro.AAX.1", "com.fabfilter.One.AAX.3", "com.fabfilter.Pro-C.AAX.2",
        "com.fabfilter.Pro-DS.AAX.1", "com.fabfilter.Pro-G.AAX.1", "com.fabfilter.Pro-L.AAX.2",
        "com.fabfilter.Pro-MB.AAX.1", "com.fabfilter.Pro-Q.AAX.3", "com.fabfilter.Pro-Q.AAX.4",
        "com.fabfilter.Pro-R.AAX.1", "com.fabfilter.Saturn.AAX.2", "com.fabfilter.Simplon.AAX.1",
        "com.fabfilter.Timeless.AAX.3", "com.fabfilter.Twin.AAX.2", "com.fabfilter.Volcano.AAX.3"
    ]

    private static let verifiedCLAPIDs: Set<String> = ["com.fabfilter.Pro-Q.Clap.3", "com.u-he.Diva.clap"]
}

import Foundation

struct CatalogEntry: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let vendor: String
    let sourceURL: URL?
    let actionURL: URL?
    let managerName: String?
    let bundleIDAliases: [String]
    let stemAliases: [String]
    let parser: String?
    let vst2Maximum: String?
    /// Formats whose version is confirmed to be comparable with this entry's official release.
    /// AAX and CLAP are opt-in because their bundle version fields are not universally product versions.
    let confirmedComparableFormats: [String]?

    func supportsReleaseComparison(format: String) -> Bool {
        guard format == "AAX" || format == "CLAP" else { return true }
        return confirmedComparableFormats?.contains(format) == true
    }
}

struct ReleaseInfo: Codable, Hashable {
    var version: String?
    var checked: Date?
    var reason: String?
    var stale = false
    var attempted: Date?
    var source: URL?
}

enum Catalog {
    static let entries: [CatalogEntry] = {
        let url = Bundle.main.url(forResource: "catalog", withExtension: "json")
            ?? Bundle.module.url(forResource: "catalog", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([CatalogEntry].self, from: data) else { return [] }
        return entries
    }()

    private static let byBundleID = Dictionary(grouping: entries.flatMap { entry in
        entry.bundleIDAliases.map { ($0.lowercased(), entry) }
    }, by: { $0.0 })
    private static let byStem = Dictionary(grouping: entries.flatMap { entry in
        Set(entry.stemAliases + [entry.name]).map { ($0.lowercased(), entry) }
    }, by: { $0.0 })

    static func match(bundleID: String, stem: String, vendor: String) -> CatalogEntry? {
        let qualified = byBundleID[bundleID.lowercased()]?.map { $0.1 } ?? []
        let exact = Set(qualified)
        if exact.count == 1 { return exact.first }
        let matches = Set((byStem[stem.lowercased()] ?? []).map { $0.1 }.filter { entry in
            if !exact.isEmpty { return exact.contains(entry) }
            return entry.vendor.caseInsensitiveCompare(vendor) == .orderedSame
        })
        return matches.count == 1 ? matches.first : nil
    }

    private static let cacheURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MyPluginManager/releases-v1.json")
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()

    static func cached() -> [String: ReleaseInfo] {
        guard let data = try? Data(contentsOf: cacheURL) else { return [:] }
        return (try? JSONDecoder().decode([String: ReleaseInfo].self, from: data)) ?? [:]
    }

    static func refresh(ids: Set<String>, force: Bool,
                        onProgress: @escaping ([String: ReleaseInfo]) async -> Void = { _ in }) async -> [String: ReleaseInfo] {
        var results = cached()
        let active = entries.filter { ids.contains($0.id) && $0.parser != nil && $0.sourceURL != nil }
        let groups = Dictionary(grouping: active, by: { $0.sourceURL! }).filter { url, entries in
            force || entries.contains { entry in
                guard let prior = results[entry.id], prior.source == url, let attempted = prior.attempted else { return true }
                return Date().timeIntervalSince(attempted) >= 86_400
            }
        }
        var pending = groups.makeIterator()
        await withTaskGroup(of: [String: ReleaseInfo].self) { tasks in
            func enqueue() {
                guard let (url, group) = pending.next() else { return }
                let previous = results
                tasks.addTask { await query(url: url, entries: group, prior: previous) }
            }
            for _ in 0..<min(6, groups.count) { enqueue() }
            while let part = await tasks.next() {
                results.merge(part) { _, new in new }
                enqueue()
                await onProgress(part)
            }
        }
        if !groups.isEmpty {
            do {
                try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(results).write(to: cacheURL, options: .atomic)
            } catch { NSLog("MyPluginManager: 公式版キャッシュの保存失敗 %@", error.localizedDescription) }
        }
        return results
    }

    private static func query(url: URL, entries: [CatalogEntry], prior: [String: ReleaseInfo]) async -> [String: ReleaseInfo] {
        let date = Date()
        var body: String?
        var failure = "公式ページで対象製品・世代のMac版を特定できませんでした。"
        do {
            let (data, response) = try await session.data(from: url)
            if let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) {
                body = String(data: data, encoding: .utf8)
            } else { failure = "公式ページから有効な応答がありませんでした。" }
        } catch { failure = "取得失敗 · " + error.localizedDescription }
        var result: [String: ReleaseInfo] = [:]
        for entry in entries {
            if let body, let version = parse(html: body, entry: entry) {
                result[entry.id] = ReleaseInfo(version: version, checked: date, attempted: date, source: url)
            } else {
                let old = prior[entry.id].flatMap { $0.source == url ? $0 : nil }
                result[entry.id] = ReleaseInfo(version: old?.version, checked: old?.checked, reason: failure,
                                               stale: old?.version != nil, attempted: date, source: url)
            }
        }
        return result
    }

    static func version(for entry: CatalogEntry, format: String, release: ReleaseInfo) -> String? {
        guard let v = release.version, entry.parser != nil else { return nil }
        guard entry.supportsReleaseComparison(format: format) else { return nil }
        if entry.parser == "arturia" && (format == "AU" || format == "App") {
            return v.split(separator: ".").prefix(3).joined(separator: ".")
        }
        if format == "VST2", let limit = entry.vst2Maximum, v.compare(limit, options: .numeric) == .orderedDescending {
            return limit
        }
        return v
    }

    static func parse(html: String, entry: CatalogEntry) -> String? {
        switch entry.parser {
        case "airwindows-consolidated":
            return consolidatedVersion(release: html)
        case "uhe":
            let slug = NSRegularExpression.escapedPattern(for: entry.name.lowercased())
            let article = first(#"<article\b[^>]*\bid=["']?prod:"# + slug + #"\b[^>]*>(.*?)</article>"#, html)
            return article.flatMap { first(#"Downloads\s*\(v([0-9.]+)\)"#, $0) }
        case "fabfilter-proq3":
            return first(#"\bid="Pro-Q-(3\.\d+)""#, html)
        case "fabfilter-proq4":
            return first(#">Download\s+FabFilter\s+Pro-Q\s+4</h2>\s*<p>[^<]*<br\s*/?>\s*(4\.\d+)\s*(?:&mdash;|—)"#, html)
        case "ssl":
            let names = ["SSL 360 Link Bus Compressor": "360 Link Bus Comp", "SSL Native Bus Compressor 2": "Bus Compressor 2",
                         "SSL Native Channel Strip 2": "Channel Strip 2"]
            let name = names[entry.name] ?? String(entry.name.dropFirst(4))
            guard let json = try? JSONSerialization.jsonObject(with: Data(html.utf8)) as? [String: Any],
                  let article = json["article"] as? [String: Any], let body = article["body"] as? String else { return nil }
            return first(#">\s*"# + NSRegularExpression.escapedPattern(for: name) + #"\s+v([0-9.]+)\s*<"#, body)
        case "arturia":
            let prefix = NSRegularExpression.escapedPattern(for: entry.name.replacingOccurrences(of: " ", with: "_"))
            let filename = prefix + #"__([0-9]+_[0-9]+_[0-9]+_[0-9]+)\.pkg"#
            if entry.name == "SEM V2" {
                // The resources page's current visible installer is V3. Only the
                // explicitly named V2 macOS installers in its archive apply.
                return captures(filename, html).map { $0.replacingOccurrences(of: "_", with: ".") }
                    .max { $0.compare($1, options: .numeric) == .orderedAscending }
            }
            return first(#"href="[^"]*/soft/"# + filename + "\"", html)?.replacingOccurrences(of: "_", with: ".")
        case "native-access":
            return first(#"Official update status\s*[-–]\s*Native Access\s*\(current version:\s*([0-9.]+)\)"#, html)
        case "audit":
            return entry.sourceURL.flatMap { AuditParsers.version(html: html, name: entry.name, url: $0) }
        default: return nil
        }
    }

    private static func consolidatedVersion(release: String) -> String? {
        struct Release: Decodable {
            struct Asset: Decodable { let name: String }
            let tag_name: String
            let draft: Bool
            let assets: [Asset]
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: Data(release.utf8)),
              release.tag_name == "DAWPlugin", !release.draft else { return nil }
        let pattern = #"^airwindows-consolidated-macOS-(\d{4}-\d{2}-\d{2})-[a-f0-9]{7,40}\.dmg$"#
        let days = Set(release.assets.compactMap { first(pattern, $0.name) })
        guard days.count == 1, let day = days.first else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withFullDate]
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        guard let date = iso.date(from: day), iso.string(from: date) == day else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = iso.timeZone
        guard let ordinal = calendar.ordinality(of: .day, in: .year, for: date) else { return nil }
        // airwin2rack's CMake project version is 1.YEAR.(strftime("%j") + 1).
        return "1.\(calendar.component(.year, from: date)).\(ordinal + 1)"
    }

    private static func first(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func captures(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}

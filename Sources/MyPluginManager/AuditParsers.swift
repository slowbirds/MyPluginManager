import Foundation

/// Each rule is tied to a particular official document, product and release field.
/// An unrelated number elsewhere on a page must never become an update.
enum AuditParsers {
    private struct Rule {
        let path: String
        let host: String
        let pattern: String
        init(_ host: String, _ path: String, _ pattern: String) {
            self.host = host
            self.path = path
            self.pattern = pattern
        }
    }
    private static let v = #"([0-9]+(?:\.[0-9]+){1,3})(?![.0-9A-Za-z])"#
    private static let rules: [String: Rule] = {
        var rows: [String: Rule] = [:]
        for (name, slug) in [("Pulsar 1178","comp-1178"), ("Pulsar MP-EQ","mp-eq"), ("Pulsar VM-Comp","vm-comp")] {
            rows[name] = Rule("pulsar.audio", "/" + slug, "Installer for Mac Pulsar " + String(name.dropFirst(7)) + " " + v + " Mac")
        }
        for name in ["Relab Color Drive", "Maselec MEA-2"] {
            rows[name] = Rule("relabdevelopment.com", "/downloads", name + #" Version Operating system.{0,100}?Download "# + v + #" Mac(?:OS|\s+10)"#)
        }
        for name in ["Valves", "Springs"] {
            rows[name] = Rule("audiothing.net", "/effects/" + name.lowercased(), #"Changelog\s*[+]?\s*v"# + v + #" \d{4}/\d\d/"#)
        }
        rows["XO"] = Rule("xlnaudio.com","/release_notes", "Release Date XO " + v)
        rows["RC-20 Retro Color"] = Rule("xlnaudio.com","/release_notes", #"RC-20 Retro Color v1 (1(?:\.\d+){1,3}) "#)
        for name in ["Material Comp", "Model N Channel"] {
            rows[name] = Rule("voosteq.com","/support", name + #" \(v"# + v + #"\) Mac"#)
        }
        for (name, prefix) in [("P450 MDN EQ","P450"), ("P455 MDN Sidecar","P455")] {
            rows[name] = Rule("pulsarmodular.com","/product/p455-mdn-sidecar", prefix + #" installers\s*[·•]\s*v"# + v + #" Mac(?:OS|\s+10)"#)
        }
        for name in ["EchoBoy", "EchoBoyJr", "EchoBoy Jr"] {
            rows[name] = Rule("soundtoys.com","/release-log", #"Release Log Soundtoys "# + v + " Update")
        }
        for (name, slug) in [
            ("bx_console Focusrite SC","bx_console-focusrite-sc"), ("bx_masterdesk Classic","bx_masterdesk-classic"),
            ("bx_greenscreamer","bx_greenscreamer"), ("bx_subfilter","bx_subfilter"), ("Ampeg SVTVR Classic","svt-vr-classic"),
            ("SPL Free Ranger","free-ranger"), ("Shadow Hills Mastering Compressor","mastering-compressor"), ("TBTECH Kirchhoff-EQ","kirchhoff-eq")
        ] {
            rows[name] = Rule("plugin-alliance.com","/products/" + slug, #"Changelog.{0,135}?Version "# + v + #" \("#)
        }
        rows["Avalon VT-747SP"] = Rule("kazrog-knowledge-bas.instantdocsbase.com","/help/avalon-vt-747sp-version-history",
                                       #"Avalon VT-747SP - Version History.{0,100}?Version "# + v + #"\s*[-–]"#)
        rows["Spring"] = Rule("eventideaudio.com","/downloads", #"Spring Installer \(Mac 64-bit\) Version "# + v)
        rows["Kelvin"] = Rule("toneprojects.com","/kelvin-tone-shaper.html","Current version: " + v)
        rows["Limitless"] = Rule("dmgaudio.com","/products_limitless.php","Current version: v" + v)
        rows["mvMeter2"] = Rule("tbproaudio.de","/products/mvmeter2","Details Version: " + v + " Last update")
        rows["Mariana"] = Rule("software.moogmusic.com","/softwareUpdate/mariana","Mariana Bass Synthesizer macOS All Formats v" + v)
        rows["MNDALA 2"] = Rule("shop.mntra.io","/engine", "Mac Windows v" + v + #"\s*[·•]"#)
        rows["TRIBE Core"] = Rule("tribeinstruments.com","/tribe-core","Latest Version " + v + " Changelog")
        rows["TRIBE Hub"] = Rule("tribeinstruments.com","/tribe-hub","Latest Version " + v + " Changelog")
        rows["TRIBE Player 2"] = Rule("tribeinstruments.com","/tribe-player-2-changelog","Tribe Player 2 Changelog " + v)
        rows["SubLabXL"] = Rule("futureaudioworkshop.com","/blog","New SubLab XL Update: " + v)
        rows["Kontakt 8"] = Rule("community.native-instruments.com","/discussion/39/", #"Kontakt \(current version:\s*(8(?:\.\d+){1,3})\)"#)
        rows["Insight 2"] = Rule("izotope.com","/pages/release-notes/insight", #"Insight 2 Release Notes Version (2(?:\.\d+){1,3}) released"#)
        rows["Tonal Balance Control 2"] = Rule("izotope.com","/pages/release-notes/tonal-balance-control", #"Version (2(?:\.\d+){1,3}) released"#)
        for name in ["RX 9","Ozone 11"] {
            rows[name] = Rule("izotope.com","/pages/legacy-products", name + #" Advanced Download for Mac \| Download for Windows Version: "# + v)
        }
        return rows
    }()

    static func supports(name: String) -> Bool {
        rules[name] != nil || name == "Oxford Inflator" || name == "Sonnox ListenHub"
    }

    static func version(html: String, name: String, url: URL) -> String? {
        if name == "Oxford Inflator" || name == "Sonnox ListenHub" {
            guard url.host == "sonnox-installers.sonnox.workers.dev",
                  let releases = try? JSONDecoder().decode([SonnoxRelease].self, from: Data(html.utf8)) else { return nil }
            let expected = name == "Oxford Inflator" ? name : "Toolbox ListenHub"
            let versions = Set(releases.filter {
                $0.productName == expected && $0.platform == "macos" && $0.type == "native" && !$0.legacy
            }.map(\.version))
            return versions.count == 1 ? versions.first : nil
        }
        guard let rule = rules[name], url.scheme == "https" else { return nil }
        var host = url.host?.lowercased() ?? ""
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let required = rule.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard host == rule.host, path == required || (name == "Kontakt 8" && path.hasPrefix(required + "/")) else { return nil }
        let plain = html
            .replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1\s*>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&middot;", with: "·").replacingOccurrences(of: "&#183;", with: "·")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: plain, range: NSRange(plain.startIndex..., in: plain)),
              let range = Range(match.range(at: 1), in: plain) else { return nil }
        return String(plain[range])
    }

    private struct SonnoxRelease: Decodable {
        let productName: String
        let platform: String
        let type: String
        let legacy: Bool
        let version: String
    }
}

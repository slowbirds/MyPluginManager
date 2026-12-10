import AppKit
import Carbon

/// Read with lstat. Finder aliases, symlinks and paths outside the scanned roots
/// are never followed by the removal workflow.
struct FileIdentity: Equatable {
    let device: dev_t
    let inode: ino_t
    let created: Int
    let createdNS: Int
    let changed: Int
    let changedNS: Int
    let plistInode: ino_t
    let plistChanged: Int
    let plistChangedNS: Int

    static func read(_ url: URL) -> FileIdentity? {
        var dir = stat(), info = stat()
        guard lstat(url.path, &dir) == 0, (dir.st_mode & S_IFMT) == S_IFDIR else { return nil }
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard lstat(plist.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        return FileIdentity(device: dir.st_dev, inode: dir.st_ino,
                            created: dir.st_birthtimespec.tv_sec, createdNS: dir.st_birthtimespec.tv_nsec,
                            changed: dir.st_ctimespec.tv_sec, changedNS: dir.st_ctimespec.tv_nsec,
                            plistInode: info.st_ino, plistChanged: info.st_ctimespec.tv_sec,
                            plistChangedNS: info.st_ctimespec.tv_nsec)
    }
}

struct TrashTarget: Identifiable {
    let url: URL
    let format: PluginFormat
    let identity: FileIdentity?
    let block: String?
    var id: String { url.path }
}

enum TrashStatus: String { case moved = "移動済み", skipped = "保留", cancelled = "取消", failed = "失敗" }
struct TrashResult: Identifiable {
    let target: TrashTarget
    let status: TrashStatus
    let detail: String
    var id: String { target.id }
}

struct FinderTrashOutcome {
    let moved: [URL]
    let error: NSError?
}

enum Removal {
    static func issue(_ target: TrashTarget, roots: [URL]) -> String? {
        if let block = target.block { return block }
        let path = target.url.standardizedFileURL
        let suffixes: [PluginFormat: String] = [
            .au: "component", .vst2: "vst", .vst3: "vst3", .clap: "clap", .aax: "aaxplugin"
        ]
        guard let suffix = suffixes[target.format], path.pathExtension.lowercased() == suffix,
              path.path == target.url.path, path.resolvingSymlinksInPath().path == path.path,
              let root = roots.first(where: { path.path.hasPrefix($0.standardizedFileURL.path + "/") }),
              Inventory.accepts(target.format, in: root)
        else { return "標準フォルダ内の実体として確認できません。" }
        var parent = path.deletingLastPathComponent()
        while parent.path != root.standardizedFileURL.path {
            if ["app", "component", "vst", "vst3", "aaxplugin", "clap", "bundle", "framework", "appex"].contains(parent.pathExtension.lowercased()) {
                return "別のバンドルに含まれています。"
            }
            parent.deleteLastPathComponent()
        }
        guard let expected = target.identity, FileIdentity.read(path) == expected else {
            return "スキャン後に実体が変更されたか、読み取れません。"
        }
        if (target.format == .aax || target.format == .clap),
           let block = Inventory.removalBlock(at: path, format: target.format) { return block }
        return nil
    }

    @MainActor
    static func execute(_ targets: [TrashTarget], roots: [URL],
                        move: (URL) throws -> Void = trash,
                        protectedMove: ([URL]) -> FinderTrashOutcome = finderTrash) -> [TrashResult] {
        var results: [TrashResult?] = []
        var seen = Set<String>()
        var protected: [(index: Int, target: TrashTarget)] = []
        for target in targets where seen.insert(target.id).inserted {
            let index = results.count
            results.append(nil)
            let issue = issue(target, roots: roots)
            if let issue {
                results[index] = .init(target: target, status: .skipped, detail: issue)
                continue
            }
            do {
                if isParentWritable(target.url) {
                    try move(target.url)
                    results[index] = .init(target: target, status: .moved, detail: "ゴミ箱に移動しました。")
                } else {
                    protected.append((index, target))
                }
            } catch let error as NSError {
                if isPermissionError(error) {
                    protected.append((index, target))
                } else {
                    results[index] = .init(target: target, status: isCancellation(error) ? .cancelled : .failed,
                                           detail: error.localizedDescription)
                }
            }
        }

        let current: [(index: Int, target: TrashTarget)] = protected.compactMap { entry -> (index: Int, target: TrashTarget)? in
            guard let problem = issue(entry.target, roots: roots) else { return entry }
            results[entry.index] = .init(target: entry.target, status: .skipped, detail: problem)
            return nil
        }
        guard !current.isEmpty else { return results.compactMap { $0 } }

        let outcome = protectedMove(current.map(\.target.url))
        for entry in current {
            var source = stat()
            let sourceExists = lstat(entry.target.url.path, &source) == 0
            let sourceGone = !sourceExists && errno == ENOENT
            let identityConfirmed = outcome.moved.contains(where: { movedURL in
                FileIdentity.read(movedURL).matchesMovedItem(entry.target.identity)
            })
            if sourceGone && (identityConfirmed || outcome.error == nil) {
                results[entry.index] = .init(target: entry.target, status: .moved, detail: "Finderでゴミ箱への移動を確認しました。")
            } else if sourceExists, let error = outcome.error, isCancellation(error) {
                results[entry.index] = .init(target: entry.target, status: .cancelled, detail: error.localizedDescription)
            } else if !sourceExists {
                results[entry.index] = .init(target: entry.target, status: .failed,
                                               detail: "移動先を確認できないため、結果を確定できませんでした。")
            } else if outcome.error == nil {
                results[entry.index] = .init(target: entry.target, status: .failed,
                                               detail: "Finderの結果を確認できませんでした。")
            } else {
                results[entry.index] = .init(target: entry.target, status: .failed,
                                               detail: outcome.error?.localizedDescription ?? "Finderでゴミ箱に移動できませんでした。")
            }
        }
        return results.compactMap { $0 }
    }

    private static func isPermissionError(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteNoPermissionError)
            || (error.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(error.code))
    }

    private static func isCancellation(_ error: NSError) -> Bool {
        (error.domain == NSOSStatusErrorDomain && error.code == -128)
            || (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError)
    }

    private static func isParentWritable(_ url: URL) -> Bool {
        FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
    }

    static func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    /// Delegate permission-restricted moves to Finder in one user-authorized batch.
    /// Paths are passed as Apple-event descriptors, never as executable script text.
    static func finderTrash(_ urls: [URL]) -> FinderTrashOutcome {
        let script = NSAppleScript(source: """
            on trashplugins(theItems)
                set theAliases to {}
                repeat with theItem in theItems
                    set end of theAliases to (theItem as alias)
                end repeat
                tell application id "com.apple.finder"
                    activate
                    delete theAliases
                end tell
            end trashplugins
            """)
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                                           eventID: AEEventID(kASSubroutineEvent),
                                           targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "trashplugins"), forKeyword: AEKeyword(keyASSubroutineName))
        let args = NSAppleEventDescriptor.list()
        let aliases = NSAppleEventDescriptor.list()
        for (index, url) in urls.enumerated() {
            aliases.insert(NSAppleEventDescriptor(fileURL: url), at: index + 1)
        }
        args.insert(aliases, at: 1)
        event.setParam(args, forKeyword: AEKeyword(keyDirectObject))
        // File references track an item across a same-volume rename, including
        // a Finder-generated name when the Trash already contains a namesake.
        let references = urls.compactMap { ($0 as NSURL).fileReferenceURL() as NSURL? }
        var info: NSDictionary?
        guard script?.executeAppleEvent(event, error: &info) != nil else {
            let moved = references.compactMap(\.filePathURL).filter { url in
                guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                               appropriateFor: url, create: false) else { return false }
                return url.deletingLastPathComponent().standardizedFileURL.path == trash.standardizedFileURL.path
            }
            return .init(moved: moved, error: NSError(domain: NSOSStatusErrorDomain,
                                                     code: info?[NSAppleScript.errorNumber] as? Int ?? -1,
                                                     userInfo: [NSLocalizedDescriptionKey: info?[NSAppleScript.errorMessage] as? String ?? "Finderでゴミ箱に移動できませんでした。"]))
        }
        return .init(moved: [], error: nil)
    }
}

private extension Optional where Wrapped == FileIdentity {
    func matchesMovedItem(_ original: FileIdentity?) -> Bool {
        guard let self, let original else { return false }
        return self.device == original.device && self.inode == original.inode
            && self.created == original.created && self.createdNS == original.createdNS
    }
}

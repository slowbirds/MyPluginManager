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

enum Removal {
    static func issue(_ target: TrashTarget, roots: [URL]) -> String? {
        if let block = target.block { return block }
        let path = target.url.standardizedFileURL
        let suffixes: [PluginFormat: String] = [.au: "component", .vst2: "vst", .vst3: "vst3"]
        guard let suffix = suffixes[target.format], path.pathExtension.lowercased() == suffix,
              path.path == target.url.path, path.resolvingSymlinksInPath().path == path.path,
              let root = roots.first(where: { path.path.hasPrefix($0.standardizedFileURL.path + "/") })
        else { return "標準フォルダ内の実体として確認できません。" }
        var parent = path.deletingLastPathComponent()
        while parent.path != root.standardizedFileURL.path {
            if ["app", "component", "vst", "vst3", "bundle", "framework", "appex"].contains(parent.pathExtension.lowercased()) {
                return "別のバンドルに含まれています。"
            }
            parent.deleteLastPathComponent()
        }
        guard let expected = target.identity, FileIdentity.read(path) == expected else {
            return "スキャン後に実体が変更されたか、読み取れません。"
        }
        return nil
    }

    @MainActor
    static func execute(_ targets: [TrashTarget], roots: [URL],
                        move: (URL) throws -> Void = trash,
                        protectedMove: (URL) throws -> Void = finderTrash) -> [TrashResult] {
        var results: [TrashResult] = []
        var seen = Set<String>()
        var cancelled = false
        for target in targets where seen.insert(target.id).inserted {
            let issue = issue(target, roots: roots)
            if cancelled || issue != nil {
                results.append(.init(target: target, status: .skipped, detail: issue ?? "操作を取り消したため未処理"))
                continue
            }
            do {
                do { try move(target.url) }
                catch let error as NSError where isPermissionError(error) {
                    if let problem = self.issue(target, roots: roots) {
                        results.append(.init(target: target, status: .skipped, detail: problem))
                        continue
                    }
                    try protectedMove(target.url)
                }
                results.append(.init(target: target, status: .moved, detail: "ゴミ箱に移動しました。"))
            } catch let error as NSError {
                cancelled = (error.domain == NSOSStatusErrorDomain && error.code == -128)
                    || (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError)
                results.append(.init(target: target, status: cancelled ? .cancelled : .failed, detail: error.localizedDescription))
            }
        }
        return results
    }

    private static func isPermissionError(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteNoPermissionError)
            || (error.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(error.code))
    }

    static func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    /// Delegate a permission-restricted move to Finder. Pass user-controlled paths
    /// as Apple-event data, never as executable script text.
    static func finderTrash(_ url: URL) throws {
        let script = NSAppleScript(source: """
            on trashplugin(thePath)
                set theItem to POSIX file thePath as alias
                tell application id "com.apple.finder" to delete theItem
            end trashplugin
            """)
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                                           eventID: AEEventID(kASSubroutineEvent),
                                           targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "trashplugin"), forKeyword: AEKeyword(keyASSubroutineName))
        let args = NSAppleEventDescriptor.list()
        args.insert(NSAppleEventDescriptor(string: url.path), at: 1)
        event.setParam(args, forKeyword: AEKeyword(keyDirectObject))
        var info: NSDictionary?
        guard script?.executeAppleEvent(event, error: &info) != nil else {
            throw NSError(domain: NSOSStatusErrorDomain, code: info?[NSAppleScript.errorNumber] as? Int ?? -1,
                          userInfo: [NSLocalizedDescriptionKey: info?[NSAppleScript.errorMessage] as? String ?? "Finderでゴミ箱に移動できませんでした。"])
        }
    }
}

import Foundation

enum AppScanner {
    private static let feedKeys = ["SUFeedURL", "SparkleFeedURL", "LSUpdateURL",
                                   "UpdateURL", "AppUpdateURL", "SUUpdateURL"]

    static func scan() -> [InstalledApp] {
        let fm = FileManager.default
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        var apps: [InstalledApp] = []
        var seen = Set<String>()

        for dir in dirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let path = dir + "/" + entry
                let plistPath = path + "/Contents/Info.plist"
                guard let plist = readPlist(plistPath) else { continue }
                let bundleId = plist["CFBundleIdentifier"] as? String ?? entry
                if seen.contains(bundleId) { continue }
                seen.insert(bundleId)
                let name = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
                    ?? String(entry.dropLast(4))
                let version = plist["CFBundleShortVersionString"] as? String ?? "0"
                let build = plist["CFBundleVersion"] as? String ?? ""

                // 主 Info.plist + .app 内所有 Info.plist（子框架/Resources）找更新地址
                var feeds: [String] = []
                for key in feedKeys {
                    if let v = plist[key] as? String, v.hasPrefix("http") { feeds.append(v) }
                }
                feeds.append(contentsOf: nestedFeedURLs(appPath: path))
                var seenFeeds = Set<String>()
                feeds = feeds.filter { seenFeeds.insert($0).inserted }

                apps.append(InstalledApp(
                    name: name, bundleId: bundleId, version: version, build: build,
                    path: path, feedURL: feeds.first, feedURLs: feeds,
                    electronGitHubRepo: electronRepo(appPath: path)))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func readPlist(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    /// 扫描 .app 内嵌套的 Info.plist（Frameworks/Helpers/Resources），深度受限避免太慢
    private static func nestedFeedURLs(appPath: String) -> [String] {
        let fm = FileManager.default
        var found: [String] = []
        let roots = ["/Contents/Frameworks", "/Contents/Helpers",
                     "/Contents/Resources", "/Contents/Library", "/Contents/PlugIns"]
        for root in roots {
            let base = appPath + root
            guard let enumerator = fm.enumerator(atPath: base) else { continue }
            var count = 0
            for case let rel as String in enumerator {
                if rel.components(separatedBy: "/").count > 6 { enumerator.skipDescendants(); continue }
                guard rel.hasSuffix("Info.plist") else { continue }
                count += 1
                if count > 40 { break }
                guard let plist = readPlist(base + "/" + rel) else { continue }
                for key in feedKeys {
                    if let v = plist[key] as? String, v.hasPrefix("http") { found.append(v) }
                }
            }
        }
        return found
    }

    /// Electron App 的 app-update.yml：provider github 时提取 owner/repo
    private static func electronRepo(appPath: String) -> String? {
        let candidates = ["/Contents/Resources/app-update.yml",
                          "/Contents/Resources/app-update.yaml"]
        for rel in candidates {
            guard let text = try? String(contentsOfFile: appPath + rel, encoding: .utf8) else { continue }
            var owner: String?, repo: String?, isGitHub = false
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                    .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
                guard parts.count == 2 else { continue }
                switch parts[0] {
                case "provider": isGitHub = parts[1] == "github"
                case "owner": owner = parts[1]
                case "repo": repo = parts[1]
                default: break
                }
            }
            if isGitHub, let owner, let repo { return "\(owner)/\(repo)" }
        }
        return nil
    }
}

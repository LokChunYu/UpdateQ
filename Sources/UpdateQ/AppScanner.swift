import Foundation

enum AppScanner {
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
                guard let data = fm.contents(atPath: plistPath),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { continue }
                let bundleId = plist["CFBundleIdentifier"] as? String ?? entry
                if seen.contains(bundleId) { continue }
                seen.insert(bundleId)
                let name = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
                    ?? String(entry.dropLast(4))
                let version = plist["CFBundleShortVersionString"] as? String ?? "0"
                let build = plist["CFBundleVersion"] as? String ?? ""
                let feed = plist["SUFeedURL"] as? String
                apps.append(InstalledApp(name: name, bundleId: bundleId, version: version,
                                         build: build, path: path, feedURL: feed))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

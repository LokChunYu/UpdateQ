import Foundation
import AppKit

enum UpdateSource: String, CaseIterable, Identifiable {
    case appStore = "App Store"
    case sparkle = "Sparkle"
    case github = "GitHub"
    case homebrew = "Homebrew"
    case unknown = "无法检测"
    var id: String { rawValue }
}

enum CheckState: Equatable {
    case pending
    case checking
    case upToDate
    case updateAvailable(latest: String)
    case undetectable
    case failed(String)
}

struct InstalledApp: Identifiable, Hashable {
    var id: String { bundleId + path }
    let name: String
    let bundleId: String
    let version: String
    let build: String
    let path: String
    let feedURL: String?

    var icon: NSImage { NSWorkspace.shared.icon(forFile: path) }
}

struct AppUpdate: Identifiable {
    var id: String { app.id }
    let app: InstalledApp
    var source: UpdateSource = .unknown
    var state: CheckState = .pending
    var latestVersion: String?
    var downloadURL: URL?
    var storeURL: URL?
    var downloading: Bool = false
    var downloadProgress: Double = 0

    var hasUpdate: Bool {
        if case .updateAvailable = state { return true }
        return false
    }
}

enum VersionCompare {
    static let prereleaseMarkers = ["beta", "alpha", "rc", "prerelease", "preview", "dev", "nightly", "snapshot", "canary", "testflight"]

    static func isPrerelease(_ version: String) -> Bool {
        let v = version.lowercased()
        return prereleaseMarkers.contains { v.contains($0) }
    }

    static func normalize(_ version: String) -> [Int] {
        var v = version.trimmingCharacters(in: .whitespaces)
        if v.hasPrefix("v") || v.hasPrefix("V") { v.removeFirst() }
        // 去掉 -beta1、+build 等后缀，只取数字段
        let core = v.split(whereSeparator: { $0 == "-" || $0 == "+" || $0 == "_" }).first.map(String.init) ?? v
        return core.split(separator: ".").map { part in
            Int(part.filter(\.isNumber)) ?? 0
        }
    }

    /// latest > current 时返回 true，正确处理 1.10 > 1.9
    static func isNewer(latest: String, than current: String) -> Bool {
        let a = normalize(latest)
        let b = normalize(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

struct Recipe: Codable {
    let bundleId: String
    let github: String?   // owner/repo
    let cask: String?     // Homebrew cask token
    let homepage: String?
}

enum Recipes {
    static let all: [Recipe] = load()
    static let byBundleId: [String: Recipe] = Dictionary(uniqueKeysWithValues: all.map { ($0.bundleId, $0) })

    private static func load() -> [Recipe] {
        guard let url = Bundle.module.url(forResource: "recipes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let recipes = try? JSONDecoder().decode([Recipe].self, from: data)
        else { return [] }
        return recipes
    }
}

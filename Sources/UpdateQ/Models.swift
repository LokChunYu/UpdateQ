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
    // 内嵌数据：不依赖 Bundle.module 资源包，避免组装 .app 时资源缺失导致启动崩溃
    static let all: [Recipe] = [
        Recipe(bundleId: "com.colliderli.iina", github: "iina/iina", cask: "iina", homepage: nil),
        Recipe(bundleId: "io.github.clash-verge-rev.clash-verge-rev", github: "clash-verge-rev/clash-verge-rev", cask: "clash-verge-rev", homepage: nil),
        Recipe(bundleId: "com.github.xxyzz.Latest", github: "mangerlahn/Latest", cask: "latest", homepage: nil),
        Recipe(bundleId: "net.freemacsoft.AppCleaner", github: nil, cask: "appcleaner", homepage: "https://freemacsoft.net/appcleaner/"),
        Recipe(bundleId: "com.google.Chrome", github: nil, cask: "google-chrome", homepage: nil),
        Recipe(bundleId: "org.mozilla.firefox", github: nil, cask: "firefox", homepage: nil),
        Recipe(bundleId: "com.microsoft.VSCode", github: nil, cask: "visual-studio-code", homepage: nil),
        Recipe(bundleId: "com.todesktop.230313mzl4w4u92", github: nil, cask: "cursor", homepage: nil),
        Recipe(bundleId: "com.spotify.client", github: nil, cask: "spotify", homepage: nil),
        Recipe(bundleId: "com.tencent.xinWeChat", github: nil, cask: "wechat", homepage: nil),
        Recipe(bundleId: "com.tencent.qq", github: nil, cask: "qq", homepage: nil),
        Recipe(bundleId: "ru.keepcoder.Telegram", github: "telegramdesktop/tdesktop", cask: "telegram", homepage: nil),
        Recipe(bundleId: "org.telegram.desktop", github: nil, cask: "telegram-desktop", homepage: nil),
        Recipe(bundleId: "com.electron.lark", github: nil, cask: "feishu", homepage: nil),
        Recipe(bundleId: "com.bytedance.macos.feishu", github: nil, cask: "feishu", homepage: nil),
        Recipe(bundleId: "com.alibaba.DingTalkMac", github: nil, cask: "dingtalk", homepage: nil),
        Recipe(bundleId: "com.netease.163music", github: nil, cask: "neteasemusic", homepage: nil),
        Recipe(bundleId: "com.sublimetext.4", github: nil, cask: "sublime-text", homepage: nil),
        Recipe(bundleId: "com.googlecode.iterm2", github: "gnachman/iTerm2", cask: "iterm2", homepage: nil),
        Recipe(bundleId: "dev.warp.Warp-Stable", github: nil, cask: "warp", homepage: nil),
        Recipe(bundleId: "com.figma.Desktop", github: nil, cask: "figma", homepage: nil),
        Recipe(bundleId: "com.docker.docker", github: nil, cask: "docker", homepage: nil),
        Recipe(bundleId: "com.obsproject.obs-studio", github: "obsproject/obs-studio", cask: "obs", homepage: nil),
        Recipe(bundleId: "org.videolan.vlc", github: nil, cask: "vlc", homepage: nil),
        Recipe(bundleId: "com.adobe.Photoshop", github: nil, cask: "adobe-creative-cloud", homepage: nil),
        Recipe(bundleId: "com.jetbrains.intellij", github: nil, cask: "intellij-idea", homepage: nil),
        Recipe(bundleId: "com.postmanlabs.mac", github: nil, cask: "postman", homepage: nil),
        Recipe(bundleId: "md.obsidian", github: "obsidianmd/obsidian-releases", cask: "obsidian", homepage: nil),
        Recipe(bundleId: "com.raycast.macos", github: nil, cask: "raycast", homepage: nil),
        Recipe(bundleId: "com.1password.1password", github: nil, cask: "1password", homepage: nil),
    ]
    static let byBundleId: [String: Recipe] = Dictionary(all.map { ($0.bundleId, $0) }, uniquingKeysWith: { first, _ in first })
}

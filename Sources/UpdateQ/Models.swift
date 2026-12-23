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
    var feedURLs: [String] = []
    var electronGitHubRepo: String? = nil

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
    static let prereleaseMarkers = ["beta", "alpha", "prerelease", "pre-release", "preview", "nightly", "snapshot", "canary", "testflight", "build", "dev", "rc"]

    static func isPrerelease(_ version: String) -> Bool {
        let v = version.lowercased()
        // 长标记直接包含判断；短标记（rc/dev）要求前后是非字母，避免误伤正常词
        for marker in prereleaseMarkers {
            if marker.count > 3 {
                if v.contains(marker) { return true }
            } else if v.range(of: "(?<![a-z])" + marker + "(?![a-z])", options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    /// 候选版本是否只是 build 号（如 "4068"），与带点的正式版本号不可比
    static func isBuildOnly(_ version: String, comparedTo current: String) -> Bool {
        let v = version.trimmingCharacters(in: .whitespaces)
        return !v.contains(".") && current.contains(".") && Int(v.filter(\.isNumber)) != nil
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

struct Recipe {
    let bundleId: String
    var name: String? = nil          // App 显示名（bundleId 对不上时按名匹配）
    let github: String?              // owner/repo
    let cask: String?                // Homebrew cask token
    let homepage: String?
    /// 按 macOS 大版本选 GitHub 发布大版本线，如 thaw: macOS 26 用 2.x、27 用 3.x
    var osVersionLines: [Int: Int]? = nil
}

enum Recipes {
    // 内嵌数据：不依赖 Bundle.module 资源包，避免组装 .app 时资源缺失导致启动崩溃
    private static let chunk1: [Recipe] = [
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
    ]
    private static let chunk2: [Recipe] = [
        Recipe(bundleId: "com.raycast.macos", github: nil, cask: "raycast", homepage: nil),
        Recipe(bundleId: "com.1password.1password", github: nil, cask: "1password", homepage: nil),
        Recipe(bundleId: "com.pilotmoon.popclip", name: "PopClip", github: nil, cask: "popclip", homepage: "https://www.popclip.app/"),
        Recipe(bundleId: "com.stonerl.Thaw", name: "Thaw", github: "stonerl/Thaw", cask: "thaw", homepage: nil, osVersionLines: [26: 2, 27: 3]),
        Recipe(bundleId: "com.jordanbaird.Ice", name: "Ice", github: "jordanbaird/Ice", cask: "jordanbaird-ice", homepage: nil),
        Recipe(bundleId: "com.knollsoft.Rectangle", github: "rxhanson/Rectangle", cask: "rectangle", homepage: nil),
        Recipe(bundleId: "eu.exelban.Stats", github: "exelban/stats", cask: "stats", homepage: nil),
        Recipe(bundleId: "com.alfredapp.Alfred", github: nil, cask: "alfred", homepage: nil),
        Recipe(bundleId: "com.runningwithcrayons.Alfred", github: nil, cask: "alfred", homepage: nil),
        Recipe(bundleId: "org.mozilla.thunderbird", github: nil, cask: "thunderbird", homepage: nil),
        Recipe(bundleId: "com.brave.Browser", github: nil, cask: "brave-browser", homepage: nil),
        Recipe(bundleId: "com.operasoftware.Opera", github: nil, cask: "opera", homepage: nil),
        Recipe(bundleId: "company.thebrowser.Browser", github: nil, cask: "arc", homepage: nil),
        Recipe(bundleId: "com.vivaldi.Vivaldi", github: nil, cask: "vivaldi", homepage: nil),
        Recipe(bundleId: "com.microsoft.edgemac", github: nil, cask: "microsoft-edge", homepage: nil),
        Recipe(bundleId: "org.torproject.torbrowser", github: nil, cask: "tor-browser", homepage: nil),
        Recipe(bundleId: "org.m0k.transmission", github: "transmission/transmission", cask: "transmission", homepage: nil),
        Recipe(bundleId: "com.qbittorrent.qBittorrent", github: "qbittorrent/qBittorrent", cask: "qbittorrent", homepage: nil),
        Recipe(bundleId: "com.getdropbox.dropbox", github: nil, cask: "dropbox", homepage: nil),
        Recipe(bundleId: "us.zoom.xos", github: nil, cask: "zoom", homepage: nil),
        Recipe(bundleId: "com.hnc.Discord", github: nil, cask: "discord", homepage: nil),
        Recipe(bundleId: "com.tinyspeck.slackmacgap", github: nil, cask: "slack", homepage: nil),
        Recipe(bundleId: "org.whispersystems.signal-desktop", github: "signalapp/Signal-Desktop", cask: "signal", homepage: nil),
        Recipe(bundleId: "net.whatsapp.WhatsApp", github: nil, cask: "whatsapp", homepage: nil),
        Recipe(bundleId: "com.microsoft.teams", github: nil, cask: "microsoft-teams", homepage: nil),
        Recipe(bundleId: "org.libreoffice.script", github: nil, cask: "libreoffice", homepage: nil),
        Recipe(bundleId: "com.evernote.Evernote", github: nil, cask: "evernote", homepage: nil),
        Recipe(bundleId: "com.notion.id", github: nil, cask: "notion", homepage: nil),
    ]
    private static let chunk3: [Recipe] = [
        Recipe(bundleId: "com.todoist.mac.Todoist", github: nil, cask: "todoist", homepage: nil),
        Recipe(bundleId: "com.agilebits.onepassword7", github: nil, cask: "1password@7", homepage: nil),
        Recipe(bundleId: "com.bitwarden.desktop", github: "bitwarden/clients", cask: "bitwarden", homepage: nil),
        Recipe(bundleId: "org.keepassxc.keepassxc", github: "keepassxreboot/keepassxc", cask: "keepassxc", homepage: nil),
        Recipe(bundleId: "com.github.GitHubClient", github: "desktop/desktop", cask: "github", homepage: nil),
        Recipe(bundleId: "com.sourcetreeapp.sourcetree", github: nil, cask: "sourcetree", homepage: nil),
        Recipe(bundleId: "dev.zed.Zed", github: "zed-industries/zed", cask: "zed", homepage: nil),
        Recipe(bundleId: "com.jetbrains.WebStorm", github: nil, cask: "webstorm", homepage: nil),
        Recipe(bundleId: "com.jetbrains.PhpStorm", github: nil, cask: "phpstorm", homepage: nil),
        Recipe(bundleId: "com.jetbrains.pycharm", github: nil, cask: "pycharm", homepage: nil),
        Recipe(bundleId: "com.jetbrains.GoLand", github: nil, cask: "goland", homepage: nil),
        Recipe(bundleId: "com.jetbrains.CLion", github: nil, cask: "clion", homepage: nil),
        Recipe(bundleId: "com.jetbrains.datagrip", github: nil, cask: "datagrip", homepage: nil),
        Recipe(bundleId: "com.google.android.studio", github: nil, cask: "android-studio", homepage: nil),
        Recipe(bundleId: "com.sublimemerge", github: nil, cask: "sublime-merge", homepage: nil),
        Recipe(bundleId: "com.barebones.bbedit", github: nil, cask: "bbedit", homepage: nil),
        Recipe(bundleId: "com.coteditor.CotEditor", github: "coteditor/CotEditor", cask: "coteditor", homepage: nil),
        Recipe(bundleId: "org.vim.MacVim", github: "macvim-dev/macvim", cask: "macvim", homepage: nil),
        Recipe(bundleId: "com.qvacua.VimR", github: "qvacua/vimr", cask: "vimr", homepage: nil),
        Recipe(bundleId: "com.panic.Nova", github: nil, cask: "nova", homepage: nil),
        Recipe(bundleId: "io.alacritty", github: "alacritty/alacritty", cask: "alacritty", homepage: nil),
        Recipe(bundleId: "com.github.wez.wezterm", github: "wez/wezterm", cask: "wezterm", homepage: nil),
        Recipe(bundleId: "net.kovidgoyal.kitty", github: "kovidgoyal/kitty", cask: "kitty", homepage: nil),
        Recipe(bundleId: "com.eugeny.tabby", github: "Eugeny/tabby", cask: "tabby", homepage: nil),
        Recipe(bundleId: "com.termius.mac", github: nil, cask: "termius", homepage: nil),
        Recipe(bundleId: "io.insomnia.app", github: "Kong/insomnia", cask: "insomnia", homepage: nil),
        Recipe(bundleId: "com.tinyapp.TablePlus", github: nil, cask: "tableplus", homepage: nil),
        Recipe(bundleId: "com.sequel-ace.sequel-ace", github: "Sequel-Ace/Sequel-Ace", cask: "sequel-ace", homepage: nil),
    ]
    private static let chunk4: [Recipe] = [
        Recipe(bundleId: "com.dbeaver.dbeaver-ce", github: "dbeaver/dbeaver", cask: "dbeaver-community", homepage: nil),
        Recipe(bundleId: "org.pgadmin.pgadmin4", github: nil, cask: "pgadmin4", homepage: nil),
        Recipe(bundleId: "com.mongodb.compass", github: nil, cask: "mongodb-compass", homepage: nil),
        Recipe(bundleId: "com.orbstack.OrbStack", github: nil, cask: "orbstack", homepage: nil),
        Recipe(bundleId: "com.canva.CanvaDesktop", github: nil, cask: "canva", homepage: nil),
        Recipe(bundleId: "com.bohemiancoding.sketch3", github: nil, cask: "sketch", homepage: nil),
        Recipe(bundleId: "org.inkscape.Inkscape", github: nil, cask: "inkscape", homepage: nil),
        Recipe(bundleId: "org.blenderfoundation.blender", github: nil, cask: "blender", homepage: nil),
        Recipe(bundleId: "org.audacityteam.audacity", github: "audacity/audacity", cask: "audacity", homepage: nil),
        Recipe(bundleId: "com.blackmagic-design.DaVinciResolve", github: nil, cask: "davinci-resolve", homepage: nil),
        Recipe(bundleId: "fr.handbrake.HandBrake", github: "HandBrake/HandBrake", cask: "handbrake-app", homepage: nil),
        Recipe(bundleId: "com.elgato.StreamDeck", github: nil, cask: "elgato-stream-deck", homepage: nil),
        Recipe(bundleId: "at.obdev.LaunchBar", github: nil, cask: "launchbar", homepage: nil),
        Recipe(bundleId: "com.manytricks.Moom", github: nil, cask: "moom", homepage: nil),
        Recipe(bundleId: "com.bjango.iStatMenus", github: nil, cask: "istat-menus", homepage: nil),
        Recipe(bundleId: "com.objective-see.lulu", github: "objective-see/LuLu", cask: "lulu", homepage: nil),
        Recipe(bundleId: "com.macpaw.CleanMyMac4", github: nil, cask: "cleanmymac", homepage: nil),
        Recipe(bundleId: "com.surteesstudios.Bartender", github: nil, cask: "bartender", homepage: nil),
        Recipe(bundleId: "org.pqrs.Karabiner-Elements", github: "pqrs-org/Karabiner-Elements", cask: "karabiner-elements", homepage: nil),
        Recipe(bundleId: "com.hegenberg.BetterTouchTool", github: nil, cask: "bettertouchtool", homepage: nil),
        Recipe(bundleId: "com.keyboardmaestro.editor", github: nil, cask: "keyboard-maestro", homepage: nil),
        Recipe(bundleId: "com.rogueamoeba.AudioHijack", github: nil, cask: "audio-hijack", homepage: nil),
        Recipe(bundleId: "com.rogueamoeba.Loopback", github: nil, cask: "loopback", homepage: nil),
        Recipe(bundleId: "org.virtualbox.app.VirtualBox", github: nil, cask: "virtualbox", homepage: nil),
        Recipe(bundleId: "com.vmware.fusion", github: nil, cask: "vmware-fusion", homepage: nil),
        Recipe(bundleId: "com.parallels.desktop.console", github: nil, cask: "parallels", homepage: nil),
        Recipe(bundleId: "com.utmapp.UTM", github: "utmapp/UTM", cask: "utm", homepage: nil),
        Recipe(bundleId: "io.balena.etcher", github: "balena-io/etcher", cask: "balenaetcher", homepage: nil),
    ]
    static let all: [Recipe] = chunk1 + chunk2 + chunk3 + chunk4
    static let byBundleId: [String: Recipe] = Dictionary(all.map { ($0.bundleId, $0) }, uniquingKeysWith: { first, _ in first })
    static let byName: [String: Recipe] = Dictionary(
        all.compactMap { r in r.name.map { ($0.lowercased(), r) } },
        uniquingKeysWith: { first, _ in first })
    static func lookup(_ app: InstalledApp) -> Recipe? {
        byBundleId[app.bundleId] ?? byName[app.name.lowercased()]
    }
}

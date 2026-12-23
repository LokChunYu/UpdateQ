import Foundation

struct CheckResult {
    let source: UpdateSource
    let latestVersion: String?
    let downloadURL: URL?
    let storeURL: URL?
}

enum UpdateChecker {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "UpdateQ/0.2.0"]
        return URLSession(configuration: config)
    }()

    /// 按 Sparkle -> App Store -> GitHub -> Homebrew 顺序检测，只返回正式版
    static func check(_ app: InstalledApp) async -> CheckResult? {
        // Sparkle：主 plist + 嵌套 plist 找到的所有 feed 逐个试
        let feeds = app.feedURLs.isEmpty ? [app.feedURL].compactMap { $0 } : app.feedURLs
        for feed in feeds {
            if let url = URL(string: feed),
               let result = await checkSparkle(feedURL: url, currentVersion: app.version) {
                return result
            }
        }
        if let result = await checkAppStore(bundleId: app.bundleId) {
            return result
        }
        let recipe = Recipes.lookup(app)
        // GitHub：recipe 优先，其次 Electron app-update.yml 推断
        if let repo = recipe?.github ?? app.electronGitHubRepo,
           let result = await checkGitHub(repo: repo, osVersionLines: recipe?.osVersionLines) {
            return result
        }
        // Homebrew：recipe token 优先，其次按 App 名猜 token（带名称校验防误报）
        if let token = recipe?.cask, let result = await checkHomebrew(token: token) {
            return result
        }
        for token in guessedCaskTokens(appName: app.name) where token != recipe?.cask {
            if let result = await checkHomebrew(token: token, verifyName: app.name) {
                return result
            }
        }
        return nil
    }

    /// App 名 -> 可能的 cask token："Visual Studio Code" -> visual-studio-code / visualstudiocode
    static func guessedCaskTokens(appName: String) -> [String] {
        let lowered = appName.lowercased()
        let hyphen = lowered
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: "-")
        let compact = hyphen.replacingOccurrences(of: "-", with: "")
        var tokens = [hyphen]
        if compact != hyphen { tokens.append(compact) }
        return tokens.filter { !$0.isEmpty }
    }

    // MARK: - Sparkle appcast

    static func checkSparkle(feedURL: URL, currentVersion: String = "") async -> CheckResult? {
        guard let (data, _) = try? await session.data(from: feedURL) else { return nil }
        let parser = AppcastParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.shouldProcessNamespaces = false
        guard xml.parse(), let item = parser.bestItem else { return nil }
        // 只有 build 号、没有正式版本号的 item 不报更新（如 PopClip 的 build 推送）
        if VersionCompare.isBuildOnly(item.version, comparedTo: currentVersion) { return nil }
        return CheckResult(source: .sparkle, latestVersion: item.version,
                           downloadURL: item.url, storeURL: nil)
    }

    // MARK: - App Store

    private struct LookupResponse: Decodable {
        struct Result: Decodable {
            let version: String
            let trackViewUrl: String?
        }
        let results: [Result]
    }

    static func checkAppStore(bundleId: String) async -> CheckResult? {
        guard let encoded = bundleId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(encoded)&entity=macSoftware"),
              let (data, _) = try? await session.data(from: url),
              let response = try? JSONDecoder().decode(LookupResponse.self, from: data),
              let first = response.results.first,
              !VersionCompare.isPrerelease(first.version)
        else { return nil }
        return CheckResult(source: .appStore, latestVersion: first.version,
                           downloadURL: nil,
                           storeURL: first.trackViewUrl.flatMap(URL.init(string:)))
    }

    // MARK: - GitHub Releases（latest 接口本身排除 prerelease/draft）

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let prerelease: Bool
        let draft: Bool
        let assets: [Asset]
        let html_url: String
    }

    static func checkGitHub(repo: String, osVersionLines: [Int: Int]? = nil) async -> CheckResult? {
        let release: GitHubRelease
        if let lines = osVersionLines, !lines.isEmpty {
            // 按本机 macOS 大版本选发布线（如 thaw: macOS 26->2.x, 27->3.x），
            // 本机版本不在表里时取不高于本机系统的最高一条线
            let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            let line = lines[osMajor] ?? lines.filter { $0.key <= osMajor }
                .max { $0.key < $1.key }?.value
            guard let line,
                  let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=50"),
                  let (data, _) = try? await session.data(from: url),
                  let releases = try? JSONDecoder().decode([GitHubRelease].self, from: data),
                  let picked = releases
                      .filter { !$0.prerelease && !$0.draft && !VersionCompare.isPrerelease($0.tag_name) }
                      .filter { VersionCompare.normalize($0.tag_name).first == line }
                      .max(by: { VersionCompare.isNewer(latest: $1.tag_name, than: $0.tag_name) })
            else { return nil }
            release = picked
        } else {
            guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest"),
                  let (data, _) = try? await session.data(from: url),
                  let latest = try? JSONDecoder().decode(GitHubRelease.self, from: data),
                  !latest.prerelease, !latest.draft,
                  !VersionCompare.isPrerelease(latest.tag_name)
            else { return nil }
            release = latest
        }
        let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
        let arch = isAppleSilicon ? ["arm64", "apple", "silicon", "universal"] : ["x86_64", "intel", "universal"]
        let asset = release.assets.first { a in
            let n = a.name.lowercased()
            return (n.hasSuffix(".dmg") || n.hasSuffix(".zip")) && arch.contains { n.contains($0) }
        } ?? release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
          ?? release.assets.first { $0.name.lowercased().hasSuffix(".zip") }
        return CheckResult(source: .github, latestVersion: version,
                           downloadURL: asset.flatMap { URL(string: $0.browser_download_url) }
                               ?? URL(string: release.html_url),
                           storeURL: nil)
    }

    // MARK: - Homebrew Cask

    private struct CaskResponse: Decodable {
        let version: String?
        let url: String?
        let name: [String]?
    }

    static func checkHomebrew(token: String, verifyName: String? = nil) async -> CheckResult? {
        guard let url = URL(string: "https://formulae.brew.sh/api/cask/\(token).json"),
              let (data, _) = try? await session.data(from: url),
              let cask = try? JSONDecoder().decode(CaskResponse.self, from: data),
              let version = cask.version,
              !VersionCompare.isPrerelease(version)
        else { return nil }
        // 猜 token 时校验 cask 名称与 App 名一致，防止同名不同 App 误报
        if let verifyName {
            let norm: (String) -> String = {
                $0.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
            }
            let names = (cask.name ?? []).map(norm)
            guard names.contains(norm(verifyName)) else { return nil }
        }
        // cask version 有时是 "1.2.3,456" 形式，取逗号前
        let clean = version.split(separator: ",").first.map(String.init) ?? version
        return CheckResult(source: .homebrew, latestVersion: clean,
                           downloadURL: cask.url.flatMap(URL.init(string:)),
                           storeURL: nil)
    }

    static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}

// MARK: - Appcast XML 解析

final class AppcastParser: NSObject, XMLParserDelegate {
    struct Item {
        var version: String = ""   // sparkle:shortVersionString（正式版本号）
        var build: String = ""     // sparkle:version（build 号）
        var url: URL?
        var isChannelItem: Bool = false  // 带 sparkle:channel 的一律视为非正式渠道
    }
    private var items: [Item] = []
    private var current: Item?
    private var currentElement = ""

    var bestItem: Item? {
        items
            .filter { !$0.version.isEmpty && !$0.isChannelItem
                      && !VersionCompare.isPrerelease($0.version) }
            .max { VersionCompare.isNewer(latest: $1.version, than: $0.version) }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "item" { current = Item() }
        if elementName == "enclosure" {
            if let v = attributes["sparkle:shortVersionString"] { current?.version = v }
            if let b = attributes["sparkle:version"] { current?.build = b }
            if let u = attributes["url"] { current?.url = URL(string: u) }
            if let channel = attributes["sparkle:channel"],
               !channel.trimmingCharacters(in: .whitespaces).isEmpty {
                current?.isChannelItem = true
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, current != nil else { return }
        if currentElement == "sparkle:shortVersionString" { current?.version = text }
        if currentElement == "sparkle:version" { current?.build = text }
        if currentElement == "sparkle:channel" { current?.isChannelItem = true }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let text = String(data: CDATABlock, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        if currentElement == "sparkle:shortVersionString" { current?.version = text }
        if currentElement == "sparkle:version" { current?.build = text }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "item", let item = current {
            var final = item
            if final.version.isEmpty { final.version = final.build }
            items.append(final)
            current = nil
        }
        currentElement = ""
    }
}

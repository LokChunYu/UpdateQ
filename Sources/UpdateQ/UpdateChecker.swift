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
        config.httpAdditionalHeaders = ["User-Agent": "UpdateQ/0.1.1"]
        return URLSession(configuration: config)
    }()

    /// 按 Sparkle -> App Store -> GitHub -> Homebrew 顺序检测，只返回正式版
    static func check(_ app: InstalledApp) async -> CheckResult? {
        if let feed = app.feedURL, let url = URL(string: feed),
           let result = await checkSparkle(feedURL: url) {
            return result
        }
        if let result = await checkAppStore(bundleId: app.bundleId) {
            return result
        }
        if let recipe = Recipes.byBundleId[app.bundleId] {
            if let repo = recipe.github, let result = await checkGitHub(repo: repo) {
                return result
            }
            if let token = recipe.cask, let result = await checkHomebrew(token: token) {
                return result
            }
        }
        return nil
    }

    // MARK: - Sparkle appcast

    static func checkSparkle(feedURL: URL) async -> CheckResult? {
        guard let (data, _) = try? await session.data(from: feedURL) else { return nil }
        let parser = AppcastParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse(), let item = parser.bestItem else { return nil }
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

    static func checkGitHub(repo: String) async -> CheckResult? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest"),
              let (data, _) = try? await session.data(from: url),
              let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
              !release.prerelease, !release.draft,
              !VersionCompare.isPrerelease(release.tag_name)
        else { return nil }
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
    }

    static func checkHomebrew(token: String) async -> CheckResult? {
        guard let url = URL(string: "https://formulae.brew.sh/api/cask/\(token).json"),
              let (data, _) = try? await session.data(from: url),
              let cask = try? JSONDecoder().decode(CaskResponse.self, from: data),
              let version = cask.version,
              !VersionCompare.isPrerelease(version)
        else { return nil }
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
        var version: String = ""
        var build: String = ""
        var url: URL?
    }
    private var items: [Item] = []
    private var current: Item?
    private var currentElement = ""

    var bestItem: Item? {
        items
            .filter { !$0.version.isEmpty && !VersionCompare.isPrerelease($0.version) }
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
            if let channel = attributes["sparkle:channel"], VersionCompare.isPrerelease(channel) {
                current?.version = "beta" // 标记为预发布，后续过滤
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, current != nil else { return }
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

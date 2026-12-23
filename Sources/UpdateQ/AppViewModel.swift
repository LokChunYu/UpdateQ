import Foundation
import AppKit
import UserNotifications

@MainActor
final class AppViewModel: ObservableObject {
    @Published var items: [AppUpdate] = []
    @Published var isChecking = false
    @Published var checkedCount = 0
    @Published var searchText = ""

    var updateCount: Int { items.filter(\.hasUpdate).count }

    func count(for source: UpdateSource) -> Int {
        items.filter { $0.source == source && $0.hasUpdate }.count
    }
    var upToDateCount: Int { items.filter { $0.state == .upToDate }.count }
    var undetectableCount: Int { items.filter { $0.state == .undetectable }.count }

    func filtered(category: SidebarCategory) -> [AppUpdate] {
        var list: [AppUpdate]
        switch category {
        case .allApps: list = items
        case .allUpdates: list = items.filter(\.hasUpdate)
        case .source(let s): list = items.filter { $0.source == s && $0.hasUpdate }
        case .upToDate: list = items.filter { $0.state == .upToDate }
        case .undetectable: list = items.filter { $0.state == .undetectable }
        }
        if !searchText.isEmpty {
            list = list.filter { $0.app.name.localizedCaseInsensitiveContains(searchText) }
        }
        return list
    }

    func checkAll(notify: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        checkedCount = 0
        let apps = AppScanner.scan()
        items = apps.map { AppUpdate(app: $0) }

        // 并发检测，限制并发数避免请求过密
        await withTaskGroup(of: (Int, CheckResult?).self) { group in
            var index = 0
            let limit = 8
            while index < min(limit, apps.count) {
                let i = index
                let app = apps[i]
                group.addTask { (i, await UpdateChecker.check(app)) }
                index += 1
            }
            for await (i, result) in group {
                apply(result: result, at: i)
                checkedCount += 1
                if index < apps.count {
                    let j = index
                    let app = apps[j]
                    group.addTask { (j, await UpdateChecker.check(app)) }
                    index += 1
                }
            }
        }
        isChecking = false
        if notify && updateCount > 0 { sendNotification() }
    }

    private func apply(result: CheckResult?, at index: Int) {
        guard items.indices.contains(index) else { return }
        guard let result, let latest = result.latestVersion else {
            items[index].state = .undetectable
            items[index].source = .unknown
            return
        }
        items[index].source = result.source
        items[index].latestVersion = latest
        items[index].downloadURL = result.downloadURL
        items[index].storeURL = result.storeURL
        if VersionCompare.isNewer(latest: latest, than: items[index].app.version) {
            items[index].state = .updateAvailable(latest: latest)
        } else {
            items[index].state = .upToDate
        }
    }

    func performUpdate(_ item: AppUpdate) {
        switch item.source {
        case .appStore:
            if let url = item.storeURL { NSWorkspace.shared.open(url) }
        case .sparkle:
            // 打开 App 本身，提示使用其自带更新；无 enclosure 时也走这条
            NSWorkspace.shared.open(URL(fileURLWithPath: item.app.path))
        case .github, .homebrew:
            if let url = item.downloadURL {
                Task { await download(url, for: item.id) }
            }
        case .unknown:
            break
        }
    }

    private func download(_ url: URL, for id: String) async {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].downloading = true
        items[idx].downloadProgress = 0
        defer {
            if let i = items.firstIndex(where: { $0.id == id }) {
                items[i].downloading = false
            }
        }
        do {
            let (bytes, response) = try await URLSession.shared.bytes(from: url)
            let total = response.expectedContentLength
            guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
            let dest = downloads.appendingPathComponent(url.lastPathComponent)
            FileManager.default.createFile(atPath: dest.path, contents: nil)
            let handle = try FileHandle(forWritingTo: dest)
            var received: Int64 = 0
            var buffer = Data()
            for try await byte in bytes {
                buffer.append(byte)
                received += 1
                if buffer.count >= 1_048_576 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if total > 0, let i = items.firstIndex(where: { $0.id == id }) {
                        items[i].downloadProgress = Double(received) / Double(total)
                    }
                }
            }
            if !buffer.isEmpty { try handle.write(contentsOf: buffer) }
            try handle.close()
            NSWorkspace.shared.open(dest)
        } catch {
            if let i = items.firstIndex(where: { $0.id == id }) {
                items[i].state = .failed("下载失败：\(error.localizedDescription)")
            }
        }
    }

    private func sendNotification() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let count = updateCount
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "UpdateQ"
            content.body = "有 \(count) 个 App 可以更新"
            let request = UNNotificationRequest(identifier: "updateq-check", content: content, trigger: nil)
            center.add(request)
        }
    }
}

enum SidebarCategory: Hashable, Identifiable {
    case allApps
    case allUpdates
    case source(UpdateSource)
    case upToDate
    case undetectable
    var id: String {
        switch self {
        case .allApps: return "allapps"
        case .allUpdates: return "all"
        case .source(let s): return s.rawValue
        case .upToDate: return "uptodate"
        case .undetectable: return "undetectable"
        }
    }
}

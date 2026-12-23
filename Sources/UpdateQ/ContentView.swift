import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppViewModel
    @AppStorage("notifyOnUpdate") private var notifyOnUpdate = true
    @State private var category: SidebarCategory? = .allUpdates

    var body: some View {
        NavigationSplitView {
            List(selection: $category) {
                row(.allApps, title: "全部 App", icon: "square.grid.2x2", count: model.items.count)
                row(.allUpdates, title: "全部更新", icon: "arrow.down.circle", count: model.updateCount)
                Section("更新来源") {
                    row(.source(.appStore), title: "App Store", icon: "bag", count: model.count(for: .appStore))
                    row(.source(.sparkle), title: "Sparkle", icon: "sparkles", count: model.count(for: .sparkle))
                    row(.source(.github), title: "GitHub", icon: "chevron.left.forwardslash.chevron.right", count: model.count(for: .github))
                    row(.source(.homebrew), title: "Homebrew", icon: "mug", count: model.count(for: .homebrew))
                }
                Section("其他") {
                    row(.upToDate, title: "已最新", icon: "checkmark.circle", count: model.upToDateCount)
                    row(.undetectable, title: "无法检测", icon: "questionmark.circle", count: model.undetectableCount)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            detailList
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.isChecking {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("检查中 \(model.checkedCount)/\(model.items.count)")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        Task { await model.checkAll(notify: notifyOnUpdate) }
                    } label: {
                        Label("检查更新", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .searchable(text: $model.searchText, prompt: "搜索 App")
        .frame(minWidth: 760, minHeight: 480)
    }

    private func row(_ cat: SidebarCategory, title: String, icon: String, count: Int) -> some View {
        Label(title, systemImage: icon)
            .badge(count)
            .tag(cat)
    }

    @ViewBuilder
    private var detailList: some View {
        let list = model.filtered(category: category ?? .allUpdates)
        if list.isEmpty && !model.isChecking {
            ContentUnavailableView(
                model.items.isEmpty ? "尚未检查" : "没有符合条件的 App",
                systemImage: "checkmark.seal",
                description: Text(model.items.isEmpty ? "点击右上角「检查更新」开始" : "换个分类或搜索词看看")
            )
        } else {
            List(list) { item in
                AppRow(item: item) { model.performUpdate(item) }
            }
            .listStyle(.inset)
        }
    }
}

struct AppRow: View {
    let item: AppUpdate
    let onUpdate: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: item.app.icon)
                .resizable()
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.app.name).font(.headline)
                    Text(item.source.rawValue)
                        .font(.caption)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if item.downloading {
                ProgressView(value: item.downloadProgress)
                    .frame(width: 90)
            } else if item.hasUpdate {
                Button("更新", action: onUpdate)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        switch item.state {
        case .updateAvailable(let latest):
            return "\(item.app.version) → \(latest)"
        case .upToDate:
            return "已是最新版 \(item.app.version)"
        case .undetectable:
            return "当前 \(item.app.version) · 未找到更新来源"
        case .failed(let msg):
            return msg
        case .pending, .checking:
            return "当前 \(item.app.version) · 等待检查"
        }
    }
}

struct SettingsView: View {
    @AppStorage("checkOnLaunch") private var checkOnLaunch = true
    @AppStorage("notifyOnUpdate") private var notifyOnUpdate = true

    var body: some View {
        Form {
            Toggle("启动时自动检查更新", isOn: $checkOnLaunch)
            Toggle("发现更新时通知提醒", isOn: $notifyOnUpdate)
            Text("UpdateQ 只提醒正式版，不显示 beta / alpha / rc 等预发布版本。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 380)
    }
}

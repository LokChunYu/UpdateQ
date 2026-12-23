# UpdateQ

macOS App 更新检查工具，检查你电脑上所有 App 是否有新版正式版可更新。支持 Intel 和 Apple 芯片，macOS 14 及以上。

## 功能

- 扫描 `/Applications` 和 `~/Applications` 下全部 App
- 侧边栏按更新来源分类：全部更新 / App Store / Sparkle / GitHub / Homebrew / 已最新 / 无法检测
- **只提醒正式版**，自动过滤 beta、alpha、rc、prerelease、preview、dev、nightly 等预发布版本
- 软件内更新：App Store 跳转商店页；Sparkle 打开 App 用其自带更新；GitHub / Homebrew 直接下载安装包到「下载」文件夹并打开
- 启动时自动检查、发现更新时系统通知（可在设置里开关）

## 更新来源说明

按以下顺序逐个尝试，命中即止：

1. **Sparkle**：App 的 Info.plist 里有 `SUFeedURL` 时，抓取 appcast 并解析最新正式版
2. **App Store**：用 iTunes lookup API 按 bundleId 查询
3. **GitHub**：内置 `recipes.json` 映射 bundleId → 仓库，查 Releases 的 latest（该接口本身排除 prerelease），按芯片架构挑 dmg/zip
4. **Homebrew**：recipes 里带 cask token 时，查 Homebrew Cask API

不在 recipes 里的 App 如果既没有 Sparkle 也没上架 App Store，会显示在「无法检测」里。欢迎给 recipes.json 提 PR 补充。

## 安装

到 [Releases](https://github.com/LokChunYu/UpdateQ/releases) 下载对应芯片的 DMG：

- Apple 芯片（M1/M2/M3/M4）：`UpdateQ-0.1.1-arm64.dmg`
- Intel 芯片：`UpdateQ-0.1.1-x86_64.dmg`

打开 DMG，把 UpdateQ 拖进「应用程序」。

> **Gatekeeper 提示**：本 App 未经 Apple 开发者证书签名公证（ad-hoc 签名），首次打开会被 macOS 拦截。处理方法：右键点击 App 选择「打开」，或到「系统设置 → 隐私与安全性」里点「仍要打开」。

## 构建

需要 macOS 14+ 和 Xcode / Swift 工具链：

```sh
git clone https://github.com/LokChunYu/UpdateQ.git
cd UpdateQ
swift build -c release                 # 当前架构
swift build -c release --arch arm64    # Apple 芯片
swift build -c release --arch x86_64   # Intel
```

推送 `v*` 标签时，GitHub Actions 会自动构建两个架构的 DMG 并发布到 Releases。

## 版本

当前版本 v0.1.1，遵循语义化版本。

## License

MIT

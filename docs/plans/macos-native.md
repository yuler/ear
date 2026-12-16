# Ear macOS 原生（SwiftUI）迁移计划

状态：决策已对齐，按下方 PR 路线分步执行。`desktop/`（Native Shell）保留，并行期结束后只面向 Linux + Windows。

## 1. 背景

`desktop/` 基于 Native Shell（NSH）+ Rust，本地构建慢，macOS 上的系统控件与交互也不够原生。新建原生 SwiftUI 版 `macos/`，延续 `ios/` 的原生化路线（见 [ios-native-design.md](../ios-native-design.md)）。

## 2. 已锁定的设计决策

| 维度         | 决策                                                                                                                       |
| ------------ | -------------------------------------------------------------------------------------------------------------------------- |
| 工程结构     | 根目录新建独立 `macos/`（XcodeGen `macos/project.yml`），初期与 `ios/` 不耦合；纯 Swift 算法后续按需抽成共享 Swift Package |
| 底层引擎     | 复用 Rust `ear` CLI（发版打包到 `Ear.app/Contents/Helpers/ear`）；原生端只负责 UI、播放和进程桥接                          |
| 数据兼容     | 沿用现有目录与 JSON 结构，老用户零迁移；只有 App 偏好设置改用 `UserDefaults`                                               |
| 最低系统     | `macOS 15.0+`（Sequoia）；在 macOS 26/27 上自动呈现 Liquid Glass                                                           |
| 交互风格     | 原生 macOS HIG（Toolbar、Settings 窗口、菜单栏快捷键、右键菜单），视觉保留 Ear 暗色优先的精听风格                          |
| v1 功能边界  | 媒体库、下载/剪贴板检测、精听播放器、Discover、iOS 局域网镜像、设置/CLI 检查、原生 AirPlay；DLNA 投屏放 v1.1               |
| 分发与更新   | 非沙盒、GitHub Releases + Developer ID 签名公证；应用内更新用 Sparkle 2（EdDSA + `appcast.xml`）                           |
| 并行与切量   | `desktop/` 与 `macos/` 并行一段时间；`macos/` 用独立的 `macos-v*` tag 发版（arm64）；稳定后再切主线                        |

### 2.1 数据路径契约（与 `desktop/`、`cli/` 保持一致）

| 用途       | 路径                                                                                                     |
| ---------- | -------------------------------------------------------------------------------------------------------- |
| 生产数据   | `~/Library/Application Support/dev.yuler.ear/library/`                                                   |
| 开发数据   | `~/Library/Application Support/dev.yuler.ear/dev/library/`（Dev 隔离规则同 `desktop/env.ts`）            |
| 覆盖变量   | `EAR_DATA_DIR`（指定数据目录）、`EAR_ENV=dev\|prod`                                                      |
| 条目元数据 | `library/<videoId>.json`、`library/archive.jsonl`                                                        |
| 字幕与封面 | `library/<videoId>/{captions.json,captions.secondary.json,poster.jpg}`                                   |
| 媒体文件   | `~/Downloads/<videoId>.{mp4,m4a}`（可在设置里修改）                                                      |

参考实现：`desktop/library/paths.ts`、`desktop/env.ts`、`cli/src/commands/download/library_sync.rs`。

## 3. 目标目录结构

```text
macos/
├── project.yml                  # XcodeGen 唯一真相（macOS 15.0+，Sparkle 2 SPM 依赖）
├── Signing.xcconfig.example     # 本地签名模板（Signing.xcconfig 保持 gitignored）
├── Ear/
│   ├── EarApp.swift             # 入口、WindowGroup、Settings Scene、菜单命令、ear:// URL Scheme
│   ├── Info.plist               # SUFeedURL / SUPublicEDKey、CFBundleURLTypes、本地网络
│   ├── Assets.xcassets/
│   ├── Resources/               # Localizable.xcstrings（zh-Hans / en）、EarTheme.swift
│   ├── Models/                  # LibraryModels、CaptionModels（含分句）、DiscoverModels、AppSettings
│   ├── Services/
│   │   ├── DataPaths.swift      # 数据路径契约（见 2.1）
│   │   ├── EarCLIRunner.swift   # Process 桥接 ear CLI，流式解析 JSON 事件
│   │   ├── LibraryStore.swift   # 读写 library/、监听外部变更、删除/批量操作
│   │   ├── DownloadManager.swift# ear parse / download，进度/速度/ETA、取消与重试
│   │   ├── ClipboardWatcher.swift
│   │   ├── MirrorService.swift  # 管理 ear serve 子进程、配对码与二维码
│   │   ├── PlayerController.swift # AVPlayer、单句暂停/循环、倍速、AirPlay
│   │   └── UpdaterController.swift # Sparkle 封装
│   └── Views/                   # MainWindow、Library/、Discover/、Player/、Settings/
└── EarTests/                    # DataPaths、LibraryStore、CaptionSegmentation、EarCLIRunner
```

## 4. 关键技术点

### 4.1 本地开发不触发 Rust 构建

`EarCLIRunner` 按以下顺序查找 `ear`：

1. `EAR_CLI_BIN` 环境变量
2. `Bundle.main` 内的 `Contents/Helpers/ear`
3. `cli/target/debug/ear`（仅 Debug 构建）
4. `~/.local/bin/ear`

只改 Swift 代码时不需要 `cargo build`，靠 Xcode 增量编译。

### 4.2 `mise` 任务

| 任务          | 作用                                                    |
| ------------- | ------------------------------------------------------- |
| `macos:gen`   | 由 `macos/project.yml` 生成 `macos/Ear.xcodeproj`       |
| `macos:open`  | 生成并用 Xcode 打开                                     |
| `macos:build` | `xcodebuild` Debug 构建                                 |
| `macos:run`   | 构建并启动（使用 4.1 的 CLI 查找顺序）                  |
| `macos:test`  | `xcodebuild test` 运行 `EarTests`                       |

### 4.3 独立发版管道

新增 `.github/workflows/macos-release.yml`：

- 触发：推送 `macos-v*` tag 或 `workflow_dispatch`
- 构建 `cli`（`aarch64-apple-darwin`）→ `xcodebuild archive` 出 `Ear.app` → 把 `ear` 拷入 `Contents/Helpers/ear`
- 复用 `scripts/macos-sign-and-notarize.sh` 完成签名与公证
- 用 Sparkle `generate_appcast` 生成 `appcast.xml` 并随 Release 发布
- 并行期内现有 `release.yml` 保持不动；`macos-v*` tag 不能干扰主线 `v*` 版本解析（`scripts/resolve-version.sh`）

## 5. 分阶段 PR 路线

| 阶段 | PR 范围                              | 交付与验收                                                                                              |
| ---- | ------------------------------------ | ------------------------------------------------------------------------------------------------------- |
| PR 0 | 迁移计划（本文档）                   | `docs/plans/macos-native.md`                                                                            |
| PR 1 | 工程脚手架 + CLI 桥接 + CI           | `macos/project.yml`、空 SwiftUI 壳、`DataPaths`、`EarCLIRunner`、`mise` 任务、`ci.yml` 跑 `macos:test`  |
| PR 2 | 媒体库、下载与剪贴板检测             | `LibraryStore`、`DownloadManager`、`ClipboardWatcher`、`LibraryView` + 单测；能读到老用户现有视频库     |
| PR 3 | 精听播放器与 Subtitle Studio         | 盲听、单句循环、倍速、双语字幕、遮挡条、键盘快捷键、AirPlay                                             |
| PR 4 | Discover、iOS 局域网镜像、设置窗口   | `DiscoverView`、`MirrorService`（`ear serve` + 二维码，iOS 端可配对同步）、Settings、CLI/ffmpeg 检测    |
| PR 5 | Sparkle 2 + `macos-v*` 发版          | EdDSA 密钥、`macos-release.yml`，发出 `macos-v0.1.0` 并验证公证与应用内更新                             |
| PR 6 | 切主线（原生版稳定后）               | `release.yml` 中 `desktop/` 收敛为 Linux + Windows，引导老用户升级；按需补 DLNA 投屏（v1.1）            |

## 6. 待定事项

- 切主线时老 NSH 用户的升级路径（`latest.json` 指向原生包，还是只弹提示让用户下载）
- 共享 Swift Package 的抽取时机（建议等 PR 3 后 `CaptionModels` 稳定再定）
- 是否需要 Universal（x86_64）构建：v1 只做 arm64

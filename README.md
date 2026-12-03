<p align="center">
  <img src="header.png" alt="AMCrossfade Header" width="100%" />
</p>

# AMCrossfade

![platform](https://img.shields.io/badge/platform-iOS%2016.5-2f6f9f)
![arch](https://img.shields.io/badge/arch-arm64%20%7C%20arm64e-2f6f9f)
![jailbreak](https://img.shields.io/badge/jailbreak-roothide%20%7C%20rootless-4f7f5f)
![version](https://img.shields.io/badge/version-1.0.16-7a5c9e)
![license](https://img.shields.io/badge/license-GPL--3.0-2f6f9f)

**Apple Music 交叉渐入渐出模块**：将高版本系统的交叉渐入渐出（Crossfade）功能移植至 iOS 16.5（支持 **roothide** 与 **rootless** 越狱环境）原生 Apple Music（`com.apple.Music`），支持**自动分析**与**手动模式**，并提供**四种切歌渐变曲线**，带来顺滑自然的连续听歌体验。

---

## 核心特性

- **双模式切换**
  - **自动（智能）模式**：结合 `MPModelLyrics` 解析出的 TTML 歌词首句 / 尾句时间边界与曲目时长，动态分析并计算最佳交叉渐入渐出秒数（支持自定义上限 `3.0 – 60.0s` 与基准 `1.0 – 60.0s`）。
  - **手动（固定）模式**：使用固定过渡时长（`1.0 – 60.0s`），稳定控制每一首曲目的衔接节奏。
- **四种切歌渐变曲线**
  - **等功率平滑（macOS 原生）**：优先激活系统底层 `EqualPower` 斜坡模式，不可用时回退至高精度 24 段正弦 / 余弦等功率曲线，过渡音量最均衡。
  - **对数 / 指数（动态感）**：前段收尾更快、后段推入更有层次，适合节奏感较强的曲目。
  - **S 型柔和曲线**：两端缓入缓出、中段平滑过渡，听感细腻自然。
  - **线性渐变**：均匀线性音量交叉过渡，简洁直观。
- **原生音频混音与智能保护**
  - 在 `AVQueuePlayer` 初始化阶段开启 iOS 16.5 `AVFCore` 内置的 `supportsAdvanceTimeForOverlappedPlayback`，驱动系统级 `AVAudioMix` / `FigPlaybackItem` 音频斜坡，告别轮询调音量带来的阶梯感与卡顿。
  - **同专辑连播保护**：顺序播放同一张专辑的相邻音轨时自动跳过交叉，保留专辑原生的无缝（Gapless）衔接体验。
  - **场景安全保护**：在单曲循环、AirPlay / CarPlay 等外部投屏以及手势拖拽进度或手动切歌时，自动重置或保护渐入状态。

---

## 设置选项

安装后前往系统 **设置 → Crossfade**（或 **AMCrossfade**）即可实时调整全部参数，无需重启音乐即可生效：

- **启用交叉渐入渐出**：总开关，实时通知 Apple Music 生效。
- **交叉渐入渐出模式**：在 `自动 (智能)` 与 `手动 (固定)` 之间切换。
- **过渡时长配置**：分别调节手动固定秒数，以及自动模式的上限与基准时长。
- **混音曲线与衔接策略**：切换四种渐变曲线风格、配置**杜比全景声策略**（跳过渐变 / 重采样到 48kHz / 强制立体声），以及开启/关闭同专辑顺序连播自动跳过。
- **运行状态与诊断**：查看当前播放条目的交叉计算结果、手动刷新状态回执、一键复制诊断日志、开启详细日志及重置默认设置。

---

## 兼容范围与包信息

| 项目 | 说明 |
| --- | --- |
| 验证环境 | iOS 16.5，roothide / rootless |
| 最低部署版本 | iOS 14.0 |
| 支持架构 | `arm64`、`arm64e` |
| 注入目标 | Apple Music (`com.apple.Music`) |
| 包 ID | `com.goddancing.amcrossfade` |
| 当前版本 | `1.0.16` |
| 开源协议 | GPL-3.0 |

---

## 如何编译

### 1. 准备构建环境

公开仓库不包含 Theos、iOS SDK 及私有框架链接桩，编译前请确保本地已安装：

- macOS 与 Xcode Command Line Tools
- 支持 `roothide` 打包方案的 [Theos](https://theos.dev/)
- `iPhoneOS16.5.sdk`
- `Preferences.framework` 链接桩（`Preferences.tbd`）
- `ldid` 与 `dpkg` / `dpkg-deb`

### 2. 检查依赖与打包

若环境变量中未预设路径，可通过 `THEOS` 与 `PREFERENCES_FRAMEWORK_DIR` 手动指定（默认会尝试读取同级目录 `../TransLyric/tools/`）：

```sh
# 1. 检查工具链与依赖是否齐全
THEOS=/path/to/roothide-theos \
PREFERENCES_FRAMEWORK_DIR=/path/to/frameworks \
./setup.sh

# 2. 清理并打包为 roothide 格式 .deb
make \
  THEOS=/path/to/roothide-theos \
  PREFERENCES_FRAMEWORK_DIR=/path/to/frameworks \
  clean package
```

如果本地路径与默认配置一致，也可以直接执行：

```sh
./setup.sh

# 打包 roothide 版本（默认）
make clean package

# 打包 rootless 版本
make THEOS_PACKAGE_SCHEME=rootless clean package
```

编译完成后，生成的 `.deb` 安装包位于 `packages/` 目录（`roothide` 为 `iphoneos-arm64e`，`rootless` 为 `iphoneos-arm64`）。

### 3. 本地单元测试

可使用 `clang` 直接在 macOS 上运行核心引擎单元测试：

```sh
clang -fobjc-arc -Wall -Wextra -Werror \
  -framework Foundation -framework CoreMedia \
  Shared/AMCFCrossfadeEngine.m Shared/AMCFConstants.m tests/AMCFCrossfadeEngineTests.m \
  -o /tmp/amcrossfade-engine-tests && /tmp/amcrossfade-engine-tests
```

# TextGrid2oto iOS 移植（试验）

Android 版 `com.tg2oto.mobile` 向 iOS 的移植。**这是实验分支，尚未编译成 IPA。**

## 一句话结论

算法层已经搬通并**逐字节对拍通过**；UI 层是 SwiftUI 源码，**没有在 Xcode 里编译过**；推
理层（RMVPE / AP / TIFA / GAME）**完全没移植**。

## 已验证（硬证据）

在 Linux 上用 Swift 6.0.3 编译 `Tg2otoCore`，用真实音源（哈鲁鲁式中文 CVVC，333 wav）
跑同一份 `word_phone.json` + 同一张 presamp 表，与 Python 原实现比对：

| 产物 | 字节数 | 结果 |
|---|---|---|
| `cv_oto.ini` | 161,224 | 完全一致 |
| `vc_oto.ini` | 294,623 | 完全一致 |
| `auto_oto.ini` | 229,838 | 完全一致 |
| `oto.ini` | 229,838 | 完全一致 |
| `presamp.ini` | 3,784 | 完全一致 |

`cmp` 无差异，不是"行数相同"，是逐字节相同。为了做到这点，移植时专门复刻了三处
容易翻车的细节：

1. **浮点格式化**：Python `f"{x}"` 的最短表示。`219.99999999999997` 不能被圆成
   `220.0`，否则整份 oto 都不对。
2. **银行家舍入**：`int(round(x))` 是 half-to-even，Swift 默认 `.rounded()` 是
   half-away-from-zero，用了 `.toNearestOrEven`。
3. **JSON 键顺序**：Python dict 保持插入顺序，Swift `JSONSerialization` 不保序，
   额外写了一个扫描器按原文取顶层 key。

另外 `word_phone.json` 里的时间是**字符串**（`"0.38"`），不是数字——直接
`as? NSNumber` 会全读成 0，输出一整份零值 oto。

## 怎么建工程

需要 macOS + Xcode 16 以上（iOS 18 SDK；要用原生液态玻璃需要 Xcode 26 / iOS 26 SDK）。

```bash
brew install xcodegen
cd iOSApp
xcodegen generate
open Tg2otoMobile.xcodeproj
# 选自己的 Team，连真机运行
```

`project.yml` 已经把 `../` 这个 SwiftPM 包作为本地依赖接进去了，
`Resources/presamp` 会整体打进 bundle。

打 IPA 还需要 Apple 开发者账号；免费 Apple ID 自签只有 7 天有效期。

## 目录

```
Tg2otoCore-Swift/
├── Package.swift              SwiftPM，iOS 18+ / macOS 14+
├── Sources/Tg2otoCore/        ✅ 已对拍通过
│   ├── OtoEntry.swift         条目模型 + ou/utau 位序
│   ├── PresampTable.swift     [VOWEL]/[CONSONANT] 解析
│   ├── CvvcGenerator.swift    CVVC 的 CV/VC/VV/_韵母/句首/句末生成
│   ├── OtoIO.swift            读写、去重、补句首、右边界修正
│   ├── WavDuration.swift      只读 WAV 头算时长
│   └── OtoPipeline.swift      完整流程 + 模板 + presamp.ini
├── Sources/tg2oto-cli/        对拍用命令行
└── iOSApp/
    ├── project.yml            XcodeGen 配置
    ├── liquid-glass-preview.html  液态玻璃界面预览（浏览器可开）
    ├── Tg2otoMobile/          ⚠️ SwiftUI，未编译验证
    │   ├── Tg2otoMobileApp.swift
    │   ├── GlassKit.swift     液态玻璃封装（iOS 26 原生 + 旧版回落）
    │   ├── OtoViewModel.swift
    │   └── OtoView.swift
    └── Resources/presamp/     8 张内置表
```

## 液态玻璃的实现取舍

iOS 26 起系统提供原生 `glassEffect`，是真折射 + 随内容流动变形。`GlassKit.swift` 里
优先调用它，低版本回落到「超薄材质 + 顶缘高光 + 细描边」，观感接近但没有真折射。

一个必要条件：**背景不能是纯色**。静态纯色背景下液态玻璃会退化成半透明灰块，所以
写了 `AuroraBackground`——三团缓慢漂移的色雾。开了「减弱动态效果」时自动停。

## 没做的部分（明确边界）

- **IPA 打不出来**：本机是 Linux，没有 Xcode，也没有签名证书。
- **SwiftUI 未编译**：`glassEffect` 等 API 按 iOS 26 文档写，签名若与你的 SDK 有出入，
  改 `GlassKit.swift` 的 `liquidGlass` 一处即可。
- **推理没移植**：RMVPE frq 生成、AP/TIFA/GAME 对齐全部缺失。这些依赖
  onnxruntime + numpy，iOS 上要么换 onnxruntime-objc，要么把模型转 Core ML。
- **TextGrid 解析没移植**：当前从 `json/word_phone.json` 起步。TextGrid → json 这一
  段仍在 Python 侧。
- **数据集构建没移植**：`build_diffdataset` 整块跳过。
- **其它录音方案**：只移植了 CVVC。CV / VCV / CVV / ARPAsing / C+H 的生成器还在
  Python 侧，结构同理可搬。
- **编码**：iOS 上 GBK/Shift-JIS 走 CoreFoundation 可以真读写，但只在 Apple 平台
  分支里可用，Linux 上回落 UTF-8，所以**非 UTF-8 输出没验证过**。

## 对拍怎么重跑

```bash
export PATH=/path/to/swift-6.0.3-RELEASE-ubuntu22.04/usr/bin:$PATH
swift build -c release
./.build/release/tg2oto-cli <presamp.ini> <word_phone.json> <输出目录>
```

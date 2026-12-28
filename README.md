<div align="center">

# Astra

**一个 App，容纳你的番剧、影视、漫画、小说与音乐。**

纯 SwiftUI 打造的 iOS 原生多媒体聚合应用 · 为 iOS 26 液态玻璃而生 · 向下兼容至 iOS 15

![Platform](https://img.shields.io/badge/platform-iOS%2015%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/SwiftUI-native-F05138?logo=swift&logoColor=white)
![Player](https://img.shields.io/badge/player-mpv-6A1B9A)
![License](https://img.shields.io/badge/license-GPL--3.0-blue)

</div>

---

## 设计理念

Astra 不想做又一个「什么都塞进去」的工具箱，而是希望把五种截然不同的内容形态，收拢进同一套克制、统一的原生体验里。

- **原生，而不是仿原生**：界面全部基于 SwiftUI 与系统组件构建。在 iOS 26 上，导航栏、底栏、卡片与按钮直接使用系统液态玻璃（Liquid Glass）；在旧系统上则平滑回退到毛玻璃材质，体验一致而不割裂。
- **一套内核，多种内容**：视频统一交由 mpv 解码渲染，支持 HDR / EDR 输出；阅读与收听同样共享收藏、历史、备份与主题体系。
- **开放生态，内容自理**：Astra 本身不提供、不托管任何内容。片源、采集站、书源与音源均由用户自行导入，并尽可能兼容社区已有的成熟规则格式。

## 功能一览

| 模块 | 能力 |
| --- | --- |
| **番剧** | Bangumi 番组计划元数据与推荐；兼容 Kazumi 规则 |
| **影视** | 豆瓣推荐；聚合苹果 CMS 采集站、TVBox、uz 影视扩展、猫影视插件，多源并发搜索、同名结果自动合并；支持网盘分享链接直接播放 |
| **漫画** | 分区、排行与搜索；条漫滚动与翻页两种阅读模式；支持云端收藏同步 |
| **小说** | 兼容「阅读（Legado）」3.x 书源，阅读进度自动续接 |
| **音乐** | 兼容洛雪音乐自定义音源与网易云账号；Folia / AMLL 风格的沉浸式逐字歌词特效 |
| **通用** | 按模块独立的收藏与历史、完整备份与恢复、轻量配置导出（只含添加的资源）、强调色与应用图标自定义 |

## 播放内核

- 基于 **mpv**（经 MPVKit 集成），覆盖主流封装与编码格式
- 支持 HDR 内容的 EDR 输出，播放信息面板可实时查看图层色彩空间与屏幕 EDR 状态
- 内置 Noto Sans SC 字幕字体，保证外挂字幕的中文排版质量

## 构建

项目使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 管理工程文件：

```bash
xcodegen generate
open Astra.xcodeproj
```

每次推送到 GitHub，Actions 都会自动编译一份**未签名 ipa**，可在对应 workflow 的 Artifacts 中下载，再通过自签工具（如 TrollStore、AltStore、Sideloadly）安装。

## 致谢

Astra 站在众多优秀开源项目的肩膀上：

[Kazumi](https://github.com/Predidit/Kazumi) · [LibreTV](https://github.com/LibreSpark/LibreTV) · [Venera](https://github.com/venera-app/venera-configs) · [阅读 Legado](https://github.com/gedoor/legado) · [洛雪音乐](https://github.com/lyswhut/lx-music-desktop) · [Folia](https://github.com/chthollyphile/folia-major) · [AMLL](https://github.com/amll-dev/applemusic-like-lyrics) · [Mineradio](https://github.com/XxHuberrr/Mineradio) · [Kumone](https://github.com/missuo/kumone) · [uz 影视扩展](https://github.com/YYDS678/uzVideo-extensions) · [SwiftSoup](https://github.com/scinfu/SwiftSoup) · [mpv](https://github.com/mpv-player/mpv) / [MPVKit](https://github.com/mpvkit/MPVKit) · [nodejs-mobile](https://github.com/nodejs-mobile/nodejs-mobile)

## 许可证

本项目以 [GPL-3.0](LICENSE) 协议开源。其中：

- 歌词特效中来自 Folia、AMLL 的部分按 **AGPL-3.0** 提供，Mineradio 移植部分为 **GPL-3.0**
- mpv 内核使用 **LGPL** 构建
- 字幕字体 Noto Sans SC 采用 **SIL OFL 1.1**

完整许可文本见 [`licenses/`](licenses)。

## 免责声明

Astra 仅是一个内容浏览与播放工具，不内置、不存储、不分发任何受版权保护的内容。所有数据源均由用户自行添加，请仅观看、阅读、收听你有权访问的内容，并遵守所在地的法律法规。

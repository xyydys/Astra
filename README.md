# Astra

用 SwiftUI 写的 iOS 原生影音阅读应用，把番剧、影视、漫画、小说、音乐放在同一个 App 里。视频统一用 mpv 播放，iOS 26 上使用系统液态玻璃界面。

应用本身不提供任何内容，片源、采集站、书源、音源都由用户自行导入。

- **番剧 / 影视**：Bangumi、豆瓣推荐，兼容 Kazumi 规则、苹果 CMS 采集站、TVBox、uz 影视扩展、猫影视插件，支持网盘分享直接播放
- **漫画**：分区、排行、搜索，条漫与翻页阅读
- **小说**：兼容「阅读」3.x 书源
- **音乐**：兼容洛雪音乐自定义音源，网易云账号，多种歌词特效
- **其他**：收藏、历史、备份恢复、轻量配置导出、可切换图标

推送到 GitHub 后由 Actions 编译出未签名 ipa；本地用 `xcodegen generate` 生成工程。

## 致谢

[Kazumi](https://github.com/Predidit/Kazumi) · [LibreTV](https://github.com/LibreSpark/LibreTV) · [Venera](https://github.com/venera-app/venera-configs) · [阅读 Legado](https://github.com/gedoor/legado) · [洛雪音乐](https://github.com/lyswhut/lx-music-desktop) · [Folia](https://github.com/chthollyphile/folia-major) · [AMLL](https://github.com/amll-dev/applemusic-like-lyrics) · [Mineradio](https://github.com/XxHuberrr/Mineradio) · [Kumone](https://github.com/missuo/kumone) · [uz 影视扩展](https://github.com/YYDS678/uzVideo-extensions) · [SwiftSoup](https://github.com/scinfu/SwiftSoup) · [mpv](https://github.com/mpv-player/mpv) / [MPVKit](https://github.com/mpvkit/MPVKit) · [nodejs-mobile](https://github.com/nodejs-mobile/nodejs-mobile)

## 许可证

[GPL-3.0](LICENSE)。歌词特效中来自 Folia、AMLL 的部分按 AGPL-3.0 提供，Mineradio 移植部分为 GPL-3.0；mpv 内核为 LGPL 版本；字幕字体 Noto Sans SC 为 SIL OFL 1.1（见 `licenses/`）。

请只观看、阅读、收听你有权访问的内容。

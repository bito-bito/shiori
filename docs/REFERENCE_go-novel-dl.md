# 参考项目：go-novel-dl

> 记录于 2026-12-20。用于评估"以它为基座"的可行性与边界。

## 1. 基本信息

| 项 | 值 |
|---|---|
| 仓库 | https://github.com/guohuiyuan/go-novel-dl |
| 语言 | Go（1.25.1+） |
| 定位 | 多源**小说**下载器（CLI / Web / 桌面壳 / Android / iOS） |
| 最新版 | v1.1.0（2026-12-19） |
| 许可证 | **AGPL-3.0** |
| iOS 产物 | `novel-dl-ios-unsigned.ipa`（17,124,232 bytes，未签名） |

### iOS 直链

```
https://github.com/guohuiyuan/go-novel-dl/releases/download/v1.1.0/novel-dl-ios-unsigned.ipa
```

SHA-256：`088856daaaff203bb03e293a6e21c725b8798d6e40508315f03bdf97a2d9cf58`

## 2. 它是什么

- 聚合搜索：并发多站，按书名/作者归并，达量提前返回并取消慢源
- 内置站点：注册 38 个、默认启用 26 个（起点、番茄、刺猬猫、ESJ、轻之文库、wenku8、SFACG、微信读书等）
- 导出：TXT / HTML / EPUB，可自定义 CSS，分阶段落盘
- Web UI：搜索、书架、历史、下载队列、发现页、阅读器、设置中心
- 移动端：Android 用 Gio + 系统 WebView 内嵌本地 Web 服务（127.0.0.1:37889）；iOS 用 WKWebView 同理
- 配置中心是 SQLite：`data/site_catalog.db`
- **书源是 Go 里写死的适配器，不支持导入自定义源**

## 3. 我们关心的部分

| 可以借的 | 说明 |
|---|---|
| `internal/site/*` | 各站点的搜索/目录/正文适配器，纯 Go |
| `internal/pipeline` | 正文清洗、简繁转换 |
| `internal/exporter` | TXT/HTML/EPUB 导出 |
| `internal/config` | SQLite 配置中心（全局 + 站点级） |
| 架构 | 本地 HTTP 服务 + WebView 的移动端形态 |
| 聚合算法 | 归并 + 达量提前返回 + 取消慢源 |

## 4. 不能直接满足的

- 它是**小说**工具，不含漫画
- 没有 Venera 那种 **JS 自定义图源/书源**生态（这是栞的差异点）
- 它的 UI 是"下载器 + Web 阅读器"，不是原生阅读 App 的交互（书架网格、阅读器手势）
- 许可证 AGPL-3.0：基于它派生必须开源（含网络服务）；如果栞不开源，就只能参考思路，不能复用代码

## 5. 以它为基础的三条路线

| 路线 | 做法 | 成本 | 风险 |
|---|---|---|---|
| **A. 只借思路** | 把聚合算法、配置中心、导出流水线在 Flutter/Dart 里重做 | 中 | 无许可证问题；无代码复用 |
| **B. Go 内核 + Flutter 壳** | 把 `internal/site` 等编译成 Go 静态库（gomobile / cgo），Flutter 通过 FFI 调；UI 自己写 | 高 | iOS 上 Go 交叉编译、CGO、FAT 静态库都是坑 |
| **C. 内嵌 WebView 壳** | 照它移动端的做法：Go 后端跑本地 HTTP，WebView 加载，Flutter/原生只做壳 | 中 | UI 受 Web 技术栈限制；仍是 AGPL 派生 |

## 6. 结论（待确认）

如果目标是"栞"（Flutter，自有 UI + JS 源引擎），建议：
- 漫画与 UI 走现有 Flutter 方案，不动
- 小说部分先按 A 路线，从 go-novel-dl 学算法与站点适配细节
- 如果确实要复用它的 Go 适配器，就走 B，并接受 AGPL 开源义务

需要先确认：栞是否打算开源？接受 AGPL 吗？

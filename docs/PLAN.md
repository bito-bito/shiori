# 栞 / Shiori — 漫画 + 轻小说 聚合阅读器 · 规划书

> 版本 v0.1（规划稿） · 2026-12-06
> 目标：一个能在 iPhone / iPad 上装的阅读器，**一个搜索框同时搜漫画和轻小说**，结果按"同一部作品"自动归并；书源/图源全部可自定义、可导入、可分享。

---

## 1. 定位

**一句话**：Venera 的图源能力 + LiteTale 的书源能力 + 一个真正的跨作品聚合层。

三个必须做到的差异点（也是现有产品都没做好的地方）：

| # | 能力 | Venera | LiteTale | 栞 |
|---|---|---|---|---|
| 1 | 漫画 + 轻小说同一个 App、同一个搜索框 | ✗ | 部分（刚加漫画） | ✓ |
| 2 | 多源搜索后**按作品归并**，不是一个源一排卡片 | ✗ | ✗ | ✓ 核心 |
| 3 | 同一作品跨源章节合并，缺章自动换源 | ✗ | ✗ | ✓ 核心 |
| 4 | 自定义源：JS 脚本 + 无代码规则 + 本地/WebDAV | JS | 规则 | 三者都要 |

**明确不做**（v1）：
- 不做社区、不做评论聚合、不做推荐算法。
- 不内置任何"资源站"清单（源由用户导入，见 §11 合规）。
- 不做账号体系（只有源自身的登录）。

---

## 2. iOS 可安装性 —— 这是第一约束，先定死

App Store 对"聚合第三方站点内容 + 下载并执行外部脚本"的容忍度极低，**不能把上架当成主路径**。四条路线：

| 路线 | 成本 | 有效期 | 能力限制 | 适用 |
|---|---|---|---|---|
| **A. 无签名 IPA + 自签**（Sideloadly / AltStore / SideStore / ESign） | 0（免费 Apple ID）/ ¥688 年（付费开发者） | 免费 7 天需重签；付费 1 年 | 免费证书：无推送、无 iCloud、无 App Groups、无 Associated Domains；需开"开发者模式" | **主路径** |
| B. TestFlight | ¥688/年 | 每版 90 天 | 基本无限制，需过 Beta 审核 | 内测分发 |
| C. App Store | ¥688/年 + 合规改造 | 长期 | 见下 | 只做"合规壳"，不指望 |
| D. PWA（Web 版） | 低 | 永久 | 跨域受限，需自建代理；无后台下载 | 桌面端 / 兜底演示 |

### 约束（2026-12-06 确认：**无 Mac、无付费开发者账号**）

目标设备（2026-12-06 确认）：

| 设备 | 系统 | 结论 |
|---|---|---|
| iPhone 15 Pro | iOS 18 | TrollStore **不支持**（17.0.1+ 永不支持）→ 免费自签 / SideStore |
| iPad Pro 2024 (M4) | iPadOS 26（待确认，见下） | 同上 |
| 开发机 | Windows，且**未装 Flutter / git / Rust** | 首版包走"纯 CI 构建"，本地零工具链 |

> 注：iOS 不存在"24"这一代——苹果 2025 年从 18 直接跳到 **26**。那台 iPad 大概率是 iPadOS 26 或 18.x，需在"设置 → 通用 → 关于本机"再确认一次。这不影响技术决策（两者都 ≥17.0.1，都走自签），只影响 UI 是否要跟进 iOS 26 的液态玻璃风格。

**Deployment target 定 16.0**（覆盖更老的二手 iPad，我们的两台机器远高于此）。iPadOS 26 的新控件作为"M5 之后可选皮肤"，不进 v1 关键路径。

这两条直接砍掉"本机 Xcode 构建"和"TestFlight"两个选项，只剩一条路，但这条路是通的：

**仓库必须是 public**（GitHub 标准 runner 对公开仓库免费，含 macOS runner；私有仓库每月只有约 200 分钟 macOS 额度，够跑 10 次左右，完全不够迭代）。公开仓库也符合这类项目"源规范开放、社区共建"的定位。

### 决策
1. **主交付物 = GitHub Release 里的 `Shiori-x.y.z-ios-unsigned.ipa`**，与 LiteTale 的做法一致：CI 在 macOS runner 上 `flutter build ios --release --no-codesign`，把 `Runner.app` 打成 `Payload/` 结构 zip 成 ipa。用户自己签（Windows 上就能签）。
2. ~~TestFlight 通道~~ 无付费账号，不做。若日后买账号，`flutter build ipa --export-method app-store` 即可补上，架构不变。
3. App Store 版本做"合规壳"：内置源只放公共领域/官方免费内容（青空文库、ComicWalker 免费区、Project Gutenberg），源仓库地址不预置，JS 引擎默认关闭并由用户显式开启 —— 但仍**不保证能过审**，不作为排期依赖。
4. 产品设计必须**假设免费证书环境**：无 App Groups、无 iCloud、无推送、7 天过期。因此：
   - 分享扩展、Widget、iCloud 同步全部做成"可选能力"，缺失时降级为本地存储 + WebDAV 手动备份。
   - 首次启动引导里写明"7 天重签"提醒，并提供一键导出全部数据（zip）的入口。

> 结论：**iOS 一定能装，代价是"自签 + 定期重签"**。这是这类 App 的行业现状，不是我们的技术缺陷。

### 2.1 "不走签名、数据线直装"为什么不成立

iOS 的 AMFI 在**每次进程启动前**校验签名，无条件、无白名单（除非拿到 Apple 自己的平台签名）。所以：

- 数据线安装的所有工具（Sideloadly / AltStore / SideStore / Apple Configurator）**都在签名**，只是把"用你的 Apple ID 申请证书 → 签 → 装"这三步自动化了。
- "第三方应用"≠"免签名"。企业证书（¥299/年，需公司 + DUNS）也是签名，且滥用会被吊销，有法律风险，不做。
- ad-hoc 签名（`codesign -s -`）在 iOS 上不被接受。

**字面意义上"不签名"只有三条路**：

| 路径 | 条件 | 效果 | 评价 |
|---|---|---|---|
| **TrollStore** | iOS 14.0β2–16.6.1 / 16.7RC(20H18) / 17.0 | 永久安装、不过期、不用电脑、不用数据线 | 唯一真正满足诉求的方案；17.0.1+ 官方声明"永不支持" |
| 越狱 | 更窄的版本区间 | 同上，能力更强 | 不推荐，维护成本高 |
| PWA | 无 | 不用签名、永不过期，但非原生 | 跨域需代理、无后台下载、Safari 内存限制 |

**结论：签名方式与 App 本身解耦。** ipa 里不写任何签名相关逻辑，同一份 `Shiori-unsigned.ipa` 通吃 TrollStore 和自签两条路——装的时候再选，不影响开发。分发策略按"用户自选"设计：README 同时给 TrollStore 和 Sideloadly 两套步骤。

---

## 3. 技术选型

| 方案 | 说明 | 评价 |
|---|---|---|
| **Flutter + QuickJS + Rust 内核**（推荐） | UI 用 Flutter；源脚本跑 QuickJS（`flutter_qjs`，Venera 已在 iOS 上验证）；解析/归并/加密/图片处理放 Rust（`flutter_rust_bridge`） | iOS 一套代码，图源兼容性最好，性能可控 |
| Flutter 纯 Dart | 解析归并都在 Dart，靠 `html`/`json_path` 包 | 起步快，但大量源并发解析时 Dart 单线程较吃力；加密/图片处理弱 |
| 原生 SwiftUI | 体验最好 | 源规范要重写两遍（Android 无解），放弃 |
| React Native / Expo | JS 引擎天然有 | iOS 上跑不受信脚本反而更难隔离，生态弱于 Flutter |

**定案：Flutter 3.x（Dart 3）+ QuickJS + Rust 内核。**

- 引擎：`flutter_qjs`（fork of ekibun/flutter_qjs）。iOS 禁用 JIT，QuickJS 是解释器，正好不受影响；Venera-Next 已用它在 iOS 上跑图源，路径已验证。
- 抽象一层 `SourceRuntime` 接口，未来可换 JavaScriptCore / rquickjs 而不动业务层。
- 源脚本**预编译为 QuickJS 字节码缓存**（首次解析后存 `.qbc`），避免每次冷启动重新 parse。
- Rust 侧：`html5ever` 解析、`opencc` 繁简转换、`simhash`/`strsim` 相似度、AES/RSA 解密、`image` 缩放。跨平台（Android/Windows/macOS 以后复用）。

---

## 4. 总体架构

```
┌──────────────────────────── iOS App (Flutter) ────────────────────────────┐
│  UI 层：搜索 / 书库 / 详情 / 阅读器(漫画) / 阅读器(小说) / 源管理 / 设置      │
├───────────────────────────────────────────────────────────────────────────┤
│  应用服务：Aggregator · Library · Downloader · Sync · ReaderSession        │
├───────────────────────────────────────────────────────────────────────────┤
│  源适配层：SourceRegistry ─┬─ JsSourceAdapter   (Venera 兼容 + Novel 扩展) │
│                            ├─ RuleSourceAdapter (Legado/LiteTale JSON 子集) │
│                            └─ LocalSourceAdapter(WebDAV / 本地 EPUB / OPDS) │
├───────────────────────────────────────────────────────────────────────────┤
│  运行时：SourceRuntime(QuickJS) + NetworkBridge + HtmlBridge + CookieJar   │
├───────────────────────────────────────────────────────────────────────────┤
│  Rust 内核：html 解析 · 归并相似度 · 加密 · 图片处理 · DB 迁移辅助          │
├───────────────────────────────────────────────────────────────────────────┤
│  存储：SQLite(drift) · 文件缓存(图片/章节) · Keychain(源凭证)              │
└───────────────────────────────────────────────────────────────────────────┘
```

---

## 5. 统一数据模型（漫画/小说同构）

```dart
enum MediaType { comic, novel }

class Work {            // 某源上的一部作品
  String sourceKey, workId;
  MediaType type;
  String title, author, cover, desc;
  List<String> tags;
  WorkStatus status;    // ongoing/completed/paused/unknown
  String lang;
}

class Chapter {         // 章节/话
  String chapterId, title;
  double index;         // 由 "第12话"/"Vol.3 Ch.12"/"番外" 解析而来
  String? group;        // 汉化组/分卷
  DateTime? updatedAt;
}

sealed class Content { }                 // 一话的正文
class ComicContent extends Content { List<PageRef> pages; }
class NovelContent extends Content { List<Block> blocks; }  // Block: p / h / img / quote

class Series {          // ★ 聚合层：跨源归并后的"同一部作品"
  String id, canonicalTitle;
  MediaType type;
  List<WorkRef> members;      // 哪个源的哪一部
  MergeOrigin origin;         // auto / manual / user-split
  double confidence;
}
```

要点：
- `Work/Chapter` 是"源视图"，永远可重建；`Series` 和用户数据（书架、进度、书签、源配置）是"用户视图"，**永不因源更新而丢失**。
- `Series` 与 `Work` 多对多，用户可手动合并/拆分，结果写 `merge_override` 表并参与下次匹配。

---

## 6. 源体系（三层，全部可自定义）

### 6.1 JS 脚本源 —— 直接吃 Venera 的图源生态

沿用 Venera 的 `ComicSource` 类协议（`search` / `explore` / `categoryComics` / `comic.loadInfo` / `comic.loadEp` / `account` / `settings`），并扩展两处：
- `comic.loadEp` 返回 `{images}` 之外，允许返回 `{blocks}` → 同一套源可产出文字内容；
- 新增 `NovelSource` 基类（字段同构，`content.load` 返回 `blocks`）。

这样 **`venera-configs` 仓库里的现成图源可以直接导入**，冷启动就有生态。

```js
class DemoNovel extends NovelSource {
  key = "demo"; name = "示例小说网"; version = "1.0.0";
  search = {
    load: async (kw, options, page) => ({
      works: [], maxPage: 1
    })
  };
  work = { loadInfo: async (id) => ({ title: "", chapters: [{id:"1", title:"第一章", index:1}] }) };
  content = { load: async (workId, chapId) => ({
    blocks: [{ type: "p", text: "……" }]
  }) };
}
```

### 6.2 无代码规则源（给不会写 JS 的人）

兼容 Legado 书源 JSON 的子集 + LiteTale JSON，纯声明式、不执行脚本。App Store 版本只开这一层。

```json
{
  "engine": "rule", "type": "novel", "name": "某站", "host": "https://example.com",
  "search": { "url": "/search?q={{key}}&p={{page}}",
              "list": "@css:.result li", "title": "@css:a@text",
              "link": "@css:a@href", "cover": "@css:img@src" },
  "toc":    { "list": "@css:#list dd", "title": "@css:a@text", "link": "@css:a@href" },
  "content":{ "text": "@css:#content@html", "remove": ["@css:.ads"] }
}
```

### 6.3 内容源

WebDAV（坚果云/Nextcloud）、本地文件（EPUB/CBZ/PDF）、OPDS。EPUB 在 iOS 上可直接"交给 Apple Books"（LiteTale 的做法），也可内置解析。

### 6.4 源仓库与生命周期

- 仓库 JSON：`[{name, url|filename, version, description, type, capabilities}]`，支持多仓库地址、增量更新、失败回滚。
- 每个源有 `capabilities`（search/explore/ranking/login/favorites/comments/download），UI 据此隐藏不可用入口。
- 源签名：可选的 ed25519 `sig` 字段，导入第三方仓库时提示"未签名"。
- 源权限：首次启用时列出它请求过的全部域名，用户可见；提供"仅 Wi-Fi""禁止本机地址"开关。

---

## 7. 聚合搜索与作品归并（核心）

### 7.1 搜索流程

```
用户输入 → SearchSession
  ├─ 对每个启用源 fan-out（每源并发 2，全局并发 6）
  ├─ 单源超时 12s，失败降级为"该源不可用"角标
  ├─ 结果流式回传，先到先显示（不等最慢的源）
  └─ 归一化 → 归并 → 分组渲染
```

### 7.2 归一化

NFKC（全半角）→ 繁转简 → 去空白/标点/装饰符号 → 剥离 `[连载中]`、`（第3卷）`、`_最新章节` 等噪声 → 保留作者、话数作为辅助特征。

### 7.3 相似度与阈值

`score = 0.55·bigramDice(title) + 0.2·tokenSetRatio(title) + 0.15·author匹配 + 0.1·章节数接近度`

- `≥ 0.86` 自动归并
- `0.70–0.86` 标记"疑似同作"，UI 给一个"合并"按钮，一次点击永久记住
- `< 0.70` 视为不同作品
- 用户手动合并/拆分 → 写 `merge_override`，优先级最高且参与后续匹配（few-shot）

### 7.4 章节级聚合（差异化最明显的地方）

归并后的 `Series` 详情页展示**并集章节目录**，每章标注"哪些源有"：

```
第 1 话   ✓A ✓B ✓C
第 2 话   ✓A ✓B ✗C   ← 默认用 A，可点开换 B
第 3 话   ✓A ✗B ✗C
```

- 默认策略：优先"章节最全 + 最近更新"的源，整本连读不换源；
- 缺章时自动跳到有该章的源（可关）；
- 加载失败自动 fallback 到下一源（1 次重试 + 1 次换源）。

---

## 8. 阅读器（双模，一套壳）

**漫画**：纵向连续 / 左右翻页 / 双页（iPad 横屏）/ 条漫模式；预加载前后 2 话；双指缩放、点击区域可配；进度条按"话"而非"页"记忆。
**小说**：分页或滚动；字号/行距/字体文件导入/背景主题；段落级排版；插图内联；TTS 用系统 `AVSpeechSynthesizer`（后期）。

共用：`ReaderSession` 负责翻页状态机、进度落库节流（1s）、亮度/静音、护眼、屏幕常亮、手势（单击/双击/长按/边缘滑动）。

---

## 9. 书库 / 下载 / 同步

- **书架**：按 Series 而非 Work 组织；分组、置顶、未读角标、更新检查（后台可手动触发，受 iOS 限制不做真后台）。
- **下载**：漫画按话下载图片到沙盒，小说存结构化 JSON + 内嵌图；队列可暂停/重试/限并发；LRU 缓存上限可设（默认 2GB）。
- **进度**：本地 SQLite 为真相源；WebDAV 备份为 JSON 快照，字段级合并（进度取 max，书签取并集）。
- **备份/迁移**：一键导出 `shiori-backup.zip`（源配置 + 书架 + 进度 + 覆盖规则），用于 7 天重签后恢复 —— 免费证书场景下这是刚需。

---

## 10. iOS 工程细节（踩坑清单）

| 项 | 处理 |
|---|---|
| ATS | 源可能是 http，需 `NSAllowsArbitraryLoads`；自签版无所谓，上架版需说明或限制 https |
| 后台下载 | 只能用 URLSession 单次后台任务；不做长时后台，切后台即暂停并保存队列 |
| 内存 | 大图先降采样再解码（`ResizeImage`/Rust `image`），单张上限 4096px，OOM 是 iOS 最常见的崩溃 |
| Cookie 登录 | WKWebView 登录页 → 导出 Cookie 注入 `Network` 桥（同 Venera 的 `loginWithWebview`） |
| 字体 | 自定义字体注册到 `FontLoader`；加密章节的字体混淆留 P2 |
| 文件 | 全部走 `NSDocumentDirectory`，开 `UIFileSharingEnabled` 方便导出备份 |
| 深色/液态玻璃 | 跟随系统；iOS 26 风格控件可选用 `cupertino` 组件 |
| 证书过期 | 启动时检测 profile 剩余天数，<2 天弹出"导出备份"提醒 |

---

## 11. 合规与安全（必须写在文档里，不是免责声明了事）

1. **软件不内置、不分发任何内容源清单**；源由用户自行导入，等同浏览器。UI 里明确"内容由第三方站点提供"。
2. JS 运行时**默认关闭**（首次需用户在设置里显式开启并阅读风险提示）；开启后仍无文件系统访问、无原生桥暴露、只能通过 `Network/Html/UI/Convert` 四个门面出网。
3. 每个源可查看其访问过的域名列表；提供"仅 https""禁止内网地址（127./10./192.168./::1）"防护。
4. 源脚本执行加 CPU 中断（QuickJS `SetInterruptHandler`，单次调用 15s）+ 内存上限（64MB），超限直接 kill 上下文并标记该源异常。
5. 不实现任何绕过付费/DRM 的功能；不内置爬虫代理。

---

## 12. 工程结构

```
shiori/
├─ apps/shiori/                 # Flutter app
│  ├─ lib/
│  │  ├─ ui/ (search, library, detail, reader_comic, reader_novel, sources, settings)
│  │  ├─ services/ (aggregator, library, downloader, sync, readersession)
│  │  ├─ sources/ (registry, js_adapter, rule_adapter, local_adapter)
│  │  ├─ runtime/ (source_runtime, network_bridge, html_bridge, cookie_jar)
│  │  └─ data/ (db, dao, models)
│  ├─ ios/ (Runner, Runner.entitlements.free / .paid)
│  └─ test/
├─ crates/shiori_core/          # Rust: html, opencc, similarity, crypto, image
├─ packages/source_spec/        # 源协议 JSON Schema + 类型生成
├─ docs/ (PLAN.md, SOURCE_SPEC.md, IOS_INSTALL.md, LEGAL.md)
└─ .github/workflows/
   ├─ ci.yml          # analyze + test（ubuntu）
   └─ ios-ipa.yml     # tag 触发：macos-14 → flutter build ios --no-codesign → 打 ipa → Release
```

关键命令：

```bash
# 产物：build/ios/iphoneos/Runner.app
flutter build ios --release --no-codesign --dart-define=FLAVOR=oss
# 转 ipa（CI 里做）
mkdir -p Payload && cp -R Runner.app Payload/ && zip -qry Shiori-unsigned.ipa Payload
# TestFlight（需付费证书）
flutter build ipa --export-method app-store
```

---

## 13. 里程碑与验收

| 里程碑 | 内容 | 周期 | 验收标准 |
|---|---|---|---|
| **M0 打通** | Flutter 空壳 + QuickJS hello + 1 个 Venera 图源能搜出结果 + unsigned IPA 装到真机 | 1–1.5 周 | 真机上跑通"搜索→详情→看图"；ipa 能被 Sideloadly 签名安装 |
| **M1 单源可用** | 源管理（导入/启用/仓库/设置）+ 漫画阅读器 + 书架 | 2 周 | 3 个图源稳定；阅读体验接近 Venera |
| **M2 聚合** | 多源并发搜索 + 归一化归并 + Series 详情 + 章节级聚合 | 2.5 周 | 一次搜索 5 源 3 秒出首屏；同一作品归并准确率人工抽检 ≥90% |
| **M3 小说** | NovelSource + 规则源 + 小说阅读器 + EPUB | 2.5 周 | 2 个书源 + 1 个规则源 + EPUB 可读；排版不劣于 LiteTale |
| **M4 完备** | 下载/缓存/进度/WebDAV 备份/更新检查 | 2 周 | 断网可读已下载内容；换机可完整恢复 |
| **M5 发布** | CI 出 ipa、安装文档、内置公共领域演示源、崩溃上报（自建） | 1 周 | Release 页有可安装产物 + 一页纸安装教程 |

**范围已定：漫画与轻小说 v1 同时做到完整。**

两者共享约 75–80% 的骨架（源注册、聚合归并、书架、下载、进度、阅读器外壳、设置、备份），差异只在「解析器 + 渲染器 + 少数源能力」三处，所以"同时完整"不是 2 倍工作量，大约多 20%。

**单人总计 14–16 周；两人 8–9 周**（M2 聚合引擎与 M3 双解析器可并行，M3 内部漫画/小说两条线也要并行才有意义）。关键路径是 M2，不是 M3——聚合引擎做不出来，双端完整也只是两个独立 App 拼在一起。

---

## 14. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| App Store 拒审 | 无法上架 | 不以过审为排期依赖；主路径自签；上架版砍 JS 引擎 |
| 源站反爬/Cloudflare | 源大面积失效 | WKWebView 通道拿 Cookie；UA/Header 可配；源失败率面板；兼容 Venera 生态分摊维护 |
| 归并误判 | 体验崩坏 | 阈值保守 + 人工合并/拆分 + 覆盖记忆；宁可少归并不多 |
| iOS 内存/大图 | 崩溃 | 降采样 + 分块加载 + 崩溃率监控 |
| GPL 传染 | 许可证问题 | **不 fork LiteTale（GPLv3）**；只用其公开的规则格式做兼容；Venera 许可证需逐一确认后再决定是否参考代码 |
| 免费证书 7 天过期 | 用户流失 | 备份一键导出 + 重签提醒 + 文档写清 |
| 法律风险 | 项目被下架 | 见 §11；源不进仓库、不推广、作者免责声明 |

---

## 15. 决策记录

| # | 决策 | 状态 |
|---|---|---|
| 1 | v1 范围 = **漫画 + 轻小说同时做到完整** | ✅ 已定（2026-12-06） |
| 2 | iOS 分发 = 无签名 IPA + 免费 Apple ID 自签 | ✅ 已定（无付费账号） |
| 3 | 技术栈 = Flutter + QuickJS + Rust | ✅ 已定 |
| 4 | 无 Mac → iOS 构建 100% 交给 GitHub Actions（仓库须 public） | ✅ 已定 |
| 5 | 本地开发基准 = Android 模拟器 + Windows 桌面端（快速迭代），iOS 靠 CI 冒烟 | ✅ 已定 |

---

## 16. 网络与构建环境（实测，2026-12-06）

本机（Windows）实测结果：

| 依赖 | 状态 | 说明 |
|---|---|---|
| github.com / api.github.com / codeload | ✅ 通 | 克隆、Release、Actions 都正常 |
| raw.githubusercontent.com | ❌ **被阻断**（连接重置） | 用 `cdn.jsdelivr.net/gh/owner/repo@ref/path` 兜底，已验证可用 |
| pub.dev | ✅ 通 | 不需要 pub.flutter-io.cn（实测超时） |
| crates.io / static.crates.io | ✅ 通 | 备用 `rsproxy.cn` 也通 |
| storage.googleapis.com | ✅ 通 | Flutter SDK/engine 产物可下 |
| cdn.cocoapods.org | ❌ DNS 解析失败 | 只在 macOS 跑 `pod install` 时用到 |
| CocoaPods/Specs (GitHub) | ❌ 超时 | 同上 |
| 源站（linovelib / bilibili / mangadex） | ✅ 通 | |

**结论：写代码、拉依赖、跑 CI 都不需要 VPN。** 真正需要代理的只有两处：

1. **raw.githubusercontent.com** —— 有 jsdelivr 等价替代，不影响进度。
2. **CocoaPods** —— 只影响"在本机 Mac 上做真机调试"这一条路。

因此构建策略定为：

- **iOS 产物全部由 GitHub Actions `macos-15` runner 产出**（Xcode 16，才能编 iOS 18 SDK）。runner 在云端出网，不受本地限制，`pod install` 天然没问题；产物 ipa 从 `objects.githubusercontent.com` 下载（实测可达）。
- 本地 Windows 只做：Flutter/Dart 逻辑开发、Rust 内核、单元/集成测试、源脚本调试（纯 Dart 跑 QuickJS 也可）。
- **真机热调试放弃**。没有 Mac 就没有 Xcode/Instruments/热重载，反馈环是"改代码 → push → CI 20 分钟 → 下载 ipa → 装"。所以：

**无 Mac 下的迭代纪律（这条很重要，决定项目成败）**

1. **业务逻辑一律不写平台代码**。所有源解析、归并、DB、下载、阅读器状态机都在纯 Dart/Rust，能在 Windows 桌面端和 Android 上跑 —— 本地秒级验证。
2. **iOS 只保留"薄壳"**：3 个平台通道（Cookie 共享、系统字体、文件导出），每个不超过 100 行。
3. **Android/Windows 桌面端当"陪跑端"**：同一份 UI，本地即可看到 95% 的真实效果（含字体、大图、滚动性能）。
4. **每次 push 都跑 iOS 冒烟**（`flutter build ios --no-codesign` + 归档 ipa），确保 iOS 从不"红超过一天"。
5. **每周打一个带版本号的 ipa**，真机验收放在周末做一次，不做逐次安装。

---

### 16.1 本机零工具链下的 M0 策略

实测：本机只有 Node，**Flutter / Dart / git / Rust 全部未安装**。装齐 Flutter + Android SDK 约 4–6 GB、二十分钟起，不该作为第一天的阻塞项。

所以 M0 拆两步：

**M0-a（零本地依赖，今天就能做）**：仓库里只放 `pubspec.yaml` + `lib/main.dart` + workflow。CI 里先 `flutter create --platforms=ios .` 现场补齐 `ios/` 目录，再 `flutter build ios --release --no-codesign`。**本机不用装任何东西**，push 就能出 ipa。产物是"能装进 iPhone 的空壳"，专验最危险的环节。

**M0-b（装本地环境）**：装 Flutter（放 `C:\flutter`，不装 Android Studio，只装命令行 SDK）+ git + Rust。目标是在 Windows 桌面端跑同一份 UI，把反馈环从 20 分钟压到 5 秒。

**顺序不能反**：先证明"能装进手机"，再花时间搭本地环境。

---

## 17. 安装手册（用户视角，写进 README）

前提：一台 Windows 电脑 + iPhone + 免费 Apple ID + 数据线。

```
1. 电脑装 iTunes（微软商店版，提供 Apple 驱动）
2. 电脑装 Sideloadly（或 AltStore + AltServer，支持 Windows）
3. iPhone：设置 → 隐私与安全性 → 开发者模式 → 打开（需重启）
4. 下载 Release 里的 Shiori-x.y.z-unsigned.ipa
5. Sideloadly 里填自己的 Apple ID，拖入 ipa，点 Start
6. iPhone：设置 → 通用 → VPN与设备管理 → 信任该开发者
7. 打开 App（首次启动引导会提示"7 天后需重签"）
```

要点：

- **免费账号 7 天过期**，重签只是把 Sideloadly 那一步再做一次，**App 内的书库/进度不会丢**（除非删除 App）。所以"备份导出"必须好用。
- **每个免费账号最多同时 3 个自签 App**，同时最多注册 10 个 App ID/周 → **Bundle ID 定下来别改**。
- **两台设备（iPhone + iPad）各签一次，各自 7 天过期** → 强烈建议用 **SideStore**：配对文件只需在 Windows 上生成一次，之后靠 WireGuard 回环在设备本地自动续签，不用电脑、不用手动点。这是 iOS 18 下最接近"装完就不用管"的方案。
- **TrollStore 不适用于本机**：仅支持 14.0β2–16.6.1 / 16.7RC / 17.0；iPhone 15 Pro（iOS 18）和 iPad Pro 2024 都在 17.0.1 以上，官方声明永不支持。不要再往这条路上花时间。
- 不推荐任何"共享企业证书/第三方签名商店"，随时吊销且有账号风险。

> 一句话：**没有 Mac 也能开发，没有付费账号也能装，代价是"7 天一次的重签"和"iOS 只能靠 CI 验证"。**

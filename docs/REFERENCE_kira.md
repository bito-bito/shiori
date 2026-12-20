# 参考项目：Kira（caolib/kira）

> 2026-12-20 记录。来源：GitHub 仓库 + 官方文档 + 代码（README、docs/architecture.md、docs/novel.md、lib/models/*）。
> 结论：**MIT，Flutter，漫画+轻小说，iOS 可装**。栞要"学习它的成熟功能"，先学它的阅读器排版与设置模型。

## 1. 基本信息

| 项 | 值 |
|---|---|
| 仓库 | https://github.com/caolib/kira |
| 许可证 | **MIT**（可参考、可复用，保留版权声明即可） |
| 技术栈 | Flutter / Dart 3.11，Riverpod 3，go_router，dio，flutter_inappwebview，cached_network_image |
| 源 | **内置两个**：拷贝漫画、热辣漫画（写死在 Dart 里，无自定义源、无 JS 引擎） |
| 平台 | Android / iOS / Windows / Linux |
| 最新版 | v1.7.11（2026-12-20），iOS 为未签名 IPA |

## 2. 小说阅读器设置模型（重点学习对象）

`lib/models/novel_reader_settings.dart`（存储键 `reader_novel_settings_v1`）

| 设置 | 范围 | 默认 |
|---|---|---|
| 字号 fontSize | 10 – 48 | 20 |
| 行距 lineHeight | 1.0 – 3.0 | 1.8（下限 1.0，否则中文行重叠） |
| 段距 paragraphSpacing | 0 – 64 | 16 |
| 正文宽度 contentWidth | 320 – 1200 dp | 720 |
| 主题 lightThemeId / darkThemeId | paper / white / green / gray / dark + 自定义 | 浅色 white，深色 gray |
| 阅读模式 mode | scroll（连续滚动）/ paged（整页翻页） | scroll |
| 翻页 | realisticPageTurn / instantPageTurn | — |
| 音量键翻页 | bool | true |
| 隐藏空行 ignoreBlankParagraphs | bool | false（只影响显示，不动源数据与段落下标） |
| 专注模式 focus | 上/下遮罩比例、透明度 | — |
| 对话样式 dialogue | 引号集合（「」『』“”""）+ 浅/深色样式 | — |
| 字体 fontFamily | 跟随应用 / 系统 / 本地字体 | 跟随应用 |
| 常亮 keepScreenOn | bool | true |
| EPUB 原始排版 | bool | — |

其它要点：
- 设置**独立于漫画**，按浅/深色分别绑定主题
- 修改字号/宽度后，围绕**当前阅读段落**重排并保持位置
- 连续滚动在卷尾会**原位追加下一卷**，回滑到卷首拼接上一卷，只保留两卷正文
- 阅读进度保存到：「书 / 卷 / 章节 / 段落下标 / 段落相对视口位置」，不保存依赖屏幕的页码
- 滚动后防抖保存；切章、返回、进入后台时刷新

## 3. 漫画阅读器模块（文件即能力清单）

`lib/pages/reader/`：
- continuous / chain scroll（连续阅读，跨话拼接）
- double page（双页）
- page mode（翻页模式）
- double tap zoom / viewer mode（双击进入查看器）
- auto scroll（自动滚动）
- long press zoom（长按放大）
- desktop input / page viewport（桌面端适配）
- tap layout（点击区域布局）
- image cache / image pipeline（图片缓存与处理）

## 4. 栞当前差距

| 能力 | Kira | 栞现状 |
|---|---|---|
| 字号/行距/段距/宽度 | ✅ 全可调 | ❌ 写死 16/1.9 |
| 阅读主题 | ✅ 5 内置 + 自定义 | ❌ 跟随全局深色 |
| 滚动/翻页双模式 | ✅ | ❌ 仅滚动 |
| 阅读进度到段落 | ✅ | ❌ 只记到章节 |
| 字体选择 | ✅ | ❌ |
| 隐藏空行 | ✅ | ❌ |
| 漫画: 双击缩放/自动滚动/双页 | ✅ | ❌ 仅纵向列表 |

## 5. 移植原则（建议）

- **参考其参数与交互，用栞自己的架构实现**：栞用 `JsonStore` 持久化，不引 Riverpod / SharedPreferences
- 先做小说排版设置（收益最大、风险最低），再做滚动位置记忆，最后做分页/漫画增强
- 不直接拷贝 Kira 文件（它依赖 Riverpod 与自身工具库），避免带进一整套依赖
- 所有参考处保留对 Kira 的 MIT 归属说明（在 README / NOTICE 中）

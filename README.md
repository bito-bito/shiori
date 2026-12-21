# 栞 / Shiori

漫画 + 轻小说聚合阅读器。一个搜索框同时搜两类内容，按「同一部作品」跨源归并。
**不含任何内容源**——源由用户自行导入（JS 脚本 / 规则 JSON / 本地 / WebDAV）。

- 目标平台：iPhone、iPad（无 Mac，iOS 由 GitHub Actions 构建）
- 当前版本：**0.13.0**（DeepSeek AI 搜索/重排/书架整理/失败源分析 + 漫画图片分块还原 + 聚合搜索来源全选 + 源内分页搜索 + 搜索结果单行预览 + 站点标签分类与点标签搜索 + 本地 EPUB/TXT 书架 + 翻页阅读）
- 规划书：[docs/PLAN.md](docs/PLAN.md) · 源规范：[docs/SOURCE_SPEC.md](docs/SOURCE_SPEC.md) · 安装：[docs/IOS_INSTALL.md](docs/IOS_INSTALL.md) · 本地书库：[docs/LOCAL_LIBRARY.md](docs/LOCAL_LIBRARY.md)

## 在手机上先看一眼（Web 预览，无需签名）

```powershell
powershell -ExecutionPolicy Bypass -File tools/preview.ps1
```

启动后终端会打印局域网地址（形如 `http://192.168.x.x:8080`）。
iPhone / iPad 用 **Safari** 打开该地址 → 分享 → **添加到主屏幕**，即可像 App 一样全屏运行。

> 同一份 Dart 代码，不是另一个工程。用于在真机上验证布局、字体、滚动，以及快速给设计反馈。
> 若手机打不开：Windows 防火墙拦了入站 8080，需要放行 `node.exe` 或端口。

## 本地书架：导入 TXT / EPUB

书架右上角「导入」→ 选择一个或多个 `.txt` / `.epub` 文件 → 自动加入书架并复制到 App 内部。

- TXT：UTF-8 / GBK / UTF-16 自动识别，按「第 X 章」「序章」等拆章；无章节标题时按长度分段
- EPUB：读取 OPF 元数据、NCX 目录、封面与插图；没有可读章节时提示可能是 DRM
- 本地书独立保存在 App 支持目录，不依赖外部文件路径；重复文件自动去重
- 详见 [docs/LOCAL_LIBRARY.md](docs/LOCAL_LIBRARY.md)

## 阅读界面（参考 Wenku8_Flutter）

小说阅读页按「档案式排版」重做：顶部是书名和 `READ / 来源`，正文上方是
`第 N 章` + `CH.xxx / TEXT` 和章节大标题，正文默认使用衬线体和米色纸张，
底部提供上一章 / 目录 / 下一章，顶部有收藏和 `AA` 排版设置。
`AA → 阅读模式` 可在上下滚动和横向翻页之间切换：翻页模式下左右滑动、点按页面左右
1/3 或底部箭头都能翻页，章末继续翻会进入下一章。
界面布局参考了 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)
（B 站视频 BV1FeJe62Ers）的思路，本仓库未复制它的源码。

## 漫画图片加载

- 阅读器会读取 Venera 源 `onImageLoad` 返回的请求头、图片 URL 覆盖和 `modifyImage`。
- 禁漫等把整张图纵向切成多块后倒序排列的源，会先还原图片再显示；连续滚动和翻页模式都生效。
- 图片请求也走 App 的代理与超时设置。

## AI 助手（DeepSeek）

入口和设置：搜索页右上角星光按钮、书架右上角星光按钮，以及搜索失败面板里的「AI 分析失败原因」。首次使用在「源 → AI 助手 → DeepSeek 助手」填入 DeepSeek API Key，测试连接后保存。

- **搜索规划**：把自然语言转换成关键词、漫画/小说、搜索源、源排序和优先源。支持排序意图：最新、总排行、月排行、周排行、日排行、最多图片、最多喜欢；源声明了对应的搜索选项时会自动传入，没有匹配项则用源默认排序。「优先某源」只调整结果源顺序，不会把其它源排除；「只搜某源」才限定范围。
- **结果重排**：AI 搜索完成后，可以在每个源内部按匹配度调整结果顺序；设置里可以关闭，AI 重排失败会保留源原顺序。
- **书架整理**：书架右上角星光按钮，按类型/收藏/已读/本地/关键词筛选，并支持经确认后批量收藏或取消收藏。AI 不会删除书架条目。
- **失败源分析**：分析当前搜索失败的源，给出可能原因和建议；只提供思路，不会自动改源脚本。
- 源 key、类型和排序选项都在本地校验；AI 不能安装源、改规则或读取 Cookie。DeepSeek 失败时可以按原文关键词回退搜索。
- API Key 只保存在本机 App 数据目录，不进入源码；API 调用费用由用户自己的 DeepSeek 账号承担。
- 当前排序意图依赖源声明的选项标签；源没有对应选项时用源默认。按更新时间排序、按题材自动识别书架等源未声明或本地没有的条件暂不支持，会在计划说明里提示。网盘链接一键导入尚未接入。

## 搜索与站点标签

- 聚合搜索：每个源只显示一行横向预览（最多露出 12 条，可折叠），不混源；点源名、「在该站点搜索」或预览末尾的「查看全部 / 站内搜索」进入该源自己的搜索页。
- 来源面板支持「全选 / 取消全选」，并显示当前筛选下已选数量；取消只影响当前筛选出的源，漫画/小说筛选切换时其它已选源会保留。
- 源内搜索页：支持源声明的搜索选项（例如禁漫的排序），3 列封面网格，结果下方显示站点标签；翻到末尾自动加载下一页，也可以点「加载下一页」，不会再只看第一页。
- 漫画详情页按站点返回的类别展示标签（作者 / 标签 / 作品 / 角色 / 浏览量 / 更新时间）。点击可搜索的标签会在当前源里按该词搜索；「在该站搜索」按书名进入。
- 说明：标签动作目前只实现了“搜索”这一类；源自定义的其它点击动作（如跳分类页）和「相关推荐」暂未实现。

## 拿到 ipa

1. 推到 GitHub，`Actions → ios-ipa` 自动跑（首次约 6–10 分钟）。
2. 跑完在 Artifacts 里下 `Shiori-unsigned-ipa`；打 tag（`v0.1.0`）会自动挂到 Release。
3. 按 [docs/IOS_INSTALL.md](docs/IOS_INSTALL.md) 签名安装。

## 本地构建（可选，需要 Flutter）

```bash
flutter create --platforms=ios --org io --project-name shiori .
flutter pub get
flutter test
flutter build ios --release --no-codesign   # macOS
flutter build windows --release             # Windows 陪跑端
```

## 目录

```
lib/            应用代码（Flutter）
test/           离线单元测试
docs/           规划、源规范、安装手册、本地书库说明
.github/        iOS 构建流水线
```

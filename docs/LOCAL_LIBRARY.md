# 本地书架（TXT / EPUB）

从 0.10.0 开始，书架可以导入本地文件。入口：**书架** 页右上角「导入」，
也可以从空书架页中间的「导入 EPUB / TXT」进入。

## 使用

1. 点「导入」或「导入 EPUB / TXT」
2. 在系统文件选择器里选择 `.txt` 或 `.epub`（支持多选）
3. 导入完成后自动加入书架；点开进入详情页，再点「开始阅读」

文件会被复制到 App 支持目录 `local_books/<id>/` 下：

- `original.txt|epub`：原始文件备份
- `chapters/c0.json`、`c1.json`…：按章节切好的正文
- `img_001.png`…、`cover.jpg`：EPUB 插图与封面
- `local_books.json`：书架元信息（书名、作者、封面、章节列表）

相同内容（SHA-256 相同）重复导入会复用已有记录。移出书架只会移除书架条目，
不会删除 `local_books/` 下的文件；重新导入同一文件即可恢复。

## TXT

- 编码：UTF-8（含 BOM）、UTF-16 LE/BE、GBK 自动尝试
- 章节标题：`第 X 章 / 回 / 节 / 卷 / 部 / 篇 / 集 / 话`，以及
  `序章 / 楔子 / 引子 / 前言 / 尾声 / 终章 / 后记 / 番外 / Chapter N`；
  「第一章起航」这种没有空格的形式也支持
- 没有章节标题时按约 3200 字分段为「第 N 部分」，短文本为「全文」
- 会尝试从开头 40 行的 `作者：xxx` 读取作者

## EPUB

- 读取 `META-INF/container.xml` → OPF
- 书名、作者、简介来自 OPF 的 `dc:title` / `dc:creator` / `dc:description`
- 章节顺序按 `spine`，标题优先取 `toc.ncx` 的目录名，其次取正文里的
  `h1`–`h6`，再其次取 XHTML 的 `<title>`
- 封面优先级：`manifest` 的 `cover-image` → `metadata` 的 `meta[name=cover]`
  → `guide` 的 cover 引用
- 正文中的 `img` 会导出到 `img_xxx.*` 并作为插图显示；远程图片仍走网络
- 不支持的图片格式（如 SVG）会跳过
- 如果没有任何可读章节，会提示「可能被 DRM 加密，或格式不受支持」
- 目前只支持未加密 EPUB；Adobe/DRM 加密的正文无法读取

## 阅读器

本次同时重做了小说阅读页（参考 B 站视频
[【轻小说文库】我开发并开源了一款轻小说阅读APP](https://www.bilibili.com/video/BV1FeJe62Ers/)
及其开源项目 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)）：

- 顶部：书名 + `READ / 来源`、收藏/加入书架、`AA` 排版设置
- 正文：`第 N 章` / `CH.xxx / TEXT`、大号章节标题、默认衬线体、米色纸张
- 底部：上一章 / 目录 / 下一章
- 阅读设置仍使用移植自 Kira 的排版面板（字号、行距、段距、页边距、主题、字体等）
- 阅读模式支持上下滚动和横向翻页（`AA → 阅读模式`）；翻页模式下左右滑动、
  点按页面左右 1/3 或底部箭头翻页，章末继续翻会切到下一章
- 翻页使用标准平移动画，暂未实现 Kira 的仿真卷页
- 默认亮色主题改为米色纸张（`paper`），正文默认使用系统宋体（iOS 的
  Songti SC，缺失时回退到 Noto Serif CJK / serif）

### 尚未实现

- 竖排文字、大屏对页、仿真卷页动画、音量键翻页
- 段落级书签/高亮、章内查找、自动滚动
- 内置思源宋体（目前使用系统宋体回退）
- 本地书库的分类、系列分卷合并、书籍信息编辑

# 源规范 v0.1（草案）

> 状态：草案，M1 前定稿。目标：**能直接吃 Venera 的图源**，同时把轻小说纳入同一套模型。

## 0. 设计原则

1. **一份数据模型**：漫画和小说只在「内容产出」上不同（图片序列 vs 文本块），搜索、目录、详情、书架全部同构。
2. **两档门槛**：会写 JS 的写脚本源；不会写 JS 的填规则 JSON。两者产出的对象完全一致。
3. **默认不可信**：源是用户导入的第三方代码，运行时无文件系统、无原生接口，只能经四个门面出网。
4. **能力声明式**：源自己声明支持什么，UI 据此隐藏入口，不做「点了才知道不支持」。

## 1. 源仓库索引

用户可添加多个仓库地址，每个地址指向一个 JSON 数组：

```json
[
  {
    "name": "示例漫画源",
    "url": "https://example.com/sources/demo.js",
    "version": "1.0.3",
    "type": "comic",
    "engine": "js",
    "description": "可选",
    "sig": "ed25519:...（可选，未签名则提示用户）"
  },
  {
    "name": "示例书源",
    "filename": "rules/demo.json",
    "version": "1.0.0",
    "type": "novel",
    "engine": "rule"
  }
]
```

`url`（绝对地址）与 `filename`（相对仓库根）二选一。

## 2. 通用字段

| 字段 | 类型 | 说明 |
|---|---|---|
| `key` | string | 全局唯一，**永不变更**，用于关联书架/进度/设置 |
| `name` | string | 显示名 |
| `version` | semver | 源版本，变化时提示更新 |
| `minAppVersion` | semver | 低于此版本不加载 |
| `type` | `comic` \| `novel` | 决定详情页与阅读器 |
| `capabilities` | string[] | `search` `explore` `ranking` `login` `favorites` `comments` `download` `tags` |
| `hosts` | string[] | 静态声明的会访问的域名（用于权限提示） |
| `settings` | object | 见 §6 |
| `translation` | object | `zh_CN` / `zh_TW` / `en` 键值表 |

## 3. JS 引擎

### 3.1 兼容层

`ComicSource` 类的方法签名、返回结构、`Network` / `Html` / `Convert` / `UI` 桥接**与 Venera 保持一致**，因此 `venera-configs` 里的现成源可直接导入，无需改动。

差异只有一处扩展：

- `comic.loadEp(comicId, epId)` 除 `{images: string[]}` 外，允许返回 `{blocks: Block[]}`（图文混排的漫画，如条漫附文字）。

### 3.2 新增 `NovelSource`

```js
class DemoNovel extends NovelSource {
  key = "demo-novel"
  name = "示例小说网"
  version = "1.0.0"
  type = "novel"
  capabilities = ["search", "favorites"]

  search = {
    // 与 ComicSource.search 同构
    load: async (keyword, options, page) => ({
      works: [/* Work */],
      maxPage: 1,
    })
  }

  work = {
    loadInfo: async (id) => ({
      title: "", author: "", cover: "", description: "",
      tags: [], status: "ongoing",
      chapters: [{ id: "c1", title: "第一章", index: 1, group: null }],
    })
  }

  content = {
    // 返回结构化块，App 负责排版（而不是让源产出 HTML）
    load: async (workId, chapterId) => ({
      title: "第一章",
      blocks: [
        { type: "p", text: "正文……" },
        { type: "img", url: "https://.../a.jpg", alt: "插图" },
      ]
    })
  }
}
```

## 4. 规则引擎（无脚本）

不执行任何代码，纯声明式。兼容 Legado 书源 JSON 的一个子集，字段命名尽量对齐，降低迁移成本。

```json
{
  "engine": "rule",
  "type": "novel",
  "key": "demo-rule",
  "name": "示例规则源",
  "host": "https://example.com",
  "charset": "utf-8",
  "headers": { "User-Agent": "Mozilla/5.0" },
  "search": {
    "url": "/search?q={{key}}&page={{page}}",
    "list": "@css:.result li",
    "title": "@css:a@text",
    "link": "@css:a@href",
    "cover": "@css:img@src",
    "author": "@css:.author@text"
  },
  "detail": { "title": "@css:h1@text", "author": "@css:.author@text" },
  "toc": {
    "list": "@css:#list dd",
    "title": "@css:a@text",
    "link": "@css:a@href"
  },
  "content": {
    "text": "@css:#content@html",
    "remove": ["@css:.ads", "@css:script"],
    "paragraphSplit": "\n"
  }
}
```

选择器语法：`@css:<selector>@text|@html|@attr`、`@json:<jsonpath>`、`@regex:<pattern>`。
`{{key}}` `{{page}}` 为占位符，URL 编码由引擎处理。

## 5. 内容块 `Block`

| type | 字段 | 渲染 |
|---|---|---|
| `p` | `text` | 段落，支持行内强调 `**` / `*` |
| `h` | `text`, `level` | 标题 |
| `img` | `url`, `alt?` | 内联插图，点开全屏 |
| `quote` | `text` | 引用块 |
| `hr` | — | 分隔线 |

**不允许源直接下发 HTML**，避免样式污染与 XSS 面。

## 6. 源设置

```js
settings = {
  quality: { title: "画质", type: "select",
             options: [{value:"hd", text:"高清"}, {value:"sd", text:"省流"}],
             default: "hd" },
  useProxy: { title: "走代理", type: "switch", default: false },
}
```

`rule` 引擎支持 `settings` 的 `input` / `select` / `switch`，值可在 URL 模板中以 `{{setting:quality}}` 引用。

## 7. 错误约定

| 抛出 | 含义 | App 行为 |
|---|---|---|
| `Login expired` | 登录态失效 | 自动走重新登录，成功后重试一次 |
| `Rate limited` | 触发风控 | 指数退避，并在源卡片上标注 |
| `Not found` | 内容已删除 | 标记失效，从聚合目录中降权 |
| 其它异常 | 未知 | 该源本次搜索记为失败，不阻塞其它源 |

## 8. 安全边界

- 运行时无 `dart:io`、无文件、无进程、无原生通道；只有 `Network` / `Html` / `Convert` / `UI` 四个门面。
- 单次调用 CPU 上限 15s（QuickJS interrupt），内存上限 64MB，超限 kill 上下文。
- 出网默认禁止内网地址段（`127.` `10.` `192.168.` `169.254.` `::1`），可在设置里对单个源放开。
- 源只能访问自己声明的 `hosts`（运行时可发现新域名，但要用户确认一次）。

## 9. 兼容策略

- 源规范自身用 `schemaVersion` 标注；App 支持 `>=1.0 <2.0`。
- 破坏性变更只在大版本做，并提供自动迁移脚本（`rule` 源）与兼容 shim（`js` 源）。

# Legado（阅读 3.0）书源引擎

栞内置了一个 **Legado 书源规则引擎**，可以导入来自 GitHub / B 站等处的
阅读 3.0 书源 JSON（如 `ZWolken/Light-Novel-Yuedu-Source`、
`VirtualTowel/source-j-legado`）。

## 怎么用

1. 「源」页 → **Legado 书源** → 右上角 `+`
2. 填一个 JSON 地址（例如 ZWolken 的 `All_bookSource.json` 发布包地址），
   或把书源 JSON 粘贴进去
3. 也可以点「一键导入吉的书源集（轻小说 9 个）」，一次导入
   `bilinovel-like`、`bilinovel`、`esjzone`、`fishhawk`、`lk-lightnovel-us`、
   `masiro`、`rezero`、`wenku` 八个文件（不含需要自建服务器的 `fqweb` 和
   漫画源 `zaimanhua`）
4. 导入成功后，书源会出现在「搜索 → 管理搜索源」里，并自动勾选

管理页可以对单个书源启用/停用、删除。

搜索页顶部新增 **搜索内容：全部 / 漫画 / 小说** 切换：选择漫画时只会列出
漫画源并只搜漫画，小说同理；「我的书库」搜索也会按类型过滤。

## Cookie / 登录

- 书源请求会自动收集 `Set-Cookie` 到该源的 Cookie 库，并在后续请求中带上
- 管理页每个书源右侧 `⋮` → **设置 Cookie**：可以把浏览器登录后的 Cookie
  （`a=b; c=d`）贴进来，对该源所有请求生效，手动 Cookie 优先于自动收集的
- 如果书源 JSON 里有 `loginUrl`，设置 Cookie 的弹窗会显示并可一键复制登录地址
- 不支持在应用内打开登录页 / WebView 登录，需要自己登录后复制 Cookie

## 支持的能力

### 请求

- `searchUrl` / `exploreUrl` 里的 `{{key}}`、`{{page}}`、`{{host}}`、`{{sourceUrl}}`
- `{{表达式}}` 模板（`{{(page-1)*20}}`、`{{java.put('key',key)}}` 等）会用 JS 求值
- `url,{"method":"POST","body":"…","charset":"gbk","headers":{…}}` 选项
- 相对地址、`//host/path`
- GBK/GB2312/GB18030 解码
- 所有请求走应用「网络」设置里的代理与超时

### 规则

- Legado 默认写法：`class.x` / `id.x` / `tag.x` / `text.x` / `children`，
  `@` 链式选择，`.0` / `.-1` 索引
- 位置/排除语法：`!0`、`!0:1:2`、`!0:3`、`.0:1:3`、`[0]`、`[-1]`、
  `[0,2,5]`、`[0:10:2]`、`[!0:3]`、`[-1:0]`（反向）
- `@css:`、`@json:` / `$...`、`@regex:` / `##` 替换、简单 XPath
  （`//tag[@attr='v']/@attr` 之类）
- `&&` 字段拼接、`||` 备选
- `@js:`、`<js>`：通过 QuickJS 执行，绑定 `result`、`src`、`baseUrl`、
  `key`、`page`、`source`（含 `header`/`bookSourceUrl`）、`java`；
  `java.getString('规则')` 会在求值前展开；`java.put/get` 用变量表；
  `cache` / `cookie` 提供空实现桩
- `ruleBookInfo.init`（JS / CSS / 正则）
- 目录翻页 `nextTocUrl`、正文多页 `nextContentUrl`

### 章节正文

规则提取 HTML → 转纯文本段落；正文里的元信息（作者、更新时间等）是否
混入取决于书源自身的 `ruleContent`，可以在书源里加 `replaceRegex` 去掉。

## 不支持 / 已知限制

- `java.ajax` / `java.post` / `java.connect` 等**同步网络**调用只能返回空串，
  依赖它们的 JS 源会拿不到数据
- Java 互操作（`org.jsoup.Jsoup.parse(...)`、`java.getElement` 返回 Jsoup 对象、
  `importClass` 等）不支持
- `webView` / 浏览器验证类书源（Cloudflare 搜索、验证码等）不支持
- 需要登录 / Cookie 的书源暂不支持（没有 Cookie 持久化与登录界面）
- 规则里依赖 `java.ajax`、`org.jsoup` 等 Java 能力的 `{{表达式}}` 会返回空串
- `ruleExplore`（发现页）目前没有 UI 入口，只支持搜索

## 实现说明

- 引擎移植自 Apache-2.0 的 [leetomlee123/book](https://github.com/leetomlee123/book)
  的 `lib/source/`，放在 `lib/legado/`，网络层和 JS 运行时已改为栞自己的
  `NetConfig` 与 `flutter_qjs`
- 位置/排除语法的语义参考了 Legado 的 `AnalyzeByJSoup.kt`
- 第三方许可详见根目录 `THIRD_PARTY_NOTICES.md`

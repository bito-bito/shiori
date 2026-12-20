# Third-party notices

## leetomlee123/book（Apache License 2.0）

`lib/legado/` 下的书源规则引擎（`analyzer/`、`engine/`、`model/`、`net/`、`rule/`、
`util/`）移植并改写了：

- 项目：<https://github.com/leetomlee123/book>
- 许可证：Apache License 2.0，全文见 `licenses/Apache-2.0-book.txt`

Shiori 所做的修改：

- 包名和引用路径改为 Shiori；
- 网络层改为走 Shiori 的 `NetConfig`（代理 / 超时统一）与 `package:http`；
- JS 运行时由 flutter_js 换成 flutter_qjs，并补充最小桩实现；
- 补充 Legado 列表位置语法（`!0:3`、`.0`、`[0:10:2]` 等）；
- `BookInfo` 换成不依赖代码生成的简化模型；
- 去掉了原工程里与书源引擎无关的 WebView / 登录 / 书架代码。

## Legado 规则语义参考（未复制其代码）

- 项目：<https://github.com/gedoor/legado>
- 许可证：Apache License 2.0

`lib/legado/analyzer/css_analyzer.dart` 里的位置/排除语法（`!0:3`、`[!0:3]`、
`[0:10:2]`、`[-1:0]`）的语义参考了 Legado `AnalyzeByJSoup.kt` 的实现。

## 书源内容

应用本身不带任何第三方书源。用户导入的书源 JSON（例如
`ZWolken/Light-Novel-Yuedu-Source`、`VirtualTowel/source-j-legado`）
不随应用分发，其许可证与内容责任由各自仓库决定。

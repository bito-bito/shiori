/// 书源导入页里的一键导入预设（只放仓库地址，不内嵌第三方书源内容）。
library;

/// Zwolken 的轻小说书源合集（含国轻/日轻/日文原版，共 40+ 源）。
const kZwolkenLightNovelAll =
    'https://github.com/ZWolken/Light-Novel-Yuedu-Source/releases/download/v24-12-13/All_bookSource.json';

/// 吉的书源集 · 哔哩轻小说（单个文件）。
const kVirtualTowelBilinovel =
    'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/bilinovel.json';

/// 吉的书源集中的轻小说源（8 个文件，共 9 个书源）。
///
/// 没有包含：
/// - `fqweb.json`：需要用户自己填自建服务器地址，默认是占位符
/// - `zaimanhua.json`：漫画源，当前 Legado 引擎只处理小说正文
const List<String> kVirtualTowelLightNovelUrls = <String>[
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/bilinovel-like.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/bilinovel.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/esjzone.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/fishhawk.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/lk-lightnovel-us.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/masiro.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/rezero.json',
  'https://raw.githubusercontent.com/VirtualTowel/source-j-legado/main/wenku.json',
];

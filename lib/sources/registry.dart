import '../core/source.dart';
import 'mangadex_source.dart';

/// 所有可用源。M1 只有内置的 Dart 源；
/// M1.5 起这里会加入 QuickJS 源（从仓库导入），但接口不变。
class Sources {
  static final List<Source> all = <Source>[
    MangaDexSource(),
  ];

  static Source? byKey(String key) {
    for (final s in all) {
      if (s.key == key) return s;
    }
    return null;
  }
}

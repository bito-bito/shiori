import '../core/source.dart';
import '../legado/store.dart';
import '../runtime/js_source.dart';
import 'legado_source.dart';
import 'local_source.dart';
import 'mangadex_source.dart';
import 'repo.dart';
import 'sfacg_source.dart';

/// 所有可用源：内置 + 用户从仓库导入的 JS 源。
/// M1.5 起 JS 源和内置源实现同一个接口，UI 不需要区分。
class Sources {
  static final List<Source> all = <Source>[
    MangaDexSource(),
    SfacgSource(),
    LocalBookSource(),
  ];

  /// 参与在线搜索的源（不含本地图书）。
  static Iterable<Source> get searchableAll => all.where((s) => s.searchable);

  static Source? byKey(String key) {
    for (final s in all) {
      if (s.key == key) return s;
    }
    return null;
  }

  /// 把已安装的 JS 源挂进列表（引擎是懒创建的，这里很便宜）。
  static void loadInstalled() {
    for (final meta in SourceRepos.instance.installed) {
      if (byKey(meta.key) != null) continue;
      all.add(JsSource(
        key: meta.key,
        displayName: meta.name,
        script: '',
        version: meta.version,
      ));
    }
  }

  /// 重新挂载已导入的 Legado 书源（搜索启用状态由 SourceRegistry 统一管理）。
  static void reloadLegado() {
    all.removeWhere((s) => s is LegadoSource);
    for (final rec in LegadoSourceStore.instance.items) {
      if (byKey(rec.id) != null) continue;
      all.add(LegadoSource(rec));
    }
  }
}

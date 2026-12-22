import 'models.dart';

/// 源接口。M1 先用 Dart 实现的「内置源」把链路跑通，
/// M1.5 再在这个接口后面挂 QuickJS 运行时（兼容 Venera 的图源）。
abstract class Source {
  /// 全局唯一、永不变更的标识
  String get key;

  /// 显示名
  String get name;

  /// 内容类型
  MediaType get type;

  /// 是否参与在线聚合搜索（本地图书源为 false）
  bool get searchable => true;

  /// 是否内置（内置源不可删除，只能停用）
  bool get builtin => true;

  /// 支持的语种，用于 UI 提示
  String get language => '';

  Future<List<SearchItem>> search(String keyword, {int page = 1});

  /// 带分页信息的搜索。默认实现复用 [search]；Venera 源会额外给出 maxPage。
  Future<SearchPageResult> searchPage(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async =>
      SearchPageResult(items: await search(keyword, page: page));

  /// 源声明的搜索选项；目前 Venera JS 源会提供，其它源为空。
  Future<List<SourceSearchOption>> searchOptions() async => const [];

  /// 是否支持按字段搜索（综合 / 作品 / 作者 / 标签 / 角色）。
  /// 目前只有禁漫（Venera JS 源 `jm`）通过 [searchPageScoped] 生效。
  bool get supportsSearchScope => false;

  /// 带搜索字段范围的搜索。不支持范围的源自动退回 [searchPage]。
  Future<SearchPageResult> searchPageScoped(
    String keyword, {
    int page = 1,
    List<String>? options,
    SearchScope scope = SearchScope.all,
  }) =>
      searchPage(keyword, page: page, options: options);

  Future<WorkDetail> loadDetail(String id);

  Future<ChapterContent> loadChapter(String detailId, String chapterId);
}

/// 源抛出的可读错误，UI 直接展示 message。
class SourceException implements Exception {
  SourceException(this.message);
  final String message;
  @override
  String toString() => message;
}

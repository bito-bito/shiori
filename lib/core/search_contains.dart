import 'models.dart';

/// 禁漫作者搜索的“包含匹配”辅助。
///
/// 禁漫的搜索按整词/前缀匹配，而且有些短词会被当成精确作者名：
/// 例如输入 `Kawa` 不会返回作者 `KawaGawa` 的作品，但输入 `Kaw` 会。
/// 这里用短前缀查询拿一批候选，再在客户端按完整作者名做包含过滤。

/// 返回用于候选查询的短前缀；不适用时返回 null。
String? authorContainsPrefix(String query) {
  final q = query.trim();
  if (q.length < 4) return null;
  if (q.contains(RegExp(r'\s'))) return null;
  if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(q)) return null;
  return q.substring(0, 3);
}

/// 直接结果里是否有作者名正好等于查询词的作品。
///
/// 只有这种“精确作者命中”才可能需要前缀补查；普通标题/标签搜索不会触发。
bool directAuthorHasExactMatch(String query, Iterable<SearchItem> items) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return false;
  return items.any(
    (item) => (item.author ?? '').trim().toLowerCase() == q,
  );
}

/// 只保留作者名包含查询词的作品（大小写不敏感）。
List<SearchItem> filterAuthorContains(
  Iterable<SearchItem> items,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return items.toList(growable: false);
  return items
      .where((item) => (item.author ?? '').toLowerCase().contains(q))
      .toList(growable: false);
}

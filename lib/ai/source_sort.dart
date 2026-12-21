import '../core/models.dart';

/// 根据 AI 的排序意图，在源声明的搜索选项里找一个最匹配的下拉选项。
///
/// 返回 null 表示这个源没有匹配的排序选项（或者本来就只有默认选项），
/// 调用方应继续使用源的默认搜索选项。
List<String>? resolveAiSortOptions(
  List<SourceSearchOption> groups,
  String sortIntent,
) {
  if (groups.isEmpty || sortIntent == 'default') return null;
  var matched = false;
  final values = <String>[];
  for (final group in groups) {
    var value = group.defaultValue;
    for (final option in group.values) {
      if (_matchesLabel(option.label, sortIntent)) {
        value = option.value;
        matched = true;
        break;
      }
    }
    values.add(value);
  }
  return matched ? values : null;
}

bool _matchesLabel(String label, String intent) {
  final text = _normalize(label);
  if (text.isEmpty) return false;
  final hasMonth = _hasAny(text, const ['月排行', '月人氣', '月人气', 'month']);
  final hasWeek = _hasAny(text, const ['周排行', '週排行', 'week']);
  final hasDay = _hasAny(text, const ['日排行', '今日', 'today', 'daily']);
  switch (intent) {
    case 'latest':
      return _hasAny(text, const [
        '最新',
        '最近',
        'dateadded',
        'datepublished',
        'recent',
        'latest',
        'newest',
        'new',
      ]);
    case 'popular_month':
      return hasMonth;
    case 'popular_week':
      return hasWeek;
    case 'popular_day':
      return hasDay;
    case 'popular_all':
      if (hasMonth || hasWeek || hasDay) return false;
      return _hasAny(text, const [
            '总排行',
            '總排行',
            '总人气',
            '總人氣',
            '排行',
            '热门',
            '熱門',
            'popularall',
            'popular',
            'alltime',
            'ranking',
            'rank',
          ]) ||
          text == 'popular';
    case 'most_pages':
      return _hasAny(text, const [
        '最多图片',
        '最多圖片',
        '最多页',
        '最多頁',
        '页数最多',
        '頁數最多',
        '图片最多',
        '圖片最多',
        'mostpages',
        'pages',
      ]);
    case 'most_likes':
      return _hasAny(text, const [
        '最多喜欢',
        '最多喜歡',
        '最多收藏',
        '喜欢',
        '喜歡',
        'mostliked',
        'mostlikes',
        'likes',
        'favorite',
        'favorites',
      ]);
    default:
      return false;
  }
}

bool _hasAny(String text, List<String> needles) =>
    needles.any((needle) => text.contains(needle));

String _normalize(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\s_\-:：·|/\\()\[\]]'), '');

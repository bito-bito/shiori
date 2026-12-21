/// 传给 AI 的源描述（不包含 Cookie、脚本或源内部数据）。
class AiSourceInfo {
  const AiSourceInfo({
    required this.key,
    required this.name,
    required this.type,
  });

  final String key;
  final String name;
  final String type;

  Map<String, dynamic> toJson() => {'key': key, 'name': name, 'type': type};
}

class AiConfig {
  const AiConfig({
    required this.apiKey,
    this.baseUrl = 'https://api.deepseek.com',
    this.model = 'deepseek-chat',
  });

  final String apiKey;
  final String baseUrl;
  final String model;

  String get chatEndpoint {
    var base = baseUrl.trim();
    if (base.isEmpty) base = 'https://api.deepseek.com';
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    if (base.endsWith('/chat/completions')) return base;
    return '$base/chat/completions';
  }
}

/// AI 能请求的源内排序意图。具体每个源能否支持，由本地按源的选项映射。
const aiSortIntents = <String>{
  'default',
  'latest',
  'popular_all',
  'popular_month',
  'popular_week',
  'popular_day',
  'most_pages',
  'most_likes',
};

String aiSortIntentLabel(String value) {
  switch (value) {
    case 'latest':
      return '最新';
    case 'popular_all':
      return '总排行';
    case 'popular_month':
      return '月排行';
    case 'popular_week':
      return '周排行';
    case 'popular_day':
      return '日排行';
    case 'most_pages':
      return '最多图片';
    case 'most_likes':
      return '最多喜欢';
    default:
      return '源默认';
  }
}

/// DeepSeek 为一次 AI 搜索生成的计划。
class AiSearchPlan {
  const AiSearchPlan({
    required this.keyword,
    required this.mediaType,
    required this.sourceKeys,
    required this.explanation,
    this.sortIntent = 'default',
    this.preferredSourceKeys = const [],
  });

  final String keyword;
  final String mediaType;

  /// 用户明确要求限定的源；空数组表示沿用当前选择。
  final List<String> sourceKeys;

  /// 只是“优先/主要看某些源”时，用这个顺序把结果源提前。
  final List<String> preferredSourceKeys;
  final String sortIntent;
  final String explanation;
}

class AiRerankItem {
  const AiRerankItem({
    required this.sourceKey,
    required this.id,
    required this.title,
    this.author,
    this.tags = const [],
    this.description,
  });

  final String sourceKey;
  final String id;
  final String title;
  final String? author;
  final List<String> tags;
  final String? description;

  String get key => '$sourceKey\u001f$id';
}

class AiRankedItem {
  const AiRankedItem({
    required this.sourceKey,
    required this.id,
    this.reason = '',
  });

  final String sourceKey;
  final String id;
  final String reason;

  String get key => '$sourceKey\u001f$id';
}

class AiRerankResult {
  const AiRerankResult({required this.items, this.explanation = ''});

  final List<AiRankedItem> items;
  final String explanation;
}

/// DeepSeek 为“整理书架”生成的非破坏性筛选/收藏计划。
class AiShelfPlan {
  const AiShelfPlan({
    this.mediaType = 'all',
    this.favorite,
    this.read,
    this.local,
    this.keyword = '',
    this.action = 'none',
    this.explanation = '',
  });

  final String mediaType;
  final bool? favorite;
  final bool? read;
  final bool? local;
  final String keyword;

  /// none | favorite | unfavorite。不会包含删除操作。
  final String action;
  final String explanation;

  bool get hasFilter =>
      mediaType != 'all' ||
      favorite != null ||
      read != null ||
      local != null ||
      keyword.trim().isNotEmpty;
}

class AiFailureInfo {
  const AiFailureInfo({
    required this.sourceKey,
    required this.sourceName,
    required this.type,
    required this.message,
  });

  final String sourceKey;
  final String sourceName;
  final String type;
  final String message;

  Map<String, dynamic> toJson() => {
        'sourceKey': sourceKey,
        'sourceName': sourceName,
        'type': type,
        'message': message,
      };
}

class AiFailureAdvice {
  const AiFailureAdvice({
    required this.sourceKey,
    required this.sourceName,
    required this.cause,
    required this.advice,
  });

  final String sourceKey;
  final String sourceName;
  final String cause;
  final String advice;
}

class AiFailureDiagnosis {
  const AiFailureDiagnosis({required this.summary, required this.items});

  final String summary;
  final List<AiFailureAdvice> items;
}

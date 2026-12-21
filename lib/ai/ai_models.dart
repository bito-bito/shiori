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

/// DeepSeek 为一次 AI 搜索生成的计划。
class AiSearchPlan {
  const AiSearchPlan({
    required this.keyword,
    required this.mediaType,
    required this.sourceKeys,
    required this.explanation,
  });

  final String keyword;
  final String mediaType;
  final List<String> sourceKeys;
  final String explanation;
}

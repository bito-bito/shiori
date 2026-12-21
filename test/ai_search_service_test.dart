import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiori/ai/ai_models.dart';
import 'package:shiori/ai/ai_service.dart';
import 'package:shiori/ai/source_sort.dart';
import 'package:shiori/core/models.dart';

void main() {
  const config = AiConfig(
    apiKey: 'test-key',
    baseUrl: 'https://api.deepseek.com',
    model: 'deepseek-chat',
  );
  const sources = [
    AiSourceInfo(key: 'mangadex', name: 'MangaDex', type: 'comic'),
    AiSourceInfo(key: 'jm', name: '禁漫天堂', type: 'comic'),
    AiSourceInfo(key: 'linovelib', name: '哔哩轻小说', type: 'novel'),
  ];

  http.Response chatResponse(String content, {int status = 200}) =>
      http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': content},
              'finish_reason': 'stop',
            }
          ],
        }),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  test('AI 搜索计划会校验源 key 和内容类型', () async {
    Map<String, dynamic>? requestBody;
    final client = MockClient((request) async {
      requestBody = jsonDecode(request.body) as Map<String, dynamic>;
      expect(
        request.url.toString(),
        'https://api.deepseek.com/chat/completions',
      );
      expect(request.headers['authorization'], 'Bearer test-key');
      return chatResponse(
        jsonEncode({
          'keyword': '春物',
          'mediaType': 'novel',
          'sourceKeys': ['linovelib', 'jm', 'not-a-source'],
          'explanation': '选择轻小说源',
        }),
      );
    });

    final plan = await AiSearchService(client: client).planSearch(
      config: config,
      userQuery: '帮我找校园恋爱轻小说春物',
      currentMediaType: 'all',
      currentSourceKeys: {'mangadex'},
      sources: sources,
    );

    expect(plan.keyword, '春物');
    expect(plan.mediaType, 'novel');
    // jm 是漫画源、not-a-source 不存在，都应在本地白名单里被过滤掉。
    expect(plan.sourceKeys, ['linovelib']);
    expect(plan.explanation, '选择轻小说源');
    expect(requestBody?['model'], 'deepseek-chat');
    expect(requestBody?['temperature'], 0.2);
    expect((requestBody?['messages'] as List).length, 2);
  });

  test('AI 没有给出关键词时抛出可读错误', () async {
    final client = MockClient(
      (_) async => chatResponse(
        jsonEncode({
          'keyword': '',
          'mediaType': 'comic',
          'sourceKeys': ['jm'],
          'explanation': '只是浏览，无法生成搜索词',
        }),
      ),
    );

    expect(
      () => AiSearchService(client: client).planSearch(
        config: config,
        userQuery: '最近更新的漫画',
        currentMediaType: 'all',
        currentSourceKeys: const {},
        sources: sources,
      ),
      throwsA(
        isA<AiException>().having(
          (e) => e.message,
          'message',
          contains('没有提取到可搜索的关键词'),
        ),
      ),
    );
  });

  test('DeepSeek 返回非 JSON 内容时回退为可读错误', () async {
    final client = MockClient((_) async => chatResponse('这不是 JSON'));
    expect(
      () => AiSearchService(client: client).planSearch(
        config: config,
        userQuery: '碧蓝档案',
        currentMediaType: 'all',
        currentSourceKeys: const {},
        sources: sources,
      ),
      throwsA(isA<AiException>()),
    );
  });

  test('DeepSeek 鉴权失败给出明确提示', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {'message': 'invalid api key'}
        }),
        401,
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(
      () => AiSearchService(client: client).testConnection(config: config),
      throwsA(
        isA<AiException>().having(
          (e) => e.message,
          'message',
          contains('鉴权失败'),
        ),
      ),
    );
  });

  test('连接测试使用普通对话，不走 JSON 模式', () async {
    Map<String, dynamic>? body;
    final client = MockClient((request) async {
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return chatResponse('OK');
    });
    await AiSearchService(client: client).testConnection(config: config);
    expect(body?.containsKey('response_format'), false);
  });

  test('AI 计划会校验排序意图与优先源，优先源不扩大“只搜”范围', () async {
    final client = MockClient(
      (_) async => chatResponse(
        jsonEncode({
          'keyword': '碧蓝档案',
          'mediaType': 'comic',
          'sourceKeys': ['mangadex'],
          'preferredSourceKeys': ['jm', 'mangadex', 'linovelib'],
          'sortIntent': 'popular_month',
          'explanation': '只搜 MangaDex，按月刊行优先',
        }),
      ),
    );
    final plan = await AiSearchService(client: client).planSearch(
      config: config,
      userQuery: '只搜 MangaDex，按月排行优先禁漫',
      currentMediaType: 'all',
      currentSourceKeys: const {},
      sources: sources,
    );
    expect(plan.sourceKeys, ['mangadex']);
    // jm 被“只搜”范围排除；linovelib 不是漫画源。
    expect(plan.preferredSourceKeys, ['mangadex']);
    expect(plan.sortIntent, 'popular_month');
  });

  test('AI 的优先源会保留在当前范围内，并过滤到正确内容类型', () async {
    final client = MockClient(
      (_) async => chatResponse(
        jsonEncode({
          'keyword': '碧蓝档案',
          'mediaType': 'comic',
          'sourceKeys': [],
          'preferredSourceKeys': ['jm', 'linovelib', 'bad-key'],
          'sortIntent': 'unknown-sort',
          'explanation': '优先禁漫',
        }),
      ),
    );
    final plan = await AiSearchService(client: client).planSearch(
      config: config,
      userQuery: '碧蓝档案，优先禁漫',
      currentMediaType: 'all',
      currentSourceKeys: {'mangadex'},
      sources: sources,
    );
    expect(plan.sourceKeys, isEmpty);
    expect(plan.preferredSourceKeys, ['jm']);
    expect(plan.sortIntent, 'default');
  });

  test('AI 排序意图能映射到源的“最新/月排行”等选项', () {
    const groups = [
      SourceSearchOption(
        label: '排序',
        values: [
          SourceSearchOptionValue('mr', '最新'),
          SourceSearchOptionValue('mv', '總排行'),
          SourceSearchOptionValue('mv_m', '月排行'),
          SourceSearchOptionValue('tf', '最多喜歡'),
        ],
        defaultValue: 'mr',
      ),
      SourceSearchOption(
        label: '状态',
        values: [
          SourceSearchOptionValue('all', '全部'),
          SourceSearchOptionValue('st1', '連載'),
        ],
        defaultValue: 'all',
      ),
    ];
    expect(resolveAiSortOptions(groups, 'latest'), ['mr', 'all']);
    expect(resolveAiSortOptions(groups, 'popular_month'), ['mv_m', 'all']);
    expect(resolveAiSortOptions(groups, 'most_likes'), ['tf', 'all']);
    expect(resolveAiSortOptions(groups, 'popular_day'), isNull);
    expect(resolveAiSortOptions(groups, 'default'), isNull);
  });

  test('无标签的源排序选项也能识别英文排序标签', () {
    const groups = [
      SourceSearchOption(
        label: '',
        values: [
          SourceSearchOptionValue('0', 'Date Added'),
          SourceSearchOptionValue('2', 'Popular:Today'),
          SourceSearchOptionValue('4', 'Popular:Month'),
          SourceSearchOptionValue('5', 'Popular:Year'),
        ],
        defaultValue: '0',
      ),
    ];
    expect(resolveAiSortOptions(groups, 'latest'), ['0']);
    expect(resolveAiSortOptions(groups, 'popular_day'), ['2']);
    expect(resolveAiSortOptions(groups, 'popular_month'), ['4']);
    expect(resolveAiSortOptions(groups, 'popular_all'), ['5']);
  });

  test('AI 重排只接受候选里已有的结果，并去掉重复项', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      final payload = jsonDecode(
        (messages.last as Map)['content'] as String,
      ) as Map<String, dynamic>;
      expect(payload['items'], hasLength(3));
      expect(body['response_format'], {'type': 'json_object'});
      return chatResponse(
        jsonEncode({
          'ordered': [
            {'sourceKey': 'jm', 'id': 'b'},
            {'sourceKey': 'jm', 'id': 'unknown'},
            {'sourceKey': 'jm', 'id': 'a'},
            {'sourceKey': 'jm', 'id': 'a'},
          ],
          'explanation': '按匹配度重排',
        }),
      );
    });
    final result = await AiSearchService(client: client).rerankSearch(
      config: config,
      userQuery: '碧蓝档案',
      mediaType: 'comic',
      preferredSourceKeys: const ['jm'],
      sortIntent: 'popular_month',
      items: const [
        AiRerankItem(sourceKey: 'jm', id: 'a', title: 'A'),
        AiRerankItem(sourceKey: 'jm', id: 'b', title: 'B'),
        AiRerankItem(sourceKey: 'mangadex', id: 'c', title: 'C'),
      ],
    );
    expect(result.items.map((e) => e.key).toList(), ['jm\u001fb', 'jm\u001fa']);
    expect(result.explanation, '按匹配度重排');
  });

  test('书架计划解析布尔筛选和收藏动作', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['response_format'], {'type': 'json_object'});
      return chatResponse(
        jsonEncode({
          'mediaType': 'novel',
          'favorite': true,
          'read': false,
          'local': 'false',
          'keyword': '春物',
          'action': 'unfavorite',
          'explanation': '未读的收藏轻小说，取消收藏',
        }),
      );
    });
    final plan = await AiSearchService(client: client).planShelf(
      config: config,
      userQuery: '把未读的收藏轻小说取消收藏',
      shelfSummary: const {'total': 10, 'novel': 4},
    );
    expect(plan.mediaType, 'novel');
    expect(plan.favorite, isTrue);
    expect(plan.read, isFalse);
    expect(plan.local, isFalse);
    expect(plan.keyword, '春物');
    expect(plan.action, 'unfavorite');
  });

  test('失败源诊断只保留输入里的源，并补全源名称', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final messages = body['messages'] as List;
      final payload = jsonDecode(
        (messages.last as Map)['content'] as String,
      ) as Map<String, dynamic>;
      expect(payload['failures'], hasLength(2));
      return chatResponse(
        jsonEncode({
          'summary': '一个超时，一个解析失败',
          'items': [
            {
              'sourceKey': 'jm',
              'cause': '请求超时，可能是网络或代理问题',
              'advice': '检查代理后重试',
            },
            {
              'sourceKey': 'unknown',
              'cause': '编造的源',
              'advice': '忽略',
            },
            {
              'sourceKey': 'mangadex',
              'cause': '页面结构变化',
              'advice': '更新源脚本',
            },
          ],
        }),
      );
    });
    final diagnosis = await AiSearchService(client: client).diagnoseFailures(
      config: config,
      userQuery: '碧蓝档案',
      mediaType: 'comic',
      failures: const [
        AiFailureInfo(
          sourceKey: 'jm',
          sourceName: '禁漫天堂',
          type: 'comic',
          message: 'TimeoutException',
        ),
        AiFailureInfo(
          sourceKey: 'mangadex',
          sourceName: 'MangaDex',
          type: 'comic',
          message: 'FormatException',
        ),
      ],
    );
    expect(diagnosis.summary, '一个超时，一个解析失败');
    expect(diagnosis.items.map((e) => e.sourceKey).toList(), ['jm', 'mangadex']);
    expect(diagnosis.items.first.sourceName, '禁漫天堂');
    expect(diagnosis.items.last.advice, '更新源脚本');
  });

  test('API 地址会自动补齐 chat/completions 路径', () {
    expect(
      const AiConfig(apiKey: 'k', baseUrl: 'https://api.deepseek.com/')
          .chatEndpoint,
      'https://api.deepseek.com/chat/completions',
    );
    expect(
      const AiConfig(apiKey: 'k', baseUrl: 'https://api.deepseek.com/v1')
          .chatEndpoint,
      'https://api.deepseek.com/v1/chat/completions',
    );
  });
}

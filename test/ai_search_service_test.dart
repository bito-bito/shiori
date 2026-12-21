import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiori/ai/ai_models.dart';
import 'package:shiori/ai/ai_service.dart';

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

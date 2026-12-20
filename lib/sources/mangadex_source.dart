import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/models.dart';
import '../core/net_config.dart';
import '../core/source.dart';

/// 内置演示源：MangaDex 公开 API。
///
/// 选它做第一个源的原因：有正式 API、无需登录、返回结构化 JSON，
/// 能一次把「搜索 → 详情 → 章节 → 阅读」整条链路跑通，且不依赖任何脚本引擎。
/// 后续的 QuickJS 源会实现同一个 [Source] 接口，UI 层不需要改动。
class MangaDexSource extends Source {
  static const _host = 'api.mangadex.org';
  static const _uploads = 'https://uploads.mangadex.org';
  static const _ua = 'Shiori/0.1.0 (Flutter; +https://github.com/bito-bito/shiori)';

  final http.Client _client = NetConfig.instance.createClient();

  @override
  String get key => 'mangadex';

  @override
  String get name => 'MangaDex';

  @override
  MediaType get type => MediaType.comic;

  @override
  String get language => '多语言';

  Future<dynamic> _get(String path, [Map<String, dynamic>? query]) async {
    final qp = <String, dynamic>{};
    query?.forEach((k, v) {
      if (v is Iterable) {
        qp[k] = v.map((e) => '$e').toList();
      } else if (v != null) {
        qp[k] = '$v';
      }
    });
    final uri = Uri.https(_host, path, qp);
    late http.Response res;
    try {
      res = await _client
          .get(uri, headers: {'User-Agent': _ua, 'Accept': 'application/json'})
          .timeout(NetConfig.instance.timeout);
    } catch (e) {
      throw SourceException('网络请求失败：$e');
    }
    if (res.statusCode == 429) {
      throw SourceException('请求过于频繁，稍后再试');
    }
    if (res.statusCode >= 400) {
      throw SourceException('接口返回 ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// 从多语言 map 里挑一个最合适的标题：优先中文，其次英文，最后随便挑一个。
  String _pick(Map<String, dynamic>? map, {String fallback = ''}) {
    if (map == null || map.isEmpty) return fallback;
    for (final k in const ['zh', 'zh-hk', 'zh-hans', 'zh-hant', 'ja', 'en']) {
      final v = map[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    final first = map.values.firstWhere((v) => v is String && v.trim().isNotEmpty,
        orElse: () => '');
    return first.isEmpty ? fallback : first.toString();
  }

  String? _coverUrl(Map<String, dynamic> manga) {
    final rels = manga['relationships'];
    if (rels is! List) return null;
    for (final r in rels) {
      if (r is Map && r['type'] == 'cover_art') {
        final fileName = (r['attributes'] as Map?)?['fileName'];
        if (fileName is String && fileName.isNotEmpty) {
          return '$_uploads/covers/${manga['id']}/$fileName.256.jpg';
        }
      }
    }
    return null;
  }

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final offset = (page - 1) * 24;
    final json = await _get('/manga', {
      'limit': 24,
      'offset': offset,
      'title': keyword,
      'includes[]': ['cover_art'],
      'order[relevance]': 'desc',
      'contentRating[]': ['safe', 'suggestive'],
      'hasAvailableChapters': 'true',
    });
    final list = (json as Map)['data'] as List? ?? [];
    return list.map((e) {
      final m = e as Map<String, dynamic>;
      final a = (m['attributes'] as Map).cast<String, dynamic>();
      final tags = <String>[];
      for (final t in (a['tags'] as List? ?? [])) {
        final nm = (t as Map)['attributes']?['name'];
        if (nm is Map) {
          final v = _pick(nm.cast<String, dynamic>());
          if (v.isNotEmpty) tags.add(v);
        }
      }
      return SearchItem(
        sourceKey: key,
        id: m['id'] as String,
        title: _pick((a['title'] as Map?)?.cast<String, dynamic>(),
            fallback: m['id'] as String),
        cover: _coverUrl(m),
        tags: tags.take(4).toList(),
        description: _pick((a['description'] as Map?)?.cast<String, dynamic>()),
      );
    }).toList();
  }

  @override
  Future<WorkDetail> loadDetail(String id) async {
    final m = await _get('/manga/$id', {
      'includes[]': ['cover_art'],
    });
    final data = (m as Map)['data'] as Map<String, dynamic>;
    final a = (data['attributes'] as Map).cast<String, dynamic>();

    var chapters = await _feed(id, const ['zh', 'zh-hk']);
    if (chapters.isEmpty) {
      chapters = await _feed(id, const []);
    }

    final tags = <String>[];
    for (final t in (a['tags'] as List? ?? [])) {
      final nm = (t as Map)['attributes']?['name'];
      if (nm is Map) {
        final v = _pick(nm.cast<String, dynamic>());
        if (v.isNotEmpty) tags.add(v);
      }
    }

    return WorkDetail(
      sourceKey: key,
      id: id,
      title: _pick((a['title'] as Map?)?.cast<String, dynamic>(), fallback: id),
      cover: _coverUrl(data),
      description: _pick((a['description'] as Map?)?.cast<String, dynamic>()),
      tags: tags,
      chapters: chapters,
    );
  }

  Future<List<ChapterInfo>> _feed(String mangaId, List<String> langs) async {
    final query = <String, dynamic>{
      'limit': 500,
      'order[chapter]': 'asc',
      'includes[]': ['scanlation_group'],
    };
    if (langs.isNotEmpty) query['translatedLanguage[]'] = langs;
    final json = await _get('/manga/$mangaId/feed', query);
    final list = (json as Map)['data'] as List? ?? [];
    final out = <ChapterInfo>[];
    var auto = 1.0;
    for (final e in list) {
      final c = e as Map<String, dynamic>;
      final a = (c['attributes'] as Map).cast<String, dynamic>();
      final num = a['chapter'];
      final idx = double.tryParse('$num') ?? auto;
      auto = idx + 1;
      final title = (a['title'] as String?)?.trim() ?? '';
      String group = '';
      for (final r in (c['relationships'] as List? ?? [])) {
        if (r is Map && r['type'] == 'scanlation_group') {
          group = (r['attributes'] as Map?)?['name']?.toString() ?? '';
          break;
        }
      }
      out.add(ChapterInfo(
        id: c['id'] as String,
        index: idx,
        title: title.isEmpty ? '第 ${num ?? idx.toInt()} 话' : title,
        group: group.isEmpty ? null : group,
      ));
    }
    out.sort((x, y) => x.index.compareTo(y.index));
    return out;
  }

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final json = await _get('/at-home/server/$chapterId');
    final data = json as Map<String, dynamic>;
    final base = data['baseUrl'] as String?;
    final ch = data['chapter'] as Map?;
    final hash = ch?['hash'];
    final files = (ch?['data'] as List?)?.cast<String>() ?? const [];
    if (base == null || hash == null || files.isEmpty) {
      throw SourceException('这一话没有可用图片');
    }
    return ComicContent(
      files.map((f) => '$base/data/$hash/$f').toList(),
      title: 'MangaDex',
    );
  }
}

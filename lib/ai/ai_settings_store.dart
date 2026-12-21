import 'package:flutter/foundation.dart';

import '../store/json_store.dart';
import 'ai_models.dart';

/// DeepSeek 接入设置。API Key 只保存在本机 App 数据目录，不进入源码。
class AiSettingsStore extends ChangeNotifier {
  AiSettingsStore._();

  static final AiSettingsStore instance = AiSettingsStore._();

  final _store = JsonStore('ai_settings.json');

  String _apiKey = '';
  String _baseUrl = 'https://api.deepseek.com';
  String _model = 'deepseek-chat';
  bool _enabled = true;
  bool _rerankEnabled = true;
  bool _loaded = false;

  String get apiKey => _apiKey;
  String get baseUrl => _baseUrl;
  String get model => _model;
  bool get enabled => _enabled;
  bool get rerankEnabled => _rerankEnabled;
  bool get loaded => _loaded;
  bool get hasKey => _apiKey.trim().isNotEmpty;
  bool get configured => _enabled && hasKey;

  AiConfig get config => AiConfig(
        apiKey: _apiKey,
        baseUrl: _baseUrl,
        model: _model,
      );

  Future<void> load() async {
    final rows = await _store.readList();
    if (rows.isNotEmpty) {
      final r = rows.first;
      _apiKey = (r['apiKey'] as String?)?.trim() ?? '';
      final base = (r['baseUrl'] as String?)?.trim() ?? '';
      _baseUrl = base.isEmpty ? 'https://api.deepseek.com' : base;
      final model = (r['model'] as String?)?.trim() ?? '';
      _model = model.isEmpty ? 'deepseek-chat' : model;
      _enabled = r['enabled'] != false;
      _rerankEnabled = r['rerankEnabled'] != false;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> save({
    required String apiKey,
    required String baseUrl,
    required String model,
    required bool enabled,
    bool? rerankEnabled,
  }) async {
    _apiKey = apiKey.trim();
    _baseUrl = baseUrl.trim().isEmpty
        ? 'https://api.deepseek.com'
        : baseUrl.trim();
    _model = model.trim().isEmpty ? 'deepseek-chat' : model.trim();
    _enabled = enabled;
    if (rerankEnabled != null) _rerankEnabled = rerankEnabled;
    notifyListeners();
    await _store.writeList([
      {
        'apiKey': _apiKey,
        'baseUrl': _baseUrl,
        'model': _model,
        'enabled': _enabled,
        'rerankEnabled': _rerankEnabled,
      }
    ]);
  }

  Future<void> clearKey() async {
    _apiKey = '';
    _enabled = false;
    notifyListeners();
    await _store.writeList([
      {
        'apiKey': '',
        'baseUrl': _baseUrl,
        'model': _model,
        'enabled': false,
        'rerankEnabled': _rerankEnabled,
      }
    ]);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 极简 JSON 持久化：一个文件一个集合。
/// 之所以不用数据库，是因为 M1 的数据量还很小，且这样在 7 天重签后
/// 整包导出/导入最省事（备份就是一个 zip）。
class JsonStore {
  JsonStore(this.fileName);

  final String fileName;
  File? _file;

  Future<File> _ensure() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}/$fileName');
    if (!await f.exists()) {
      await f.create(recursive: true);
      await f.writeAsString('[]');
    }
    _file = f;
    return f;
  }

  Future<List<Map<String, dynamic>>> readList() async {
    try {
      final f = await _ensure();
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('JsonStore($fileName) 读取失败: $e');
      return [];
    }
  }

  Future<void> writeList(List<Map<String, dynamic>> items) async {
    try {
      final f = await _ensure();
      await f.writeAsString(jsonEncode(items));
    } catch (e) {
      debugPrint('JsonStore($fileName) 写入失败: $e');
    }
  }
}

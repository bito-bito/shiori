import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import 'platform_info.dart';

/// M0 外壳：只验证一件事 —— 这份代码能不能被 CI 编成 ipa 并装进 iPhone。
/// 刻意不引入任何第三方依赖，把首次构建的失败概率压到最低。
void main() => runApp(const ShioriApp());

const String _buildId = String.fromEnvironment('BUILD_ID', defaultValue: 'local');
const String _buildSha = String.fromEnvironment('BUILD_SHA', defaultValue: 'unknown');

class ShioriApp extends StatelessWidget {
  const ShioriApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '栞',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6B5B95),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  String get _deviceLabel {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'iPhone / iPad';
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.windows:
        return 'Windows（开发陪跑端）';
      default:
        return defaultTargetPlatform.name;
    }
  }

  String get _osVersion {
    try {
      return osVersion();
    } catch (_) {
      return '读取失败';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 40),
          children: [
            Text('栞', style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w700, letterSpacing: 8)),
            const SizedBox(height: 4),
            Text('Shiori · 漫画与轻小说聚合阅读器',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 28),
            _Card(
              title: '构建信息',
              rows: {
                '版本': '0.1.0 (M0)',
                '构建号': _buildId,
                '提交': _buildSha,
                '设备类型': _deviceLabel,
                '系统': _osVersion,
              },
            ),
            const SizedBox(height: 16),
            const _Card(
              title: 'M0 验收清单',
              rows: {
                'CI 能编出 ipa': '✓ 看到这行即通过',
                '设备能安装并启动': '正在验证',
                '读取系统信息': '✓ 上方已显示',
              },
            ),
            const SizedBox(height: 16),
            _Card(
              title: '下一步',
              rows: const {
                'M1': '源管理 + 漫画阅读器',
                'M2': '多源聚合搜索',
                'M3': '轻小说 / 规则源 / EPUB',
              },
              footer: '当前为空壳，不含任何内容源。',
              theme: theme,
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.rows,
    this.footer,
    this.theme,
  });

  final String title;
  final Map<String, String> rows;
  final String? footer;
  final ThemeData? theme;

  @override
  Widget build(BuildContext context) {
    final t = theme ?? Theme.of(context);
    final mono = t.textTheme.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      color: t.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.textTheme.titleSmall?.copyWith(
            color: t.colorScheme.primary)),
          const SizedBox(height: 12),
          for (final e in rows.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 88, child: Text(e.key, style: mono)),
                  Expanded(child: Text(e.value,
                      style: t.textTheme.bodyMedium?.copyWith(
                        color: t.colorScheme.onSurface))),
                ],
              ),
            ),
          if (footer != null) ...[
            const SizedBox(height: 10),
            Text(footer!, style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

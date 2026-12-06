import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/source.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';

class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: SourceRegistry.instance,
          builder: (context, _) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                Text('源', style: t.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700, letterSpacing: 2)),
                const SizedBox(height: 4),
                Text('内置源随 App 提供；自定义源在 M1.5 接入',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                for (final s in Sources.all) _sourceTile(t, s),
                const SizedBox(height: 24),
                _note(t),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _sourceTile(ThemeData t, Source s) {
    final enabled = SourceRegistry.instance.isEnabled(s.key);
    final isComic = s.type == MediaType.comic;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: t.colorScheme.primary.withValues(alpha: .18),
            child: Icon(isComic ? Icons.photo_library_outlined : Icons.menu_book_outlined,
                size: 18, color: t.colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: t.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text('${isComic ? "漫画" : "轻小说"} · ${s.language}',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Switch(
            value: enabled,
            onChanged: (v) => SourceRegistry.instance.setEnabled(s.key, v),
          ),
        ],
      ),
    );
  }

  Widget _note(ThemeData t) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.colorScheme.outlineVariant.withValues(alpha: .3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('关于源', style: t.textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(
            'M1 阶段跑通的是内置 Dart 源。下一步接入 QuickJS 运行时，'
            '让你能直接导入 Venera 格式的 JS 图源与规则书源，'
            '届时新增源不需要更新 App。',
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant, height: 1.6),
          ),
        ],
      ),
    );
  }
}

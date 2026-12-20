import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';

/// 管理搜索源：对应搜索页的「管理搜索源」入口。
class SearchSourcesPage extends StatefulWidget {
  const SearchSourcesPage({super.key, this.mediaType = 'all'});

  /// all | comic | novel
  final String mediaType;

  @override
  State<SearchSourcesPage> createState() => _SearchSourcesPageState();
}

class _SearchSourcesPageState extends State<SearchSourcesPage> {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final all = Sources.searchableAll.where((s) {
      if (widget.mediaType == 'comic') return s.type == MediaType.comic;
      if (widget.mediaType == 'novel') return s.type == MediaType.novel;
      return true;
    }).toList();
    final suffix = widget.mediaType == 'comic'
        ? '（漫画）'
        : widget.mediaType == 'novel'
            ? '（小说）'
            : '';
    return Scaffold(
      appBar: AppBar(title: Text('管理搜索源$suffix')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
            child: Text(
              '关掉的源不会出现在搜索结果里，但书架上的书不受影响。',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final s in all)
            SwitchListTile(
              title: Text(s.name),
              subtitle: Text(
                '${s.type == MediaType.novel ? '轻小说' : '漫画'} · ${s.key}',
              ),
              value: SourceRegistry.instance.isEnabled(s.key),
              onChanged: (v) async {
                await SourceRegistry.instance.setEnabled(s.key, v);
                if (mounted) setState(() {});
              },
            ),
        ],
      ),
    );
  }
}

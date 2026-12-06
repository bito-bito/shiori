// 本地验证脚本：不进 App 也能跑通源的数据链路。
// 用法：dart run tool/probe.dart "chainsaw man"
import 'package:shiori/core/models.dart';
import 'package:shiori/sources/mangadex_source.dart';

Future<void> main(List<String> args) async {
  final kw = args.isEmpty ? 'chainsaw' : args.join(' ');
  final src = MangaDexSource();

  print('== 搜索: $kw ==');
  final results = await src.search(kw);
  for (final r in results.take(5)) {
    print('  ${r.title}  [${r.tags.join(", ")}]  ${r.cover ?? ""}');
  }
  if (results.isEmpty) {
    print('  没有结果');
    return;
  }

  final first = results.first;
  print('\n== 详情: ${first.title} ==');
  final detail = await src.loadDetail(first.id);
  print('  标题: ${detail.title}');
  print('  分类: ${detail.tags.take(6).join(", ")}');
  print('  章节: ${detail.chapters.length} 话');
  for (final c in detail.chapters.take(3)) {
    print('    - ${c.title}  (index=${c.index}, group=${c.group})');
  }
  if (detail.chapters.isEmpty) return;

  final ch = detail.chapters.first;
  print('\n== 阅读: ${ch.title} ==');
  final content = await src.loadChapter(detail.id, ch.id);
  if (content is ComicContent) {
    print('  图片数: ${content.pages.length}');
    print('  第一张: ${content.pages.first}');
  }
}

import '../core/models.dart';
import 'ai_models.dart';

/// 本地执行 AI 书架筛选计划。AI 不直接改书架，只给出可确认的条件。
bool shelfItemMatchesAiPlan(
  ShelfItem item,
  AiShelfPlan plan, {
  required bool hasRead,
  required MediaType? sourceType,
}) {
  if (plan.mediaType != 'all' && sourceType?.name != plan.mediaType) {
    return false;
  }
  if (plan.favorite != null && item.favorite != plan.favorite) {
    return false;
  }
  if (plan.read != null && hasRead != plan.read) {
    return false;
  }
  final isLocal = item.sourceKey == 'local';
  if (plan.local != null && isLocal != plan.local) {
    return false;
  }
  final keyword = plan.keyword.trim().toLowerCase();
  if (keyword.isNotEmpty) {
    final haystack =
        '${item.title} ${item.author ?? ''}'.toLowerCase();
    if (!haystack.contains(keyword)) return false;
  }
  return true;
}

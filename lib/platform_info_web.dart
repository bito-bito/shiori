/// Web 端没有 dart:io，用 UA 里能拿到的信息兜底。
String osVersion() {
  return 'Web 预览（无 dart:io，无法读取系统版本）';
}

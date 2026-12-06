import 'dart:io' show Platform;

/// 原生端：拿到完整系统版本串，例如
/// "Version 18.1 (Build 22B83)" 或 "Windows 10.0.22631"。
String osVersion() {
  try {
    return Platform.operatingSystemVersion;
  } catch (_) {
    return '读取失败';
  }
}

import 'package:flutter/foundation.dart';

/// 简化的日志接口（移植自 leetomlee123/book 的 AppLog）。
class AppLog {
  AppLog._();

  static void d(String tag, String msg) => debugPrint('[$tag] $msg');

  static void i(String tag, String msg) => debugPrint('[$tag] $msg');

  static void w(String tag, String msg, {Object? error}) =>
      debugPrint('[$tag] $msg${error == null ? '' : ' : $error'}');

  static void e(
    String tag,
    String msg, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      debugPrint('[$tag] $msg${error == null ? '' : ' : $error'}');
}

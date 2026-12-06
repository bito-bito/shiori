import 'package:flutter/material.dart';

import 'store/stores.dart';
import 'ui/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SourceRegistry.instance.load();
  await ShelfStore.instance.load();
  await HistoryStore.instance.load();
  runApp(const ShioriApp());
}

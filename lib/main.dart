import 'package:flutter/material.dart';

import 'ai/ai_settings_store.dart';
import 'core/net_config.dart';
import 'legado/cookies.dart';
import 'legado/store.dart';
import 'local/local_store.dart';
import 'netdisk/netdisk_account_store.dart';
import 'sources/registry.dart';
import 'sources/repo.dart';
import 'store/chapter_cache_store.dart';
import 'store/jm_domain_store.dart';
import 'store/stores.dart';
import 'ui/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NetConfig.instance.load();
  await AiSettingsStore.instance.load();
  await NetdiskAccountStore.instance.load();
  await SourceRegistry.instance.load();
  await ShelfStore.instance.load();
  await HistoryStore.instance.load();
  await SearchPrefsStore.instance.load();
  await ReaderPrefsStore.instance.load();
  await SourceRepos.instance.load();
  await ChapterCacheStore.instance.load();
  await JmDomainStore.instance.load();
  await LegadoSourceStore.instance.load();
  await LegadoCookieStore.instance.load();
  await LocalBookStore.instance.load();
  Sources.loadInstalled();
  Sources.reloadLegado();
  runApp(const ShioriApp());
}

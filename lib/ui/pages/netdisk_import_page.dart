import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/models.dart';
import '../../local/book_archive.dart';
import '../../local/local_store.dart';
import '../../netdisk/netdisk_account_store.dart';
import '../../netdisk/netdisk_link_parser.dart';
import '../../netdisk/netdisk_models.dart';
import '../../netdisk/netdisk_service.dart';
import '../../store/stores.dart';
import 'netdisk_login_page.dart';

/// 粘贴百度/夸克分享链接 → 扫描 TXT/EPUB → 勾选 → 下载并加入书架。
class NetdiskImportPage extends StatefulWidget {
  const NetdiskImportPage({super.key});

  @override
  State<NetdiskImportPage> createState() => _NetdiskImportPageState();
}

class _NetdiskImportPageState extends State<NetdiskImportPage> {
  final _linkController = TextEditingController();
  final _codeController = TextEditingController();
  final _service = NetdiskService();

  NetdiskLink? _link;
  NetdiskScanResult? _result;
  final Set<String> _selected = <String>{};
  final List<String> _warnings = <String>[];
  final List<String> _failures = <String>[];

  bool _scanning = false;
  bool _importing = false;
  bool _cancelImport = false;
  int _done = 0;
  int _total = 0;
  String? _error;
  String _progress = '';

  @override
  void dispose() {
    _linkController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _clearLogin(NetdiskProvider provider) async {
    await NetdiskAccountStore.instance.clear(provider);
    // WebView 只用于网盘登录；清掉它的会话，避免下次打开登录页时还是旧账号。
    await CookieManager.instance().deleteAllCookies();
    if (!mounted) return;
    setState(() {
      _error = null;
    });
  }

  Future<void> _pasteLink() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    if (mounted) {
      setState(() {
        _linkController.text = text;
        _error = null;
      });
    }
  }

  Future<bool> _ensureLogin(
    NetdiskProvider provider, {
    bool force = false,
  }) async {
    if (!force && NetdiskAccountStore.instance.isLoggedIn(provider)) {
      return true;
    }
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NetdiskLoginPage(provider: provider),
      ),
    );
    return ok == true && NetdiskAccountStore.instance.isLoggedIn(provider);
  }

  Future<void> _scan() async {
    if (_scanning || _importing) return;
    final input = _linkController.text.trim();
    if (input.isEmpty) {
      setState(() => _error = '请先粘贴百度网盘或夸克网盘分享链接');
      return;
    }
    NetdiskLink link;
    try {
      link = NetdiskLinkParser.parse(input);
    } on NetdiskImportException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final typedCode = _codeController.text.trim();
    if (typedCode.isNotEmpty) {
      link = NetdiskLink(
        provider: link.provider,
        shareId: link.shareId,
        passcode: typedCode,
        uri: link.uri,
      );
    } else if (link.passcode.isNotEmpty) {
      _codeController.text = link.passcode;
    }
    setState(() {
      _scanning = true;
      _error = null;
      _result = null;
      _selected.clear();
      _link = link;
      _importing = false;
      _warnings.clear();
      _failures.clear();
      _progress = '';
    });
    try {
      final result = await _service.scan(link);
      if (!mounted) return;
      final files = [...result.files]
        ..sort((a, b) {
          final folderCompare = a.folder.toLowerCase().compareTo(
                b.folder.toLowerCase(),
              );
          if (folderCompare != 0) return folderCompare;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      final epubKeys = {
        for (final f in files)
          if (f.isEpub) f.key,
      };
      final fallback = files.isEmpty ? <String>{} : {for (final f in files) f.key};
      setState(() {
        _result = NetdiskScanResult(
          provider: result.provider,
          title: result.title,
          files: files,
          ignored: result.ignored,
          foldersVisited: result.foldersVisited,
          truncated: result.truncated,
        );
        _selected.addAll(epubKeys.isNotEmpty ? epubKeys : fallback);
        _scanning = false;
      });
    } on NetdiskImportException catch (e) {
      if (!mounted) return;
      if (e.loginRequired) {
        setState(() => _scanning = false);
        final ok = await _ensureLogin(link.provider, force: true);
        if (ok && mounted) {
          await _scan();
        } else if (mounted) {
          setState(() => _error = e.message);
        }
        return;
      }
      setState(() {
        _scanning = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = '解析失败：$e';
      });
    }
  }

  Future<void> _startImport() async {
    if (_scanning || _importing) return;
    final link = _link;
    final result = _result;
    if (link == null || result == null) return;
    final files = [
      for (final file in result.files)
        if (_selected.contains(file.key)) file,
    ];
    if (files.isEmpty) {
      _snack('先勾选要导入的书');
      return;
    }
    final loggedIn = await _ensureLogin(link.provider);
    if (!loggedIn || !mounted) return;

    setState(() {
      _importing = true;
      _cancelImport = false;
      _done = 0;
      _total = files.length;
      _failures.clear();
      _warnings.clear();
      _error = null;
      _progress = '准备开始…';
    });
    var success = 0;
    var stoppedForLogin = false;
    for (final file in files) {
      if (_cancelImport) break;
      if (!mounted) return;
      setState(() {
        _progress = '正在下载 ${_done + 1}/$_total：${file.name}';
      });
      try {
        final bytes = await _service.downloadFile(
          file,
          onWarning: (message) {
            if (mounted) setState(() => _warnings.add(message));
          },
        );
        final entries = file.isTxtZip
            ? extractBooksFromZip(file.name, bytes)
            : [
                BookArchiveEntry(name: file.name, bytes: bytes),
              ];
        if (entries.isEmpty) {
          throw const FormatException('压缩包里没有 TXT / EPUB');
        }
        var importedHere = 0;
        for (final entry in entries) {
          final meta = await LocalBookStore.instance.importBook(
            fileName: entry.name,
            bytes: entry.bytes,
          );
          await ShelfStore.instance.add(ShelfItem(
            sourceKey: 'local',
            id: meta.id,
            title: meta.title,
            cover: meta.cover,
            author: meta.author,
          ));
          importedHere++;
        }
        success += importedHere;
      } on NetdiskImportException catch (e) {
        _failures.add('${file.name}：${e.message}');
        if (e.loginRequired) {
          stoppedForLogin = true;
          _error = e.message;
        }
      } catch (e) {
        _failures.add('${file.name}：$e');
      }
      _done++;
      if (mounted) {
        setState(() {
          _progress = '已处理 $_done/$_total';
        });
      }
      if (stoppedForLogin) break;
    }
    if (!mounted) return;
    setState(() {
      _importing = false;
      _progress = '';
    });
    final lines = <String>[];
    if (success > 0) lines.add('成功导入 $success 本');
    if (_cancelImport) lines.add('已取消剩余文件');
    if (_failures.isNotEmpty) {
      lines.add('${_failures.length} 本失败：${_failures.first}');
      if (_failures.length > 1) {
        lines.add('其余失败：${_failures.skip(1).take(2).join('；')}');
      }
    }
    if (_warnings.isNotEmpty) {
      lines.add('提示：${_warnings.first}');
    }
    if (lines.isEmpty) lines.add('没有导入任何文件');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入结果'),
        content: SingleChildScrollView(
          child: Text(lines.join('\n'), style: const TextStyle(height: 1.5)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget _accountBar(ThemeData t) {
    return AnimatedBuilder(
      animation: NetdiskAccountStore.instance,
      builder: (context, _) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final provider in NetdiskProvider.values)
                if (NetdiskAccountStore.instance.isLoggedIn(provider))
                  InputChip(
                    avatar: const Icon(Icons.check_circle, size: 16),
                    label: Text('${provider.label}：已登录'),
                    onPressed: _importing
                        ? null
                        : () async {
                            await _ensureLogin(provider, force: true);
                          },
                    onDeleted: _importing ? null : () => _clearLogin(provider),
                    deleteButtonTooltipMessage: '退出登录',
                  )
                else
                  ActionChip(
                    avatar: const Icon(Icons.cloud_outlined, size: 16),
                    label: Text('${provider.label}：未登录'),
                    onPressed: _importing
                        ? null
                        : () async {
                            await _ensureLogin(provider, force: true);
                          },
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _form(ThemeData t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _linkController,
            maxLines: 3,
            minLines: 1,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: '分享链接',
              hintText: '粘贴百度网盘或夸克网盘的分享链接',
              helperText: '支持 TXT / EPUB（.txt.zip 会自动解压）；其它压缩包和格式忽略',
              suffixIcon: IconButton(
                tooltip: '粘贴剪贴板链接',
                icon: const Icon(Icons.content_paste),
                onPressed: _scanning || _importing ? null : _pasteLink,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _codeController,
            maxLength: 8,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: '提取码（可选）',
              hintText: '没有提取码就留空',
              counterText: '',
              helperText: '也可以直接粘贴“链接 + 提取码：xxxx”的整段文字',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '百度分享下载需要登录，且可能临时转存到你的网盘后清理；夸克分享下载也需要登录。',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _scanning || _importing ? null : _scan,
                icon: _scanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 18),
                label: Text(_scanning ? '解析中…' : '解析并扫描'),
              ),
            ],
          ),
          if (_result != null) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(Icons.auto_stories, size: 18, color: t.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${_result!.title} · 找到 ${_result!.files.length} 本可导入',
                    style: t.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (_result!.ignored > 0 || _result!.truncated)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  [
                    if (_result!.ignored > 0)
                      '忽略 ${_result!.ignored} 个其它格式文件',
                    if (_result!.truncated) '文件太多，扫描已截断',
                  ].join(' · '),
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (_result!.files.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  '没有找到 TXT / EPUB。这个分享里可能只有图片、压缩包或不支持的格式。',
                  style: t.textTheme.bodyMedium?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _quickSelect(ThemeData t) {
    final result = _result;
    if (result == null || result.files.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Wrap(
        spacing: 2,
        children: [
          TextButton(
            onPressed: _importing
                ? null
                : () => setState(() {
                      _selected
                        ..clear()
                        ..addAll(result.files.map((f) => f.key));
                    }),
            child: const Text('全选'),
          ),
          TextButton(
            onPressed: _importing
                ? null
                : () => setState(() {
                      _selected
                        ..clear()
                        ..addAll(result.files
                            .where((f) => f.isEpub)
                            .map((f) => f.key));
                    }),
            child: const Text('仅 EPUB'),
          ),
          TextButton(
            onPressed: _importing
                ? null
                : () => setState(() {
                      _selected
                        ..clear()
                        ..addAll(result.files
                            .where((f) => f.isTxt || f.isTxtZip)
                            .map((f) => f.key));
                    }),
            child: const Text('仅 TXT'),
          ),
          TextButton(
            onPressed: _importing
                ? null
                : () => setState(() => _selected.clear()),
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }

  Widget _fileList(ThemeData t) {
    final result = _result;
    if (result == null || result.files.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final file in result.files)
          CheckboxListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            value: _selected.contains(file.key),
            onChanged: _importing
                ? null
                : (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(file.key);
                      } else {
                        _selected.remove(file.key);
                      }
                    }),
            title: Text(
              file.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                file.formatLabel,
                if (file.folder.isNotEmpty) file.folder,
                formatBytes(file.size),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
          ),
      ],
    );
  }

  Widget _bottomBar(ThemeData t) {
    final result = _result;
    if (result == null || result.files.isEmpty) return const SizedBox.shrink();
    if (_importing) {
      final progress = _total == 0 ? null : _done / _total;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _progress.isEmpty ? '正在导入…' : _progress,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: _cancelImport
                        ? null
                        : () => setState(() => _cancelImport = true),
                    child: Text(_cancelImport ? '正在取消…' : '取消'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final selectedFiles = [
      for (final f in result.files)
        if (_selected.contains(f.key)) f,
    ];
    final totalBytes = selectedFiles.fold<int>(0, (sum, f) => sum + f.size);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '已选 ${selectedFiles.length} / ${result.files.length} 本'
                '${totalBytes > 0 ? ' · ${formatBytes(totalBytes)}' : ''}',
                style: t.textTheme.bodySmall?.copyWith(
                  color: t.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: _scanning || _importing || selectedFiles.isEmpty
                  ? null
                  : _startImport,
              icon: const Icon(Icons.download, size: 18),
              label: const Text('导入已选'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return PopScope(
      canPop: !_importing,
      child: Scaffold(
        appBar: AppBar(title: const Text('网盘链接导入')),
        body: Column(
          children: [
            _accountBar(t),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 20),
                children: [
                  _form(t),
                  _quickSelect(t),
                  _fileList(t),
                  if (_result != null && _result!.files.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: Text(
                        _result!.files.any((f) => f.isEpub)
                            ? '默认勾选 EPUB；可以手动勾选 TXT / TXT 压缩包，或点上方「全选」全部导入。'
                            : '默认勾选扫描到的书；可以点上方「全选」或「清空」调整。',
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _bottomBar(t),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../netdisk/netdisk_account_store.dart';
import '../../netdisk/netdisk_models.dart';
import '../../netdisk/netdisk_service.dart';

/// 百度/夸克的 App 内网页登录。登录完成后读取 WebView 的 Cookie 并校验保存。
class NetdiskLoginPage extends StatefulWidget {
  const NetdiskLoginPage({super.key, required this.provider});

  final NetdiskProvider provider;

  @override
  State<NetdiskLoginPage> createState() => _NetdiskLoginPageState();
}

class _NetdiskLoginPageState extends State<NetdiskLoginPage> {
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  String get _loginUrl => switch (widget.provider) {
        NetdiskProvider.baidu => 'https://pan.baidu.com/',
        NetdiskProvider.quark => 'https://pan.quark.cn/?fr=pc&platform=pc',
      };

  Future<List<Cookie>> _cookiesFor(String url) async {
    return CookieManager.instance().getCookies(url: WebUri(url));
  }

  String _cookieString(List<Cookie> cookies) {
    final entries = <String, String>{};
    for (final cookie in cookies) {
      if (cookie.name.trim().isEmpty || cookie.value.trim().isEmpty) continue;
      final expires = cookie.expiresDate;
      if (expires != null &&
          expires > 0 &&
          expires < DateTime.now().millisecondsSinceEpoch) {
        continue;
      }
      entries.putIfAbsent(cookie.name, () => cookie.value);
    }
    return entries.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> _wideViewport(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: r'''
(function () {
  var m = document.querySelector('meta[name="viewport"]');
  if (!m) {
    m = document.createElement('meta');
    m.setAttribute('name', 'viewport');
    document.head.appendChild(m);
  }
  m.setAttribute('content', 'width=1280, initial-scale=0.32, minimum-scale=0.2, maximum-scale=5, user-scalable=yes');
  window.dispatchEvent(new Event('resize'));
})();
''');
    } catch (_) {}
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String cookie;
      if (widget.provider == NetdiskProvider.baidu) {
        final pan = _cookieString(await _cookiesFor('https://pan.baidu.com/'));
        final root = _cookieString(await _cookiesFor('https://baidu.com/'));
        final panClean = sanitizeCookieHeader(pan);
        if (cookieValue(panClean, 'STOKEN').isEmpty ||
            cookieValue(panClean, 'BDUSS').isEmpty) {
          throw const NetdiskImportException(
            '还没有检测到百度登录（需要 BDUSS 与 Pan 域 STOKEN），请完成登录后再点「完成」',
            loginRequired: true,
          );
        }
        cookie = sanitizeCookieHeader('$panClean; $root');
      } else {
        final pan = _cookieString(await _cookiesFor('https://pan.quark.cn/'));
        final root = _cookieString(await _cookiesFor('https://quark.cn/'));
        cookie = sanitizeCookieHeader('$pan; $root');
        if (cookie.isEmpty) {
          throw const NetdiskImportException(
            '还没有检测到夸克登录，请完成登录后再点「完成」',
            loginRequired: true,
          );
        }
      }
      final nickname = await NetdiskService().validateLogin(
        widget.provider,
        cookie,
      );
      await NetdiskAccountStore.instance.saveCookie(
        widget.provider,
        cookie,
        nickname: widget.provider == NetdiskProvider.quark ? nickname : '',
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on NetdiskImportException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '读取登录状态失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.provider.label}登录'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _finish,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('完成'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
            color: t.colorScheme.primaryContainer.withValues(alpha: .35),
            child: Text(
              '在下面的网页完成${widget.provider.label}登录后，点右上角「完成」。网页按电脑版显示，可以双指缩放和左右拖动。登录态只保存在本机，不会上传给 DeepSeek 或写入安装包。',
              style: t.textTheme.bodySmall?.copyWith(height: 1.4),
            ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              color: t.colorScheme.errorContainer.withValues(alpha: .45),
              child: Text(
                _error!,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.error),
              ),
            ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: Stack(
              children: [
                InAppWebView(
                  initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
                  initialSettings: InAppWebViewSettings(
                    userAgent: _desktopUa,
                    javaScriptEnabled: true,
                    supportZoom: true,
                    useWideViewPort: true,
                    loadWithOverviewMode: true,
                    transparentBackground: false,
                  ),
                  onWebViewCreated: (controller) {},
                  onLoadStart: (controller, url) {
                    if (mounted) setState(() => _loading = true);
                  },
                  onLoadStop: (controller, url) {
                    _wideViewport(controller);
                    if (mounted) setState(() => _loading = false);
                  },
                  onReceivedError: (controller, request, error) {
                    if (mounted) {
                      setState(() {
                        _loading = false;
                        _error = '网页加载失败：${error.description}';
                      });
                    }
                  },
                ),
                if (_saving)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: .18),
                      child: const Center(
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

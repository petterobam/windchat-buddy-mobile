import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../l10n/l10n.dart';
import '../../windchat/mobile_product_state.dart';
import '../../windchat/windchat_auth.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// The Mobile sign-in path for the same AIGC Auth deployment as Desktop.
///
/// Auth finishes by redirecting to `windchatbuddy://auth/callback` with a
/// one-time token pair. The navigation delegate consumes that URL before the
/// platform handles the custom scheme, then the tokens go straight to secure
/// storage.
class WindChatLoginPage extends ConsumerStatefulWidget {
  const WindChatLoginPage({super.key, this.switchAccount = false});

  final bool switchAccount;

  @override
  ConsumerState<WindChatLoginPage> createState() => _WindChatLoginPageState();
}

class _WindChatLoginPageState extends ConsumerState<WindChatLoginPage> {
  late final WebViewController _controller;
  bool _finishing = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(mobileAnalyticsProvider.notifier).track('mobile.auth_login_started');
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final callback = _callback(request.url);
            if (callback != null) {
              unawaited(_finish(callback));
              return NavigationDecision.prevent;
            }
            final uri = Uri.tryParse(request.url);
            if (uri != null && uri.scheme != 'http' && uri.scheme != 'https' && uri.scheme != 'about') {
              if (const {'lark', 'feishu', 'sslocal', 'bytedance', 'intent'}.contains(uri.scheme)) {
                unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url == null) return;
            final callback = _callback(url);
            if (callback != null) unawaited(_finish(callback));
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            if (!mounted || error.isForMainFrame != true || _finishing) return;
            setState(() {
              _loading = false;
              _error = context.l10n.windChatLoginLoadError;
            });
          },
        ),
      )
      ..loadRequest(WindChatAuthConfig.loginUri(switchAccount: widget.switchAccount));
  }

  WindChatTokens? _callback(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    return parseWindChatAuthCallback(uri);
  }

  Future<void> _finish(WindChatTokens tokens) async {
    if (_finishing) return;
    _finishing = true;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      await ref.read(windChatAuthProvider.notifier).completeLogin(tokens);
      ref.read(mobileAnalyticsProvider.notifier).track('mobile.auth_login_succeeded');
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      ref.read(mobileAnalyticsProvider.notifier).track('mobile.auth_login_failed', status: 'failed');
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _loading = false;
        _error = context.l10n.windChatLoginVerifyError;
      });
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _loading = true;
    });
    unawaited(_controller.reload());
  }

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.windChatLoginPageTitle)),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(minHeight: 2)),
          if (_error case final message?)
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.error, size: 38, color: colors.warning),
                        const SizedBox(height: 14),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 18),
                        FilledButton(onPressed: _retry, child: Text(context.l10n.windChatLoginRetry)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

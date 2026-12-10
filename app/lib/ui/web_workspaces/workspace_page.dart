import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../l10n/l10n.dart';
import '../../state/voice_state.dart';
import '../chat/voice/voice_bridge.dart' show VoicePermission;
import '../../state/web_workspace_state.dart';
import '../../windchat/mobile_product_state.dart';
import '../../windchat/windchat_auth.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../windchat/windchat_login_page.dart';
import 'workspace_identity.dart';

const _trustedHosts = {
  'chat.huacemedia.com',
  'aigc-auth.huacemedia.com',
  'accounts.feishu.cn',
  'open.feishu.cn',
  'accounts.larksuite.com',
  'open.larksuite.com',
};
const _externalSchemes = {'lark', 'feishu', 'sslocal', 'bytedance', 'intent'};

class WebWorkspacePage extends ConsumerWidget {
  const WebWorkspacePage({super.key, required this.surface, required this.onMenu, required this.onClose});

  final WebWorkspaceSurface surface;
  final VoidCallback onMenu;
  final VoidCallback onClose;

  /// A pushed, authenticated Chat surface for settings/help entries.
  static Route<void> route(WebWorkspaceSurface surface) => MaterialPageRoute<void>(
    builder: (context) => WebWorkspacePage(
      surface: surface,
      onMenu: () => Navigator.of(context).pop(),
      onClose: () => Navigator.of(context).pop(),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(windChatAuthProvider);
    final user = auth.value?.user;
    // The hosted web surfaces own their scrolling and composer layout, but the
    // native shell must shrink their viewport when the software keyboard opens.
    return AnimatedPadding(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _WorkspaceHeader(surface: surface, onMenu: onMenu, onClose: onClose),
              Expanded(
                child: user == null
                    ? const _LoginRequired()
                    : _WorkspaceWebView(key: ValueKey('${surface.id}:${user.id}'), surface: surface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceHeader extends StatelessWidget {
  const _WorkspaceHeader({required this.surface, required this.onMenu, required this.onClose});

  final WebWorkspaceSurface surface;
  final VoidCallback onMenu;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = switch (surface) {
      WebWorkspaceSurface.messages => l10n.webWorkspaceMessages,
      WebWorkspaceSurface.meetings => l10n.webWorkspaceMeetings,
      WebWorkspaceSurface.documents => l10n.webWorkspaceDocuments,
      WebWorkspaceSurface.community || WebWorkspaceSurface.feedback => l10n.mobileHelpCommunityTitle,
      WebWorkspaceSurface.pluginPlaza => l10n.mobileHelpPluginsTitle,
      WebWorkspaceSurface.releases => l10n.mobileHelpUpdatesTitle,
      WebWorkspaceSurface.product => l10n.hubAbout,
    };
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: NavigationToolbar(
          leading: GlassIconButton(icon: AppIcons.menu, tooltip: l10n.shellChatList, onPressed: onMenu),
          middle: Text(title, style: Theme.of(context).textTheme.titleMedium),
          trailing: GlassIconButton(icon: AppIcons.close, tooltip: l10n.webWorkspaceBackToChat, onPressed: onClose),
        ),
      ),
    );
  }
}

class _LoginRequired extends ConsumerWidget {
  const _LoginRequired();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.chat, size: 46, color: theme.colorScheme.primary),
            const SizedBox(height: 18),
            Text(l10n.webWorkspaceLoginRequiredTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              l10n.webWorkspaceLoginRequiredBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () =>
                  Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const WindChatLoginPage())),
              icon: const Icon(AppIcons.account, size: 18),
              label: Text(l10n.webWorkspaceLogin),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceWebView extends ConsumerStatefulWidget {
  const _WorkspaceWebView({super.key, required this.surface});

  final WebWorkspaceSurface surface;

  @override
  ConsumerState<_WorkspaceWebView> createState() => _WorkspaceWebViewState();
}

class _WorkspaceWebViewState extends ConsumerState<_WorkspaceWebView> {
  WebViewController? _controller;
  Future<_WorkspaceSession>? _session;
  bool _loading = true;
  bool _firstLoadFinished = false;
  bool _injected = false;
  bool _recoveringAuth = false;
  bool _trustedPage = true;
  String? _error;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _session = _prepare();
  }

  Future<_WorkspaceSession> _prepare({bool forceRefresh = false}) async {
    final accessToken = await ref.read(windChatAuthProvider.notifier).validAccessToken(forceRefresh: forceRefresh);
    final stored = await ref.read(windChatSessionStoreProvider).read();
    if (stored == null || accessToken == null || accessToken.isEmpty) {
      throw const _WorkspaceSessionMissing();
    }
    final identity = await ref.read(mobileIdentityStoreProvider).readOrCreate();
    final user = ref.read(windChatAuthProvider).value?.user ?? stored.user;
    final cacheScope = user == null ? null : 'user-${user.id}';
    return _WorkspaceSession(
      tokens: stored.tokens,
      target: WebWorkspaceIdentity.uriFor(
        widget.surface,
        deviceId: identity.deviceId,
        installationId: identity.installationId,
        cacheScope: cacheScope,
        accessToken: accessToken,
        refreshToken: stored.tokens.refreshToken,
      ),
    );
  }

  void _rebuild({required bool forceRefresh}) {
    if (!mounted) return;
    setState(() {
      _error = null;
      _loading = true;
      _controller = null;
      _firstLoadFinished = false;
      _injected = false;
      _attempt += 1;
      _session = _prepare(forceRefresh: forceRefresh);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return FutureBuilder<_WorkspaceSession>(
      future: _session,
      builder: (context, snap) {
        if (snap.hasError) {
          final missing = snap.error is _WorkspaceSessionMissing;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.error, size: 38, color: theme.colorScheme.error),
                  const SizedBox(height: 14),
                  Text(
                    missing ? l10n.webWorkspaceLoginRequiredTitle : l10n.webWorkspaceLoadFailed,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => _rebuild(forceRefresh: true), child: Text(l10n.webWorkspaceRetry)),
                ],
              ),
            ),
          );
        }
        final session = snap.data;
        if (session == null) {
          return const Center(child: CircularProgressIndicator());
        }
        _controller ??= _createController(session);
        return Stack(
          fit: StackFit.expand,
          children: [
            WebViewWidget(key: ValueKey(_attempt), controller: _controller!),
            if (_loading) const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(minHeight: 2)),
            if (_error case final error?)
              Positioned.fill(
                child: ColoredBox(
                  color: theme.colorScheme.surface,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.error, size: 38, color: theme.colorScheme.error),
                          const SizedBox(height: 14),
                          Text(error, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => _rebuild(forceRefresh: true),
                            child: Text(l10n.webWorkspaceRetry),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  WebViewController _createController(_WorkspaceSession session) {
    final controller =
        WebViewController(
            onPermissionRequest: (request) async {
              final wantsAudio = request.types.contains(WebViewPermissionResourceType.microphone);
              if (wantsAudio) {
                final permission = await ref.read(voiceBridgeProvider).requestPermission();
                if (permission == VoicePermission.granted) {
                  await request.grant();
                  return;
                }
              }
              await request.deny();
            },
          )
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Theme.of(context).colorScheme.surface)
          ..addJavaScriptChannel(
            'WindBuddyTokenSync',
            onMessageReceived: (message) {
              if (!_trustedPage) return;
              unawaited(_adoptTokens(message.message));
            },
          )
          ..addJavaScriptChannel(
            'WindBuddyWorkspaceAuth',
            onMessageReceived: (message) {
              if (!_trustedPage || _recoveringAuth) return;
              try {
                final value = jsonDecode(message.message);
                if (value is Map && value['type'] == 'auth_required') {
                  _recoveringAuth = true;
                  _rebuild(forceRefresh: true);
                }
              } catch (_) {
                // Ignore malformed bridge messages from the embedded page.
              }
            },
          )
          ..setNavigationDelegate(
            NavigationDelegate(
              onNavigationRequest: (request) {
                final uri = Uri.tryParse(request.url);
                if (uri == null) return NavigationDecision.prevent;
                if (uri.scheme == 'http' || uri.scheme == 'https') {
                  if (_trustedHosts.contains(uri.host)) return NavigationDecision.navigate;
                  unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
                  return NavigationDecision.prevent;
                }
                if (_externalSchemes.contains(uri.scheme)) {
                  unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
                }
                return NavigationDecision.prevent;
              },
              onUrlChange: (change) {
                final uri = Uri.tryParse(change.url ?? '');
                _trustedPage = uri?.host == 'chat.huacemedia.com';
              },
              onPageStarted: (_) {
                if (mounted) setState(() => _loading = true);
              },
              onPageFinished: (url) {
                if (!mounted) return;
                final uri = Uri.tryParse(url);
                if (!_firstLoadFinished && uri?.host == 'chat.huacemedia.com') {
                  _firstLoadFinished = true;
                  unawaited(_installTokenBridge(session));
                  return;
                }
                if (_injected) setState(() => _loading = false);
              },
              onWebResourceError: (error) {
                if (!mounted || error.isForMainFrame != true) return;
                setState(() {
                  _loading = false;
                  _error = context.l10n.webWorkspaceLoadFailed;
                });
              },
            ),
          )
          ..loadRequest(session.target);
    return controller;
  }

  Future<void> _installTokenBridge(_WorkspaceSession session) async {
    final controller = _controller;
    if (controller == null || _injected) return;
    _injected = true;
    final syncScript = '''
(() => {
  if (window.__windBuddyTokenSyncInstalled) return true;
  window.__windBuddyTokenSyncInstalled = true;
  const original = Storage.prototype.setItem;
  Storage.prototype.setItem = function(key, value) {
    const result = original.call(this, key, value);
    if (this === window.localStorage && (key === 'access_token' || key === 'refresh_token')) {
      const access = window.localStorage.getItem('access_token') || '';
      const refresh = window.localStorage.getItem('refresh_token') || '';
      if (access && refresh && window.WindBuddyTokenSync) {
        window.WindBuddyTokenSync.postMessage(JSON.stringify({access_token: access, refresh_token: refresh}));
      }
    }
    return result;
  };
  return true;
})()
''';
    final tokenScript =
        '''
(() => {
  const access = ${jsonEncode(session.tokens.accessToken)};
  const refresh = ${jsonEncode(session.tokens.refreshToken)};
  const existingAccess = localStorage.getItem('access_token') || '';
  const existingRefresh = localStorage.getItem('refresh_token') || '';
  if (existingAccess && existingRefresh) {
    if (existingAccess !== access || existingRefresh !== refresh) {
      window.WindBuddyTokenSync?.postMessage(JSON.stringify({
        access_token: existingAccess,
        refresh_token: existingRefresh,
      }));
    }
    return false;
  }
  localStorage.setItem('access_token', access);
  localStorage.setItem('refresh_token', refresh);
  window.location.reload();
  return true;
})()
''';
    try {
      await controller.runJavaScript(syncScript);
      await controller.runJavaScript(tokenScript);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _recoveringAuth = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _adoptTokens(String raw) async {
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return;
      final access = value['access_token']?.toString() ?? '';
      final refresh = value['refresh_token']?.toString() ?? '';
      if (access.isEmpty || refresh.isEmpty) return;
      await ref
          .read(windChatAuthProvider.notifier)
          .adoptCompanionTokens(WindChatTokens(accessToken: access, refreshToken: refresh));
    } catch (_) {
      // A damaged bridge message is ignored; the page keeps its own copy.
    }
  }
}

class _WorkspaceSession {
  const _WorkspaceSession({required this.tokens, required this.target});

  final WindChatTokens tokens;
  final Uri target;
}

class _WorkspaceSessionMissing implements Exception {
  const _WorkspaceSessionMissing();
}

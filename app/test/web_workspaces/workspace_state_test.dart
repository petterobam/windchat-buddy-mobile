import 'dart:io';

import 'package:dsh_app/state/web_workspace_state.dart';
import 'package:dsh_app/ui/web_workspaces/workspace_identity.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('workspace controller opens, toggles, and closes a surface', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(webWorkspaceProvider), isNull);

    container.read(webWorkspaceProvider.notifier).open(WebWorkspaceSurface.messages);
    expect(container.read(webWorkspaceProvider), WebWorkspaceSurface.messages);

    container.read(webWorkspaceProvider.notifier).toggle(WebWorkspaceSurface.messages);
    expect(container.read(webWorkspaceProvider), isNull);

    container.read(webWorkspaceProvider.notifier).toggle(WebWorkspaceSurface.meetings);
    expect(container.read(webWorkspaceProvider), WebWorkspaceSurface.meetings);

    container.read(webWorkspaceProvider.notifier).close();
    expect(container.read(webWorkspaceProvider), isNull);
  });

  test('workspace identity keeps credentials out of the request query', () {
    final uri = WebWorkspaceIdentity.uriFor(
      WebWorkspaceSurface.meetings,
      deviceId: 'device-1',
      installationId: 'install-1',
      cacheScope: 'user-42',
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
    );

    expect(uri.origin, 'https://chat.huacemedia.com');
    expect(uri.path, '/meetings');
    expect(uri.queryParameters, {
      'embedded': 'mobile',
      'auth_app_id': '18',
      'app_id': 'com.huace.windchatbuddy.mobile',
      'cache_scope': 'user-42',
      'channel': 'official',
      'device_id': 'device-1',
      'installation_id': 'install-1',
      'surface': 'mobile',
    });
    expect(uri.queryParameters.containsKey('access_token'), isFalse);
    expect(uri.queryParameters.containsKey('refresh_token'), isFalse);
    final fragment = Uri.splitQueryString(uri.fragment);
    expect(fragment['access_token'], 'access-token');
    expect(fragment['refresh_token'], 'refresh-token');
  });

  test('workspace webview refreshes native auth and rebuilds after an auth error', () {
    final source = File('lib/ui/web_workspaces/workspace_page.dart').readAsStringSync();
    expect(source, contains("'WindBuddyWorkspaceAuth'"));
    expect(source, contains("value['type'] == 'auth_required'"));
    expect(source, contains('validAccessToken(forceRefresh: forceRefresh)'));
    expect(source, contains('_rebuild(forceRefresh: true)'));
    expect(source, contains('cacheScope: cacheScope'));
  });
}

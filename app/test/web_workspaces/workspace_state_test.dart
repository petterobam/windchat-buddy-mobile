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

  test('workspace identity is carried as non-secret query parameters', () {
    final uri = WebWorkspaceIdentity.uriFor(
      WebWorkspaceSurface.meetings,
      deviceId: 'device-1',
      installationId: 'install-1',
    );

    expect(uri.origin, 'https://chat.huacemedia.com');
    expect(uri.path, '/meetings');
    expect(uri.queryParameters, {
      'embedded': 'mobile',
      'auth_app_id': '18',
      'app_id': 'com.huace.windchatbuddy.mobile',
      'channel': 'official',
      'device_id': 'device-1',
      'installation_id': 'install-1',
      'surface': 'mobile',
    });
  });
}

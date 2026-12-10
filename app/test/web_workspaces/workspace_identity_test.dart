import 'package:dsh_app/state/web_workspace_state.dart';
import 'package:dsh_app/ui/web_workspaces/workspace_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standalone Chat surfaces keep their route and query', () {
    final uri = WebWorkspaceIdentity.uriFor(
      WebWorkspaceSurface.feedback,
      deviceId: 'device',
      installationId: 'install',
      cacheScope: 'user-7',
      accessToken: 'access',
      refreshToken: 'refresh',
    );

    expect(uri.path, '/community');
    expect(uri.queryParameters['tab'], 'feedback');
    expect(uri.queryParameters['surface'], 'mobile');
    expect(uri.queryParameters['cache_scope'], 'user-7');
    expect(uri.fragment, contains('access_token=access'));
    expect(uri.fragment, contains('refresh_token=refresh'));
  });

  test('product and release surfaces use the Chat standalone paths', () {
    Uri uri(WebWorkspaceSurface surface) => WebWorkspaceIdentity.uriFor(
      surface,
      deviceId: 'device',
      installationId: 'install',
      accessToken: 'access',
      refreshToken: 'refresh',
    );

    expect(uri(WebWorkspaceSurface.product).path, '/product');
    expect(uri(WebWorkspaceSurface.releases).path, '/releases');
    expect(uri(WebWorkspaceSurface.pluginPlaza).path, '/plugins');
  });
}

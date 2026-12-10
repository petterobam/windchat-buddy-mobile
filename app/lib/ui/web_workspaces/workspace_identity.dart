import '../../state/web_workspace_state.dart';

/// Product identity sent to the WindChat web surfaces.
///
/// This is not a credential. The server still derives the signed-in user from
/// the bearer token and can reject an unknown product or device.
abstract final class WebWorkspaceIdentity {
  static const origin = 'https://chat.huacemedia.com';
  static const authAppId = 18;
  static const productAppId = 'com.huace.windchatbuddy.mobile';
  static const channel = 'official';
  static const surface = 'mobile';

  static Uri uriFor(
    WebWorkspaceSurface workspace, {
    required String deviceId,
    required String installationId,
    String? cacheScope,
    required String accessToken,
    required String refreshToken,
  }) {
    final query = <String, String>{
      'embedded': surface,
      'auth_app_id': '$authAppId',
      'app_id': productAppId,
      'channel': channel,
      'device_id': deviceId,
      'installation_id': installationId,
      'surface': surface,
      ...workspace.query,
    };
    if (cacheScope != null && cacheScope.isNotEmpty) query['cache_scope'] = cacheScope;
    // Keep credentials out of the request line/server logs. auth.ts consumes
    // this one-time fragment before the page renders and removes it from history.
    final fragment = Uri(queryParameters: {'access_token': accessToken, 'refresh_token': refreshToken}).query;
    return Uri.parse('$origin/${workspace.route}').replace(queryParameters: query, fragment: fragment);
  }
}

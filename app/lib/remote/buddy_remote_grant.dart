import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// First-party Buddy Remote authorization endpoint.
///
/// The AIGC App18 access token never goes to the Remote Server. It is used
/// only here to obtain a short-lived, audience-scoped Remote grant.
abstract final class BuddyRemoteGrantConfig {
  static const baseUrl = String.fromEnvironment(
    'BUDDY_REMOTE_GRANT_BASE_URL',
    defaultValue: 'https://chat.huacemedia.com',
  );
  static const apiBase = '$baseUrl/api/buddy/remote/v1';

  /// Development-only token for a locally running auth-disabled backend.
  /// Empty in production builds.
  static const devToken = String.fromEnvironment('BUDDY_REMOTE_GRANT_DEV_TOKEN');
}

class BuddyRemoteGrant {
  const BuddyRemoteGrant({
    required this.grant,
    required this.remoteUrl,
    required this.expiresAt,
    required this.buddyUserId,
  });

  final String grant;
  final String remoteUrl;
  final DateTime expiresAt;
  final String buddyUserId;
}

class BuddyRemoteGrantException implements Exception {
  const BuddyRemoteGrantException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class BuddyRemoteGrantApi {
  BuddyRemoteGrantApi({http.Client? client, Uri? apiBase})
    : _client = client ?? http.Client(),
      _apiBase = _normalizeBase(apiBase ?? Uri.parse(BuddyRemoteGrantConfig.apiBase));

  final http.Client _client;
  final Uri _apiBase;

  static Uri _normalizeBase(Uri value) {
    final path = value.path.endsWith('/') ? value.path : '${value.path}/';
    return value.replace(path: path);
  }

  Future<BuddyRemoteGrant> issue({
    required String accessToken,
    required String intent,
    required String deviceId,
    required String role,
    required String identityKey,
    required String platform,
    String? clientVersion,
    String? harnessVersion,
    String? remoteUrl,
    String? shareId,
    String? hostDeviceId,
    int? accessVersion,
  }) async {
    final bearer = accessToken.isNotEmpty
        ? accessToken
        : BuddyRemoteGrantConfig.devToken;
    if (bearer.isEmpty) throw const BuddyRemoteGrantException('请先登录有风 Buddy 账号');
    final response = await _client.post(
      _apiBase.resolve('grants'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $bearer',
      },
      body: jsonEncode({
        'intent': intent,
        'deviceId': deviceId,
        'role': role,
        'identityKey': identityKey,
        'platform': platform,
        'clientVersion': ?clientVersion,
        'harnessVersion': ?harnessVersion,
        'remoteUrl': ?remoteUrl,
        'shareId': ?shareId,
        'hostDeviceId': ?hostDeviceId,
        'accessVersion': ?accessVersion,
      }),
    );
    Object? decoded;
    try {
      decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException catch (error) {
      throw BuddyRemoteGrantException('Remote 授权服务返回了无效数据', cause: error);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? decoded['detail']?.toString() : null;
      throw BuddyRemoteGrantException(message ?? 'Remote 授权申请失败');
    }
    if (decoded is! Map) throw const BuddyRemoteGrantException('Remote 授权响应缺少数据');
    final grant = decoded['grant']?.toString();
    final grantRemoteUrl = decoded['remoteUrl']?.toString();
    final expiresAt = decoded['expiresAt'];
    final buddyUserId = decoded['buddyUserId']?.toString();
    if (grant == null || grant.isEmpty || grantRemoteUrl == null || grantRemoteUrl.isEmpty || buddyUserId == null || buddyUserId.isEmpty) {
      throw const BuddyRemoteGrantException('Remote 授权响应不完整');
    }
    final expires = expiresAt is int
        ? DateTime.fromMillisecondsSinceEpoch(expiresAt, isUtc: true)
        : DateTime.now().toUtc().add(const Duration(minutes: 2));
    return BuddyRemoteGrant(
      grant: grant,
      remoteUrl: grantRemoteUrl,
      expiresAt: expires,
      buddyUserId: buddyUserId,
    );
  }

  void close() => _client.close();
}

final buddyRemoteGrantApiProvider = Provider<BuddyRemoteGrantApi>((ref) {
  final api = BuddyRemoteGrantApi();
  ref.onDispose(api.close);
  return api;
});

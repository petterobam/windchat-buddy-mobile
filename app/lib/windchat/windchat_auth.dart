import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../remote/secret_store.dart';
import '../secrets/secure_storage.dart';

/// The AIGC Auth deployment shared by 有风 Buddy Desktop and Mobile.
///
/// Mobile keeps the rotating tokens in Android Keystore / iOS Keychain-backed
/// storage. The embedded WindChat workspaces receive a scoped copy in their own
/// WebView storage; token rotations are written back through
/// `WindBuddyTokenSync`. Tokens never enter SharedPreferences, logs, or URL
/// history beyond the one-time callback that delivers them.
abstract final class WindChatAuthConfig {
  static const appId = 18;
  static const origin = 'https://aigc-auth.huacemedia.com';
  static const apiBaseUrl = '$origin/aigc-auth/api/v1';
  static const loginUrl = '$origin/aigc-auth/login';
  static const callbackUrl = 'windchatbuddy://auth/callback';

  static Uri loginUri({bool switchAccount = false}) {
    final redirect = Uri.encodeComponent(callbackUrl);
    return Uri.parse('$loginUrl?redirect=$redirect&appId=$appId${switchAccount ? '&switch=1' : ''}');
  }
}

class WindChatTokens {
  const WindChatTokens({required this.accessToken, required this.refreshToken});

  final String accessToken;
  final String refreshToken;
}

class WindChatUser {
  const WindChatUser({required this.id, this.username, this.nickname, this.email, this.avatarUrl});

  factory WindChatUser.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    final id = rawId?.toString().trim() ?? '';
    if (id.isEmpty) throw const FormatException('有风账号信息缺少用户 ID');
    String? text(Object? value) {
      final result = value?.toString().trim();
      return result == null || result.isEmpty ? null : result;
    }

    return WindChatUser(
      id: id,
      username: text(json['username']),
      nickname: text(json['nickname']) ?? text(json['name']),
      email: text(json['email']),
      avatarUrl: text(json['avatarUrl']) ?? text(json['avatar_url']) ?? text(json['avatar']),
    );
  }

  factory WindChatUser.fromJsonText(String source) =>
      WindChatUser.fromJson((jsonDecode(source) as Map).cast<String, Object?>());

  final String id;
  final String? username;
  final String? nickname;
  final String? email;
  final String? avatarUrl;

  String get displayName => nickname ?? username ?? email ?? '有风用户';

  Map<String, Object?> toJson() => {
    'id': id,
    if (username != null) 'username': username,
    if (nickname != null) 'nickname': nickname,
    if (email != null) 'email': email,
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
  };

  String toJsonText() => jsonEncode(toJson());
}

class WindChatAuthState {
  const WindChatAuthState({this.user, this.offline = false, this.sessionExpired = false, this.error});

  final WindChatUser? user;
  final bool offline;

  /// The refresh token was rejected by Auth. The cached profile is kept so
  /// the interface can name the account, but no API request may use it until
  /// the person signs in again.
  final bool sessionExpired;
  final String? error;

  bool get signedIn => user != null;
}

class WindChatAuthException implements Exception {
  const WindChatAuthException(this.message, {this.cause, this.statusCode, this.sessionExpired = false});

  final String message;
  final Object? cause;
  final int? statusCode;
  final bool sessionExpired;

  @override
  String toString() => message;
}

/// JWT access tokens carry their own expiry. Opaque tokens return null; those
/// deployments still recover by refreshing once after a 401 response.
DateTime? windChatAccessTokenExpiresAt(String token) {
  final parts = token.split('.');
  if (parts.length < 2 || parts[1].isEmpty) return null;
  try {
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    if (payload is! Map || payload['exp'] is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch((payload['exp'] as num).toInt() * 1000, isUtc: true);
  } catch (_) {
    return null;
  }
}

/// The one-time token pair delivered by the Auth callback. Auth supports both
/// the ordinary query names and the Desktop sync names.
WindChatTokens? parseWindChatAuthCallback(Uri uri) {
  if (uri.scheme != 'windchatbuddy' || uri.host != 'auth' || uri.path != '/callback') return null;
  String? nonEmpty(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  final access = nonEmpty(uri.queryParameters['access_token']) ?? nonEmpty(uri.queryParameters['sync_access_token']);
  final refresh = nonEmpty(uri.queryParameters['refresh_token']) ?? nonEmpty(uri.queryParameters['sync_refresh_token']);
  if (access == null || refresh == null) return null;
  return WindChatTokens(accessToken: access, refreshToken: refresh);
}

class WindChatStoredSession {
  const WindChatStoredSession({required this.tokens, this.user});

  final WindChatTokens tokens;
  final WindChatUser? user;
}

class WindChatSessionStore {
  WindChatSessionStore([AppSecureStorage? storage]) : _storage = storage ?? const AppSecureStorage();

  static const _prefix = 'windchat.auth.v1.';
  static const _accessKey = '${_prefix}access_token';
  static const _refreshKey = '${_prefix}refresh_token';
  static const _userKey = '${_prefix}user';

  final AppSecureStorage _storage;

  Future<WindChatStoredSession?> read() async {
    final access = await _storage.read(key: _accessKey);
    final refresh = await _storage.read(key: _refreshKey);
    if (access == null || access.isEmpty || refresh == null || refresh.isEmpty) return null;
    WindChatUser? user;
    try {
      final raw = await _storage.read(key: _userKey);
      if (raw != null && raw.isNotEmpty) user = WindChatUser.fromJsonText(raw);
    } catch (_) {
      // A damaged display cache must not discard otherwise usable credentials.
    }
    return WindChatStoredSession(
      tokens: WindChatTokens(accessToken: access, refreshToken: refresh),
      user: user,
    );
  }

  Future<void> writeTokens(WindChatTokens tokens) async {
    await _storage.write(key: _accessKey, value: tokens.accessToken);
    await _storage.write(key: _refreshKey, value: tokens.refreshToken);
  }

  Future<void> writeUser(WindChatUser user) => _storage.write(key: _userKey, value: user.toJsonText());

  Future<void> clearTokens() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }

  Future<void> clear() async {
    await clearTokens();
    await _storage.delete(key: _userKey);
  }
}

class WindChatAuthApi {
  WindChatAuthApi({http.Client? client, Uri? apiBase})
    : _client = client ?? http.Client(),
      _apiBase = apiBase ?? Uri.parse(WindChatAuthConfig.apiBaseUrl);

  final http.Client _client;
  final Uri _apiBase;

  Uri _endpoint(String path, [Map<String, String>? query]) =>
      _apiBase.replace(path: '${_apiBase.path}$path', queryParameters: query);

  Future<Map<String, Object?>> _json(http.Response response) async {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException catch (error) {
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw WindChatAuthException('登录状态已过期', cause: error, statusCode: response.statusCode, sessionExpired: true);
      }
      throw WindChatAuthException('登录服务返回了无效数据', cause: error, statusCode: response.statusCode);
    }
    if (decoded is! Map) {
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw WindChatAuthException('登录状态已过期', statusCode: response.statusCode, sessionExpired: true);
      }
      throw WindChatAuthException('登录服务返回了无效数据', statusCode: response.statusCode);
    }
    return decoded.cast<String, Object?>();
  }

  Future<WindChatUser> currentUser(String accessToken) async {
    final response = await _client.get(
      _endpoint('/auth/me', {'appId': '${WindChatAuthConfig.appId}'}),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    final body = await _json(response);
    if (response.statusCode == 401 || body['code'] == 401 || body['code'] == 40101) {
      throw const WindChatAuthException('登录状态已过期', statusCode: 401, sessionExpired: true);
    }
    if (response.statusCode < 200 || response.statusCode >= 300 || body['code'] != 0) {
      throw WindChatAuthException(body['message']?.toString() ?? '读取有风账号失败');
    }
    final data = body['data'];
    final raw = data is Map && data['user'] is Map ? data['user'] : data;
    if (raw is! Map) throw const WindChatAuthException('有风账号信息缺失');
    return WindChatUser.fromJson(raw.cast<String, Object?>());
  }

  Future<WindChatTokens> refresh(String refreshToken) async {
    final response = await _client.post(
      _endpoint('/auth/refresh'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'refreshToken': refreshToken, 'appId': WindChatAuthConfig.appId}),
    );
    final body = await _json(response);
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        body['code'] == 401 ||
        body['code'] == 403 ||
        body['code'] == 40101) {
      throw WindChatAuthException(
        body['message']?.toString() ?? '登录状态已过期',
        statusCode: response.statusCode == 200 ? 401 : response.statusCode,
        sessionExpired: true,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300 || body['code'] != 0) {
      throw WindChatAuthException(body['message']?.toString() ?? '刷新登录状态失败', statusCode: response.statusCode);
    }
    final data = body['data'];
    if (data is! Map) throw const WindChatAuthException('刷新登录状态时缺少令牌');
    final access = data['accessToken']?.toString() ?? data['access_token']?.toString();
    final refresh = data['refreshToken']?.toString() ?? data['refresh_token']?.toString();
    if (access == null || access.isEmpty || refresh == null || refresh.isEmpty) {
      throw const WindChatAuthException('刷新登录状态时缺少令牌');
    }
    return WindChatTokens(accessToken: access, refreshToken: refresh);
  }

  Future<void> logout(String accessToken) async {
    try {
      await _client.post(_endpoint('/auth/logout'), headers: {'Authorization': 'Bearer $accessToken'});
    } catch (_) {
      // Local sign-out always succeeds; the server copy can expire on its own.
    }
  }
}

class WindChatAuthController extends AsyncNotifier<WindChatAuthState> {
  WindChatSessionStore get _store => ref.read(windChatSessionStoreProvider);
  WindChatAuthApi get _api => ref.read(windChatAuthApiProvider);

  WindChatStoredSession? _session;
  Future<String?>? _refreshing;
  Timer? _tokenRefreshTimer;

  @override
  Future<WindChatAuthState> build() async {
    ref.onDispose(() {
      _tokenRefreshTimer?.cancel();
      _tokenRefreshTimer = null;
    });
    _session = await _store.read();
    final stored = _session;
    if (stored == null) return const WindChatAuthState();
    Object? verificationError;
    try {
      final user = await _api.currentUser(stored.tokens.accessToken);
      await _store.writeUser(user);
      _session = WindChatStoredSession(tokens: stored.tokens, user: user);
      _scheduleTokenRefresh(stored.tokens);
      return WindChatAuthState(user: user);
    } catch (error) {
      verificationError = error;
    }
    try {
      final refreshed = await _refreshStored(stored);
      return WindChatAuthState(user: refreshed.user);
    } catch (refreshError) {
      if (stored.user != null) {
        if (_isExpired(refreshError)) {
          await _store.clearTokens();
          _session = null;
          _tokenRefreshTimer?.cancel();
          return WindChatAuthState(user: stored.user, sessionExpired: true, error: refreshError.toString());
        }
        // A cached profile still gives the interface an identity while the
        // refresh service is unavailable. Sensitive operations retry later.
        return WindChatAuthState(user: stored.user, offline: true, error: refreshError.toString());
      }
      if (_isExpired(refreshError)) {
        await _store.clearTokens();
        _session = null;
        _tokenRefreshTimer?.cancel();
        return WindChatAuthState(sessionExpired: true, error: refreshError.toString());
      }
      return WindChatAuthState(error: verificationError.toString());
    }
  }

  Future<WindChatUser> completeLogin(WindChatTokens tokens) async {
    final previous = state;
    state = const AsyncLoading();
    try {
      final user = await _api.currentUser(tokens.accessToken);
      await _store.writeTokens(tokens);
      await _store.writeUser(user);
      _session = WindChatStoredSession(tokens: tokens, user: user);
      _scheduleTokenRefresh(tokens);
      state = AsyncData(WindChatAuthState(user: user));
      return user;
    } catch (error, stack) {
      state = previous.hasValue ? previous : AsyncData(WindChatAuthState(error: error.toString()));
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// Adopt a token pair rotated by one of the embedded WindChat web
  /// workspaces. The web page and the native shell share one rotating session;
  /// without this write-back the next native refresh would spend an older
  /// refresh token and sign the account out.
  Future<void> adoptCompanionTokens(WindChatTokens tokens) async {
    final user = _session?.user;
    await _store.writeTokens(tokens);
    _session = WindChatStoredSession(tokens: tokens, user: user);
    _scheduleTokenRefresh(tokens);
  }

  /// Returns the current access token, rotating the refresh token when the
  /// server reports the stored access token as expired.
  Future<String?> validAccessToken({bool forceRefresh = false}) async {
    final session = _session;
    if (session == null) return null;
    final expiresAt = windChatAccessTokenExpiresAt(session.tokens.accessToken);
    final expiresSoon =
        expiresAt != null && !expiresAt.isAfter(DateTime.now().toUtc().add(const Duration(seconds: 45)));
    if (!forceRefresh && !expiresSoon) return session.tokens.accessToken;
    final pending = _refreshing;
    if (pending != null) return pending;
    final operation = _refreshSession(session);
    _refreshing = operation;
    try {
      return await operation;
    } finally {
      if (identical(_refreshing, operation)) _refreshing = null;
    }
  }

  Future<WindChatStoredSession> _refreshStored(WindChatStoredSession session) async {
    final tokens = await _api.refresh(session.tokens.refreshToken);
    final user = session.user ?? await _api.currentUser(tokens.accessToken);
    await _store.writeTokens(tokens);
    await _store.writeUser(user);
    final refreshed = WindChatStoredSession(tokens: tokens, user: user);
    _session = refreshed;
    _scheduleTokenRefresh(tokens);
    return refreshed;
  }

  Future<String?> _refreshSession(WindChatStoredSession session) async {
    final user = session.user;
    try {
      final refreshed = await _refreshStored(session);
      state = AsyncData(WindChatAuthState(user: refreshed.user));
      return refreshed.tokens.accessToken;
    } catch (error, stack) {
      if (_isExpired(error)) {
        await _store.clearTokens();
        _session = null;
        _tokenRefreshTimer?.cancel();
        state = AsyncData(WindChatAuthState(user: user, sessionExpired: true, error: error.toString()));
        return null;
      }
      // A temporary network/5xx failure says nothing about the refresh token.
      // Keep the rotating pair so the next foreground/retry can recover it.
      state = AsyncData(WindChatAuthState(user: user, offline: true, error: error.toString()));
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> logout() async {
    final access = _session?.tokens.accessToken;
    if (access != null) await _api.logout(access);
    _tokenRefreshTimer?.cancel();
    _tokenRefreshTimer = null;
    await _store.clear();
    _session = null;
    state = const AsyncData(WindChatAuthState());
  }

  static bool _isExpired(Object error) => error is WindChatAuthException && error.sessionExpired;

  void _scheduleTokenRefresh(WindChatTokens tokens) {
    _tokenRefreshTimer?.cancel();
    final expiresAt = windChatAccessTokenExpiresAt(tokens.accessToken);
    if (expiresAt == null) return;
    final delay = expiresAt.difference(DateTime.now().toUtc()) - const Duration(seconds: 45);
    _tokenRefreshTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      unawaited(_refreshBeforeExpiry());
    });
  }

  Future<void> _refreshBeforeExpiry() async {
    if (_session == null) return;
    try {
      await validAccessToken(forceRefresh: true);
    } catch (_) {
      if (_session == null) return;
      _tokenRefreshTimer?.cancel();
      _tokenRefreshTimer = Timer(const Duration(minutes: 1), () {
        unawaited(_refreshBeforeExpiry());
      });
    }
  }
}

final windChatSessionStoreProvider = Provider<WindChatSessionStore>((ref) => WindChatSessionStore());
final windChatAuthApiProvider = Provider<WindChatAuthApi>((ref) => WindChatAuthApi());
final windChatAuthProvider = AsyncNotifierProvider<WindChatAuthController, WindChatAuthState>(
  WindChatAuthController.new,
);

/// DSH Remote's pairing identity, keys and tokens are partitioned by the
/// signed-in WindChat user. Signing out hides a user's paired computers without
/// deleting the encrypted records; signing back in restores them.
class AccountScopedSecretStore implements SecretStore {
  AccountScopedSecretStore({required this.inner, required this.accountId});

  final SecretStore inner;
  final String accountId;

  String _key(String key) => 'windchat.account.${Uri.encodeComponent(accountId)}.$key';

  @override
  Future<String?> read(String key) => inner.read(_key(key));

  @override
  Future<void> write(String key, String value) => inner.write(_key(key), value);

  @override
  Future<void> delete(String key) => inner.delete(_key(key));
}

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/app_error_log.dart';
import '../secrets/secure_storage.dart';
import '../state/app_info.dart';
import '../state/connection_state.dart';
import '../state/engine_settings_state.dart' show engineSettingsProvider;
import '../state/plugins_state.dart' show installedPluginsProvider;
import '../update/version.dart';
import '../usage/usage_ledger.dart' show UsageDevice;
import '../usage/usage_net.dart' show UsageDeviceChannel;
import 'windchat_auth.dart';

/// Product APIs that are not part of AIGC Auth itself. They use the same
/// rotating WindChat access token as the rest of the mobile app, and never
/// receive or persist a personal MaaS key.
abstract final class MobileProductConfig {
  /// Product APIs live on the 有风 Buddy application host, not the AIGC Auth
  /// origin used for sign-in. They share the same bearer token.
  static const origin = 'https://chat.huacemedia.com';
  static const apiBase = '$origin/api';
  static const usageEndpoint = '$apiBase/buddy/usage/v1/events';
  static const deviceEndpoint = '$apiBase/buddy/mobile/v1/devices/register';
  static const modelAccessEndpoint = '$apiBase/mobile/model-access/v1/prepare';
  static const buddyPluginsEndpoint = '$apiBase/buddy/plugins';
}

/// The local DSH route populated from WindChat's managed model access. It uses
/// the same route and credential names as Desktop so a profile built on either
/// surface has one predictable Huace provider.
const windChatManagedProviderRoute = 'huace-default';
const windChatManagedKeyRef = 'HUACE_MAAS_API_KEY';
const windChatAccessTokenRef = 'WIND_CHAT_ACCESS_TOKEN';
const builtinGenerationBundleName = '@windchat/builtin-generation';
const builtinGenerationBundlePath = '/opt/dsh/node_modules/@windchat/builtin-generation';
const _windChatManagedDisplayName = '华策默认模型';
const _defaultModelSettingsNs = 'agent-default-model';
const _windChatDefaultInput = ['text', 'image'];
const _windChatReasoningEfforts = <String, String?>{'off': null, 'low': 'low', 'medium': 'medium', 'high': 'high'};

class MobileApiException implements Exception {
  const MobileApiException(this.message, {this.statusCode, this.unauthorized = false});

  final String message;
  final int? statusCode;
  final bool unauthorized;

  @override
  String toString() => message;
}

/// A local managed-model write completed without leaving a usable route or
/// credential. The message is user-safe; it never contains the credential.
class MobileModelProvisioningException implements Exception {
  const MobileModelProvisioningException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MobileDeviceIdentity {
  const MobileDeviceIdentity({required this.installationId, required this.deviceId, required this.device});

  final String installationId;
  final String deviceId;
  final UsageDevice device;

  String get platform => Platform.isAndroid
      ? 'android'
      : Platform.isIOS
      ? 'ios'
      : Platform.operatingSystem == 'ohos'
      ? 'ohos'
      : Platform.operatingSystem;

  String get osVersion => _clean(Platform.operatingSystemVersion, 80);
  String get deviceModel => _clean(device.model, 80);
}

String _clean(String source, int limit) {
  final text = source.trim().replaceAll(RegExp(r'[^A-Za-z0-9 ._()\-/:]'), '');
  return text.length <= limit ? text : text.substring(0, limit);
}

String _uuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

class MobileIdentityStore {
  MobileIdentityStore([AppSecureStorage? storage]) : _storage = storage ?? const AppSecureStorage();

  final AppSecureStorage _storage;
  static const _installationKey = 'mobile.product.installation_id';
  static const _deviceKey = 'mobile.product.device_id';

  Future<MobileDeviceIdentity> readOrCreate() async {
    var installation = await _storage.read(key: _installationKey);
    var device = await _storage.read(key: _deviceKey);
    if (installation == null || installation.length != 36) {
      installation = _uuid();
      await _storage.write(key: _installationKey, value: installation);
    }
    if (device == null || device.length < 36) {
      device = _uuid();
      await _storage.write(key: _deviceKey, value: device);
    }
    final facts = await const UsageDeviceChannel().read();
    return MobileDeviceIdentity(installationId: installation, deviceId: device, device: facts);
  }
}

class MobilePreparedModels {
  const MobilePreparedModels({
    required this.credential,
    required this.expiresAt,
    required this.proxyBaseUrl,
    required this.models,
    required this.defaultModel,
    this.imageModels = const [],
    this.videoModels = const [],
    this.searchEndpoint = '',
    this.maasSearchEndpoint = '',
  });

  final String credential;
  final DateTime expiresAt;
  final String proxyBaseUrl;
  final List<MobileModelInfo> models;
  final String defaultModel;
  final List<MobileModelInfo> imageModels;
  final List<MobileModelInfo> videoModels;
  final String searchEndpoint;
  final String maasSearchEndpoint;
}

class MobileModelInfo {
  const MobileModelInfo({
    required this.id,
    required this.name,
    this.modelType = '',
    this.endpointTypes = const [],
    this.capabilities = const [],
  });
  final String id;
  final String name;
  final String modelType;
  final List<String> endpointTypes;
  final List<String> capabilities;

  bool get isImage => modelType == 'image';
  bool get isVideo => modelType == 'video';
}

class MobileBuddyPlugin {
  const MobileBuddyPlugin({
    required this.id,
    required this.name,
    required this.summary,
    required this.packageName,
    required this.category,
    required this.kind,
    required this.latestVersion,
    required this.publisherType,
    this.iconUrl,
    this.description = '',
    this.archiveUrl,
    this.checksumSha256,
    this.platforms = const [],
    this.tags = const [],
    this.changelog,
  });

  final String id;
  final String name;
  final String summary;
  final String description;
  final String packageName;
  final String category;
  final String kind;
  final String latestVersion;
  final String publisherType;
  final String? iconUrl;
  final String? archiveUrl;
  final String? checksumSha256;
  final List<String> platforms;
  final List<String> tags;
  final String? changelog;

  bool get official => publisherType == 'official';

  static MobileBuddyPlugin? tryFrom(Object? value) {
    if (value is! Map) return null;
    final id = value['id']?.toString() ?? '';
    final name = value['name']?.toString() ?? '';
    final packageName = value['package_name']?.toString() ?? '';
    final latestVersion = value['latest_version']?.toString() ?? '';
    if (id.isEmpty || name.isEmpty || packageName.isEmpty || latestVersion.isEmpty) return null;
    return MobileBuddyPlugin(
      id: id,
      name: name,
      summary: value['summary']?.toString() ?? '',
      description: value['description']?.toString() ?? '',
      packageName: packageName,
      category: value['category']?.toString() ?? '',
      kind: value['plugin_kind']?.toString() ?? '',
      latestVersion: latestVersion,
      publisherType: value['publisher_type']?.toString() ?? 'community',
      iconUrl: value['icon_url']?.toString(),
      archiveUrl: value['archive_url']?.toString(),
      checksumSha256: value['checksum_sha256']?.toString(),
      platforms: _mobileStringList(value['platforms']),
      tags: _mobileStringList(value['tags']),
      changelog: value['changelog']?.toString(),
    );
  }
}

MobileBuddyPlugin _mergeBuddyPlugin(MobileBuddyPlugin left, MobileBuddyPlugin right) {
  final leftVersion = AppVersion.tryParse(left.latestVersion);
  final rightVersion = AppVersion.tryParse(right.latestVersion);
  final rightIsNewer = leftVersion == null || (rightVersion != null && rightVersion.compareTo(leftVersion) > 0);
  final latest = rightIsNewer ? right : left;
  return MobileBuddyPlugin(
    id: latest.id,
    name: latest.name,
    summary: latest.summary,
    description: latest.description,
    packageName: latest.packageName,
    category: latest.category,
    kind: latest.kind,
    latestVersion: latest.latestVersion,
    publisherType: latest.publisherType,
    iconUrl: latest.iconUrl,
    archiveUrl: latest.archiveUrl,
    checksumSha256: latest.checksumSha256,
    platforms: {...left.platforms, ...right.platforms}.toList(growable: false),
    tags: {...left.tags, ...right.tags}.toList(growable: false),
    changelog: latest.changelog,
  );
}

List<String> _mobileStringList(Object? value) => value is List
    ? [
        for (final item in value)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ]
    : const [];

class MobileProductApi {
  MobileProductApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  Future<void> registerDevice(String token, MobileDeviceIdentity identity, {String channel = 'official'}) async {
    final response = await _client.post(
      Uri.parse(MobileProductConfig.deviceEndpoint),
      headers: {..._headers(token), 'X-Buddy-Installation-Id': identity.installationId},
      body: jsonEncode({
        'installation_id': identity.installationId,
        'device_id': identity.deviceId,
        'platform': identity.platform,
        'os_version': identity.osVersion,
        'app_version': AppInfo.version.split('+').first,
        'device_model': identity.deviceModel,
        'channel': channel,
      }),
    );
    _check(response, '设备注册失败');
  }

  Future<MobilePreparedModels> prepareModels(String token) async {
    final response = await _client.post(Uri.parse(MobileProductConfig.modelAccessEndpoint), headers: _headers(token));
    if (response.statusCode == 404 || response.statusCode == 405) {
      return _prepareModelsWithDesktopCompatibility(token);
    }
    final body = _check(response, '华策模型同步失败');
    final models = _models(body);
    final credential = body['credential']?.toString() ?? '';
    if (credential.isEmpty || models.isEmpty) {
      throw const MobileApiException('模型凭据或模型列表缺失');
    }
    return MobilePreparedModels(
      credential: credential,
      expiresAt:
          DateTime.tryParse(body['expires_at']?.toString() ?? '') ?? DateTime.now().add(const Duration(minutes: 5)),
      proxyBaseUrl: body['proxy_base_url']?.toString() ?? '',
      models: models,
      defaultModel: body['default_model']?.toString() ?? models.first.id,
      imageModels: _modelList(body['image_models']),
      videoModels: _modelList(body['video_models']),
      searchEndpoint: (body['search'] as Map?)?['proxy_endpoint']?.toString() ?? '',
      maasSearchEndpoint: (body['search'] as Map?)?['maas_endpoint']?.toString() ?? '',
    );
  }

  /// Existing AIGC deployments already expose Desktop's prepare + models APIs.
  /// During a rolling deployment Mobile still gets model metadata and a usable
  /// selection, while the short-lived proxy endpoint is added server-side.
  Future<MobilePreparedModels> _prepareModelsWithDesktopCompatibility(String token) async {
    final prepared = await _client.post(
      Uri.parse('${MobileProductConfig.apiBase}/model-access/prepare'),
      headers: _headers(token),
    );
    _check(prepared, '华策模型同步失败');
    final response = await _client.get(Uri.parse('${MobileProductConfig.apiBase}/models'), headers: _headers(token));
    final body = _check(response, '华策模型同步失败');
    final models = _models(body);
    if (models.isEmpty) throw const MobileApiException('模型列表为空');
    return MobilePreparedModels(
      credential: '',
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      proxyBaseUrl: '',
      models: models,
      defaultModel: body['default_model']?.toString() ?? models.first.id,
    );
  }

  List<MobileModelInfo> _models(Map<String, Object?> body) => _modelList(body['models']);

  List<MobileModelInfo> _modelList(Object? rawModels) => rawModels is List
      ? [
          for (final item in rawModels)
            if (item is Map)
              MobileModelInfo(
                id: item['id']?.toString().trim() ?? '',
                name: item['name']?.toString() ?? item['id']?.toString() ?? '',
                modelType: item['model_type']?.toString().toLowerCase() ?? '',
                endpointTypes: _stringList(item['supported_endpoint_types']),
                capabilities: _stringList(item['capabilities']),
              ),
        ].where((item) => item.id.isNotEmpty).toList(growable: false)
      : const <MobileModelInfo>[];

  List<String> _stringList(Object? value) => value is List
      ? [
          for (final item in value)
            if (item is String && item.trim().isNotEmpty) item.trim(),
        ]
      : const [];

  Future<List<MobileBuddyPlugin>> loadBuddyPlugins(
    String token, {
    String? platform,
    Iterable<String>? platforms,
  }) async {
    final inferred = Platform.isIOS
        ? 'ios'
        : Platform.isAndroid
        ? 'android'
        : null;
    final requested = (platforms?.toList(growable: false) ?? <String>[?platform, if (platform == null) ?inferred])
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (requested.isEmpty) return const [];
    final byId = <String, MobileBuddyPlugin>{};
    Object? lastError;
    var succeeded = 0;
    for (final targetPlatform in requested) {
      final uri = Uri.parse(MobileProductConfig.buddyPluginsEndpoint)
          .replace(queryParameters: {'channel': 'stable', 'platform': targetPlatform});
      try {
        final response = await _client.get(uri, headers: _headers(token));
        final body = _check(response, '插件目录同步失败');
        final raw = body['plugins'];
        succeeded += 1;
        if (raw is! List) continue;
        for (final item in raw) {
          final plugin = MobileBuddyPlugin.tryFrom(item);
          if (plugin == null) continue;
          final previous = byId[plugin.id];
          byId[plugin.id] = previous == null ? plugin : _mergeBuddyPlugin(previous, plugin);
        }
      } on Object catch (error) {
        lastError = error;
      }
    }
    if (succeeded == 0 && lastError != null) throw lastError;
    return byId.values.toList(growable: false);
  }

  Future<void> sendEvents(String token, MobileDeviceIdentity identity, List<Map<String, Object?>> events) async {
    Future<http.Response> post(List<Map<String, Object?>> batch) => _client.post(
      Uri.parse(MobileProductConfig.usageEndpoint),
      headers: {
        ..._headers(token),
        'X-Buddy-Installation-Id': identity.installationId,
        'X-DSH-Desktop-Installation-Id': identity.installationId,
      },
      body: jsonEncode({
        'schema_version': 1,
        'batch_id': _uuid(),
        'events': batch,
        'intervals': const [],
        'snapshot': null,
      }),
    );
    var response = await post(events);
    // Until the mobile-aware schema reaches production, older servers reject
    // source=mobile. Re-label the same allowlisted events as plugin telemetry
    // with client_kind=mobile so the durable queue can still drain.
    if (response.statusCode == 422 && response.body.contains('"source"')) {
      response = await post([
        for (final event in events)
          {
            ...event,
            'source': 'desktop_plugin',
            'attributes': {
              ...(event['attributes'] is Map
                  ? (event['attributes']! as Map).cast<String, Object?>()
                  : const <String, Object?>{}),
              'client_kind': 'mobile',
            },
          },
      ]);
    }
    _check(response, '移动端事件上报失败');
  }

  Map<String, Object?> _check(http.Response response, String fallback) {
    Map<String, Object?>? body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) body = decoded.cast<String, Object?>();
    } catch (_) {
      // The status below carries the actionable result.
    }
    if (response.statusCode == 401 || body?['code'] == 401) {
      throw const MobileApiException('登录状态已过期', statusCode: 401, unauthorized: true);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = body?['detail'];
      final message = detail is Map ? detail['message'] ?? detail['code'] : detail;
      throw MobileApiException(message?.toString() ?? fallback, statusCode: response.statusCode);
    }
    return body ?? const {};
  }
}

final mobileIdentityStoreProvider = Provider<MobileIdentityStore>((ref) => MobileIdentityStore());
final mobileProductApiProvider = Provider<MobileProductApi>((ref) => MobileProductApi());

typedef MobileAccessTokenProvider = Future<String?> Function({bool forceRefresh});

/// Prepares managed model access with one refresh-and-replay after a 401.
///
/// Auth rotates access tokens independently from the short-lived model proxy
/// credential. A phone that has been idle can therefore reach this endpoint
/// with an expired access token even though its refresh token is still valid.
Future<MobilePreparedModels> prepareMobileModelsWithAuthRetry({
  required MobileAccessTokenProvider accessToken,
  required Future<void> Function(String token) registerDevice,
  required Future<MobilePreparedModels> Function(String token) prepare,
}) async {
  final initial = await accessToken(forceRefresh: false);
  if (initial == null || initial.isEmpty) {
    throw const MobileApiException('登录状态已过期', statusCode: 401, unauthorized: true);
  }

  Future<MobilePreparedModels> attempt(String token, {required bool retried}) async {
    try {
      try {
        await registerDevice(token);
      } on MobileApiException catch (error) {
        // Device registration is additive on older deployments.
        if (error.statusCode != 404 && error.statusCode != 405) rethrow;
      }
      return await prepare(token);
    } on MobileApiException catch (error) {
      if (!error.unauthorized || retried) rethrow;
      final renewed = await accessToken(forceRefresh: true);
      if (renewed == null || renewed.isEmpty) rethrow;
      return attempt(renewed, retried: true);
    }
  }

  return attempt(initial, retried: false);
}

class MobileModelAccessState {
  const MobileModelAccessState({
    this.phase = MobileModelPhase.idle,
    this.models = const [],
    this.selectedModel,
    this.credential = '',
    this.credentialExpiresAt,
    this.proxyBaseUrl = '',
    this.imageModels = const [],
    this.videoModels = const [],
    this.searchEndpoint = '',
    this.maasSearchEndpoint = '',
    this.error,
  });

  final MobileModelPhase phase;
  final List<MobileModelInfo> models;
  final List<MobileModelInfo> imageModels;
  final List<MobileModelInfo> videoModels;
  final String? selectedModel;

  /// Short-lived token for the mobile model proxy. Kept in memory only; the
  /// local engine receives it as its Huace provider credential.
  final String credential;
  final DateTime? credentialExpiresAt;
  final String proxyBaseUrl;

  /// Provider endpoint the local runtime calls for `web_search`.
  final String searchEndpoint;

  /// Public source endpoint shown in settings; requests still go through
  /// [searchEndpoint] because the phone holds only a short-lived proxy token.
  final String maasSearchEndpoint;
  final String? error;

  bool get ready => phase == MobileModelPhase.ready;
  bool get hasImageModels => imageModels.isNotEmpty;
  bool get hasVideoModels => videoModels.isNotEmpty;
  bool get hasSearch => ready && searchEndpoint.isNotEmpty;
  bool get syncing => phase == MobileModelPhase.syncing;
  bool get hasLocalManagedModels => credential.isNotEmpty && proxyBaseUrl.isNotEmpty && models.isNotEmpty;
  bool get canConfigureLocal => ready && hasLocalManagedModels;

  MobileModelAccessState copyWith({MobileModelPhase? phase, String? error, bool clearError = false}) =>
      MobileModelAccessState(
        phase: phase ?? this.phase,
        models: models,
        selectedModel: selectedModel,
        credential: credential,
        credentialExpiresAt: credentialExpiresAt,
        proxyBaseUrl: proxyBaseUrl,
        imageModels: imageModels,
        videoModels: videoModels,
        searchEndpoint: searchEndpoint,
        maasSearchEndpoint: maasSearchEndpoint,
        error: clearError ? null : error ?? this.error,
      );
}

enum MobileModelPhase { idle, syncing, ready, failed }

/// The hand-declared local route for WindChat's managed models. Null until the
/// server supplied a usable proxy credential; the Desktop-compatibility
/// fallback intentionally has no credential and must not be written locally.
ProviderProfile? windChatManagedProviderProfile(MobileModelAccessState state) {
  if (!state.canConfigureLocal) return null;
  final baseUrl = state.proxyBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
  if (baseUrl.isEmpty) return null;
  final seen = <String>{};
  final models = <ProviderModelSpec>[];
  for (final model in state.models) {
    final id = model.id.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    final name = model.name.trim();
    models.add(
      ProviderModelSpec(
        id: id,
        name: name.isEmpty || name == id ? null : name,
        input: _windChatDefaultInput,
        extra: const {'reasoningEfforts': _windChatReasoningEfforts},
      ),
    );
  }
  if (models.isEmpty) return null;
  return ProviderProfile(
    route: windChatManagedProviderRoute,
    displayName: _windChatManagedDisplayName,
    api: ProviderApi.openaiCompletions.wire,
    baseUrl: baseUrl,
    apiKeyEnv: windChatManagedKeyRef,
    models: models,
    defaultInput: _windChatDefaultInput,
  );
}

/// A route the installed Host can always validate, used when a richer catalog
/// supplied by the server contains a model entry this runtime rejects.
ProviderProfile? _minimalManagedProviderProfile(MobileModelAccessState state) {
  final full = windChatManagedProviderProfile(state);
  if (full == null) return null;
  final selected = state.selectedModel?.trim();
  final model = full.models.where((item) => item.id == selected).firstOrNull ?? full.models.firstOrNull;
  if (model == null) return null;
  return ProviderProfile(
    route: full.route,
    displayName: full.displayName,
    api: full.api,
    baseUrl: full.baseUrl,
    apiKeyEnv: full.apiKeyEnv,
    models: [
      ProviderModelSpec(id: model.id, input: const ['text']),
    ],
    defaultInput: const ['text'],
  );
}

bool _isManagedProviderValidationFailure(Object error) =>
    error is DshRemoteException &&
    (error.message.contains('llm-pi-ai') ||
        error.code.startsWith('settings/') ||
        error.code == 'gateway/arguments-invalid' ||
        error.code == 'gateway/bad-request');

Future<T> _retryManagedLocal<T>(Future<T> Function() operation, {int attempts = 3}) async {
  Object? lastError;
  StackTrace? lastStack;
  for (var attempt = 0; attempt < attempts; attempt++) {
    try {
      return await operation();
    } on Object catch (error, stack) {
      final transient = switch (error) {
        DshTransportException() || DshCarrierLostException() => true,
        DshHttpException(:final statusCode) => statusCode >= 500,
        DshRemoteException(code: 'gateway/internal') => true,
        _ => false,
      };
      if (!transient) rethrow;
      lastError = error;
      lastStack = stack;
    }
    if (attempt + 1 < attempts) {
      await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
    }
  }
  Error.throwWithStackTrace(lastError!, lastStack!);
}

Future<void> _saveManagedProvider({
  required MobileModelAccessState access,
  required ProviderProfile profile,
  required ProviderSettings? providers,
  required Future<ProviderSettings> Function(ProviderProfile profile) saveProvider,
  bool force = false,
}) async {
  final existing = providers?.byRoute(windChatManagedProviderRoute);
  if (!force && existing != null && _managedProfileFingerprint(existing) == _managedProfileFingerprint(profile)) return;
  try {
    await _retryManagedLocal(() => saveProvider(profile));
  } on Object catch (error) {
    final minimal = _minimalManagedProviderProfile(access);
    if (minimal == null || !_isManagedProviderValidationFailure(error)) rethrow;
    await _retryManagedLocal(() => saveProvider(minimal));
  }
}

Future<void> _storeManagedCredential(
  Future<void> Function(String key, String ref) storeKey,
  String key,
  String ref,
) async {
  try {
    await _retryManagedLocal(() => storeKey(key, ref));
  } on DshRemoteException catch (error) {
    // The launch environment already owns this reference, so the Host can use
    // it without receiving another copy. Do not turn that into a model failure.
    if (error.code != 'credential/rejected') rethrow;
  }
}

/// Reads back only the configured/writable bit; the credential value remains
/// inside the Host. A successful `credentials/set` is not enough evidence when
/// an older runtime or a damaged credential file silently dropped the value.
Future<void> _verifyManagedCredential({
  required Future<void> Function(String key, String ref) storeKey,
  required Future<Map<String, CredentialStatus>> Function(List<String> refs) readCredentials,
  required String key,
  required String ref,
}) async {
  var status = await _retryManagedLocal(() => readCredentials([ref]));
  if (status[ref]?.configured == true) return;
  // Re-apply the short-lived value once. This is the targeted repair path for
  // a provider profile that survived while its credential file did not.
  await _storeManagedCredential(storeKey, key, ref);
  status = await _retryManagedLocal(() => readCredentials([ref]));
  if (status[ref]?.configured != true) {
    throw const MobileModelProvisioningException('华策本机模型凭据写入后仍缺失，请重新同步');
  }
}

Future<void> _ensureManagedDefaultModel({
  required MobileModelAccessState access,
  required Future<SettingsSection?> Function(String ns) readSettings,
  required Future<SettingsSection> Function(String ns, List<SettingsOp> ops, int revision) writeSettings,
}) async {
  try {
    for (var attempt = 0; attempt < 2; attempt++) {
      final section = await _retryManagedLocal(() => readSettings(_defaultModelSettingsNs));
      if (section == null || !section.writable) return;
      final selected = access.selectedModel?.trim() ?? access.models.firstOrNull?.id.trim();
      final ops = windChatManagedDefaultOps(section.user, selected);
      if (ops == null) return;
      try {
        await _retryManagedLocal(() => writeSettings(_defaultModelSettingsNs, ops, section.revision));
        return;
      } on DshRemoteException catch (error) {
        // The provider and credential are already installed. A concurrent
        // session may have changed the remembered default; refresh once and
        // retry, but never report the whole managed model route as unusable
        // because only this first-use selection could not be persisted.
        if (error.code == 'settings/conflict' && attempt == 0) continue;
        return;
      }
    }
  } catch (_) {
    // First-use selection is best effort. The provider and model credential
    // above are the parts that make chat usable and already succeeded.
  }
}

/// The default-model write for first use. Once the user layer names both
/// provider and model, that is a deliberate choice and stays untouched.
List<SettingsOp>? windChatManagedDefaultOps(Map<String, Object?>? user, String? selected) {
  if (user?['provider'] is String && user?['model'] is String) return null;
  if (selected == null || selected.isEmpty) return null;
  return [
    const SettingsOp.set(['provider'], windChatManagedProviderRoute),
    SettingsOp.set(['model'], selected),
    const SettingsOp.unset(['reasoningEffort']),
  ];
}

/// Writes the managed route, proxy credential and first-use default into one
/// local DSH host. Callbacks keep the orchestration independently testable
/// from a live Host while the production caller passes the real DshClient.
Future<void> installWindChatManagedModels({
  required MobileModelAccessState access,
  required Future<ProviderSettings?> Function() readProviders,
  required Future<ProviderSettings> Function(ProviderProfile profile) saveProvider,
  required Future<void> Function(String key, String ref) storeKey,
  required Future<SettingsSection?> Function(String ns) readSettings,
  required Future<SettingsSection> Function(String ns, List<SettingsOp> ops, int revision) writeSettings,
  Future<Map<String, CredentialStatus>> Function(List<String> refs)? readCredentials,
  bool forceProviderWrite = false,
  String? windChatAccessToken,
}) async {
  final profile = windChatManagedProviderProfile(access);
  if (profile == null) return;
  final providers = await _retryManagedLocal(readProviders);
  if (providers == null) {
    // A local connection can be visible before the pi-ai settings section is
    // ready. Treat that as a retryable provisioning failure instead of
    // returning as if the route and key were installed.
    throw const MobileModelProvisioningException('本机模型设置尚未准备好');
  }
  await _saveManagedProvider(
    access: access,
    profile: profile,
    providers: providers,
    saveProvider: saveProvider,
    force: forceProviderWrite,
  );
  await _storeManagedCredential(storeKey, access.credential, windChatManagedKeyRef);
  if (readCredentials != null) {
    await _verifyManagedCredential(
      storeKey: storeKey,
      readCredentials: readCredentials,
      key: access.credential,
      ref: windChatManagedKeyRef,
    );
  }
  if (windChatAccessToken != null && windChatAccessToken.isNotEmpty) {
    // Built-in media uploads reference workspace files through Chat's file
    // service. The rotating account token stays in the local Host credential
    // store, just like the short-lived MaaS proxy credential.
    try {
      await _storeManagedCredential(storeKey, windChatAccessToken, windChatAccessTokenRef);
    } catch (_) {
      // Chat only needs the managed model credential. Media uploads can use
      // the same account token after the next successful sync.
    }
  }

  await _ensureManagedDefaultModel(access: access, readSettings: readSettings, writeSettings: writeSettings);
}

/// Ensures the shipped generation bundle is selected in the local profile.
/// This is provisioning of built-in functionality, not a marketplace action.
Future<void> ensureBuiltinGenerationBundle({
  required Future<List<PluginBundle>> Function() listBundles,
  required Future<void> Function(String name) enableBundle,
  required Future<void> Function() installBundle,
}) async {
  final bundles = await listBundles();
  final bundle = bundles.where((item) => item.name == builtinGenerationBundleName).firstOrNull;
  if (bundle?.enabled == true) return;
  // The iOS runtime ships this bundle as an installation-owned profile layer.
  // It has no pnpm to install it again, so selecting the existing layer is the
  // only valid provisioning path there. Android currently reaches the same
  // branch after its shipped package has been made discoverable.
  if (bundle?.installed == true || bundle?.availability == 'installation') {
    await enableBundle(builtinGenerationBundleName);
    return;
  }
  await installBundle();
}

String _managedProfileFingerprint(ProviderProfile profile) => jsonEncode({
  'displayName': profile.displayName,
  'api': profile.api,
  'baseURL': profile.baseUrl,
  'apiKeyEnv': profile.apiKeyEnv,
  'defaultInput': profile.defaultInput,
  'models': [for (final model in profile.models) model.toJson()],
});

class MobileModelAccessController extends AsyncNotifier<MobileModelAccessState> {
  static const _selectedPrefix = 'mobile.product.selected_model.';
  String? _userId;
  bool _running = false;
  Completer<void>? _syncBarrier;
  bool _applyingLocal = false;
  bool _applyAgain = false;
  Completer<void>? _applyBarrier;
  bool _builtinGenerationReady = false;
  bool _builtinGenerationStarting = false;
  bool _forceProviderWrite = false;
  bool _hooked = false;
  AppLifecycleListener? _lifecycle;
  Timer? _refreshTimer;
  Timer? _localRetryTimer;
  var _localRetryAttempts = 0;

  @override
  Future<MobileModelAccessState> build() async {
    if (!_hooked) {
      _hooked = true;
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(refreshIfNeeded()));
      ref.onDispose(() {
        _refreshTimer?.cancel();
        _refreshTimer = null;
        _localRetryTimer?.cancel();
        _localRetryTimer = null;
        _lifecycle?.dispose();
        _lifecycle = null;
      });
    }
    ref.listen(localConnectionProvider, (previous, next) {
      if (previous?.value?.client != next.value?.client) {
        _builtinGenerationReady = false;
        _builtinGenerationStarting = false;
      }
      final connection = next.value;
      if (connection != null) unawaited(_applyToLocal(connection));
    }, fireImmediately: true);
    final auth = ref.watch(windChatAuthProvider);
    final user = auth.value?.user;
    if (user == null) {
      _userId = null;
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _localRetryTimer?.cancel();
      _localRetryTimer = null;
      _localRetryAttempts = 0;
      if (!auth.isLoading) unawaited(_clearLocalCredential());
      return const MobileModelAccessState();
    }
    _userId = user.id;
    if (_running) return state.value ?? const MobileModelAccessState(phase: MobileModelPhase.syncing);
    _running = true;
    _syncBarrier = Completer<void>();
    try {
      return await _sync(user.id);
    } finally {
      _running = false;
      final barrier = _syncBarrier;
      _syncBarrier = null;
      if (barrier != null && !barrier.isCompleted) barrier.complete();
    }
  }

  Future<MobileModelAccessState> _sync(String userId, {bool waitForLocal = false}) async {
    state = const AsyncData(MobileModelAccessState(phase: MobileModelPhase.syncing));
    final analytics = ref.read(mobileAnalyticsProvider.notifier);
    analytics.track('mobile.model_sync_started');
    try {
      final identity = await ref.read(mobileIdentityStoreProvider).readOrCreate();
      final api = ref.read(mobileProductApiProvider);
      final prepared = await prepareMobileModelsWithAuthRetry(
        accessToken: ({bool forceRefresh = false}) =>
            ref.read(windChatAuthProvider.notifier).validAccessToken(forceRefresh: forceRefresh),
        registerDevice: (token) => api.registerDevice(token, identity),
        prepare: api.prepareModels,
      );
      final prefs = await SharedPreferences.getInstance();
      final remembered = prefs.getString('$_selectedPrefix$userId');
      final selected = remembered != null && prepared.models.any((model) => model.id == remembered)
          ? remembered
          : prepared.defaultModel;
      await prefs.setString('$_selectedPrefix$userId', selected);
      analytics.track('mobile.model_sync_succeeded', attributes: {'model_count': prepared.models.length});
      unawaited(analytics.flush());
      final ready = MobileModelAccessState(
        phase: MobileModelPhase.ready,
        models: prepared.models,
        selectedModel: selected,
        credential: prepared.credential,
        credentialExpiresAt: prepared.expiresAt,
        proxyBaseUrl: prepared.proxyBaseUrl,
        imageModels: prepared.imageModels,
        videoModels: prepared.videoModels,
        searchEndpoint: prepared.searchEndpoint,
        maasSearchEndpoint: prepared.maasSearchEndpoint,
      );
      state = AsyncData(ready);
      _localRetryAttempts = 0;
      _localRetryTimer?.cancel();
      _localRetryTimer = null;
      _scheduleRefresh(prepared.expiresAt);
      if (waitForLocal) {
        await _applyToLocal();
        return state.value ?? ready;
      }
      unawaited(_applyToLocal());
      return ready;
    } catch (error) {
      analytics.track('mobile.model_sync_failed', errorCode: _errorCode(error));
      final failed = MobileModelAccessState(
        phase: MobileModelPhase.failed,
        error: error is MobileApiException ? error.message : '华策模型暂不可用，请稍后重试',
      );
      state = AsyncData(failed);
      return failed;
    }
  }

  /// Fetches a fresh short-lived credential and overwrites only the managed
  /// route, its credential and the first-use managed default. Account,
  /// conversations, workspaces, other providers and plugins are untouched.
  Future<void> repairLocal() async {
    await _awaitCurrentSync();
    final user = _userId;
    if (user == null) return;
    _forceProviderWrite = true;
    try {
      await _sync(user, waitForLocal: true);
    } finally {
      _forceProviderWrite = false;
    }
  }

  Future<void> retry() => repairLocal();

  /// Renews the short-lived proxy token before the local engine needs it. A
  /// foreground timer handles an open app; the lifecycle hook catches a timer
  /// that was suspended in the background.
  Future<void> refreshIfNeeded({bool force = false}) async {
    await _awaitCurrentSync();
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null || !current.ready) {
      await retry();
      return;
    }
    final expires = current.credentialExpiresAt;
    if (!force && expires != null && expires.difference(DateTime.now()) > const Duration(seconds: 60)) {
      // Re-assert the route and key on resume. This catches a local runtime
      // reset or a credential-file loss without waiting for a new expiry.
      await _applyToLocal();
      return;
    }
    final user = _userId;
    if (user != null) await _sync(user, waitForLocal: true);
  }

  Future<void> _awaitCurrentSync() async {
    final barrier = _syncBarrier;
    if (barrier != null) await barrier.future;
  }

  Future<void> select(String modelId) async {
    final current = state.value;
    final user = _userId;
    if (current == null || user == null || !current.models.any((model) => model.id == modelId)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_selectedPrefix$user', modelId);
    state = AsyncData(
      MobileModelAccessState(
        phase: MobileModelPhase.ready,
        models: current.models,
        selectedModel: modelId,
        credential: current.credential,
        credentialExpiresAt: current.credentialExpiresAt,
        proxyBaseUrl: current.proxyBaseUrl,
        imageModels: current.imageModels,
        videoModels: current.videoModels,
        searchEndpoint: current.searchEndpoint,
        maasSearchEndpoint: current.maasSearchEndpoint,
      ),
    );
    unawaited(_applyToLocal());
  }

  void _scheduleRefresh(DateTime expiresAt) {
    _refreshTimer?.cancel();
    final delay = expiresAt.difference(DateTime.now()) - const Duration(seconds: 45);
    _refreshTimer = Timer(delay < const Duration(seconds: 5) ? const Duration(seconds: 5) : delay, () {
      unawaited(refreshIfNeeded());
    });
  }

  Future<void> _applyToLocal([HostConnection? connection]) async {
    if (_applyingLocal) {
      _applyAgain = true;
      await _applyBarrier?.future;
      return;
    }
    _applyingLocal = true;
    _applyBarrier = Completer<void>();
    try {
      do {
        _applyAgain = false;
        await _applyOnce(connection);
        connection = null;
      } while (_applyAgain && ref.mounted);
      _localRetryAttempts = 0;
      _localRetryTimer?.cancel();
      _localRetryTimer = null;
    } catch (error, stack) {
      appErrorLog.record(AppErrorSource.session, error, stack);
      final current = state.value;
      if (ref.mounted && current != null) {
        state = AsyncData(current.copyWith(phase: MobileModelPhase.failed, error: '华策模型已同步，但本机模型配置失败，请点击重试修复'));
        _scheduleLocalRetry();
      }
    } finally {
      _applyingLocal = false;
      final barrier = _applyBarrier;
      _applyBarrier = null;
      if (barrier != null && !barrier.isCompleted) barrier.complete();
    }
  }

  /// Replays local provisioning after a transient timeout or settings conflict.
  /// A new local connection already triggers the same path; this bounded timer
  /// covers failures on an otherwise healthy connection where no state event
  /// follows. Persistent configuration errors remain visible after the budget.
  void _scheduleLocalRetry() {
    if (_localRetryAttempts >= 2 || !ref.mounted) return;
    _localRetryTimer?.cancel();
    final delay = Duration(seconds: _localRetryAttempts == 0 ? 1 : 3);
    _localRetryAttempts++;
    _localRetryTimer = Timer(delay, () {
      _localRetryTimer = null;
      if (!ref.mounted) return;
      final connection = ref.read(localConnectionProvider).value;
      if (connection != null && connection.isLocal) unawaited(_applyToLocal(connection));
    });
  }

  Future<void> _applyOnce(HostConnection? connection) async {
    final access = state.value;
    // A local RPC failure keeps the prepared credential and models in the
    // failed state. Reapply them when a restarted local engine connects; the
    // account can stay signed in even though the previous RPC was interrupted.
    if (access == null || !access.hasLocalManagedModels) return;
    final conn = connection ?? ref.read(localConnectionProvider).value;
    if (conn == null || !conn.isLocal) return;
    final client = conn.client;
    String? windChatAccessToken;
    try {
      windChatAccessToken = await ref.read(windChatAuthProvider.notifier).validAccessToken();
    } catch (_) {
      // The managed model proxy credential was already prepared by _sync.
      // The account access token is only an optional media-upload credential.
    }
    await installWindChatManagedModels(
      access: access,
      readProviders: () async {
        try {
          final settings = await client.providerSettings();
          if (settings != null) return settings;
        } catch (_) {
          // The local HTTP fast path uses a worker isolate for list reads. If
          // that path is unavailable on a platform, settings/describe is the
          // same read on the main RPC path and remains fully authoritative.
        }
        final section = await client.settingsSection(piAiSettingsNs);
        return section == null ? null : ProviderSettings.fromSection(section);
      },
      saveProvider: client.saveProvider,
      storeKey: (key, ref) => client.setProviderKey(key, ref: ref),
      readSettings: client.settingsSection,
      writeSettings: (ns, ops, revision) => client.mutateSettings(ns, ops, expectedRevision: revision),
      readCredentials: client.describeCredentials,
      forceProviderWrite: _forceProviderWrite,
      windChatAccessToken: windChatAccessToken,
    );
    final current = state.value;
    if (ref.mounted && current?.phase == MobileModelPhase.failed) {
      state = AsyncData(current!.copyWith(phase: MobileModelPhase.ready, clearError: true));
    }
    unawaited(_ensureBuiltinGeneration(client));
  }

  Future<void> _ensureBuiltinGeneration(DshClient client) async {
    if (_builtinGenerationReady || _builtinGenerationStarting) return;
    _builtinGenerationStarting = true;
    try {
      await ensureBuiltinGenerationBundle(
        // Use the RPC directly: the displayed plugin list may still be a
        // background snapshot from before this built-in bundle was selected.
        listBundles: () async {
          final raw = await client.rpc.call('pluginManager/listBundles');
          if (raw is! List) return const <PluginBundle>[];
          return [
            for (final item in raw)
              if (item is Map) PluginBundle.fromJson(item),
          ];
        },
        enableBundle: (name) async {
          await client.setBundleEnabled(name, true);
        },
        installBundle: () async {
          await client.installBundle(
            builtinGenerationBundlePath,
            enabled: true,
            saveExact: true,
            timeout: const Duration(minutes: 3),
          );
        },
      );
      _builtinGenerationReady = true;
      if (ref.mounted) {
        ref.invalidate(installedPluginsProvider);
        ref.invalidate(engineSettingsProvider);
      }
    } catch (_) {
      // A stale runtime can lack the shipped bundle. Chat model access still
      // works; the next sync retries provisioning when the runtime is current.
    } finally {
      _builtinGenerationStarting = false;
    }
  }

  Future<void> _clearLocalCredential() async {
    final conn = ref.read(localConnectionProvider).value;
    if (conn == null || !conn.isLocal) return;
    try {
      await conn.client.clearProviderKey(ref: windChatManagedKeyRef);
      await conn.client.clearProviderKey(ref: windChatAccessTokenRef);
    } catch (_) {
      // Sign-out is local either way; stale credentials expire or are unusable.
    }
  }

  static String _errorCode(Object error) => switch (error) {
    MobileApiException(:final statusCode) when statusCode == 401 => 'AUTH_EXPIRED',
    MobileApiException() => 'MODEL_SYNC_FAILED',
    _ => 'NETWORK_OR_UNKNOWN',
  };
}

final mobileModelAccessProvider = AsyncNotifierProvider<MobileModelAccessController, MobileModelAccessState>(
  MobileModelAccessController.new,
);

/// Whether Mobile already has a WindChat-backed way to use models. A signed-in
/// account is enough: a failed sync must not send the person back to a
/// DeepSeek API-key setup step; the model row offers retry instead.
final windChatModelAccessAvailableProvider = Provider<bool>((ref) {
  return ref.watch(windChatAuthProvider.select((auth) => auth.value?.signedIn ?? false));
});

class MobileAnalyticsState {
  const MobileAnalyticsState({this.queueLength = 0, this.lastError});
  final int queueLength;
  final String? lastError;
}

/// Anonymous, allowlisted mobile product events. It is always enabled by
/// product decision, contains no prompts, filenames, paths or credentials, and
/// uses a durable queue so a network failure never blocks the UI.
class MobileAnalyticsController extends Notifier<MobileAnalyticsState> {
  static const _queueKey = 'mobile.product.analytics.queue.v1';
  static const _maxEvents = 200;
  final List<Map<String, Object?>> _queue = [];
  bool _loaded = false;
  bool _flushing = false;
  bool _appOpenTracked = false;
  MobileDeviceIdentity? _identity;
  AppLifecycleListener? _lifecycle;

  @override
  MobileAnalyticsState build() {
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(foreground()));
    ref.onDispose(() => _lifecycle?.dispose());
    unawaited(_load());
    return const MobileAnalyticsState();
  }

  Future<void> _load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    final raw = prefs.getString(_queueKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _queue.addAll([
            for (final item in decoded)
              if (item is Map) item.cast<String, Object?>(),
          ]);
        }
      } catch (_) {
        // A damaged queue is dropped; it never blocks the app.
      }
    }
    _loaded = true;
    state = MobileAnalyticsState(queueLength: _queue.length);
    if (!_appOpenTracked) {
      _appOpenTracked = true;
      track('mobile.app_open');
    }
    await foreground();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_queueKey, jsonEncode(_queue));
    if (!ref.mounted) return;
    state = MobileAnalyticsState(queueLength: _queue.length, lastError: state.lastError);
  }

  String? get _userId => ref.mounted ? ref.read(windChatAuthProvider).value?.user?.id : null;

  void track(
    String name, {
    String subjectType = 'app',
    String subjectId = 'mobile',
    String? status,
    String? errorCode,
    Map<String, Object?> attributes = const {},
  }) {
    final now = DateTime.now().toUtc();
    _queue.add({
      'event_id': _uuid(),
      'occurred_at': now.toIso8601String(),
      'source': 'mobile',
      'name': name,
      'subject': {'type': subjectType, 'id': subjectId},
      'context': <String, Object?>{},
      ...?(status == null
          ? null
          : {
              'outcome': {
                'status': status,
                ...?(errorCode == null ? null : {'error_code': errorCode}),
              },
            }),
      'attributes': {
        ...attributes,
        if (_identity != null) ...{
          'app_version': AppInfo.version.split('+').first,
          'platform': _identity!.platform,
          'os_version': _identity!.osVersion,
          'device_model': _identity!.deviceModel,
          'arch': _identity!.device.abi,
          'channel': 'official',
        },
      },
    });
    if (_queue.length > _maxEvents) _queue.removeRange(0, _queue.length - _maxEvents);
    unawaited(_save());
    if (_userId != null) unawaited(flush());
  }

  Future<void> foreground() async {
    if (!_loaded) return;
    if (!_appOpenTracked) {
      _appOpenTracked = true;
      track('mobile.app_open');
    }
    await flush();
  }

  Future<void> flush() async {
    if (_flushing || _queue.isEmpty || _userId == null) return;
    _flushing = true;
    try {
      final token = await ref.read(windChatAuthProvider.notifier).validAccessToken();
      if (!ref.mounted) return;
      if (token == null) return;
      _identity ??= await ref.read(mobileIdentityStoreProvider).readOrCreate();
      if (!ref.mounted) return;
      final identity = _identity!;
      final deviceFacts = <String, Object?>{
        'app_version': AppInfo.version.split('+').first,
        'platform': identity.platform,
        'os_version': identity.osVersion,
        'device_model': identity.deviceModel,
        'arch': identity.device.abi,
        'channel': 'official',
      };
      final batch = [
        for (final event in _queue.take(50))
          {
            ...event,
            'attributes': {
              ...deviceFacts,
              ...(event['attributes'] is Map
                  ? (event['attributes']! as Map).cast<String, Object?>()
                  : const <String, Object?>{}),
            },
          },
      ];
      await ref.read(mobileProductApiProvider).sendEvents(token, identity, batch);
      if (!ref.mounted) return;
      final ids = batch.map((event) => event['event_id']).toSet();
      _queue.removeWhere((event) => ids.contains(event['event_id']));
      state = MobileAnalyticsState(queueLength: _queue.length);
      await _save();
    } catch (error) {
      if (ref.mounted) state = MobileAnalyticsState(queueLength: _queue.length, lastError: '$error');
    } finally {
      _flushing = false;
    }
  }
}

final mobileAnalyticsProvider = NotifierProvider<MobileAnalyticsController, MobileAnalyticsState>(
  MobileAnalyticsController.new,
);

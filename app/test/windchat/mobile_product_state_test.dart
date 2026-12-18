import 'dart:convert';

import 'package:dsh_app/usage/usage_ledger.dart' show UsageDevice;
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('mobile model preparation carries metadata, not the server MaaS key', () async {
    late http.Request captured;
    final api = MobileProductApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'credential': 'short-lived-proxy-token',
            'expires_at': '2026-12-02T14:00:00Z',
            'proxy_base_url': 'https://chat.example/api/mobile/model-proxy/v1',
            'models': [
              {
                'id': 'deepseek-v4-flash',
                'name': 'V4 Flash',
                'model_type': 'text',
                'supported_endpoint_types': ['openai'],
              },
              {'id': 'deepseek-v4-pro', 'name': 'V4 Pro', 'model_type': 'text'},
            ],
            'image_models': [
              {'id': 'pai-image', 'name': 'PAI Image', 'model_type': 'image'},
            ],
            'video_models': [
              {'id': 'pai-video', 'name': 'PAI Video', 'model_type': 'video'},
            ],
            'search': {
              'proxy_endpoint': 'https://chat.example/api/mobile/model-proxy/v1/search/web',
              'maas_endpoint': 'https://aigc-models.huacemedia.com/v1/search/web',
            },
            'default_model': 'deepseek-v4-flash',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final prepared = await api.prepareModels('windchat-access');

    expect(captured.url.path, '/api/mobile/model-access/v1/prepare');
    expect(captured.url.host, 'chat.huacemedia.com');
    expect(captured.headers['authorization'], 'Bearer windchat-access');
    expect(prepared.credential, 'short-lived-proxy-token');
    expect(prepared.models.map((model) => model.id), ['deepseek-v4-flash', 'deepseek-v4-pro']);
    expect(prepared.models.first.endpointTypes, ['openai']);
    expect(prepared.imageModels.single.id, 'pai-image');
    expect(prepared.videoModels.single.id, 'pai-video');
    expect(prepared.searchEndpoint, endsWith('/search/web'));
    expect(prepared.maasSearchEndpoint, 'https://aigc-models.huacemedia.com/v1/search/web');
    expect(prepared.defaultModel, 'deepseek-v4-flash');
    expect(captured.body, isEmpty);
  });

  test('WindChat plugin catalogue parses display names and archive metadata', () async {
    late http.Request captured;
    final api = MobileProductApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'plugins': [
              {
                'id': 'media',
                'name': '生图生视频',
                'summary': '在对话里生成图片和视频',
                'package_name': '@dsh-go/media',
                'category': 'media',
                'plugin_kind': 'business',
                'latest_version': '0.3.0',
                'publisher_type': 'official',
                'archive_url': 'https://oss.example/media.zip',
                'checksum_sha256': 'abc',
                'platforms': ['darwin', 'win32'],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final plugins = await api.loadBuddyPlugins('windchat-access', platform: 'ios');

    expect(captured.url.path, '/api/buddy/plugins');
    expect(captured.url.queryParameters['channel'], 'stable');
    expect(captured.headers['authorization'], 'Bearer windchat-access');
    expect(plugins.single.name, '生图生视频');
    expect(plugins.single.packageName, '@dsh-go/media');
    expect(plugins.single.official, isTrue);
    expect(plugins.single.archiveUrl, 'https://oss.example/media.zip');
  });

  test('managed model access becomes a local Huace provider profile', () {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [
        MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash'),
        MobileModelInfo(id: 'deepseek-v4-pro', name: 'V4 Pro'),
      ],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1/',
    );

    final profile = windChatManagedProviderProfile(access)!;

    expect(profile.route, windChatManagedProviderRoute);
    expect(profile.displayName, '华策默认模型');
    expect(profile.api, 'openai-completions');
    expect(profile.baseUrl, 'https://chat.example/api/mobile/model-proxy/v1');
    expect(profile.apiKeyEnv, windChatManagedKeyRef);
    expect(profile.defaultInput, ['text', 'image']);
    expect(profile.models.map((model) => model.id), ['deepseek-v4-flash', 'deepseek-v4-pro']);
    expect(profile.models.first.input, ['text', 'image']);
    expect(profile.models.first.extra['reasoningEfforts'], isA<Map<String, String?>>());
  });

  test('managed provider profile trims and de-duplicates server model ids', () {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [
        MobileModelInfo(id: ' deepseek-v4-flash ', name: 'Flash'),
        MobileModelInfo(id: 'deepseek-v4-flash', name: 'Duplicate Flash'),
        MobileModelInfo(id: '   ', name: 'Blank'),
        MobileModelInfo(id: 'deepseek-v4-pro', name: 'Pro'),
      ],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );

    final profile = windChatManagedProviderProfile(access)!;
    expect(profile.models.map((model) => model.id), ['deepseek-v4-flash', 'deepseek-v4-pro']);
    expect(profile.models.first.name, 'Flash');
  });

  test('Desktop-compatible metadata without a proxy credential is not installed locally', () {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
    );

    expect(windChatManagedProviderProfile(access), isNull);
    expect(access.hasLocalManagedModels, isFalse);
  });

  test('prepared access survives a local RPC failure for reconnect replay', () {
    const failed = MobileModelAccessState(
      phase: MobileModelPhase.failed,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
      error: '华策模型已同步，但本机模型配置失败，请重试',
    );

    expect(failed.ready, isFalse);
    expect(failed.canConfigureLocal, isFalse);
    expect(failed.hasLocalManagedModels, isTrue);

    final recovered = failed.copyWith(phase: MobileModelPhase.ready, clearError: true);
    expect(recovered.phase, MobileModelPhase.ready);
    expect(recovered.credential, failed.credential);
    expect(recovered.models.single.id, 'deepseek-v4-flash');
    expect(recovered.error, isNull);
  });

  test('the managed default is first-use only and never overwrites a user choice', () {
    final firstUse = windChatManagedDefaultOps(null, 'deepseek-v4-flash')!;
    expect(firstUse.map((op) => op.op), ['set', 'set', 'unset']);
    expect(firstUse[0].value, windChatManagedProviderRoute);
    expect(firstUse[1].value, 'deepseek-v4-flash');
    expect(
      windChatManagedDefaultOps(const {
        'provider': 'deepseek-official',
        'model': 'deepseek-flash',
      }, 'deepseek-v4-flash'),
      isNull,
    );
  });

  test('local installation writes the managed provider, proxy credential and first default', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    ProviderProfile? saved;
    final stored = <String, String>{};
    List<SettingsOp>? writtenOps;
    var revision = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
      saveProvider: (profile) async {
        saved = profile;
        return const ProviderSettings(profiles: [], revision: 2);
      },
      storeKey: (key, ref) async {
        stored[ref] = key;
      },
      readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
      writeSettings: (ns, ops, expectedRevision) async {
        writtenOps = ops;
        revision = expectedRevision;
        return const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8);
      },
      windChatAccessToken: 'windchat-access-token',
    );

    expect(saved?.route, windChatManagedProviderRoute);
    expect(saved?.baseUrl, 'https://chat.example/api/mobile/model-proxy/v1');
    expect(saved?.apiKeyEnv, windChatManagedKeyRef);
    expect(stored[windChatManagedKeyRef], 'short-lived-proxy-token');
    expect(stored[windChatAccessTokenRef], 'windchat-access-token');
    expect(revision, 7);
    expect(writtenOps?.map((op) => op.value), containsAll([windChatManagedProviderRoute, 'deepseek-v4-flash']));
  });

  test('missing pi-ai settings fail visibly instead of silently skipping route and key', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    var stored = 0;

    await expectLater(
      installWindChatManagedModels(
        access: access,
        readProviders: () async => null,
        saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
        storeKey: (_, _) async => stored++,
        readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
        writeSettings: (_, _, _) async => throw StateError('must not write'),
      ),
      throwsA(isA<MobileModelProvisioningException>()),
    );
    expect(stored, 0);
  });

  test('credential verification repairs a route whose key disappeared after a runtime reset', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final profile = windChatManagedProviderProfile(access)!;
    var providerWrites = 0;
    var stores = 0;
    var configured = false;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => ProviderSettings(profiles: [profile], revision: 1),
      saveProvider: (profile) async {
        providerWrites++;
        return ProviderSettings(profiles: [profile], revision: 2);
      },
      storeKey: (_, ref) async {
        if (ref == windChatManagedKeyRef) {
          stores++;
          configured = true;
        }
      },
      readSettings: (_) async => const SettingsSection(
        ns: 'agent-default-model',
        value: {},
        revision: 7,
        user: {'provider': 'deepseek-official', 'model': 'deepseek-flash'},
      ),
      writeSettings: (_, _, _) async => throw StateError('must not write'),
      // Simulate a stale first read after the credential file was reset; the
      // targeted second write must restore the key rather than leave it missing.
      readCredentials: (_) async {
        if (stores == 1) configured = false;
        return {windChatManagedKeyRef: CredentialStatus(configured: configured, writable: true)};
      },
    );

    expect(providerWrites, 0);
    expect(stores, 2);
  });

  test('credential verification fails when the managed key remains missing', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );

    await expectLater(
      installWindChatManagedModels(
        access: access,
        readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
        saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
        storeKey: (_, _) async {},
        readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
        writeSettings: (_, _, _) async => throw StateError('must not write'),
        readCredentials: (_) async => const {
          windChatManagedKeyRef: CredentialStatus(configured: false, writable: true),
        },
      ),
      throwsA(isA<MobileModelProvisioningException>()),
    );
  });

  test('targeted repair keeps unrelated providers and the user model choice', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final existing = ProviderProfile(
      route: 'custom-existing',
      displayName: 'Existing route',
      api: ProviderApi.openaiCompletions.wire,
      baseUrl: 'https://existing.example/v1',
      apiKeyEnv: 'CUSTOM_EXISTING_API_KEY',
      models: const [
        ProviderModelSpec(id: 'existing-model', input: ['text']),
      ],
    );
    final saves = <ProviderProfile>[];
    var defaultWrites = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => ProviderSettings(profiles: [existing], revision: 1),
      saveProvider: (profile) async {
        saves.add(profile);
        return ProviderSettings(profiles: [existing, profile], revision: 2);
      },
      storeKey: (_, _) async {},
      readSettings: (_) async => const SettingsSection(
        ns: 'agent-default-model',
        value: {},
        revision: 7,
        user: {'provider': 'custom-existing', 'model': 'existing-model'},
      ),
      writeSettings: (_, _, _) async {
        defaultWrites++;
        return const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8);
      },
      readCredentials: (_) async => const {windChatManagedKeyRef: CredentialStatus(configured: true, writable: true)},
    );

    expect(saves.single.route, windChatManagedProviderRoute);
    expect(saves.single.models.single.id, 'deepseek-v4-flash');
    expect(defaultWrites, 0);
  });

  test('credential refresh leaves an identical provider profile untouched', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final profile = windChatManagedProviderProfile(access)!;
    var providerWrites = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => ProviderSettings(profiles: [profile], revision: 1),
      saveProvider: (profile) async {
        providerWrites++;
        return ProviderSettings(profiles: [profile], revision: 2);
      },
      storeKey: (_, _) async {},
      readSettings: (_) async => const SettingsSection(
        ns: 'agent-default-model',
        value: {},
        revision: 7,
        user: {'provider': 'deepseek-official', 'model': 'deepseek-flash'},
      ),
      writeSettings: (_, _, _) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8),
    );

    expect(providerWrites, 0);
  });

  test('targeted repair rewrites an identical managed profile', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final profile = windChatManagedProviderProfile(access)!;
    var providerWrites = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => ProviderSettings(profiles: [profile], revision: 1),
      saveProvider: (profile) async {
        providerWrites++;
        return ProviderSettings(profiles: [profile], revision: 2);
      },
      storeKey: (_, _) async {},
      readSettings: (_) async => const SettingsSection(
        ns: 'agent-default-model',
        value: {},
        revision: 7,
        user: {'provider': 'deepseek-official', 'model': 'deepseek-flash'},
      ),
      writeSettings: (_, _, _) async => throw StateError('must not write'),
      readCredentials: (_) async => const {windChatManagedKeyRef: CredentialStatus(configured: true, writable: true)},
      forceProviderWrite: true,
    );

    expect(providerWrites, 1);
  });

  test('local installation falls back to the selected minimal model when the catalog is rejected', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [
        MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash'),
        MobileModelInfo(id: 'deepseek-v4-pro', name: 'V4 Pro'),
      ],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final saves = <ProviderProfile>[];
    final stored = <String, String>{};

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
      saveProvider: (profile) async {
        saves.add(profile);
        if (saves.length == 1) {
          throw const DshRemoteException('settings/invalid', 'llm-pi-ai: provider "huace-default" rejected');
        }
        return ProviderSettings(profiles: [profile], revision: 2);
      },
      storeKey: (key, ref) async => stored[ref] = key,
      readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
      writeSettings: (_, _, _) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8),
    );

    expect(saves, hasLength(2));
    expect(saves.last.models.map((model) => model.id), ['deepseek-v4-flash']);
    expect(saves.last.models.single.extra, isEmpty);
    expect(stored[windChatManagedKeyRef], 'short-lived-proxy-token');
  });

  test('local installation refreshes a conflicting first-use default without failing the model route', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    final revisions = <int>[];
    var reads = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
      saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
      storeKey: (_, _) async {},
      readSettings: (_) async =>
          SettingsSection(ns: 'agent-default-model', value: const {}, revision: ++reads == 1 ? 7 : 8),
      writeSettings: (_, _, revision) async {
        revisions.add(revision);
        if (revisions.length == 1) {
          throw const DshRemoteException('settings/conflict', 'stale revision');
        }
        return SettingsSection(ns: 'agent-default-model', value: const {}, revision: 9);
      },
    );

    expect(revisions, [7, 8]);
  });

  test('optional default and media credentials do not invalidate a working chat route', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    var primaryStored = 0;
    var mediaTried = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
      saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
      storeKey: (_, ref) async {
        if (ref == windChatManagedKeyRef) primaryStored++;
        if (ref == windChatAccessTokenRef) {
          mediaTried++;
          throw StateError('media upload credential unavailable');
        }
      },
      readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
      writeSettings: (_, _, _) async => throw const DshRemoteException('settings/conflict', 'still stale'),
      windChatAccessToken: 'windchat-access-token',
    );

    expect(primaryStored, 1);
    expect(mediaTried, 1);
  });

  test('local installation retries a transient provider read', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    var reads = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async {
        reads++;
        if (reads == 1) throw const DshTransportException('local host reconnecting');
        return const ProviderSettings(profiles: [], revision: 1);
      },
      saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
      storeKey: (_, _) async {},
      readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
      writeSettings: (_, _, _) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8),
    );

    expect(reads, 2);
  });

  test('a launch-environment managed credential is accepted without rewriting it', () async {
    const access = MobileModelAccessState(
      phase: MobileModelPhase.ready,
      models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
      selectedModel: 'deepseek-v4-flash',
      credential: 'short-lived-proxy-token',
      proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
    );
    var defaultWrites = 0;

    await installWindChatManagedModels(
      access: access,
      readProviders: () async => const ProviderSettings(profiles: [], revision: 1),
      saveProvider: (profile) async => ProviderSettings(profiles: [profile], revision: 2),
      storeKey: (_, ref) async {
        if (ref == windChatManagedKeyRef) {
          throw const DshRemoteException('credential/rejected', 'supplied by the launch environment');
        }
      },
      readSettings: (_) async => const SettingsSection(ns: 'agent-default-model', value: {}, revision: 7),
      writeSettings: (_, _, _) async {
        defaultWrites++;
        return const SettingsSection(ns: 'agent-default-model', value: {}, revision: 8);
      },
    );

    expect(defaultWrites, 1);
  });

  test('built-in generation bundle is enabled when present and installed when absent', () async {
    var enabled = 0;
    var installed = 0;
    Future<void> run(List<PluginBundle> bundles) => ensureBuiltinGenerationBundle(
      listBundles: () async => bundles,
      enableBundle: (_) async {
        enabled++;
      },
      installBundle: () async {
        installed++;
      },
    );

    await run(const [PluginBundle(name: builtinGenerationBundleName, enabled: true, installed: true)]);
    expect((enabled, installed), (0, 0));

    await run(const [PluginBundle(name: builtinGenerationBundleName, installed: true)]);
    expect((enabled, installed), (1, 0));

    await run(const [PluginBundle(name: builtinGenerationBundleName, availability: 'installation')]);
    expect((enabled, installed), (2, 0));

    await run(const []);
    expect((enabled, installed), (2, 1));
  });

  test('expired WindChat auth is surfaced as an actionable unauthorized error', () async {
    final api = MobileProductApi(client: MockClient((_) async => http.Response('{"detail":"expired"}', 401)));

    await expectLater(
      api.prepareModels('expired'),
      throwsA(isA<MobileApiException>().having((error) => error.unauthorized, 'unauthorized', isTrue)),
    );
  });

  test('managed model preparation refreshes and replays once after a 401', () async {
    final registrations = <String>[];
    final preparations = <String>[];
    var refreshes = 0;

    final prepared = await prepareMobileModelsWithAuthRetry(
      accessToken: ({bool forceRefresh = false}) async {
        if (forceRefresh) {
          refreshes++;
          return 'fresh-access';
        }
        return 'stale-access';
      },
      registerDevice: (token) async => registrations.add(token),
      prepare: (token) async {
        preparations.add(token);
        if (token == 'stale-access') {
          throw const MobileApiException('登录状态已过期', statusCode: 401, unauthorized: true);
        }
        return MobilePreparedModels(
          credential: 'proxy-credential',
          expiresAt: DateTime(2026),
          proxyBaseUrl: 'https://chat.example/api/mobile/model-proxy/v1',
          models: const [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
          defaultModel: 'deepseek-v4-flash',
        );
      },
    );

    expect(refreshes, 1);
    expect(registrations, ['stale-access', 'fresh-access']);
    expect(preparations, ['stale-access', 'fresh-access']);
    expect(prepared.credential, 'proxy-credential');
  });

  test('managed model preparation never loops after a second 401', () async {
    var refreshes = 0;
    var preparations = 0;

    await expectLater(
      prepareMobileModelsWithAuthRetry(
        accessToken: ({bool forceRefresh = false}) async {
          if (forceRefresh) refreshes++;
          return forceRefresh ? 'fresh-access' : 'stale-access';
        },
        registerDevice: (_) async {},
        prepare: (_) async {
          preparations++;
          throw const MobileApiException('登录状态已过期', statusCode: 401, unauthorized: true);
        },
      ),
      throwsA(isA<MobileApiException>().having((error) => error.unauthorized, 'unauthorized', isTrue)),
    );

    expect(refreshes, 1);
    expect(preparations, 2);
  });

  test('rolling deployment falls back to Desktop model metadata APIs', () async {
    final calls = <String>[];
    final api = MobileProductApi(
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/mobile/model-access/v1/prepare') {
          return http.Response('not found', 404);
        }
        if (request.url.path == '/api/model-access/prepare') {
          return http.Response('{"state":"existing"}', 200);
        }
        if (request.url.path == '/api/models') {
          return http.Response(
            jsonEncode({
              'default_model': 'deepseek-v4-flash',
              'models': [
                {'id': 'deepseek-v4-flash', 'name': 'V4 Flash'},
              ],
            }),
            200,
          );
        }
        return http.Response('unexpected', 500);
      }),
    );

    final prepared = await api.prepareModels('token');

    expect(calls, ['POST /api/mobile/model-access/v1/prepare', 'POST /api/model-access/prepare', 'GET /api/models']);
    expect(prepared.credential, isEmpty);
    expect(prepared.models.single.id, 'deepseek-v4-flash');
  });

  test('analytics retries older usage schema with mobile client kind', () async {
    final bodies = <String>[];
    final api = MobileProductApi(
      client: MockClient((request) async {
        bodies.add(request.body);
        if (bodies.length == 1) {
          return http.Response('{"detail":[{"loc":["body","events",0,"source"]}]}', 422);
        }
        return http.Response(
          '{"accepted":1,"duplicates":0,"intervals_accepted":0,"intervals_duplicates":0,"rejected":[],"snapshot_accepted":false,"server_time":"2026-12-03T00:00:00Z"}',
          200,
        );
      }),
    );
    final identity = MobileDeviceIdentity(
      installationId: '123e4567-e89b-42d3-a456-426614174301',
      deviceId: '123e4567-e89b-42d3-a456-426614174302',
      device: const UsageDevice(app: '0.1.0', abi: 'arm64-v8a'),
    );

    await api.sendEvents('token', identity, [
      {
        'event_id': 'event-12345678',
        'occurred_at': '2026-12-03T00:00:00Z',
        'source': 'mobile',
        'name': 'mobile.app_open',
        'subject': {'type': 'app', 'id': 'mobile'},
        'context': <String, Object?>{},
        'attributes': {'platform': 'android'},
      },
    ]);

    expect(bodies, hasLength(2));
    expect(bodies[0], contains('"source":"mobile"'));
    expect(bodies[1], contains('"source":"desktop_plugin"'));
    expect(bodies[1], contains('"client_kind":"mobile"'));
  });
}

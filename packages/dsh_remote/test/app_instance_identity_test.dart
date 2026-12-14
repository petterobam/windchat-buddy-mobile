import 'package:dsh_remote/dsh_remote.dart';
import 'package:test/test.dart';

import 'support/fake_remote.dart';

const _installation = '019a0000-0000-7000-8000-0000000000bb';

RemoteAppInstance instance(
  RemoteAppVariant variant, {
  String installationId = _installation,
  String appId = 'com.huace.windchatbuddy.mobile',
  String displayName = 'Youfeng Buddy',
}) => RemoteAppInstance(
  productId: variant == RemoteAppVariant.stable ? 'windchat-buddy' : 'windchat-buddy-${variant.name}',
  appId: appId,
  appVariant: variant,
  installationId: installationId,
  displayName: displayName,
  deviceModel: 'iPhone 16 Pro',
  osVersion: 'iOS 26.1',
  buildNumber: '2030497596',
);

void main() {
  late FakeRemoteServer server;
  late MemorySecretStore secrets;

  setUp(() async {
    server = await FakeRemoteServer.start();
    secrets = MemorySecretStore();
  });

  tearDown(() async {
    await server.close();
  });

  test('stable migration copies v1 secrets once and keeps the same device identity', () async {
    final legacy = RemoteAccount(secrets: secrets, serverUrl: server.url);
    final before = await legacy.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    await legacy.close();
    final legacyKeys = secrets.values.keys.toSet();

    final stable = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(RemoteAppVariant.stable),
    );
    addTearDown(stable.close);
    expect((await stable.currentUser())?.deviceId, before.deviceId);
    expect(secrets.values.keys.where((key) => key.startsWith('dsh_remote.v2.')), hasLength(3));
    expect(secrets.values.keys.where((key) => key.endsWith('.migratedFromV1')), hasLength(1));
    expect(secrets.values.keys.toSet().containsAll(legacyKeys), isTrue, reason: 'the v1 keys stay recoverable');
    final profile = await stable.currentDevice();
    expect(profile?.productId, 'windchat-buddy');
    expect(profile?.installationId, _installation);

    await stable.renameSelf('张伟的 iPhone', expectedNameVersion: 1);
    expect(secrets.values.keys.where((key) => key.endsWith('.migratedFromV1')), hasLength(1));
  });

  test('beta and dev never read or migrate stable v1 identity', () async {
    final legacy = RemoteAccount(secrets: secrets, serverUrl: server.url);
    final stableDevice = await legacy.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    await legacy.close();

    final beta = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(
        RemoteAppVariant.beta,
        appId: 'com.huace.windchatbuddy.mobile.beta',
        displayName: '有风 Buddy Beta · iPhone',
      ),
    );
    addTearDown(beta.close);
    expect(await beta.currentUser(), isNull);
    expect(secrets.values.keys.where((key) => key.contains('.migratedFromV1')), isEmpty);

    final signedIn = await beta.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    expect(signedIn.deviceId, isNot(stableDevice.deviceId));
    expect(server.devices[signedIn.deviceId]!.descriptor['appVariant'], 'beta');
    expect(server.devices[stableDevice.deviceId]!.descriptor['clientVersion'], '0.1.0');
  });

  test('same phone can hold stable and beta as independent devices', () async {
    final stable = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(RemoteAppVariant.stable),
    );
    final beta = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(
        RemoteAppVariant.beta,
        appId: 'com.huace.windchatbuddy.mobile.beta',
        displayName: '有风 Buddy Beta · iPhone',
      ),
    );
    addTearDown(stable.close);
    addTearDown(beta.close);
    final stableUser = await stable.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    final betaUser = await beta.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    expect(stableUser.deviceId, isNot(betaUser.deviceId));
    expect(server.devices, hasLength(2));
    expect(server.devices[stableUser.deviceId]!.descriptor['productId'], 'windchat-buddy');
    expect(server.devices[betaUser.deviceId]!.descriptor['productId'], 'windchat-buddy-beta');
    expect(server.devices[betaUser.deviceId]!.descriptor['installationId'], _installation);
    expect((await stable.currentDevice())?.name, 'Youfeng Buddy');
    expect((await beta.currentDevice())?.name, '有风 Buddy Beta · iPhone');
  });

  test('self rename increments the version and rejects a stale writer', () async {
    final first = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(RemoteAppVariant.stable),
    );
    final second = RemoteAccount(
      secrets: secrets,
      serverUrl: server.url,
      appInstance: instance(RemoteAppVariant.stable),
    );
    addTearDown(first.close);
    addTearDown(second.close);
    await first.loginWithPassword(FakeRemoteServer.account, FakeRemoteServer.password);
    await second.currentUser();

    final renamed = await first.renameSelf('我的手机', expectedNameVersion: 1);
    expect(renamed.name, '我的手机');
    expect(renamed.nameVersion, 2);
    await expectLater(
      second.renameSelf('旧页面写入', expectedNameVersion: 1),
      throwsA(isA<RemoteConnectException>().having((e) => e.code, 'code', 'NAME_VERSION_CONFLICT')),
    );
    expect((await first.currentDevice())?.name, '我的手机');
  });
}

import 'package:dsh_app/remote/relay/relay_backend.dart';
import 'package:dsh_app/remote/relay/relay_host_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('caches the last host directory and restores it as offline', () async {
    final hosts = [
      const RelayHost(
        id: 'mac',
        name: '家里的 Mac',
        online: true,
        platform: 'darwin',
        harnessVersion: '0.2.1',
        fingerprint: 'ABCD EF01',
        membershipId: 'membership-1',
      ),
      const RelayHost(id: 'win', name: '办公室 PC', online: true, platform: 'win32'),
    ];

    await RelayHostCache.write('chat.example.com', 'user-1', hosts);
    final restored = await RelayHostCache.read('chat.example.com', 'user-1');

    expect(restored, isNotNull);
    expect(restored!.map((host) => host.id), ['mac', 'win']);
    expect(restored.every((host) => !host.online), isTrue);
    expect(restored.first.membershipId, 'membership-1');
    expect(restored.first.harnessVersion, '0.2.1');

    await RelayHostCache.clear('chat.example.com', 'user-1');
    expect(await RelayHostCache.read('chat.example.com', 'user-1'), isNull);
  });

  test('scopes cached directories by server and account', () async {
    await RelayHostCache.write('server-a', 'user-a', [const RelayHost(id: 'a', name: 'A', online: true)]);

    expect(await RelayHostCache.read('server-b', 'user-a'), isNull);
    expect(await RelayHostCache.read('server-a', 'user-b'), isNull);
  });
}

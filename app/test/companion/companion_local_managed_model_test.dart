import 'package:dsh_app/companion/companion_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/windchat/mobile_product_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ready = MobileModelAccessState(
    phase: MobileModelPhase.ready,
    models: [MobileModelInfo(id: 'deepseek-v4-flash', name: 'V4 Flash')],
    selectedModel: 'deepseek-v4-flash',
    credential: 'short-lived',
    proxyBaseUrl: 'https://example.invalid/model-proxy/v1',
  );

  test('this-phone companion sessions can explicitly use the signed-in Huace route', () {
    final selection = companionLocalManagedModel(host: HostRef.local, mode: CompanionMode.full, access: ready);
    expect(selection?.provider, windChatManagedProviderRoute);
    expect(selection?.model, 'deepseek-v4-flash');
  });

  test('light, remote, and unavailable model access keep the host default', () {
    expect(companionLocalManagedModel(host: HostRef.local, mode: CompanionMode.light, access: ready), isNull);
    expect(companionLocalManagedModel(host: HostRef.ssh('other'), mode: CompanionMode.full, access: ready), isNull);
    expect(
      companionLocalManagedModel(
        host: HostRef.local,
        mode: CompanionMode.full,
        access: const MobileModelAccessState(phase: MobileModelPhase.syncing),
      ),
      isNull,
    );
  });
}

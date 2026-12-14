import 'dart:async';

import 'package:dsh_app/state/collaboration_interactions_state.dart';
import 'package:dsh_app/state/notify_state.dart' show FlagController, appForegroundProvider;
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('does not overlap polls and stops after the provider is disposed', () async {
    final first = Completer<void>();
    var calls = 0;
    var active = 0;
    var maxActive = 0;
    final container = ProviderContainer(
      overrides: [
        collaborationInteractionsReaderProvider('session-1').overrideWithValue(() async {
          calls += 1;
          active += 1;
          if (active > maxActive) maxActive = active;
          try {
            if (calls == 1) await first.future;
            return const <RemoteCollaborationInteraction>[];
          } finally {
            active -= 1;
          }
        }),
        collaborationInteractionsPollIntervalProvider.overrideWithValue(const Duration(milliseconds: 10)),
      ],
    );
    final subscription = container.listen(collaborationInteractionsProvider('session-1'), (_, _) {});

    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(calls, 1);
    first.complete();
    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(calls, greaterThanOrEqualTo(2));
    expect(maxActive, 1);

    subscription.close();
    container.dispose();
    final settled = calls;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(calls, settled);
  });
  test('does not poll while the app is in the background', () async {
    var calls = 0;
    final container = ProviderContainer(
      overrides: [
        appForegroundProvider.overrideWith(() => FlagController(false)),
        collaborationInteractionsReaderProvider('session-1').overrideWithValue(() async {
          calls += 1;
          return const <RemoteCollaborationInteraction>[];
        }),
        collaborationInteractionsPollIntervalProvider.overrideWithValue(const Duration(milliseconds: 10)),
      ],
    );
    final subscription = container.listen(collaborationInteractionsProvider('session-1'), (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(calls, 0);
    subscription.close();
    container.dispose();
  });
}

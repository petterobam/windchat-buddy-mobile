import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';
import 'notify_state.dart' show appForegroundProvider;

typedef CollaborationInteractionsReader = Future<List<RemoteCollaborationInteraction>> Function();

/// Reads the capability-gated Host summaries for one Session.
///
/// Kept separate so polling/backpressure can be tested without a live transport.
final collaborationInteractionsReaderProvider = Provider.autoDispose.family<CollaborationInteractionsReader?, String>((
  ref,
  sessionId,
) {
  final collaboration = ref.watch(activeConnectionProvider).value?.client.remoteCollaboration;
  if (collaboration == null || !collaboration.interactionsSupported) return null;
  return () async {
    final result = await collaboration.interactions();
    return [
      for (final interaction in result.interactions)
        if (interaction.sessionId == sessionId) interaction,
    ];
  };
});

/// Poll cadence for the guest-safe interaction banner.
final collaborationInteractionsPollIntervalProvider = Provider<Duration>((ref) => const Duration(seconds: 5));

/// Guest-safe approval/question waits for one Session.
///
/// The Host sends only `sessionId`, kind and time. Polling keeps the guest
/// banner current without opening the owner-only `$events` waterfall; the Host
/// still fails closed on every approval/question response.
final collaborationInteractionsProvider = StreamProvider.autoDispose
    .family<List<RemoteCollaborationInteraction>, String>((ref, sessionId) {
      final read = ref.watch(collaborationInteractionsReaderProvider(sessionId));
      final foreground = ref.watch(appForegroundProvider);
      if (read == null || !foreground) return Stream.value(const <RemoteCollaborationInteraction>[]);

      final controller = StreamController<List<RemoteCollaborationInteraction>>();
      var active = true;
      var polling = false;

      Future<void> poll() async {
        if (!active || polling) return;
        polling = true;
        try {
          final result = await read();
          if (!active) return;
          controller.add(result);
        } catch (_) {
          // Capability discovery can race an older Host; no banner is safer
          // than presenting stale or invented interaction state.
        } finally {
          polling = false;
        }
      }

      final timer = Timer.periodic(ref.watch(collaborationInteractionsPollIntervalProvider), (_) => unawaited(poll()));
      unawaited(poll());
      ref.onDispose(() {
        active = false;
        timer.cancel();
        unawaited(controller.close());
      });
      return controller.stream;
    });

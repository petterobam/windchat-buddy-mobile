import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connection_state.dart';

/// Guest-safe approval/question waits for one Session.
///
/// The Host sends only `sessionId`, kind and time. Polling keeps the guest
/// banner current without opening the owner-only `$events` waterfall; the Host
/// still fails closed on every approval/question response.
final collaborationInteractionsProvider = StreamProvider.autoDispose
    .family<List<RemoteCollaborationInteraction>, String>((ref, sessionId) {
      final collaboration = ref.watch(activeConnectionProvider).value?.client.remoteCollaboration;
      if (collaboration == null || !collaboration.interactionsSupported) {
        return Stream.value(const <RemoteCollaborationInteraction>[]);
      }

      final controller = StreamController<List<RemoteCollaborationInteraction>>();
      var active = true;
      var polling = false;

      Future<void> poll() async {
        if (!active || polling) return;
        polling = true;
        try {
          final result = await collaboration.interactions();
          if (!active) return;
          controller.add([
            for (final interaction in result.interactions)
              if (interaction.sessionId == sessionId) interaction,
          ]);
        } catch (_) {
          // Capability discovery can race an older Host; no banner is safer
          // than presenting stale or invented interaction state.
        } finally {
          polling = false;
        }
      }

      final timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(poll()));
      unawaited(poll());
      ref.onDispose(() {
        active = false;
        timer.cancel();
        unawaited(controller.close());
      });
      return controller.stream;
    });

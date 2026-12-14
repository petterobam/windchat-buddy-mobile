import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/collaboration_interactions_state.dart';
import '../../theme/app_icons.dart';
import 'chat_card.dart';
import 'owner_only_interaction.dart';

/// A guest-safe notice that the computer is waiting for its owner.
///
/// It intentionally shows no command, file, question or option text.
class SharedInteractionBanner extends ConsumerWidget {
  const SharedInteractionBanner({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interactions = ref.watch(collaborationInteractionsProvider(sessionId)).value ?? const [];
    if (interactions.isEmpty) return const SizedBox(width: double.infinity);
    final l10n = context.l10n;
    final question = interactions.any((item) => item.kind == 'question');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChatCard(
        key: const ValueKey('shared-interaction-banner'),
        icon: AppIcons.approval,
        title: question ? ownerOnlyQuestionTitle(l10n.localeName) : ownerOnlyApprovalTitle(l10n.localeName),
        tone: ChatCardTone.attention,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(ChatCard.inset, 0, ChatCard.inset, ChatCard.inset),
            child: Text(
              question ? ownerOnlyQuestionHint(l10n.localeName) : ownerOnlyApprovalHint(l10n.localeName),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

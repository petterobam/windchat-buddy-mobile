// 酒馆's built-in character shelf. A starter is imported as an ordinary card,
// so it can immediately be chatted with, edited, exported or removed.

import 'dart:async';

import 'package:dsh_tavern/dsh_tavern.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../tavern/tavern_provider.dart';
import '../../tavern/tavern_starters.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'tavern_character_page.dart';
import 'tavern_widgets.dart' show deleteTavernCharacters, showTavernActions;

class TavernStarterPage extends ConsumerStatefulWidget {
  const TavernStarterPage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const TavernStarterPage());

  @override
  ConsumerState<TavernStarterPage> createState() => _TavernStarterPageState();
}

class _TavernStarterPageState extends ConsumerState<TavernStarterPage> {
  final _importing = <String>{};

  Future<void> _choose(TavernStarterCharacter starter, TavernCharacter? existing) async {
    if (existing != null) {
      await Navigator.of(context).push(TavernCharacterPage.route(existing.id));
      return;
    }
    if (!_importing.add(starter.id)) return;
    setState(() {});
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    try {
      final data = await rootBundle.load(starter.asset);
      final character = await ref
          .read(tavernProvider)
          .importCard(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), fileName: '${starter.id}.charx');
      if (!mounted) return;
      ref.invalidate(tavernCharactersProvider);
      messenger.showSnackBar(SnackBar(content: Text(l10n.tavernImported(character.name))));
      await navigator.push(TavernCharacterPage.route(character.id));
    } on Object {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(l10n.tavernImportFailed)));
    } finally {
      if (mounted) setState(() => _importing.remove(starter.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final byName = {
      for (final character in ref.watch(tavernCharactersProvider).value ?? const <TavernCharacter>[])
        character.name: character,
    };
    return AppPage.list(
      title: l10n.tavernStarterTitle,
      subtitle: Text(l10n.tavernStarterSubtitle),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            l10n.tavernStarterHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
          ),
        ),
        for (final starter in tavernStarterCharacters)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _StarterCard(
              key: ValueKey('tavern-starter-${starter.id}'),
              starter: starter,
              existing: byName[starter.name],
              importing: _importing.contains(starter.id),
              onTap: () => unawaited(_choose(starter, byName[starter.name])),
              onLongPress: switch (byName[starter.name]) {
                final character? => () => unawaited(
                  showTavernActions(context, [
                    (
                      AppIcons.favorite,
                      l10n.tavernStarterOpen,
                      () => Navigator.of(context).push(TavernCharacterPage.route(character.id)),
                    ),
                    (
                      AppIcons.delete,
                      l10n.commonDelete,
                      () => unawaited(deleteTavernCharacters(context, ref, [character])),
                    ),
                  ]),
                ),
                _ => null,
              },
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _StarterCard extends StatelessWidget {
  const _StarterCard({
    super.key,
    required this.starter,
    required this.existing,
    required this.importing,
    required this.onTap,
    this.onLongPress,
  });

  final TavernStarterCharacter starter;
  final TavernCharacter? existing;
  final bool importing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final added = existing != null;
    return GlassSurface(
      tier: GlassTier.card,
      borderRadius: AppShape.radiusLg,
      padding: EdgeInsets.zero,
      onTap: importing ? null : onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: AppShape.radiusLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 156,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: switch (starter.id) {
                          'windbuddy-linwan' => const [Color(0xFF294B55), Color(0xFF111E2C)],
                          'windbuddy-guxinghe' => const [Color(0xFF16345F), Color(0xFF081226)],
                          'windbuddy-shenyan' => const [Color(0xFF4E2638), Color(0xFF161824)],
                          _ => const [Color(0xFF3A2453), Color(0xFF11182F)],
                        },
                      ),
                    ),
                  ),
                  Image.asset(
                    starter.cover,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.high,
                    frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
                      opacity: sync || frame != null ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                      child: child,
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xB30A0B12)],
                        stops: [0.42, 1],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 13,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(starter.name, style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white)),
                              const SizedBox(height: 2),
                              Text(
                                starter.role,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.82),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (added)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.32),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              child: Text(
                                l10n.tavernStarterAdded,
                                style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(starter.tagline, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tag in starter.tags)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary.withValues(alpha: 0.09),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  child: Text(
                                    tag,
                                    style: theme.textTheme.labelSmall?.copyWith(color: dsh.textTertiary),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonal(
                    onPressed: importing ? null : onTap,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                    ),
                    child: importing
                        ? const SizedBox.square(dimension: 17, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(added ? l10n.tavernStarterOpen : l10n.tavernStarterAdd),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/web_workspace_state.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// Persistent four-slot navigation for the native shell.
///
/// Conversation is the leftmost and default slot (`webWorkspaceProvider` is
/// null), followed by the three hosted WindChat surfaces.
class WorkspaceBottomBar extends ConsumerWidget {
  const WorkspaceBottomBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selected = ref.watch(webWorkspaceProvider);
    final entries = <_WorkspaceEntry>[
      _WorkspaceEntry(surface: null, icon: AppIcons.conversations, label: l10n.chatChat, keyName: 'conversation'),
      _WorkspaceEntry(
        surface: WebWorkspaceSurface.messages,
        icon: AppIcons.chat,
        label: l10n.webWorkspaceMessages,
        keyName: 'messages',
      ),
      _WorkspaceEntry(
        surface: WebWorkspaceSurface.meetings,
        icon: AppIcons.call,
        label: l10n.webWorkspaceMeetings,
        keyName: 'meetings',
      ),
      _WorkspaceEntry(
        surface: WebWorkspaceSurface.documents,
        icon: AppIcons.document,
        label: l10n.webWorkspaceDocuments,
        keyName: 'documents',
      ),
    ];
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
        child: GlassSurface(
          tier: GlassTier.card,
          blur: false,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                for (final entry in entries)
                  Expanded(
                    child: _BottomBarItem(
                      entry: entry,
                      selected: selected == entry.surface,
                      onTap: () {
                        if (entry.surface == null) {
                          ref.read(webWorkspaceProvider.notifier).close();
                        } else {
                          ref.read(webWorkspaceProvider.notifier).open(entry.surface!);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceEntry {
  const _WorkspaceEntry({required this.surface, required this.icon, required this.label, required this.keyName});

  final WebWorkspaceSurface? surface;
  final IconData icon;
  final String label;
  final String keyName;
}

class _BottomBarItem extends StatelessWidget {
  const _BottomBarItem({required this.entry, required this.selected, required this.onTap});

  final _WorkspaceEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final foreground = selected ? scheme.primary : colors.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      label: entry.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: theme.brightness == Brightness.dark ? 0.22 : 0.09)
              : Colors.transparent,
          shape: Squircle.border(AppShape.md),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('workspace-tab-${entry.keyName}'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(entry.icon, size: 20, color: foreground),
                  const SizedBox(height: 2),
                  Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

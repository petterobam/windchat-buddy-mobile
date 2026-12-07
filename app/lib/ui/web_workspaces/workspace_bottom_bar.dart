import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/web_workspace_state.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

class WebWorkspaceMenu extends ConsumerWidget {
  const WebWorkspaceMenu({super.key, required this.onSelected, this.compact = false});

  final ValueChanged<WebWorkspaceSurface> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(webWorkspaceProvider);
    final entries = WebWorkspaceSurface.values;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, compact ? 0 : 2, 10, compact ? 6 : 10),
      child: Row(
        children: [
          for (var index = 0; index < entries.length; index++) ...[
            if (index > 0) const SizedBox(width: 6),
            Expanded(
              child: _WorkspaceKey(
                surface: entries[index],
                selected: selected == entries[index],
                compact: compact,
                onTap: () => onSelected(entries[index]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WorkspaceKey extends StatelessWidget {
  const _WorkspaceKey({required this.surface, required this.selected, required this.compact, required this.onTap});

  final WebWorkspaceSurface surface;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final (icon, label) = switch (surface) {
      WebWorkspaceSurface.messages => (AppIcons.chat, l10n.webWorkspaceMessages),
      WebWorkspaceSurface.meetings => (AppIcons.call, l10n.webWorkspaceMeetings),
      WebWorkspaceSurface.documents => (AppIcons.document, l10n.webWorkspaceDocuments),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: theme.brightness == Brightness.dark ? 0.24 : 0.10)
            : Colors.transparent,
        shape: Squircle.border(AppShape.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('web-workspace-${surface.id}'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 42 : 48),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: compact ? 6 : 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: compact ? 19 : 20, color: selected ? scheme.primary : colors.textTertiary),
                  if (!compact) ...[
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected ? scheme.primary : scheme.onSurfaceVariant,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

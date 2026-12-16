// The knowledge-base chip in the composer tray. Selection itself lives in the
// chat composer's ＋ panel; this chip makes the selected Skill visible and
// removable without opening another page.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../plugins/native/native_knowledge.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

class KnowledgeBaseChip extends StatelessWidget {
  const KnowledgeBaseChip({super.key, required this.base, required this.onRemove});

  final NativeKnowledgeBase base;
  final VoidCallback onRemove;

  static const minHeight = 32.0;
  static const glyph = 16.0;

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.3);

  static double heightOf(BuildContext context) {
    final style = _style(context);
    final line = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) * (style?.height ?? 1.3);
    return math.max(minHeight, line + 12);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = DshColors.of(context).textTertiary;
    final height = heightOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.chatKnowledgeSelected(base.label),
      child: DecoratedBox(
        decoration: ShapeDecoration(color: colors.primary.withValues(alpha: 0.09), shape: const StadiumBorder()),
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: height,
                child: Center(
                  child: ExcludeSemantics(
                    child: Icon(base.icon ?? AppIcons.skill, size: glyph, color: colors.primary),
                  ),
                ),
              ),
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    base.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: _style(context)?.copyWith(color: colors.onSurface),
                  ),
                ),
              ),
              Semantics(
                container: true,
                button: true,
                label: l10n.chatKnowledgeRemove,
                child: GestureDetector(
                  key: const ValueKey('knowledge-base-remove'),
                  onTap: onRemove,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox.square(
                    dimension: height,
                    child: Center(
                      child: Icon(AppIcons.close, size: glyph, color: muted),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// About 有风 Buddy Mobile: version, update and product support links.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/app_info.dart';
import '../../state/star_prompt.dart' show starLinkOpenerProvider;
import '../../state/update_state.dart';
import '../../state/web_workspace_state.dart';
import '../../windchat/windchat_auth.dart';
import '../community/community_widgets.dart' show openCommunityLink;
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../update/update_tiles.dart';
import '../web_workspaces/workspace_page.dart';
import 'mobile_help_page.dart' show WindChatMobileLinks;
import 'settings_widgets.dart';

/// The installed version as the app shows it: `0.9.6 (10271234)`.
String installedVersionLabel(WidgetRef ref) {
  // What Android reports as installed (the compiled-in constant until it does).
  final installed = ref.watch(appUpdateProvider.select((s) => s.current));
  return installed.build == null ? installed.name : '${installed.name} (${installed.build})';
}

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final version = installedVersionLabel(ref);
    return AppPage.list(
      title: l10n.hubAbout,
      children: [
        SettingsSection(
          children: [
            SettingsTile(
              spot: Spots.version,
              value: Text(version, style: AppType.tabular(theme.textTheme.bodyMedium!)),
            ),
            const AppUpdateTiles(),
            SettingsTile(
              key: const ValueKey('settings-star'),
              spot: Spots.star,
              subtitle: l10n.hubAboutStarHint,
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => unawaited(_openProduct(context, ref)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Column(
            children: [
              BrandMark(size: 18, color: colors.textDisabled),
              const SizedBox(height: 10),
              Text(
                AppInfo.slogan,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(color: colors.textTertiary),
              ),
              const SizedBox(height: 8),
              Text(
                AppInfo.disclaimer,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(color: colors.textTertiary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openProduct(BuildContext context, WidgetRef ref) async {
    if (ref.read(windChatAuthProvider).value?.signedIn == true) {
      await Navigator.of(context).push(WebWorkspacePage.route(WebWorkspaceSurface.product));
      return;
    }
    final uri = Uri.parse(WindChatMobileLinks.product);
    try {
      if (await ref.read(starLinkOpenerProvider)(uri)) return;
    } catch (_) {
      // Fall through to the shared external-link presentation.
    }
    if (context.mounted) await openCommunityLink(context, uri.toString());
  }
}

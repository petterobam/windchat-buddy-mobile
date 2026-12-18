import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/plugins_state.dart';
import '../../windchat/mobile_product_state.dart';
import '../common/app_sheet.dart';
import '../common/list_page_row.dart';
import '../theme/theme.dart';
import 'plugin_detail_sheet.dart';
import 'plugin_widgets.dart';

Future<void> showChatPluginDetails(BuildContext context, MobileBuddyPlugin plugin) {
  return showAppSheet<void>(context, heightFactor: 0.76, builder: (_) => ChatPluginDetailsSheet(plugin: plugin));
}

class ChatPluginDetailsSheet extends ConsumerWidget {
  const ChatPluginDetailsSheet({super.key, required this.plugin});

  final MobileBuddyPlugin plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final installed = ref
        .watch(installedPluginsProvider)
        .value
        ?.where((bundle) => bundle.name == plugin.packageName)
        .firstOrNull;
    final summary = plugin.summary.trim();
    final description = plugin.description.trim();
    final platforms = plugin.platforms
        .map(
          (platform) => switch (platform) {
            'ios' => 'iOS',
            'android' => 'Android',
            'ohos' => 'HarmonyOS',
            _ => platform,
          },
        )
        .where((platform) => platform.isNotEmpty)
        .join(' / ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(l10n.pluginsDetailsTitle),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              PluginHero(
                avatar: PluginAvatar(name: plugin.packageName, title: plugin.name, icon: plugin.iconUrl),
                title: plugin.name,
                subtitle: plugin.packageName,
                monoSubtitle: true,
                badges: [
                  PluginBadge(
                    plugin.official ? l10n.marketTierOfficial : l10n.marketTierAdapted,
                    tone: plugin.official ? PluginBadgeTone.official : PluginBadgeTone.neutral,
                  ),
                ],
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 18),
                SelectableText(summary, style: theme.textTheme.titleSmall?.copyWith(height: 1.55)),
              ],
              if (description.isNotEmpty && description != summary) ...[
                const SizedBox(height: 10),
                SelectableText(
                  description,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.textTertiary, height: 1.7),
                ),
              ],
              const SizedBox(height: 20),
              ListPageCard(
                margin: EdgeInsets.zero,
                children: [
                  ListPageRow(title: l10n.commonVersion, trailing: Text(plugin.latestVersion)),
                  if (installed != null)
                    ListPageRow(title: l10n.hubPluginInstalledVersion, trailing: Text(installed.version ?? '—')),
                  ListPageRow(title: l10n.pluginsPlatforms, trailing: Text(platforms.isEmpty ? '—' : platforms)),
                  ListPageRow(
                    title: l10n.hubPluginSource,
                    trailing: Text(plugin.official ? l10n.marketTierOfficial : l10n.marketTierAdapted),
                  ),
                  ListPageRow(
                    title: l10n.hubPluginPackageName,
                    trailing: Text(
                      plugin.packageName,
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                    ),
                  ),
                ],
              ),
              if ((plugin.changelog ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(l10n.pluginsChangelog, style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SelectableText(plugin.changelog!.trim(), style: theme.textTheme.bodyMedium?.copyWith(height: 1.7)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

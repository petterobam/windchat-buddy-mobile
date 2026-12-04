// The rows that say where replies come from — 渠道, 模型, 思考 — shared by
// 酒馆设置 and the stage panel's 本局. Signed-in mobile defaults to WindChat's
// managed Huace catalog; DeepSeek stays available as an explicit fallback.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../tavern/tavern_settings.dart';
import '../../windchat/mobile_product_state.dart';
import '../../windchat/windchat_auth.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import '../workspace/text_prompt.dart';
import 'tavern_channels_page.dart';

/// [keyPrefix] tells the two places apart (`tavern` / `tavern-session`);
/// [tinted] false draws the icons as on secondary pages; [open] pushes a
/// page (the stage panel closes its drawer first).
List<Widget> tavernModelRows(
  BuildContext context,
  WidgetRef ref, {
  required String keyPrefix,
  bool tinted = true,
  bool thinkingSubtitle = true,
  void Function(Route<void> route)? open,
}) {
  final l10n = context.l10n;
  final settings = ref.watch(tavernSettingsProvider);
  final controller = ref.read(tavernSettingsProvider.notifier);
  final channel = settings.activeChannel;
  final push = open ?? (route) => unawaited(Navigator.of(context).push(route));
  final signedIn = ref.watch(windChatAuthProvider.select((auth) => auth.value?.signedIn ?? false));
  final access = ref.watch(mobileModelAccessProvider).value;
  final managed = settings.useWindChatManaged;
  final typed = !tavernModels.contains(settings.model) &&
      !(access?.models.any((model) => model.id == settings.model) ?? false);
  Future<void> typeModel() async {
    final name = await showTextPrompt(
      context,
      title: l10n.tavernModelName,
      initial: typed ? settings.model : '',
      hint: 'deepseek-…',
      mono: true,
      validate: (text) => text.isEmpty ? l10n.tavernChannelModelMissing : null,
    );
    if (name != null) await controller.setModel(name);
  }

  final channelRow = SettingsTile(
    key: ValueKey('$keyPrefix-channel'),
    icon: AppIcons.providers,
    tinted: tinted,
    title: l10n.tavernChannel,
    value: Text(
      managed
          ? l10n.tavernWindChatManaged
          : channel?.name ?? l10n.tavernChannelDeepSeek,
    ),
    onTap: () => push(TavernChannelsPage.route()),
  );
  if (managed) {
    final models = access?.models ?? const <MobileModelInfo>[];
    final selected = models.any((model) => model.id == settings.model)
        ? settings.model
        : access?.selectedModel;
    return [
      channelRow,
      if (!signedIn || access == null || !access.ready)
        SettingsTile(
          key: ValueKey('$keyPrefix-model'),
          icon: AppIcons.model,
          tinted: tinted,
          title: l10n.tavernSettingsModel,
          subtitle: !signedIn
              ? l10n.tavernWindChatUnavailable
              : access?.syncing == true
              ? l10n.tavernWindChatSyncing
              : l10n.tavernWindChatUnavailable,
          trailing: const Icon(AppIcons.refresh, size: 18),
          onTap: () => unawaited(
            ref.read(mobileModelAccessProvider.notifier).refreshIfNeeded(force: true),
          ),
        )
      else
        SettingsSegmentTile<String?>(
          key: ValueKey('$keyPrefix-model'),
          icon: AppIcons.model,
          tinted: tinted,
          title: l10n.tavernSettingsModel,
          segments: [
            for (final model in models)
              PillSegment<String?>(model.id, model.name.isEmpty ? model.id : model.name),
          ],
          selected: selected,
          onChanged: (model) {
            if (model == null) return;
            unawaited(controller.setModel(model));
            unawaited(ref.read(mobileModelAccessProvider.notifier).select(model));
          },
        ),
      SettingsSwitchTile(
        key: ValueKey('$keyPrefix-thinking'),
        icon: AppIcons.generating,
        tinted: tinted,
        title: l10n.tavernThinking,
        subtitle: thinkingSubtitle ? l10n.tavernThinkingSubtitle : null,
        value: settings.thinking,
        onChanged: (on) => unawaited(controller.setThinking(on)),
      ),
    ];
  }
  return [
    channelRow,
    if (channel == null)
      SettingsSegmentTile<String?>(
        key: ValueKey('$keyPrefix-model'),
        icon: AppIcons.model,
        tinted: tinted,
        title: l10n.tavernSettingsModel,
        segments: [
          PillSegment(tavernModels[0], l10n.tavernModelFlash),
          PillSegment(tavernModels[1], l10n.tavernModelPro),
          PillSegment(null, typed ? settings.model : l10n.tavernNumberCustom),
        ],
        selected: typed ? null : settings.model,
        onChanged: (model) => unawaited(model == null ? typeModel() : controller.setModel(model)),
        onReselect: (model) {
          if (model == null) unawaited(typeModel());
        },
      )
    else
      SettingsTile(
        key: ValueKey('$keyPrefix-model'),
        icon: AppIcons.model,
        tinted: tinted,
        title: l10n.tavernSettingsModel,
        value: Text(channel.model),
        onTap: () => push(TavernChannelEditPage.route(channel)),
      ),
    if (!settings.useWindChatManaged && settings.deepseekApi)
      SettingsSwitchTile(
        key: ValueKey('$keyPrefix-thinking'),
        icon: AppIcons.generating,
        tinted: tinted,
        title: l10n.tavernThinking,
        subtitle: thinkingSubtitle ? l10n.tavernThinkingSubtitle : null,
        value: settings.thinking,
        onChanged: (on) => unawaited(controller.setThinking(on)),
      ),
  ];
}

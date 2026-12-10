import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/app_info.dart';
import '../../windchat/mobile_product_state.dart';
import '../../state/web_workspace_state.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../web_workspaces/workspace_page.dart';
import 'settings_widgets.dart';

abstract final class WindChatMobileLinks {
  static const community = '${MobileProductConfig.origin}/community';
  static const feedback = '${MobileProductConfig.origin}/community?tab=feedback';
  static const plugins = '${MobileProductConfig.origin}/plugins';
  static const releases = '${MobileProductConfig.origin}/releases';
  static const product = '${MobileProductConfig.origin}/product';
}

/// Product help for 有风 Buddy Mobile. It intentionally describes this app's
/// own settings and account behavior, rather than forwarding DSH Go's generic
/// guide page or upstream forum.
class MobileHelpPage extends ConsumerWidget {
  const MobileHelpPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final english = AppLocale.isEnglish;
    final colors = DshColors.of(context);
    void open(WebWorkspaceSurface surface) => Navigator.of(context).push(WebWorkspacePage.route(surface));
    return AppPage.list(
      title: l10n.mobileHelpTitle,
      children: [
        SettingsSection(
          title: l10n.mobileHelpStart,
          children: [
            SettingsTile(
              icon: AppIcons.account,
              tint: 0,
              title: l10n.mobileHelpAccount,
              subtitle: l10n.mobileHelpAccountHint,
            ),
            SettingsTile(
              icon: AppIcons.webSearch,
              tint: 4,
              title: l10n.engineSearchTitle,
              subtitle: l10n.mobileHelpSearchHint,
            ),
            SettingsTile(
              icon: AppIcons.generateMedia,
              tint: 2,
              title: l10n.mediaSettingsTitle,
              subtitle: l10n.mobileHelpMediaHint,
            ),
            SettingsTile(icon: AppIcons.plugin, tint: 5, title: l10n.hubPlugins, subtitle: l10n.mobileHelpPluginHint),
            SettingsTile(
              icon: AppIcons.remoteHosts,
              tint: 6,
              title: l10n.mobileHelpHosts,
              subtitle: l10n.mobileHelpHostsHint,
            ),
          ],
        ),
        SettingsSection(
          title: l10n.mobileHelpCommunity,
          children: [
            SettingsTile(
              icon: AppIcons.community,
              tint: 7,
              title: l10n.mobileHelpCommunityTitle,
              subtitle: l10n.mobileHelpCommunityHint,
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => open(WebWorkspaceSurface.community),
            ),
            SettingsTile(
              icon: AppIcons.bug,
              tint: 7,
              title: l10n.mobileHelpFeedbackTitle,
              subtitle: l10n.mobileHelpFeedbackHint,
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => open(WebWorkspaceSurface.feedback),
            ),
            SettingsTile(
              icon: AppIcons.plugin,
              tint: 7,
              title: l10n.mobileHelpPluginsTitle,
              subtitle: l10n.mobileHelpPluginsHint,
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => open(WebWorkspaceSurface.pluginPlaza),
            ),
            SettingsTile(
              icon: AppIcons.history,
              tint: 7,
              title: l10n.mobileHelpUpdatesTitle,
              subtitle: l10n.mobileHelpUpdatesHint,
              trailing: Icon(AppIcons.openExternal, size: 18, color: colors.textTertiary),
              onTap: () => open(WebWorkspaceSurface.releases),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Text(
            english
                ? 'Settings in this page apply to the current host. Remote-host settings stay on that computer; phone-only account and secure-storage settings stay on this device.'
                : '本页说明对应当前主机。远程主机的插件与引擎设置保存在那台电脑上；账号和本机安全存储设置只保存在这台手机。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.7),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
          child: Text(
            AppInfo.disclaimer,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.textTertiary),
          ),
        ),
      ],
    );
  }
}

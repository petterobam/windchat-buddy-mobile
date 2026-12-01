import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/account_api.dart' show AccountProfile;
import '../../windchat/windchat_auth.dart';
import '../account/account_widgets.dart' show AccountAvatar;
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'windchat_login_page.dart';

/// The account that owns this Mobile installation, paired computers, and the
/// encrypted DSH Remote credentials.
class WindChatAccountCard extends ConsumerWidget {
  const WindChatAccountCard({super.key});

  Future<void> _login(BuildContext context, {bool switchAccount = false}) async {
    await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => WindChatLoginPage(switchAccount: switchAccount)));
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.windChatLogoutTitle),
        content: Text(l10n.windChatLogoutBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.windChatCommonCancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.windChatLogoutConfirm)),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(windChatAuthProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(windChatAuthProvider);
    final state = async.value;
    final user = state?.user;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);

    if (user == null) {
      if (async.isLoading && !async.hasValue) {
        return SettingsSection(
          title: l10n.windChatAccountTitle,
          children: [
            SettingsTile(
              icon: AppIcons.profile,
              tinted: false,
              title: l10n.windChatAccountReading,
              trailing: const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ],
        );
      }
      return SettingsSection(
        title: l10n.windChatAccountTitle,
        footer: Text(state?.error ?? l10n.windChatAccountLoginFooter),
        children: [
          SettingsTile(
            icon: AppIcons.profile,
            tinted: false,
            title: l10n.windChatAccountLogin,
            subtitle: l10n.windChatAccountLoginHint,
            onTap: () => unawaited(_login(context)),
          ),
        ],
      );
    }

    final contact = user.email ?? user.username;
    return SettingsSection(
      title: l10n.windChatAccountTitle,
      footer: Text(l10n.windChatAccountEncryptedFooter),
      children: [
        SettingsTile(
          icon: AppIcons.profile,
          tinted: false,
          title: user.displayName,
          subtitle: state?.offline == true ? l10n.windChatAccountOffline : (contact ?? l10n.windChatAccountLoggedIn),
          value: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: AccountAvatar(
                  profile: AccountProfile(
                    id: user.id,
                    name: user.displayName,
                    contact: contact,
                    avatarUrl: user.avatarUrl,
                  ),
                  size: 30,
                ),
              ),
              TextButton(onPressed: () => unawaited(_confirmLogout(context, ref)), child: const Text('退出')),
            ],
          ),
        ),
        SettingsTile(
          icon: AppIcons.account,
          tinted: false,
          title: l10n.windChatAccountSwitch,
          subtitle: l10n.windChatAccountSwitchHint,
          onTap: () => unawaited(_login(context, switchAccount: true)),
        ),
        if (state?.error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(error, style: theme.textTheme.bodySmall?.copyWith(color: colors.warning)),
          ),
      ],
    );
  }
}

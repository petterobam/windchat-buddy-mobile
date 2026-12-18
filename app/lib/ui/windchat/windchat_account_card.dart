import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/account_api.dart' show AccountProfile;
import '../../windchat/mobile_product_state.dart';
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
    final expired = state?.sessionExpired == true;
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
      footer: Text(expired ? l10n.stateSignInExpired : l10n.windChatAccountEncryptedFooter),
      children: [
        SettingsTile(
          icon: AppIcons.profile,
          tinted: false,
          title: user.displayName,
          subtitle: expired
              ? l10n.stateSignInExpired
              : state?.offline == true
              ? l10n.windChatAccountOffline
              : (contact ?? l10n.windChatAccountLoggedIn),
          value: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (expired)
                TextButton(onPressed: () => unawaited(_login(context)), child: Text(l10n.chatSignInAgain))
              else ...[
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
            ],
          ),
        ),
        if (!expired) const _MobileModelTile(),
        if (!expired) const _ManagedModelRepairTile(),
        SettingsTile(
          icon: AppIcons.account,
          tinted: false,
          title: l10n.windChatAccountSwitch,
          subtitle: l10n.windChatAccountSwitchHint,
          onTap: () => unawaited(_login(context, switchAccount: true)),
        ),
        if (!expired && state?.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(state!.error!, style: theme.textTheme.bodySmall?.copyWith(color: colors.warning)),
          ),
      ],
    );
  }
}

class _ManagedModelRepairTile extends ConsumerWidget {
  const _ManagedModelRepairTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(mobileModelAccessProvider).value ?? const MobileModelAccessState();
    final busy = state.syncing;
    return SettingsTile(
      icon: AppIcons.refresh,
      tinted: false,
      title: l10n.windChatModelsRepair,
      subtitle: busy ? l10n.windChatModelsSyncing : l10n.windChatModelsRepairHint,
      trailing: busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
      onTap: busy
          ? null
          : () async {
              await ref.read(mobileModelAccessProvider.notifier).repairLocal();
              if (!context.mounted) return;
              if (ref.read(mobileModelAccessProvider).value?.ready != true) {
                ScaffoldMessenger.maybeOf(context)
                    ?.showSnackBar(SnackBar(content: Text(context.l10n.windChatModelsFailed)));
              }
            },
    );
  }
}

class _MobileModelTile extends ConsumerWidget {
  const _MobileModelTile();

  Future<void> _choose(BuildContext context, WidgetRef ref, MobileModelAccessState state) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.l10n.windChatModelsTitle), subtitle: Text(context.l10n.windChatModelsHint)),
            for (final model in state.models)
              RadioListTile<String>(
                value: model.id,
                groupValue: state.selectedModel,
                title: Text(model.name),
                subtitle: model.name == model.id ? null : Text(model.id),
                onChanged: (value) => Navigator.of(context).pop(value),
              ),
          ],
        ),
      ),
    );
    if (selected != null) await ref.read(mobileModelAccessProvider.notifier).select(selected);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(mobileModelAccessProvider);
    final state = async.value ?? const MobileModelAccessState();
    final selected = state.models.where((model) => model.id == state.selectedModel).firstOrNull;
    final String subtitle;
    switch (state.phase) {
      case MobileModelPhase.ready:
        subtitle = selected?.name ?? l10n.windChatModelsReady;
      case MobileModelPhase.syncing:
      case MobileModelPhase.idle when async.isLoading:
        subtitle = l10n.windChatModelsSyncing;
      case MobileModelPhase.failed:
        subtitle = state.error ?? l10n.windChatModelsFailed;
      case MobileModelPhase.idle:
        subtitle = l10n.windChatModelsWaiting;
    }
    return SettingsTile(
      icon: AppIcons.model,
      tinted: false,
      title: l10n.windChatModelsTitle,
      subtitle: subtitle,
      trailing: state.phase == MobileModelPhase.syncing
          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      onTap: state.ready
          ? () => unawaited(_choose(context, ref, state))
          : state.phase == MobileModelPhase.failed
          ? () => unawaited(ref.read(mobileModelAccessProvider.notifier).repairLocal())
          : null,
    );
  }
}

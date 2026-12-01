import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出有风账号？'),
        content: const Text('已配对电脑的加密凭证会保留在本机；再次登录同一账号后恢复连接。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('退出')),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(windChatAuthProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(windChatAuthProvider);
    final state = async.value;
    final user = state?.user;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);

    if (user == null) {
      if (async.isLoading && !async.hasValue) {
        return const SettingsSection(
          title: '有风 Buddy 账号',
          children: [
            SettingsTile(
              icon: AppIcons.profile,
              tinted: false,
              title: '正在读取登录状态',
              trailing: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ],
        );
      }
      return SettingsSection(
        title: '有风 Buddy 账号',
        footer: Text(state?.error ?? '登录后即可扫描电脑端“有风 Buddy 移动端”二维码并安全保存配对信息。'),
        children: [
          SettingsTile(
            icon: AppIcons.profile,
            tinted: false,
            title: '登录有风账号',
            subtitle: '使用与有风 Buddy 相同的账号体系',
            onTap: () => unawaited(_login(context)),
          ),
        ],
      );
    }

    final contact = user.email ?? user.username;
    return SettingsSection(
      title: '有风 Buddy 账号',
      footer: const Text('配对密钥与设备凭证仅保存在当前账号的本机加密存储中。'),
      children: [
        SettingsTile(
          icon: AppIcons.profile,
          tinted: false,
          title: user.displayName,
          subtitle: state?.offline == true ? '已登录 · 当前离线，可使用已保存的设备' : (contact ?? '已登录'),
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
          title: '切换有风账号',
          subtitle: '用于切换拥有不同电脑配对关系的账号',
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

// The authenticated WindChat plugin catalogue. It is the product's canonical
// official list, while dshfind remains the community-discovery index.

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plugins/native/native_state.dart' show nativeContributionsProvider;
import '../windchat/mobile_product_state.dart';
import '../windchat/windchat_auth.dart';
import 'hosts_state.dart' show activeHostProvider, activeRelayHostProvider;
import 'plugins_state.dart';

/// Platforms whose catalog belongs to the selected execution target.
///
/// A local DSH is the phone and uses its mobile scene. A Remote Host is a
/// desktop machine: use its reported OS when available, otherwise query the
/// three desktop scenes and merge their entries by package identity.
final chatPluginCatalogPlatformsProvider = Provider<List<String>>((ref) {
  final active = ref.watch(activeHostProvider);
  if (active.isLocal) {
    return [Platform.isIOS ? 'ios' : 'android'];
  }
  final relay = ref.watch(activeRelayHostProvider);
  final desktop = switch (relay?.platform?.toLowerCase()) {
    'darwin' || 'macos' || 'mac' => 'darwin',
    'win32' || 'windows' => 'win32',
    'linux' => 'linux',
    _ => null,
  };
  return desktop == null ? const ['darwin', 'win32', 'linux'] : [desktop];
});

final chatPluginCatalogProvider = FutureProvider<List<MobileBuddyPlugin>>((ref) async {
  final auth = ref.watch(windChatAuthProvider).value;
  if (auth?.signedIn != true) return const [];
  final token = await ref.read(windChatAuthProvider.notifier).validAccessToken();
  if (token == null || token.isEmpty) return const [];
  final platforms = ref.watch(chatPluginCatalogPlatformsProvider);
  return ref.read(mobileProductApiProvider).loadBuddyPlugins(token, platforms: platforms);
}, retry: (_, _) => null);

final chatPluginByPackageProvider = Provider<Map<String, MobileBuddyPlugin>>((ref) {
  final plugins = ref.watch(chatPluginCatalogProvider).value ?? const <MobileBuddyPlugin>[];
  return {for (final plugin in plugins) plugin.packageName: plugin};
});

/// A human title for an installed bundle. The order matters: a plugin's own
/// native title wins, then bundle metadata, then the Chat catalogue, then the
/// legacy official index, and only then a readable form of the package id.
final pluginDisplayTitleProvider = Provider.family<String, String>((ref, package) {
  final native = ref.watch(nativeContributionsProvider.select((value) => value.plugin(package)?.title?.trim()));
  if (native != null && native.isNotEmpty) return native;

  final bundle = ref.watch(
    installedPluginsProvider.select((state) => state.value?.where((item) => item.name == package).firstOrNull),
  );
  final bundleTitle = bundle?.meta?.title?.resolve('zh');
  if (bundleTitle != null && bundleTitle.isNotEmpty && bundleTitle != package) return bundleTitle;

  final chat = ref.watch(chatPluginByPackageProvider)[package];
  if (chat != null && chat.name.isNotEmpty) return chat.name;

  final market = ref.watch(officialMarketProvider.select((state) => state.value?.byName[package]));
  final marketTitle = market?.title();
  if (marketTitle != null && marketTitle.isNotEmpty && marketTitle != package) return marketTitle;

  return humanizePluginId(package);
});

String humanizePluginId(String value) {
  var text = value.trim();
  if (text.contains('/')) text = text.split('/').last;
  for (final prefix in const ['dsh-plugin-', 'dsh-client-ui-', 'dsh-client-', 'dsh-tool-', 'dsh-']) {
    if (text.startsWith(prefix) && text.length > prefix.length) {
      text = text.substring(prefix.length);
      break;
    }
  }
  text = text.replaceAll(RegExp(r'[-_]+'), ' ').trim();
  if (text.isEmpty) return value;
  return text
      .split(RegExp(r'\s+'))
      .map((word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

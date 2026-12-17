import '../l10n/l10n.dart';

/// Build-time app metadata.
///
/// There is no package_info plugin in the dependency set, so the version is a
/// constant kept in sync with `pubspec.yaml` (checked by tooling tests). Release builds can
/// override it with `--dart-define=DSH_APP_VERSION=1.2.0+7`.
abstract final class AppInfo {
  static const version = String.fromEnvironment(
    'DSH_APP_VERSION',
    defaultValue: '0.1.19+2030504966',
  );

  /// Product-instance metadata shared with Buddy Remote.
  static const remoteVariant = String.fromEnvironment(
    'DSH_APP_VARIANT',
    defaultValue: 'stable',
  );
  static const _remoteAppIdOverride = String.fromEnvironment('DSH_APP_ID');
  static const _remoteProductIdOverride = String.fromEnvironment(
    'DSH_PRODUCT_ID',
  );

  static String get remoteAppId {
    if (_remoteAppIdOverride.isNotEmpty) return _remoteAppIdOverride;
    return switch (remoteVariant) {
      'beta' => 'com.huace.windchatbuddy.mobile.beta',
      'dev' => 'com.huace.windchatbuddy.mobile.test',
      _ => 'com.huace.windchatbuddy.mobile',
    };
  }

  static String get remoteProductId {
    if (_remoteProductIdOverride.isNotEmpty) return _remoteProductIdOverride;
    return switch (remoteVariant) {
      'beta' => 'windchat-buddy-beta',
      'dev' => 'windchat-buddy-dev',
      _ => 'windchat-buddy',
    };
  }

  static String get remoteChannel => switch (remoteVariant) {
    'beta' => 'beta',
    'dev' => 'dev',
    _ => 'stable',
  };

  static String get buildNumber =>
      version.contains('+') ? version.split('+').last : '1';

  /// The DSH Go compatibility line this Mobile fork implements. Product
  /// releases use their own [version] (0.x), while official marketplace and
  /// workshop entries still declare `minApp` against the upstream 1.x line.
  static const compatibilityVersion = '1.0.11';

  /// "1.0.0 (1)" for display.
  static String get displayVersion {
    final parts = version.split('+');
    return parts.length == 2 ? '${parts[0]} (${parts[1]})' : version;
  }

  /// The app's name as the phone shows it: launcher, Recents, notifications, system
  /// settings, the licence page. Matches `android:label` in AndroidManifest.xml.
  static const name = '有风 Buddy Mobile';

  /// The in-app wordmark: the drawer's lockup, the welcome page and the brand mark's
  /// spoken label.
  static const wordmark = '有风';

  /// Required wording: the app is built on DSH but is not an official DeepSeek product.
  /// Shown on the About and licence pages.
  static String get disclaimer => appL10n.stateAppDisclaimer;

  /// The line under the brand mark (welcome page, 关于 dsh-go).
  static String get slogan => appL10n.appSlogan;

  /// The original DSH Go author and their personal profiles, not project pages.
  static const author = 'ccch1mneyyy';
  static const authorBilibiliName = 'ccchimneyyy';
  static const authorBilibiliUrl = 'https://b23.tv/9WBns6Y';
  static const authorXHandle = '@cccch1mneyyyy';
  static const authorXUrl = 'https://x.com/cccch1mneyyyy';
  static const authorGithubUrl = 'https://github.com/ccch1mneyyy';

  static const deepseekPlatform = 'https://platform.deepseek.com/api_keys';
  static const remoteConsole = 'https://chat.huacemedia.com/remote/app';

  /// DSH Remote's upstream, credited under the DSH Remote card as its GitHub
  /// handle and name.
  static const remoteProject = 'petterobam/windchat-buddy-mobile';
  static const remoteProjectUrl = 'https://github.com/$remoteProject';
}

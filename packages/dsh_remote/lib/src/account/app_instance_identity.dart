/// Product-instance identity used to isolate DSH Remote credentials and keys.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' as hashes;

/// Distribution channel of the installed application.
enum RemoteAppVariant { stable, beta, dev }

/// Builds a product-instance identity for one installed application.
///
/// [installationId] belongs to the installation, while the Remote device id and
/// Noise key are generated independently per Server. Stable, Beta and Dev
/// builds must pass different [appId] values so their secure-storage
/// namespaces cannot collide.
class RemoteAppInstance {
  const RemoteAppInstance({
    required this.productId,
    required this.appId,
    required this.appVariant,
    required this.installationId,
    this.channel,
    this.displayName,
    this.deviceModel,
    this.osVersion,
    this.buildNumber,
  });

  final String productId;
  final String appId;
  final RemoteAppVariant appVariant;
  final String installationId;

  /// Update/release channel. Defaults to the application variant name.
  final String? channel;

  /// Initial device name when this instance has no saved Remote identity.
  final String? displayName;
  final String? deviceModel;
  final String? osVersion;
  final String? buildNumber;

  String get effectiveChannel => channel ?? appVariant.name;

  /// Canonical product-instance scope seed. It intentionally excludes the
  /// Server: each Server receives a separate Remote device identity.
  String get scopeSeed => [productId, appId, appVariant.name, effectiveChannel, installationId].join('\u0000');

  /// Stable, non-secret namespace component used in secure-storage keys.
  String get scope => hashes.sha256.convert(utf8.encode(scopeSeed)).toString().substring(0, 24);

  void validate() {
    void text(String value, String field, int max) {
      if (value.trim().isEmpty || utf8.encode(value).length > max) {
        throw ArgumentError.value(value, field, 'must be 1..$max bytes of visible text');
      }
    }

    text(productId, 'productId', 128);
    text(appId, 'appId', 256);
    text(installationId, 'installationId', 128);
    text(effectiveChannel, 'channel', 64);
    if (installationId.length < 8 || !RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(installationId)) {
      throw ArgumentError.value(installationId, 'installationId', 'must contain 8..128 safe identifier characters');
    }
    for (final (value, field, max) in [
      (displayName, 'displayName', 128),
      (deviceModel, 'deviceModel', 160),
      (osVersion, 'osVersion', 160),
      (buildNumber, 'buildNumber', 64),
    ]) {
      if (value != null) text(value, field, max);
    }
  }
}

/// Resolves the current installation lazily. The callback runs once per
/// [RemoteAccount] instance, before the first secure-storage read.
typedef RemoteAppInstanceProvider = Future<RemoteAppInstance> Function();

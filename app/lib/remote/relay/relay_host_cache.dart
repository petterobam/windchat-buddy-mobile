import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'relay_backend.dart';

/// Last successful Host directory for one account/server pair. It is a cold
/// start display fallback only; cached entries are always marked offline until
/// a live directory response proves presence again.
class RelayHostCache {
  static const _prefix = 'remote_host_cache.v1.';
  static const _maxEntries = 64;

  static String _key(String server, String accountId) =>
      '$_prefix${sha256.convert(utf8.encode('$server\u0000$accountId'))}';

  static Future<List<RelayHost>?> read(String server, String accountId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(server, accountId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final hosts = <RelayHost>[];
      for (final value in decoded) {
        if (value is! Map) continue;
        final host = _fromJson(value.cast<String, Object?>());
        if (host != null && hosts.length < _maxEntries) hosts.add(host);
      }
      return hosts;
    } on Object {
      return null;
    }
  }

  static Future<void> write(String server, String accountId, List<RelayHost> hosts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(server, accountId),
        jsonEncode([for (final host in hosts.take(_maxEntries)) _toJson(host)]),
      );
    } on Object {
      // Cache persistence must never turn a successful account refresh into a
      // user-visible failure.
    }
  }

  static Future<void> clear(String server, String accountId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(server, accountId));
    } on Object {
      // Ignore storage failures during logout; credentials are handled first.
    }
  }

  static Map<String, Object?> _toJson(RelayHost host) => {
    'id': host.id,
    'name': host.name,
    'platform': host.platform,
    'harnessVersion': host.harnessVersion,
    'fingerprint': host.fingerprint,
    'membershipId': host.membershipId,
    'sharedWithMe': host.sharedWithMe,
    'shareId': host.shareId,
    'accessVersion': host.accessVersion,
    'access': host.access,
    'trust': host.trust.name,
  };

  static RelayHost? _fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) return null;
    final trust = switch (json['trust']) {
      'pinned' => RelayTrust.pinned,
      'unpinned' => RelayTrust.unpinned,
      'keyChanged' => RelayTrust.keyChanged,
      'unknown' => RelayTrust.unknown,
      _ => RelayTrust.unknown,
    };
    return RelayHost(
      id: id,
      name: name,
      // Presence is live-only. A cached host stays visibly offline and can be
      // retried by the normal host-selection path.
      online: false,
      platform: json['platform'] as String?,
      harnessVersion: json['harnessVersion'] as String?,
      fingerprint: json['fingerprint'] as String?,
      membershipId: json['membershipId'] as String?,
      sharedWithMe: json['sharedWithMe'] == true,
      shareId: json['shareId'] as String?,
      accessVersion: json['accessVersion'] as int?,
      access: switch (json['access']) {
        final Map<Object?, Object?> values => {
          for (final entry in values.entries)
            if (entry.key is String && entry.value is bool) entry.key! as String: entry.value! as bool,
        },
        _ => const {},
      },
      trust: trust,
    );
  }
}

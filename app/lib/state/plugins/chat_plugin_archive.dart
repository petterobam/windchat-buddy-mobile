import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../share_code/guest_fs.dart';
import '../../windchat/mobile_product_state.dart';
import 'local_plugin_archive.dart';

enum ChatPluginArchiveProblem implements Exception { invalidUrl, network, tooLarge, checksum }

/// Downloads one ZIP published by the Chat plugin plaza and stages it as the
/// npm-compatible tgz the local DSH engine installs. The temporary ZIP is
/// removed before returning; the staged tgz lives under the engine profile.
abstract final class ChatPluginArchive {
  static const _limit = 32 * 1024 * 1024;

  static Future<LocalPluginArchive> stage(MobileBuddyPlugin plugin, {required GuestFs guest, HttpClient? http}) async {
    final uri = Uri.tryParse(plugin.archiveUrl ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw ChatPluginArchiveProblem.invalidUrl;
    }
    final client = http ?? HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    final temp = await Directory.systemTemp.createTemp('chat-plugin-');
    final file = File('${temp.path}/plugin.zip');
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 30));
      request.headers.set(HttpHeaders.acceptHeader, 'application/zip, application/octet-stream');
      final response = await request.close().timeout(const Duration(seconds: 60));
      if (response.statusCode != HttpStatus.ok) throw ChatPluginArchiveProblem.network;
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        total += chunk.length;
        if (total > _limit) throw ChatPluginArchiveProblem.tooLarge;
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      final expected = plugin.checksumSha256?.trim().toLowerCase();
      if (expected != null && expected.isNotEmpty) {
        final actual = sha256.convert(bytes).toString();
        if (actual != expected) throw ChatPluginArchiveProblem.checksum;
      }
      await file.writeAsBytes(bytes, flush: true);
      return await LocalPluginArchive.stageZip(file, guest);
    } on SocketException {
      throw ChatPluginArchiveProblem.network;
    } on TimeoutException {
      throw ChatPluginArchiveProblem.network;
    } on HttpException {
      throw ChatPluginArchiveProblem.network;
    } finally {
      client.close(force: true);
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        // Best effort: the OS may clear its own temp directory.
      }
    }
  }
}

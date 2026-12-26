import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class PackTransferService {
  final Uri manifestUrl;

  PackTransferService(this.manifestUrl);

  Future<Directory> _packsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/packs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Map<String, dynamic>> fetchRemoteManifest() async {
    final res = await http.get(manifestUrl);
    if (res.statusCode != 200) {
      throw HttpException('Manifest HTTP ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<int> syncPacks({void Function(String status)? onProgress}) async {
    final dir = await _packsDir();
    final manifest = await fetchRemoteManifest();
    final packs = (manifest['packs'] as List<dynamic>? ?? []);
    int updated = 0;

    for (final item in packs) {
      final entry = item as Map<String, dynamic>;
      final fileName = entry['file'] as String;
      final expectedSha = (entry['sha256'] as String).toLowerCase();
      final targetFile = File('${dir.path}/$fileName');

      if (await targetFile.exists()) {
        final currentSha = sha256.convert(await targetFile.readAsBytes()).toString();
        if (currentSha == expectedSha) continue;
      }

      onProgress?.call('Telechargement de $fileName...');
      final packUri = manifestUrl.resolve(fileName);
      final res = await http.get(packUri);
      if (res.statusCode != 200) {
        throw HttpException('Echec $fileName (HTTP ${res.statusCode})');
      }

      final actualSha = sha256.convert(res.bodyBytes).toString();
      if (actualSha != expectedSha) {
        throw FormatException('SHA-256 invalide pour $fileName');
      }

      final tmpFile = File('${dir.path}/.$fileName.tmp');
      await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
      await tmpFile.rename(targetFile.path);
      updated++;
    }

    final localManifest = File('${dir.path}/manifest.json');
    await localManifest.writeAsString(jsonEncode(manifest), flush: true);
    return updated;
  }
}
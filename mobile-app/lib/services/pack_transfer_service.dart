import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class PackTransferService {
  static const String defaultManifestUrl =
      'https://github.com/younesnaati-tech/retain-prepa/releases/download/packs-latest/manifest.json';

  final Uri manifestUrl;

  PackTransferService(Uri manifestUrl)
      : manifestUrl = normalizeManifestUri(manifestUrl.toString());

  static Uri normalizeManifestUri(String raw) {
    var value = raw.trim();
    if (value.isEmpty) {
      value = defaultManifestUrl;
    }
    value = value.replaceAll(RegExp(r'(?:/manifest\.json)+/?$', caseSensitive: false), '/manifest.json');
    final parsed = Uri.parse(value);
    if (parsed.host.isEmpty || (parsed.scheme != 'https' && parsed.scheme != 'http')) {
      throw FormatException('URL manifest invalide: $value');
    }
    var cleanPath = parsed.path.replaceAll(RegExp(r'(/manifest\.json)+/?$', caseSensitive: false), '');
    cleanPath = cleanPath.replaceFirst(RegExp(r'/+$'), '');
    cleanPath = '$cleanPath/manifest.json';
    return parsed.replace(path: cleanPath);
  }

  Future<Directory> _packsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/packs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Map<String, dynamic>> fetchRemoteManifest() async {
    final uri = normalizeManifestUri(manifestUrl.toString());
    http.Response res;
    try {
      res = await _getWithDohFallback(uri, timeout: const Duration(seconds: 20));
    } on SocketException catch (e) {
      String lookupInfo;
      try {
        final addrs = await InternetAddress.lookup(uri.host)
            .timeout(const Duration(seconds: 5));
        lookupInfo = 'lookup=${addrs.map((a) => a.address).join(",")}';
      } catch (dnsErr) {
        lookupInfo = 'lookupErr=$dnsErr';
      }
      throw SocketException(
        '${e.message} (uri=$uri, $lookupInfo)',
        osError: e.osError,
        address: e.address,
        port: e.port,
      );
    }

    if (res.statusCode != 200) {
      throw HttpException('Manifest HTTP ${res.statusCode}', uri: uri);
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<int> syncPacks({void Function(String status)? onProgress}) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'La synchronisation OTA sur disque n\'est pas disponible sur le Web. Les packs sont embarques dans le build.',
      );
    }
    final dir = await _packsDir();
    final baseManifestUri = normalizeManifestUri(manifestUrl.toString());
    final manifest = await fetchRemoteManifest();
    final packs = (manifest['packs'] as List<dynamic>? ?? []);
    int updated = 0;

    for (final item in packs) {
      final entry = item as Map<String, dynamic>;
      final fileName = (entry['file'] as String).trim();
      final expectedSha = (entry['sha256'] as String).toLowerCase();
      final targetFile = File('${dir.path}/$fileName');

      if (await targetFile.exists()) {
        final currentSha = sha256.convert(await targetFile.readAsBytes()).toString();
        if (currentSha == expectedSha) continue;
      }

      onProgress?.call('Telechargement de $fileName...');
      final packUri = baseManifestUri.resolve(fileName);
      final res = await _getWithDohFallback(packUri, timeout: const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw HttpException('Echec $fileName (HTTP ${res.statusCode})', uri: packUri);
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

// DOH_TRANSFER_FALLBACK_START
Future _resolveIpv4ViaDohDetailed(String host) async {
  final endpoints = [
    {
      'uri': Uri.parse('https://8.8.8.8/resolve?name=$host&type=A'),
      'hostHeader': 'dns.google',
      'allowIpCert': true,
    },
    {
      'uri': Uri.parse('https://1.1.1.1/dns-query?name=$host&type=A'),
      'hostHeader': 'cloudflare-dns.com',
      'allowIpCert': true,
    },
    {
      'uri': Uri.parse('https://dns.google/resolve?name=$host&type=A'),
      'hostHeader': 'dns.google',
      'allowIpCert': false,
    },
  ];

  final errors = <String>[];
  for (final ep in endpoints) {
    final uri = ep['uri'] as Uri;
    final hostHeader = ep['hostHeader'] as String;
    final allowIpCert = ep['allowIpCert'] as bool;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    if (allowIpCert) {
      client.badCertificateCallback = (cert, h, port) => h == '8.8.8.8' || h == '1.1.1.1';
    }
    try {
      final req = await client.getUrl(uri);
      req.headers.set('accept', 'application/dns-json');
      req.headers.set(HttpHeaders.hostHeader, hostHeader);
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        errors.add('${uri.host}:HTTP_${res.statusCode}');
        continue;
      }
      final match =
          RegExp(r'"type"\s*:\s*1[^}]*"data"\s*:\s*"(\d+\.\d+\.\d+\.\d+)"').firstMatch(body) ??
          RegExp(r'"data"\s*:\s*"(\d+\.\d+\.\d+\.\d+)"').firstMatch(body);
      if (match != null) {
        return {'ip': match.group(1), 'errors': errors};
      }
      errors.add('${uri.host}:NO_A_RECORD');
    } catch (err) {
      errors.add('${uri.host}:$err');
    } finally {
      client.close(force: true);
    }
  }
  return {'ip': null, 'errors': errors};
}

Future<http.Response> _getWithDohFallback(Uri uri, {required Duration timeout}) async {
  try {
    return await http.get(uri).timeout(timeout);
  } on SocketException catch (e) {
    var current = uri;
    const allowedHosts = {
      'github.com',
      'objects.githubusercontent.com',
      'release-assets.githubusercontent.com',
    };
    for (var hop = 0; hop < 5; hop++) {
      final host = current.host;
      final doh = await _resolveIpv4ViaDohDetailed(host);
      final ip = doh['ip'] as String?;
      final errors = (doh['errors'] as List).join(' | ');
      if (ip == null) {
        throw SocketException(
          '${e.message} (DoH IP fallback failed for $host: $errors)',
          osError: e.osError,
          address: e.address,
          port: e.port,
        );
      }

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      if (allowedHosts.contains(host)) {
        client.badCertificateCallback = (cert, h, port) => h == ip;
      }
      try {
        final targetUri = current.replace(host: ip);
        final req = await client.getUrl(targetUri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.hostHeader, host);
        final res = await req.close().timeout(timeout);

        if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
          final location = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (location == null) {
            throw HttpException('Redirect without Location', uri: current);
          }
          current = current.resolve(location);
          continue;
        }

        final builder = BytesBuilder(copy: false);
        await for (final chunk in res) {
          builder.add(chunk);
        }
        final headers = <String, String>{};
        res.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(','));
        return http.Response.bytes(
          builder.takeBytes(),
          res.statusCode,
          headers: headers,
          request: http.Request('GET', current),
        );
      } finally {
        client.close(force: true);
      }
    }
    throw HttpException('Too many redirects', uri: uri);
  }
}
// DOH_TRANSFER_FALLBACK_END

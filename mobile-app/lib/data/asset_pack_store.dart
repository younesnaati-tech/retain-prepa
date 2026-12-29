import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'models.dart';
import 'imported_pack_store.dart';
import 'pack_store.dart';

class AssetPackStore implements PackStore {
  const AssetPackStore({
    required this.assetPaths,
    this.fallbackStore = const _EmptyPackStore(),
    this.remoteBaseUrl = 'https://github.com/younesnaati-tech/retain-prepa/releases/download/packs-latest',
    this.remoteManifestPath = 'manifest.json',
  });

  final List<String> assetPaths;
  final PackStore fallbackStore;
  final String? remoteBaseUrl;
  final String remoteManifestPath;

  Future<String?> _httpGetText(String path) async {
    final base = remoteBaseUrl?.trim();
    if (base == null || base.isEmpty) return null;
    final cleanBase = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(Uri.parse('$cleanBase/$cleanPath'));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      return await res.transform(const Utf8Decoder()).join();
    } catch (e) {
      debugPrint('STORE_HTTP_ERR ($cleanPath): $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<QCMPack>> _loadRemotePacks() async {
    final rawManifest = await _httpGetText(remoteManifestPath);
    if (rawManifest == null) return const [];
    final decoded = jsonDecode(rawManifest);
    if (decoded is! Map) return const [];
    final packs = decoded['packs'];
    if (packs is! List) return const [];

    final result = <QCMPack>[];
    for (final item in packs) {
      final fileName = item is String
          ? item.trim()
          : (item is Map ? (item['file'] ?? '').toString().trim() : '');
      if (fileName.isEmpty) continue;
      final rawPack = await _httpGetText(fileName);
      if (rawPack == null) continue;
      final packJson = jsonDecode(rawPack);
      if (packJson is Map<String, dynamic>) {
        result.add(QCMPack.fromJson(packJson));
      } else if (packJson is Map) {
        result.add(QCMPack.fromJson(Map<String, dynamic>.from(packJson)));
      }
    }
    return result;
  }

  @override
  Future<List<QCMPack>> loadPacks() async {
    final merged = <String, QCMPack>{};

    try {
      final remotePacks = await _loadRemotePacks();
      for (final pack in remotePacks) {
        merged[pack.id] = pack;
      }
    } catch (e) {
      debugPrint('STORE_REMOTE_ERR: $e');
    }

    for (final path in assetPaths) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final pack = QCMPack.fromJson(decoded);
          merged.putIfAbsent(pack.id, () => pack);
        }
      } catch (_) {
        // Ignore un asset absent ou mal forme en dev
      }
    }

    try {
      final importedMaps = await ImportedPackStore().loadAllPacks();
      for (final rawMap in importedMaps) {
        try {
          final pack = QCMPack.fromJson(Map<String, dynamic>.from(rawMap));
          merged[pack.id] = pack;
        } catch (e) {
          debugPrint('STORE_IMPORTED_PACK_ERR: $e');
        }
      }
    } catch (e) {
      debugPrint('STORE_IMPORTED_ERR: $e');
    }

    if (merged.isNotEmpty) return merged.values.toList();
    return fallbackStore.loadPacks();
  }
}

class _EmptyPackStore implements PackStore {
  const _EmptyPackStore();

  @override
  Future<List<QCMPack>> loadPacks() async => const [];
}

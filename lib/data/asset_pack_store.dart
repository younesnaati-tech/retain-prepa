import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'models.dart';
import 'pack_store.dart';

class AssetPackStore implements PackStore {
  const AssetPackStore({
    required this.assetPaths,
    this.fallbackStore = const _EmptyPackStore(),
  });

  final List<String> assetPaths;
  final PackStore fallbackStore;

  @override
  Future<List<QCMPack>> loadPacks() async {
    final loaded = <QCMPack>[];
    for (final path in assetPaths) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          loaded.add(QCMPack.fromJson(decoded));
        }
      } catch (_) {
        // Ignore un asset absent ou mal forme en dev
      }
    }
    if (loaded.isNotEmpty) return loaded;
    return fallbackStore.loadPacks();
  }
}

class _EmptyPackStore implements PackStore {
  const _EmptyPackStore();

  @override
  Future<List<QCMPack>> loadPacks() async => const [];
}

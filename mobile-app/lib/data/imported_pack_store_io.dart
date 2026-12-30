import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class ImportedPackStore {
  ImportedPackStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider = directoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryProvider;

  Future<Directory> _dir() async {
    final base = await _directoryProvider();
    final dir = Directory('${base.path}/packs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Map<String, dynamic> _validateAndNormalize(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Le JSON du pack doit etre un objet.');
    }
    final map = Map<String, dynamic>.from(decoded);
    final questions = map['questions'];
    if (questions is! List || questions.isEmpty) {
      throw const FormatException('Champ questions manquant ou vide.');
    }
    final packId = (map['pack_id'] ?? map['id'] ?? '').toString().trim();
    if (packId.isEmpty) {
      throw const FormatException('Champ pack_id ou id requis.');
    }
    map['pack_id'] = packId;
    return map;
  }

  Future<String> savePackJson(String rawJson) async {
    final map = _validateAndNormalize(rawJson);
    final packId = map['pack_id'] as String;

    final packsDir = await _dir();

    final targetFile = File('${packsDir.path}/imported_${_safeId(packId)}.json');
    final tempFile = File('${targetFile.path}.tmp');

    final staleFiles = await _findMatchingImportedFiles(
      packsDir,
      packId,
      excludeFile: targetFile,
    );
    for (final stale in staleFiles) {
      try {
        if (await stale.exists()) {
          await stale.delete();
        }
      } catch (_) {}
    }

    await tempFile.writeAsString(jsonEncode(map), flush: true);
    await tempFile.rename(targetFile.path);
    return packId;
  }

  Future<List<Map<String, dynamic>>> loadAllPacks() async {
    final dir = await _dir();
    if (!await dir.exists()) return const <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    await for (final ent in dir.list(followLinks: false)) {
      if (ent is File && ent.path.endsWith('.json')) {
        final name = ent.uri.pathSegments.last;
        if (!name.startsWith('imported_')) continue;
        try {
          final decoded = jsonDecode(await ent.readAsString(encoding: utf8));
          if (decoded is Map) {
            out.add(Map<String, dynamic>.from(decoded));
          }
        } catch (_) {}
      }
    }
    return out;
  }

  Future<bool> deletePack(String packId) async {
    final packsDir = await _dir();
    if (!await packsDir.exists()) return false;

    final targetFile = File('${packsDir.path}/imported_${_safeId(packId)}.json');
    final candidates = <String, File>{};

    if (await targetFile.exists()) {
      candidates[targetFile.absolute.path.toLowerCase()] = targetFile;
    }

    final extraMatches = await _findMatchingImportedFiles(packsDir, packId);
    for (final file in extraMatches) {
      candidates[file.absolute.path.toLowerCase()] = file;
    }

    if (candidates.isEmpty) return false;

    var deletedAny = false;
    for (final file in candidates.values) {
      try {
        if (await file.exists()) {
          await file.delete();
          deletedAny = true;
        }
      } catch (_) {}
    }
    return deletedAny;
  }

  String _safeId(String rawId) {
    return rawId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  }

  String _canonicalId(String rawId) {
    return rawId.trim().toLowerCase();
  }

  Future<List<File>> _findMatchingImportedFiles(
    Directory packsDir,
    String packId, {
    File? excludeFile,
  }) async {
    if (!await packsDir.exists()) return const <File>[];

    final targetCanonical = _canonicalId(packId);
    if (targetCanonical.isEmpty) return const <File>[];

    final targetSafeLower = _safeId(packId).toLowerCase();
    final excludePath = excludeFile == null
        ? null
        : File(excludeFile.path).absolute.path.toLowerCase();

    final matches = <File>[];
    await for (final entity in packsDir.list(followLinks: false)) {
      if (entity is! File) continue;

      final name = entity.uri.pathSegments.isNotEmpty
          ? entity.uri.pathSegments.last
          : entity.path.split(Platform.pathSeparator).last;

      if (!name.startsWith('imported_') || !name.endsWith('.json')) continue;
      if (name.endsWith('.tmp')) continue;

      final absLower = entity.absolute.path.toLowerCase();
      if (excludePath != null && absLower == excludePath) continue;

      var matched = false;
      try {
        final content = await entity.readAsString();
        final decoded = jsonDecode(content);
        if (decoded is Map) {
          final internalId =
              (decoded['pack_id'] ?? decoded['id'] ?? '').toString();
          if (_canonicalId(internalId) == targetCanonical) {
            matched = true;
          }
        }
      } catch (_) {}

      if (!matched) {
        final stem =
            name.substring('imported_'.length, name.length - '.json'.length);
        if (stem.toLowerCase() == targetSafeLower) {
          matched = true;
        }
      }

      if (matched) {
        matches.add(entity);
      }
    }
    return matches;
  }
}

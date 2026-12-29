import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class ImportedPackStore {
  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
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
    final safeId = packId.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
    final dir = await _dir();
    final file = File('${dir.path}/imported_$safeId.json');
    final tmp = File('${dir.path}/.imported_$safeId.tmp');
    await tmp.writeAsString(jsonEncode(map), encoding: utf8, flush: true);
    await tmp.rename(file.path);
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
    final dir = await _dir();
    final safeId = packId.trim().replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/imported_$safeId.json');
    if (await file.exists()) {
      await file.delete();
      return true;
    }
    return false;
  }
}
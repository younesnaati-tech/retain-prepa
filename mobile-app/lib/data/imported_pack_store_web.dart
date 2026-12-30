import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

class ImportedPackStore {
  static const String _storageKey = 'retain_mpsi_imported_packs_v1';

  JSObject? _storage() {
    try {
      final s = globalContext.getProperty('localStorage'.toJS);
      return s.isA<JSObject>() ? s as JSObject : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _readMap() async {
    final s = _storage();
    if (s == null) return <String, dynamic>{};
    final rawJs = s.callMethod('getItem'.toJS, _storageKey.toJS);
    final raw = rawJs.isA<JSString>() ? (rawJs as JSString).toDart : null;
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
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
    final store = await _readMap();

    final targetLower = packId.toLowerCase();
    final staleKeys = store.keys
        .where((k) => k.toString().toLowerCase() == targetLower && k != packId)
        .toList();
    for (final k in staleKeys) {
      store.remove(k);
    }
    store[packId] = map;

    final s = _storage();
    if (s == null) {
      throw StateError('localStorage indisponible sur ce navigateur.');
    }
    try {
      s.callMethod('setItem'.toJS, _storageKey.toJS, jsonEncode(store).toJS);
    } catch (e) {
      throw StateError('Echec ecriture localStorage: $e');
    }
    return packId;
  }

  Future<List<Map<String, dynamic>>> loadAllPacks() async {
    final store = await _readMap();
    return store.values
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<bool> deletePack(String packId) async {
    final store = await _readMap();
    final targetLower = packId.trim().toLowerCase();
    final keysToRemove = store.keys
        .where((k) => k.toString().toLowerCase() == targetLower)
        .toList();
    if (keysToRemove.isEmpty) return false;
    for (final k in keysToRemove) {
      store.remove(k);
    }
    final s = _storage();
    if (s != null) {
      try {
        s.callMethod('setItem'.toJS, _storageKey.toJS, jsonEncode(store).toJS);
      } catch (e) {
        throw StateError('Echec ecriture localStorage: $e');
      }
    }
    return true;
  }
}

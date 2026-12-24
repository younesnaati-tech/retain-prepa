import 'dart:convert';
import 'dart:js_interop';

@JS('window.localStorage.getItem')
external JSString? _lsGet(JSString key);

@JS('window.localStorage.setItem')
external void _lsSet(JSString key, JSString value);

class ProgressStore {
  ProgressStore(this.filePath, {this.storageKey = 'retain_mpsi_progress_v1'});

  final String filePath;
  final String storageKey;

  Future<Map<String, dynamic>> loadRaw() async {
    try {
      final raw = _lsGet(storageKey.toJS)?.toDart;
      if (raw == null || raw.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> saveRaw(Map<String, dynamic> data) async {
    try {
      _lsSet(storageKey.toJS, jsonEncode(data).toJS);
    } catch (_) {}
  }
}

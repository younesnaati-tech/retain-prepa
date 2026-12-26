import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

class ProgressStore {
  ProgressStore(this.filePath, {this.storageKey = 'retain_mpsi_progress_v1'});

  final String filePath;
  final String storageKey;

  JSObject? _localStorage() {
    try {
      final storage = globalContext.getProperty('localStorage'.toJS);
      if (storage.isA<JSObject>()) {
        return storage as JSObject;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> loadRaw() async {
    try {
      final storage = _localStorage();
      if (storage == null) return <String, dynamic>{};
      final rawJs = storage.callMethod('getItem'.toJS, storageKey.toJS);
      final raw = rawJs.isA<JSString>() ? (rawJs as JSString).toDart : null;
      if (raw == null || raw.isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> saveRaw(Map<String, dynamic> data) async {
    try {
      final storage = _localStorage();
      if (storage == null) return;
      storage.callMethod(
        'setItem'.toJS,
        storageKey.toJS,
        jsonEncode(data).toJS,
      );
    } catch (_) {}
  }
}

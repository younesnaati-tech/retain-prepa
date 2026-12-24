import 'dart:convert';
import 'dart:io';

class ProgressStore {
  ProgressStore(this.filePath, {this.storageKey = 'retain_mpsi_progress_v1'});

  final String filePath;
  final String storageKey;

  Future<Map<String, dynamic>> loadRaw() async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return <String, dynamic>{};
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> saveRaw(Map<String, dynamic> data) async {
    try {
      final file = File(filePath);
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }
}

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/data/models.dart';

void main() {
  test('All manifest packs parse cleanly with valid answer indices', () {
    final manifestFile = File('assets/packs/manifest.json');
    expect(manifestFile.existsSync(), isTrue, reason: 'Missing assets/packs/manifest.json');

    final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
    final entries = (manifest['packs'] as List<dynamic>? ?? const []);
    expect(entries, isNotEmpty, reason: 'manifest.json contains no packs');

    for (final entry in entries) {
      final map = entry as Map<String, dynamic>;
      final fileName = map['file'] as String;
      final path = 'assets/packs/$fileName';
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'Missing asset: $path');

      final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pack = QCMPack.fromJson(decoded);

      expect(pack.id, isNotEmpty);
      expect(pack.matiere, isNotEmpty);
      expect(pack.questions, isNotEmpty);

      for (var i = 0; i < pack.questions.length; i++) {
        final q = pack.questions[i];
        expect(q.questionHash, isNotEmpty);
        expect(q.choix, isNotEmpty);
        expect(
          q.bonneReponseIndex,
          inInclusiveRange(0, q.choix.length - 1),
          reason: 'Out-of-range answer index in ${pack.id} / q$i',
        );
      }
    }
  });
}

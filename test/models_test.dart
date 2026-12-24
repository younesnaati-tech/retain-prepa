import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/data/models.dart';

void main() {
  const packFiles = [
    'assets/packs/mpsi-0a6fee024a.json',
    'assets/packs/mpsi-31c3178cd6.json',
    'assets/packs/mpsi-3ba92e8a66.json',
    'assets/packs/mpsi-7f7c139830.json',
  ];

  test('All bundled packs parse cleanly with valid answer indices', () {
    for (final path in packFiles) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: 'Missing asset: ');

      final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pack = QCMPack.fromJson(decoded);

      expect(pack.id, isNotEmpty);
      expect(pack.matiere, isNotEmpty);
      expect(pack.questions, isNotEmpty);

      for (final q in pack.questions) {
        expect(q.questionHash, isNotEmpty);
        expect(q.choix, isNotEmpty);
        expect(
          q.bonneReponseIndex,
          inInclusiveRange(0, q.choix.length - 1),
          reason: 'Out-of-range answer index in  / ',
        );
      }
    }
  });
}
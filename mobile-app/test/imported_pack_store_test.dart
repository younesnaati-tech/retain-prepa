import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/data/imported_pack_store_io.dart';

String _samplePackJson({
  String id = 'recette_mpsi_01',
  String title = 'Pack Recette v1',
  int questionCount = 1,
}) {
  final questions = List.generate(
    questionCount,
    (i) => {
      'id': 'q_${i + 1}',
      'question': 'Question ${i + 1} ($title)',
      'choices': ['A', 'B', 'C', 'D'],
      'answerIndex': 0,
    },
  );
  return jsonEncode({
    'id': id,
    'pack_id': id,
    'title': title,
    'questions': questions,
  });
}

void main() {
  late Directory tempDir;
  late ImportedPackStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('imported_pack_store_test_');
    store = ImportedPackStore(directoryProvider: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('rejette un JSON malforme avec FormatException', () async {
    expect(
      () => store.savePackJson('{json_invalide'),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejette un objet sans questions non vides ou sans identifiant', () async {
    const emptyQuestions = '{"id":"p1","questions":[]}';
    const missingId = '{"questions":[{"id":"q1","question":"Q?"}]}';

    expect(
      () => store.savePackJson(emptyQuestions),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => store.savePackJson(missingId),
      throwsA(isA<FormatException>()),
    );
  });

  test('ecrase proprement lors d\'une collision d\'ID', () async {
    final id1 = await store.savePackJson(
      _samplePackJson(id: 'recette_mpsi_01', title: 'Version 1', questionCount: 1),
    );
    final id2 = await store.savePackJson(
      _samplePackJson(id: 'recette_mpsi_01', title: 'Version 2', questionCount: 2),
    );

    expect(id1, 'recette_mpsi_01');
    expect(id2, 'recette_mpsi_01');

    final packs = await store.loadAllPacks();
    final matching = packs
        .where((p) => p['pack_id'] == 'recette_mpsi_01' || p['id'] == 'recette_mpsi_01')
        .toList();

    expect(matching.length, 1);
    expect(matching.first['title'], 'Version 2');
    expect((matching.first['questions'] as List).length, 2);
  });

  test('supprime un pack importe et retourne false pour un pack asset/OTA absent', () async {
    final packId = await store.savePackJson(_samplePackJson(id: 'recette_mpsi_01'));
    expect(packId, 'recette_mpsi_01');

    final deleted = await store.deletePack('recette_mpsi_01');
    expect(deleted, isTrue);

    final afterDelete = await store.loadAllPacks();
    expect(afterDelete.any((p) => p['pack_id'] == 'recette_mpsi_01'), isFalse);

    final missingDeleted = await store.deletePack('mpsi-1c36ceafd9');
    expect(missingDeleted, isFalse);
  });

  test('normalise les caracteres speciaux et respecte la casse dans savePackJson/deletePack', () async {
    const rawId = '  MPSI / Chap.01: Logique & Ensembles!  ';
    final savedId = await store.savePackJson(_samplePackJson(id: rawId, title: 'Logique'));
    expect(savedId, 'MPSI / Chap.01: Logique & Ensembles!');

    final packsDir = Directory('${tempDir.path}/packs');
    final expectedFile = File(
      '${packsDir.path}/imported_MPSI___Chap_01__Logique___Ensembles_.json',
    );
    expect(await expectedFile.exists(), isTrue);

    // Parite avec le Web : deletePack est insensible a la casse et supprime l'entree correspondante.
    final caseInsensitiveDeleted = await store.deletePack('mpsi / chap.01: logique & ensembles!');
    expect(caseInsensitiveDeleted, isTrue);
    expect(await expectedFile.exists(), isFalse);

    // Second appel idempotent : retourne false.
    final deletedAgain = await store.deletePack(savedId);
    expect(deletedAgain, isFalse);
  });
}

import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'models.dart';
import 'pack_store.dart';

class AssetJsonPackStore implements PackStore {
  AssetJsonPackStore({required this.assetPaths});

  final List<String> assetPaths;

  @override
  Future<List<QCMPack>> loadPacks() async {
    final packs = <QCMPack>[];
    for (final path in assetPaths) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) continue;
        packs.add(_parsePack(decoded, path));
      } catch (_) {}
    }
    return packs;
  }

  QCMPack _parsePack(Map<String, dynamic> json, String path) {
    final id = (json['pack_id'] ?? json['id'] ?? path.split('/').last.replaceAll('.json', '')).toString();
    final matiere = (json['matiere'] ?? json['subject'] ?? 'Maths').toString();
    final chapitre = (json['chapitre'] ?? json['chapter'] ?? id).toString();
    final createdAt = (json['created_at'] ?? json['createdAt'] ?? '').toString();
    final sha256 = (json['sha256'] ?? '').toString();

    final rawQuestions = json['questions'];
    final questions = <Question>[];
    if (rawQuestions is List) {
      for (var i = 0; i < rawQuestions.length; i++) {
        final item = rawQuestions[i];
        if (item is! Map<String, dynamic>) continue;
        final choicesRaw = item['choix'] ?? item['choices'] ?? const <dynamic>[];
        final choices = choicesRaw is List ? choicesRaw.map((e) => e.toString()).toList() : const <String>[];
        final ansIdx = (item['bonneReponseIndex'] ?? item['answer_index'] ?? 0) as int;
        final pagesRaw = item['sourcePages'] ?? item['source_pages'] ?? const <dynamic>[];
        final pages = pagesRaw is List ? pagesRaw.map((e) => (e as num).toInt()).toList() : const <int>[];
        final tagsRaw = item['tags'] ?? const <dynamic>[];
        final tags = tagsRaw is List ? tagsRaw.map((e) => e.toString()).toList() : const <String>[];

        questions.add(
          Question(
            id: (item['id'] as num?)?.toInt() ?? (i + 1),
            questionHash: (item['questionHash'] ?? item['question_hash'] ?? '$id-q$i').toString(),
            difficulte: (item['difficulte'] ?? item['difficulty'] ?? 'Standard').toString(),
            enonce: (item['enonce'] ?? item['question'] ?? '').toString(),
            choix: choices,
            bonneReponseIndex: ansIdx.clamp(0, choices.isEmpty ? 0 : choices.length - 1),
            explication: (item['explication'] ?? item['explanation'] ?? '').toString(),
            pointsClesPieges: (item['pointsClesPieges'] ?? item['pitfalls'] ?? '').toString(),
            sourcePages: pages,
            tags: tags,
          ),
        );
      }
    }

    return QCMPack(
      id: id,
      matiere: matiere,
      chapitre: chapitre,
      createdAt: createdAt,
      sha256: sha256,
      questions: questions,
    );
  }
}
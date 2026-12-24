import 'dart:convert';

class QCMPack {
  const QCMPack({
    required this.id,
    required this.matiere,
    required this.chapitre,
    required this.createdAt,
    required this.sha256,
    required this.questions,
  });

  final String id;
  final String matiere;
  final String chapitre;
  final String createdAt;
  final String sha256;
  final List<Question> questions;

  factory QCMPack.fromJson(Map<String, dynamic> json) {
    final rawQuestions = (json['questions'] as List<dynamic>? ?? const []);
    return QCMPack(
      id: (json['pack_id'] ?? json['id'] ?? '').toString(),
      matiere: (json['matiere'] ?? '').toString(),
      chapitre: (json['chapitre'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      sha256: (json['sha256'] ?? '').toString(),
      questions: rawQuestions
          .whereType<Map<String, dynamic>>()
          .map(Question.fromJson)
          .toList(),
    );
  }
}

class Question {
  const Question({
    required this.id,
    required this.questionHash,
    required this.difficulte,
    required this.enonce,
    required this.choix,
    required this.bonneReponseIndex,
    required this.explication,
    required this.pointsClesPieges,
    required this.sourcePages,
    required this.tags,
    this.status = 'new',
  });

  final int id;
  final String questionHash;
  final String difficulte;
  final String enonce;
  final List<String> choix;
  final int bonneReponseIndex;
  final String explication;
  final String pointsClesPieges;
  final List<int> sourcePages;
  final List<String> tags;
  final String status;

  factory Question.fromJson(Map<String, dynamic> json) {
    final rawChoices = (json['choix'] as List<dynamic>? ?? const []);
    final rawPages = (json['source_pages'] as List<dynamic>? ?? const []);
    final rawTags = (json['tags'] as List<dynamic>? ?? const []);

    return Question(
      id: json['id'] is int ? json['id'] as int : int.tryParse(json['id']?.toString() ?? '') ?? (json['id']?.toString().hashCode.abs() ?? 0),
      questionHash: (json['questionHash'] ?? json['question_hash'] ?? json['question_id'] ?? json['id'] ?? '').toString(),
      difficulte: (json['difficulte'] ?? 'MPSI').toString(),
      enonce: (json['enonce'] ?? '').toString(),
      choix: rawChoices.map((e) => e.toString()).toList(),
      bonneReponseIndex: (json['bonne_reponse_index'] as num?)?.toInt() ?? 0,
      explication: (json['explication'] ?? '').toString(),
      pointsClesPieges: (json['points_cles_pieges'] ?? '').toString(),
      sourcePages: rawPages.whereType<num>().map((e) => e.toInt()).toList(),
      tags: rawTags.map((e) => e.toString()).toList(),
      status: (json['status'] ?? 'new').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'question_hash': questionHash,
        'difficulte': difficulte,
        'enonce': enonce,
        'choix': choix,
        'bonne_reponse_index': bonneReponseIndex,
        'explication': explication,
        'points_cles_pieges': pointsClesPieges,
        'source_pages': sourcePages,
        'tags': tags,
        'status': status,
      };

  String toEncodedJson() => jsonEncode(toJson());
}

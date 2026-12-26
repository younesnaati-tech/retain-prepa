import 'dart:async';
import 'progress_store.dart';

typedef ReviewEntryMap = Map<String, ReviewEntry>;

class ReviewEntry {
  const ReviewEntry({
    required this.key,
    required this.packId,
    required this.questionHash,
    required this.wrongCount,
    required this.streak,
    required this.lastErrorAt,
  });

  final String key;
  final String packId;
  final String questionHash;
  final int wrongCount;
  final int streak;
  final String lastErrorAt;

  bool get isMastered => streak >= 2;

  factory ReviewEntry.fromMap(String key, Map<String, dynamic> map) {
    return ReviewEntry(
      key: key,
      packId: (map['pack_id'] ?? '').toString(),
      questionHash: (map['question_hash'] ?? '').toString(),
      wrongCount: (map['wrong_count'] as num?)?.toInt() ?? 0,
      streak: (map['streak'] as num?)?.toInt() ?? 0,
      lastErrorAt: (map['last_error_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'pack_id': packId,
        'question_hash': questionHash,
        'wrong_count': wrongCount,
        'streak': streak,
        'last_error_at': lastErrorAt,
      };
}

class ReviewQueueStore {
  ReviewQueueStore(this._store);

  static const String _rootKey = 'review_queue_v1';
  final ProgressStore _store;

  static String makeKey(String packId, String questionHash) =>
      '${packId.trim()}::${questionHash.trim()}';

  Future<ReviewEntryMap> loadAll() async {
    final raw = await _store.loadRaw();
    final section = raw[_rootKey];
    if (section is! Map) return const {};
    final out = <String, ReviewEntry>{};
    for (final entry in section.entries) {
      if (entry.value is Map) {
        final key = entry.key.toString();
        out[key] = ReviewEntry.fromMap(
          key,
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    return out;
  }

  Future<List<ReviewEntry>> loadPending() async {
    final all = await loadAll();
    final pending = all.values.where((e) => !e.isMastered).toList()
      ..sort((a, b) => b.lastErrorAt.compareTo(a.lastErrorAt));
    return pending;
  }

  Future<void> recordAnswer({
    required String packId,
    required String questionHash,
    required bool isCorrect,
  }) async {
    if (questionHash.trim().isEmpty) return;
    final raw = Map<String, dynamic>.from(await _store.loadRaw());
    final section = raw[_rootKey] is Map
        ? Map<String, dynamic>.from(raw[_rootKey] as Map)
        : <String, dynamic>{};

    final key = makeKey(packId, questionHash);
    final existingMap = section[key] is Map
        ? Map<String, dynamic>.from(section[key] as Map)
        : <String, dynamic>{};
    final current = ReviewEntry.fromMap(key, existingMap);

    if (isCorrect) {
      if (!section.containsKey(key)) return;
      final nextStreak = current.streak + 1;
      section[key] = ReviewEntry(
        key: key,
        packId: current.packId.isNotEmpty ? current.packId : packId,
        questionHash: questionHash,
        wrongCount: current.wrongCount,
        streak: nextStreak,
        lastErrorAt: current.lastErrorAt,
      ).toMap();
    } else {
      section[key] = ReviewEntry(
        key: key,
        packId: packId,
        questionHash: questionHash,
        wrongCount: current.wrongCount + 1,
        streak: 0,
        lastErrorAt: DateTime.now().toIso8601String(),
      ).toMap();
    }

    raw[_rootKey] = section;
    await _store.saveRaw(raw);
  }

  Future<void> clearMastered() async {
    final raw = Map<String, dynamic>.from(await _store.loadRaw());
    if (raw[_rootKey] is! Map) return;
    final section = Map<String, dynamic>.from(raw[_rootKey] as Map);
    section.removeWhere((_, v) {
      if (v is! Map) return false;
      final streak = (v['streak'] as num?)?.toInt() ?? 0;
      return streak >= 2;
    });
    raw[_rootKey] = section;
    await _store.saveRaw(raw);
  }
}
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'data/asset_pack_store.dart';
import 'home_screen.dart';
import 'theme/app_theme.dart';
import 'ui/quiz_screen.dart';
import 'data/progress_store.dart';
import 'data/review_queue_store.dart';

void main() {
  runApp(const RetainMpsiApp());
}

class RetainMpsiApp extends StatefulWidget {
  const RetainMpsiApp({super.key});

  @override
  State<RetainMpsiApp> createState() => _RetainMpsiAppState();
}

class _RetainMpsiAppState extends State<RetainMpsiApp> {
  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final data = await _progressStore.loadRaw();
    final missedRaw = data['missed'];
    final resultsRaw = data['results'];
    if (!mounted) return;
    setState(() {
      if (missedRaw is List) {
        _missedQuestionIds
          ..clear()
          ..addAll(missedRaw.map((e) => e.toString()));
      }
      if (resultsRaw is Map) {
        _results.clear();
        resultsRaw.forEach((k, v) {
          if (v is Map) {
            final score = (v['score'] as num?)?.toInt() ?? 0;
            final total = (v['total'] as num?)?.toInt() ?? 0;
            if (total > 0) {
              final id = (v['packId'] ?? k).toString();
              _results[id] = PackResult(
                packId: id,
                matiere: (v['matiere'] ?? 'Maths').toString(),
                chapitre: (v['chapitre'] ?? id).toString(),
                score: score,
                total: total,
              );
              _recordBestResult(id, _results[id]!);
              _recordBestResult(id, _results[id]!);
            }
          }
        });
      }
    });
  }

  Future<void> _resetChapterProgress(
    List<String> packIds,
    String matiere,
    String chapitre, {
    bool clearMissed = true,
  }) async {
    final idsLower = packIds.map((e) => e.toLowerCase()).toSet();
    final fallbackKey = '${matiere.toLowerCase()}::${chapitre.toLowerCase()}';
    setState(() {
      _bestResults.removeWhere((k, v) {
        final kl = k.toLowerCase();
        return idsLower.contains(kl) ||
            kl == fallbackKey ||
            (v.matiere.toLowerCase() == matiere.toLowerCase() &&
                v.chapitre.toLowerCase() == chapitre.toLowerCase());
      });
      _results.removeWhere((k, v) {
        final kl = k.toLowerCase();
        return idsLower.contains(kl) ||
            kl == fallbackKey ||
            (v.matiere.toLowerCase() == matiere.toLowerCase() &&
                v.chapitre.toLowerCase() == chapitre.toLowerCase());
      });
      if (clearMissed) {
        _missedQuestionIds.removeWhere((qid) {
          final ql = qid.toLowerCase();
          return idsLower.any((id) => ql.startsWith('$id::') || ql.startsWith('$id:'));
        });
      }
    });
    await _saveProgress();
  }

  Future<void> _clearMissedOnly() async {
    setState(() => _missedQuestionIds.clear());
    await _saveProgress();
  }

  Future<void> _resetAllProgress() async {
    setState(() {
      _results.clear();
      _bestResults.clear();
      _missedQuestionIds.clear();
    });
    await _saveProgress();
  }

  Future<void> _importProgressJson(String rawJson) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final resMap = (decoded['results'] as Map<String, dynamic>? ?? {});
    final missedList = (decoded['missed'] as List<dynamic>? ?? []);
    setState(() {
      _results.clear();
      _bestResults.clear();
      resMap.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          _results[k] = PackResult(
            packId: (v['pack_id'] ?? k).toString(),
            matiere: (v['matiere'] ?? '').toString(),
            chapitre: (v['chapitre'] ?? '').toString(),
            score: (v['score'] as num? ?? 0).toInt(),
            total: (v['total'] as num? ?? 0).toInt(),
          );
          _recordBestResult(k, _results[k]!);
        }
      });
      _missedQuestionIds
        ..clear()
        ..addAll(missedList.map((e) => e.toString()));
    });
    await _saveProgress();
  }


  void _recordBestResult(String key, PackResult res) {
    if (res.total <= 0) return;
    final k = key.toLowerCase();
    final prev = _bestResults[k];
    if (prev == null || res.ratio > prev.ratio || (res.ratio == prev.ratio && res.score > prev.score)) {
      _bestResults[k] = res;
    }
  }

  Future<void> _saveProgress() async {
    final encodedResults = <String, dynamic>{};
    _results.forEach((k, v) {
      encodedResults[k] = {
        'packId': v.packId,
        'matiere': v.matiere,
        'chapitre': v.chapitre,
        'score': v.score,
        'total': v.total,
      };
    });
    await _progressStore.saveRaw({
      'results': encodedResults,
      'missed': _missedQuestionIds.toList(),
    });
  }
  bool _isDark = true;
  final Map<String, PackResult> _results = {};
  final Map<String, PackResult> _bestResults = {};
  bool _useBestScore = true;
  final Set<String> _missedQuestionIds = {};
  final ProgressStore _progressStore = ProgressStore('retain_mpsi_progress.json');
  late final ReviewQueueStore _reviewQueueStore = ReviewQueueStore(_progressStore);

  static const String _packManifestAsset = 'assets/packs/manifest.json';
  static const String _packsBaseUrl = 'http://127.0.0.1:8765';

  final AssetPackStore _store = AssetPackStore(
    assetPaths: const [
      'assets/packs/mpsi-0a6fee024a.json',
      'assets/packs/mpsi-31c3178cd6.json',
      'assets/packs/mpsi-9733de1895.json',
      'assets/packs/mpsi-chap2-curated.json',
      'assets/packs/mpsi-ffa0933df8.json',
      'assets/packs/mpsi-optique-fixture.json',
    ],
    remoteBaseUrl: _packsBaseUrl,
  );

  late Future<List<PackSummary>> _summariesFuture = _loadSummaries();

  String scopedQuestionId(String packId, Object rawId) => '$packId:$rawId';

  Future<String?> _httpGetText(String path) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(Uri.parse('$_packsBaseUrl/$path'));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      return await res.transform(const Utf8Decoder()).join();
    } catch (e) {
      debugPrint('HTTP_PACK_ERR ($path): $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> _loadManifestJson() async {
    final remoteRaw = await _httpGetText('manifest.json');
    if (remoteRaw != null) {
      try {
        final decoded = jsonDecode(remoteRaw);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (e, st) {
        debugPrint('HTTP_MANIFEST_PARSE_ERR: $e\n$st');
      }
    }
    try {
      final raw = await rootBundle.loadString(_packManifestAsset);
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (e, st) {
      debugPrint('MANIFEST_SUMMARY_ERR: $e\n$st');
    }
    return null;
  }

  Future<List<PackSummary>> _loadSummaries() async {
    try {
      final decoded = await _loadManifestJson();
      if (decoded == null) return const [];
      final packs = decoded['packs'];
      if (packs is! List) return const [];

      final summaries = <PackSummary>[];
      for (final item in packs) {
        if (item is String) {
          final rawPack = await _httpGetText(item);
          if (rawPack != null) {
            final json = jsonDecode(rawPack);
            if (json is Map<String, dynamic>) {
              final packId = (json['pack_id'] ?? json['id'] ?? item).toString();
              final matiere = (json['matiere'] ?? 'Maths').toString();
              final chapitre = (json['chapitre'] ?? packId).toString();
              final questions = json['questions'];
              final count = questions is List ? questions.length : 0;
              summaries.add(
                PackSummary(
                  packId: packId,
                  matiere: matiere,
                  chapitre: chapitre,
                  questionCount: count,
                ),
              );
            }
          }
          continue;
        }
        if (item is! Map) continue;
        final fileName = (item['file'] ?? '').toString().trim();
        if (fileName.isEmpty) continue;
        final packId =
            (item['pack_id'] ?? fileName.replaceAll('.json', '')).toString();
        final matiere = (item['matiere'] ?? 'Maths').toString();
        final chapitre = (item['chapitre'] ?? packId).toString();
        final count = (item['count'] as num?)?.toInt() ?? 0;
        summaries.add(
          PackSummary(
            packId: packId,
            matiere: matiere,
            chapitre: chapitre,
            questionCount: count,
          ),
        );
      }
      return summaries;
    } catch (e, st) {
      debugPrint('MANIFEST_SUMMARY_ERR: $e\n$st');
      return const [];
    }
  }
  void _openQuiz(BuildContext context, {String? matiere, String? chapitre, bool catchup = false, int? maxQuestions}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QuizScreen(
          store: _store,
          isDark: _isDark,
          onToggleTheme: () => setState(() => _isDark = !_isDark),
          filterMatiere: matiere,
          filterChapitre: chapitre,
          catchupQuestionIds: catchup ? _missedQuestionIds : null,
                    reviewQueueStore: _reviewQueueStore,
          maxQuestions: maxQuestions,
          onSessionFinished: (packId, m, c, score, total, missedIds) {
            if (total <= 0) return;
            final isAllSubject = !catchup && (chapitre == null || chapitre.trim().isEmpty);
            final id = isAllSubject ? "all::$m" : (packId ?? "$m::$c");

            setState(() {
              _results[id] = PackResult(
                packId: id,
                matiere: m,
                chapitre: c,
                score: score,
                total: total,
              );
              final missedSet = missedIds.map((raw) {
                if (raw.contains(':') || RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(raw)) return raw;
                return scopedQuestionId(id, raw);
              }).toSet();
              if (catchup) {
                final sessionIds = _missedQuestionIds.toSet();
                for (final qid in sessionIds) {
                  if (!missedSet.contains(qid)) {
                    _missedQuestionIds.remove(qid);
                  }
                }
              }
              _missedQuestionIds.addAll(missedSet);
            });
            Future<void>(() async {
              final pending = await _reviewQueueStore.loadPending();
              final pendingIds = pending
                  .map((e) {
                    final h = e.questionHash;
                    if (h.contains(':') || RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(h)) return h;
                    return e.packId.isNotEmpty ? scopedQuestionId(e.packId, h) : h;
                  })
                  .where((s) => s.isNotEmpty)
                  .toSet();
              if (!mounted) return;
              setState(() {
                _missedQuestionIds
                  ..clear()
                  ..addAll(pendingIds);
              });
              await _saveProgress();
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Retain MPSI',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      home: Builder(
        builder: (context) => FutureBuilder<List<PackSummary>>(
          future: _summariesFuture,
          builder: (context, snapshot) {
            final summaries = snapshot.data ?? const <PackSummary>[];
            return HomeScreen(
              packs: summaries,
              results: _results,
              bestResults: _bestResults,
              useBestScore: _useBestScore,
              initialManifestUrl: '$_packsBaseUrl/manifest.json',
              onPacksUpdated: () => setState(() => _summariesFuture = _loadSummaries()),
              onToggleUseBestScore: (v) => setState(() => _useBestScore = v),
              missedQuestionIds: _missedQuestionIds,
              onStartQuiz: (matiere, chapitre, {maxQuestions}) =>
                  _openQuiz(context, matiere: matiere, chapitre: chapitre, maxQuestions: maxQuestions),
              onStartCatchup: () => _openQuiz(context, catchup: true),
              onResetChapter: _resetChapterProgress,
              onClearMissedOnly: _clearMissedOnly,
              onResetAll: _resetAllProgress,
              onImportProgressJson: _importProgressJson,
            );
          },
        ),
      ),
    
      // mobile_frame_builder
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        final w = MediaQuery.sizeOf(context).width;
        if (w <= 600) return content;
        return ColoredBox(
          color: const Color(0xFF070B12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    vertical: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                ),
                child: content,
              ),
            ),
          ),
        );
      },
);
  }
}

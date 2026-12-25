import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'data/asset_pack_store.dart';
import 'home_screen.dart';
import 'theme/app_theme.dart';
import 'ui/quiz_screen.dart';
import 'data/progress_store.dart';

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
            }
          }
        });
      }
    });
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
  final Set<String> _missedQuestionIds = {};
  final ProgressStore _progressStore = ProgressStore('retain_mpsi_progress.json');

  static const List<String> _packAssets = [
    'assets/packs/mpsi-3ba92e8a66.json',
    'assets/packs/mpsi-7f7c139830.json',
  ];

  final _store = AssetPackStore(
    assetPaths: _packAssets,
  );

  late final Future<List<PackSummary>> _summariesFuture = _loadSummaries();

  String _normEnonce(String s) {
    return s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<List<PackSummary>> _loadSummaries() async {
    final summaries = <PackSummary>[];
    final seenByChapter = <String, Set<String>>{};
    for (final path in _packAssets) {
      try {
        final raw = await rootBundle.loadString(path);
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) continue;

        final packId = (decoded['pack_id'] ?? decoded['id'] ?? path.split('/').last.replaceAll('.json', '')).toString();
        final matiere = (decoded['matiere'] ?? decoded['subject'] ?? 'Maths').toString();
        final chapitre = (decoded['chapitre'] ?? decoded['chapter'] ?? packId).toString();
        final chapterKey = '$matiere::$chapitre';
        final seen = seenByChapter.putIfAbsent(chapterKey, () => <String>{});
        final questions = decoded['questions'];
        var uniqueCount = 0;
        if (questions is List) {
          for (var idx = 0; idx < questions.length; idx++) {
            final item = questions[idx];
            final rawEnonce = item is Map
                ? (item['enonce'] ?? item['question'] ?? '').toString()
                : '';
            final norm = _normEnonce(rawEnonce);
            final key = norm.isNotEmpty ? norm : '$packId#$idx';
            if (seen.add(key)) uniqueCount++;
          }
        }

        summaries.add(
          PackSummary(
            packId: packId,
            matiere: matiere,
            chapitre: chapitre,
            questionCount: uniqueCount,
          ),
        );
      } catch (_) {
        // Ignore un pack illisible ou absent au démarrage
      }
    }
    return summaries;
}

  void _openQuiz(BuildContext context, {String? matiere, String? chapitre, bool catchup = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QuizScreen(
          store: _store,
          isDark: _isDark,
          onToggleTheme: () => setState(() => _isDark = !_isDark),
          filterMatiere: matiere,
          filterChapitre: chapitre,
          catchupQuestionIds: catchup ? _missedQuestionIds : null,
          onSessionFinished: (packId, m, c, score, total, missedIds) {
            if (total <= 0) return;
            final id = packId ?? "$m::$c";

            setState(() {
              _results[id] = PackResult(
                packId: id,
                matiere: m,
                chapitre: c,
                score: score,
                total: total,
              );
              final missedSet = missedIds.toSet();
                if (catchup) {
                  final sessionIds = _missedQuestionIds.toSet();
                  for (final id in sessionIds) {
                    if (!missedSet.contains(id)) {
                      _missedQuestionIds.remove(id);
                    }
                  }
                  _missedQuestionIds.addAll(missedSet);
                } else {
                  _missedQuestionIds.addAll(missedSet);
                }
            });
            _saveProgress();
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
              missedQuestionIds: _missedQuestionIds,
              onStartQuiz: (matiere, chapitre) =>
                  _openQuiz(context, matiere: matiere, chapitre: chapitre),
              onStartCatchup: () => _openQuiz(context, catchup: true),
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

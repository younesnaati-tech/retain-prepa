import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'data/asset_pack_store.dart';
import 'home_screen.dart';
import 'theme/app_theme.dart';
import 'ui/quiz_screen.dart';
import 'data/progress_store.dart';
import 'data/imported_pack_store.dart';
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
    if (!kIsWeb) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final resolved = '${dir.path}${Platform.pathSeparator}retain_mpsi_progress.json';
        _progressStore = ProgressStore(resolved);
      } catch (_) {}
    }
    final data = await _progressStore.loadRaw();
    final rawHidden = data['hiddenPackIds'];
    final missedRaw = data['missed'];
    final resultsRaw = data['results'];
    if (!mounted) return;
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
    setState(() {
      if (rawHidden is List) {
        _hiddenPackIds
          ..clear()
          ..addAll(rawHidden.map((e) => e.toString().trim()).where((e) => e.isNotEmpty));
      }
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
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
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

  Future<void> _deletePacks(List<String> packIds, {bool clearProgress = true}) async {
    final ids = packIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (ids.isEmpty) return;
    final idsLower = ids.map((e) => e.toLowerCase()).toSet();
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _hiddenPackIds.addAll(ids);
      if (clearProgress) {
        _results.removeWhere((k, v) =>
          ids.contains(k) ||
          idsLower.contains(k.toLowerCase()) ||
          ids.contains(v.packId) ||
          idsLower.contains(v.packId.toLowerCase())
        );
        _missedQuestionIds.removeWhere((qid) {
          final idx = qid.indexOf(':');
          if (idx <= 0) return false;
          return idsLower.contains(qid.substring(0, idx).toLowerCase());
        });
      }
      _summariesFuture = _loadSummaries();
    });
    await _saveProgress();
  }

  Future<void> _restoreHiddenPacks() async {
    if (_hiddenPackIds.isEmpty) return;
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _hiddenPackIds.clear();
      _summariesFuture = _loadSummaries();
    });
    await _saveProgress();
  }

  Future<void> _resetAllProgress() async {
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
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
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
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
      'hiddenPackIds': _hiddenPackIds.toList(),
      'results': encodedResults,
      'missed': _missedQuestionIds.toList(),
    });
  }
  bool _isDark = true;
  final Map<String, PackResult> _results = {};
  final Map<String, PackResult> _bestResults = {};
  bool _useBestScore = true;
  final Set<String> _missedQuestionIds = {};
  ProgressStore _progressStore = ProgressStore('retain_mpsi_progress.json');
  ReviewQueueStore? _reviewQueueStoreCache;
  String? _reviewQueueStorePath;
  ReviewQueueStore get _reviewQueueStore {
    final currentPath = _progressStore.filePath;
    if (_reviewQueueStoreCache == null || _reviewQueueStorePath != currentPath) {
      _reviewQueueStoreCache = ReviewQueueStore(_progressStore);
      _reviewQueueStorePath = currentPath;
    }
    return _reviewQueueStoreCache!;
  }

  static const String _packManifestAsset = 'assets/packs/manifest.json';
  static const String _packsBaseUrl = 'https://github.com/younesnaati-tech/retain-prepa/releases/download/packs-latest';

  final AssetPackStore _store = AssetPackStore(
    assetPaths: const [
      'assets/packs/mpsi-32c0db5774.json',
      'assets/packs/mpsi-3be05e96c9.json',
      'assets/packs/mpsi-4793489aa2.json',
      'assets/packs/mpsi-86230531cb.json',
      'assets/packs/mpsi-892516c538.json',
      'assets/packs/mpsi-8973fb8a23.json',
      'assets/packs/mpsi-c52625006e.json',
    ],
    remoteBaseUrl: _packsBaseUrl,
  );

  late Future<List<PackSummary>> _summariesFuture = _loadSummaries();
  final Set<String> _hiddenPackIds = <String>{};
  final ImportedPackStore _importedPackStore = ImportedPackStore();

  Future<void> _importPackJson(String rawJson) async {
    final packId = await _importedPackStore.savePackJson(rawJson);
    final targetLower = packId.toLowerCase();
    _hiddenPackIds.removeWhere((id) => id.toLowerCase() == targetLower);
    await _saveProgress();
    if (!mounted) return;
    for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _summariesFuture = _loadSummaries();
    });
  }

  String scopedQuestionId(String packId, Object rawId) => '$packId:$rawId';

  Future<String?> _httpGetText(String path) async {
    if (kIsWeb) return null;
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
      final mergedById = <String, PackSummary>{};

      // 1. Charger les metadonnees depuis les assets bundles (manifest + JSON)
      try {
        final rawAssetManifest = await rootBundle.loadString(_packManifestAsset);
        final decodedAsset = jsonDecode(rawAssetManifest);
        if (decodedAsset is Map) {
          final assetPacks = decodedAsset['packs'];
          if (assetPacks is List) {
            for (final item in assetPacks) {
              if (item is! Map) continue;
              final fileName = (item['file'] ?? '').toString().trim();
              if (fileName.isEmpty) continue;
              final packId = (item['pack_id'] ?? fileName.replaceAll('.json', '')).toString();
              var matiere = (item['matiere'] ?? '').toString().trim();
              var chapitre = (item['chapitre'] ?? '').toString().trim();
              var count = (item['count'] as num?)?.toInt() ?? 0;

              try {
                final rawJson = await rootBundle.loadString('assets/packs/$fileName');
                final pj = jsonDecode(rawJson);
                if (pj is Map) {
                  matiere = (pj['matiere'] ?? matiere).toString().trim();
                  chapitre = (pj['chapitre'] ?? chapitre).toString().trim();
                  final qs = pj['questions'];
                  if (qs is List) count = qs.length;
                }
              } catch (_) {}

              mergedById[packId] = PackSummary(
                packId: packId,
                matiere: matiere.isEmpty ? 'Maths' : matiere,
                chapitre: chapitre.isEmpty ? packId : chapitre,
                questionCount: count,
              );
            }
          }
        }
      } catch (_) {}

      // 2. Enrichir / fusionner avec le dossier OTA local (<documents>/packs)
      if (!kIsWeb) {
        try {
        final docsDir = await getApplicationDocumentsDirectory();
        final packsDir = Directory('${docsDir.path}/packs');
        final localManifestFile = File('${packsDir.path}/manifest.json');
        final filesToRead = <String>{};

        if (await localManifestFile.exists()) {
          final decodedLocal = jsonDecode(await localManifestFile.readAsString());
          if (decodedLocal is Map && decodedLocal['packs'] is List) {
            for (final item in (decodedLocal['packs'] as List)) {
              if (item is String && item.trim().isNotEmpty) {
                filesToRead.add(item.trim());
              } else if (item is Map) {
                final fn = (item['file'] ?? '').toString().trim();
                if (fn.isNotEmpty) filesToRead.add(fn);
              }
            }
          }
        }

        if (await packsDir.exists()) {
          await for (final ent in packsDir.list(followLinks: false)) {
            if (ent is File && ent.path.endsWith('.json') && !ent.path.endsWith('manifest.json')) {
              filesToRead.add(ent.uri.pathSegments.last);
            }
          }
        }

        for (final fileName in filesToRead) {
          final f = File('${packsDir.path}/$fileName');
          if (!await f.exists()) continue;
          final pj = jsonDecode(await f.readAsString());
          if (pj is! Map) continue;
          final packId = (pj['pack_id'] ?? pj['id'] ?? fileName.replaceAll('.json', '')).toString();
          final existing = mergedById[packId];
          final matiere = (pj['matiere'] ?? existing?.matiere ?? 'Maths').toString().trim();
          final chapitre = (pj['chapitre'] ?? existing?.chapitre ?? packId).toString().trim();
          final qs = pj['questions'];
          final count = qs is List ? qs.length : (existing?.questionCount ?? 0);

          mergedById[packId] = PackSummary(
            packId: packId,
            matiere: matiere.isEmpty ? 'Maths' : matiere,
            chapitre: chapitre.isEmpty ? packId : chapitre,
            questionCount: count,
          );
        }
      } catch (e) {
        debugPrint('LOCAL_PACKS_SUMMARY_ERR: $e');
      }
      }

            // 2b. Fusionner les packs JSON importes (Web + Android) avant filtrage _hiddenPackIds
      try {
        final importedPacks = await _importedPackStore.loadAllPacks();
        for (final pj in importedPacks) {
          final packId = (pj['pack_id'] ?? pj['id'] ?? '').toString().trim();
          if (packId.isEmpty) continue;
          final existing = mergedById[packId];
          final matiereRaw = (pj['matiere'] ?? existing?.matiere ?? 'Maths').toString().trim();
          final chapitreRaw = (pj['chapitre'] ?? existing?.chapitre ?? packId).toString().trim();
          final qs = pj['questions'];
          final count = qs is List ? qs.length : (existing?.questionCount ?? 0);
          mergedById[packId] = PackSummary(
            packId: packId,
            matiere: matiereRaw.isEmpty ? 'Maths' : matiereRaw,
            chapitre: chapitreRaw.isEmpty ? packId : chapitreRaw,
            questionCount: count,
          );
        }
      } catch (e) {
        debugPrint('IMPORTED_PACKS_SUMMARY_ERR: ');
      }

if (mergedById.isNotEmpty) {
        if (_hiddenPackIds.isNotEmpty) {
        final hiddenLower = _hiddenPackIds.map((e) => e.toLowerCase()).toSet(); mergedById.removeWhere((k, _) => _hiddenPackIds.contains(k) || hiddenLower.contains(k.toLowerCase()));
      }
      return mergedById.values.toList();
      }

      // 3. Fallback manifest distant si aucun pack local/asset
      final decoded = await _loadManifestJson();
      if (decoded == null) return const [];
      final packs = decoded['packs'];
      if (packs is! List) return const [];

      final summaries = <PackSummary>[];
      for (final item in packs) {
        if (item is! Map) continue;
        final fileName = (item['file'] ?? '').toString().trim();
        if (fileName.isEmpty) continue;
        final packId = (item['pack_id'] ?? fileName.replaceAll('.json', '')).toString();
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
    } catch (e) {
      debugPrint('MANIFEST_SUMMARY_ERR: $e');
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

            for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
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
              for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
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
              initialManifestUrl: _packsBaseUrl,
              onPacksUpdated: () {
                final nextFuture = _loadSummaries();
                if (!mounted) return;
                for (final id in ids) {
      try {
        await _importedPackStore.deletePack(id);
      } catch (e) {
        debugPrint('DELETE_IMPORTED_PACK_ERR ($id): $e');
      }
    }
    if (!mounted) return;
    setState(() { _summariesFuture = nextFuture; });
              },
              onToggleUseBestScore: (v) => setState(() => _useBestScore = v),
              missedQuestionIds: _missedQuestionIds,
              onStartQuiz: (matiere, chapitre, {maxQuestions}) =>
                  _openQuiz(context, matiere: matiere, chapitre: chapitre, maxQuestions: maxQuestions),
              onStartCatchup: () => _openQuiz(context, catchup: true),
              onResetChapter: _resetChapterProgress,
              onClearMissedOnly: _clearMissedOnly,
              onResetAll: _resetAllProgress,
              onImportProgressJson: _importProgressJson,
            onImportPackJson: _importPackJson,
              hiddenPackCount: _hiddenPackIds.length,
              onDeletePacks: _deletePacks,
              onRestoreHiddenPacks: _restoreHiddenPacks,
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







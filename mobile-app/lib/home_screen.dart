import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'settings_screen.dart';
import 'models/pack_sort.dart';
import 'widgets/pack_sort_bar.dart';

class PackSummary {
  final String packId;
  final String matiere;
  final String chapitre;
  final int questionCount;

    final int difficulty;
  final DateTime? importedAt;
  final int? chapterNumber;
const PackSummary({
    required this.packId,
    required this.matiere,
    required this.chapitre,
    required this.questionCount,
      this.difficulty = 0,
    this.importedAt,
    this.chapterNumber,
});
}

class PackResult {
  final String packId;
  final String matiere;
  final String chapitre;
  final int score;
  final int total;

  const PackResult({
    required this.packId,
    required this.matiere,
    required this.chapitre,
    required this.score,
    required this.total,
  });

  double get ratio => total == 0 ? 0 : score / total;
}

extension PackResultMetrics on PackResult {
  bool get isCompleted => total > 0;
  int get percent => total <= 0 ? 0 : ((score / total).clamp(0.0, 1.0) * 100).round();
}

class _ChapterProgress {
  final int completedPacks;
  final int totalPacks;
  final int scoreSum;
  final int totalSum;
  final double? avgRatio;
  final String statusLabel;

  const _ChapterProgress({
    required this.completedPacks,
    required this.totalPacks,
    required this.scoreSum,
    required this.totalSum,
    required this.avgRatio,
    required this.statusLabel,
  });
}

class _MergedChapter {
  final String matiere;
  final String chapitre;
  final List<String> packIds;
  final int questionCount;

  const _MergedChapter({
    required this.matiere,
    required this.chapitre,
    required this.packIds,
    required this.questionCount,
  });
}

class HomeScreen extends StatelessWidget {
  final List<PackSummary> packs;
  final Map<String, PackResult> results;
  final Map<String, PackResult>? bestResults;
  final bool useBestScore;
  final String initialManifestUrl;
  final VoidCallback? onPacksUpdated;
  final ValueChanged<bool>? onToggleUseBestScore;
  final Set<String> missedQuestionIds;
  final void Function(String? matiere, String? chapitre, {int? maxQuestions}) onStartQuiz;
  final VoidCallback onStartCatchup;
  final Future<void> Function(List<String> packIds, String matiere, String chapitre, {bool clearMissed}) onResetChapter;
  final Future<void> Function() onClearMissedOnly;
  final Future<void> Function() onResetAll;
  final Future<void> Function(String rawJson) onImportProgressJson;
  final Future<void> Function(String rawJson)? onImportPackJson;
  final int hiddenPackCount;
  final Future<void> Function(List<String> packIds, {bool clearProgress})? onDeletePacks;
  final Future<void> Function()? onRestoreHiddenPacks;

  const HomeScreen({
    super.key,
    required this.packs,
    required this.results,
    this.bestResults,
    this.useBestScore = true,
    this.initialManifestUrl = '',
    this.onPacksUpdated,
    this.onToggleUseBestScore,
    required this.missedQuestionIds,
    required this.onStartQuiz,
    required this.onStartCatchup,
    required this.onResetChapter,
    required this.onClearMissedOnly,
    required this.onResetAll,
    required this.onImportProgressJson,
    this.onImportPackJson,
    this.hiddenPackCount = 0,
    this.onDeletePacks,
    this.onRestoreHiddenPacks,
  });

  String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  @override
  Widget build(BuildContext context) {
    final matieres = <String>{for (final p in packs) p.matiere}.toList()
      ..sort((a, b) => a == 'Maths' ? -1 : (b == 'Maths' ? 1 : a.compareTo(b)));

    final activeResults = useBestScore && bestResults != null && bestResults!.isNotEmpty ? bestResults! : results;
    PackResult? resultForPack(PackSummary pack) {
      return activeResults[pack.packId.toLowerCase()] ?? activeResults[pack.packId] ?? activeResults['${pack.matiere}::${pack.chapitre}'];
    }

    final weakByChapter = <String, PackSummary>{};
    for (final p in packs) {
      final r = resultForPack(p);
      if (r == null || r.ratio >= 0.70) continue;
      final key = '${p.matiere}::${p.chapitre}';
      final prev = weakByChapter[key];
      if (prev == null) {
        weakByChapter[key] = p;
      } else {
        final prevR = resultForPack(prev)!;
        if (r.ratio < prevR.ratio) weakByChapter[key] = p;
      }
    }
    final weakPacks = weakByChapter.values.toList();

    final grouped = <String, _MergedChapter>{};
    for (final p in packs) {
      final key = '${_norm(p.matiere)}::${_norm(p.chapitre)}';
      final existing = grouped[key];
      if (existing == null) {
        grouped[key] = _MergedChapter(
          matiere: p.matiere,
          chapitre: p.chapitre,
          packIds: [p.packId],
          questionCount: p.questionCount,
        );
      } else {
        grouped[key] = _MergedChapter(
          matiere: existing.matiere,
          chapitre: existing.chapitre,
          packIds: [...existing.packIds, p.packId],
          questionCount: existing.questionCount + p.questionCount,
        );
      }
    }

    _ChapterProgress progressFor(_MergedChapter item) {
      final matched = <PackResult>[
        for (final id in item.packIds)
          if (results[id] != null && results[id]!.total > 0) results[id]!,
      ];
      if (matched.isEmpty) {
        final fallback = results['${item.matiere}::${item.chapitre}'];
        if (fallback != null && fallback.total > 0) matched.add(fallback);
      }
      if (matched.isEmpty) {
        return _ChapterProgress(
          completedPacks: 0,
          totalPacks: item.packIds.length,
          scoreSum: 0,
          totalSum: 0,
          avgRatio: null,
          statusLabel: 'Nouveau',
        );
      }
      final scoreSum = matched.fold<int>(0, (s, r) => s + r.score);
      final totalSum = matched.fold<int>(0, (s, r) => s + r.total);
      final avgRatio = totalSum > 0 ? (scoreSum / totalSum).clamp(0.0, 1.0) : 0.0;
      final status = avgRatio < 0.70 ? 'À revoir' : 'Terminé';
      return _ChapterProgress(
        completedPacks: matched.length,
        totalPacks: item.packIds.length,
        scoreSum: scoreSum,
        totalSum: totalSum,
        avgRatio: avgRatio,
        statusLabel: status,
      );
    }

    final completedChapters = grouped.values.where((g) => progressFor(g).completedPacks > 0).length;
    final allResults = results.entries
        .where((e) => !e.key.startsWith('all::') && e.value.total > 0)
        .map((e) => e.value)
        .toList();

    int tierFor(_MergedChapter item) {
      final matched = [
        for (final id in item.packIds)
          if (results[id] != null) results[id]!,
      ];
      if (matched.isEmpty) return 0; // Nouveau / jamais entraine
      final minRatio = matched.map((r) => r.ratio).reduce((a, b) => a < b ? a : b);
      if (minRatio < 0.70) return 1; // Peu reussi (< 70 %)
      return 2; // Deja entraine
    }

    double bestOrMinRatio(_MergedChapter item) {
      final matched = [
        for (final id in item.packIds)
          if (results[id] != null) results[id]!,
      ];
      if (matched.isEmpty) return -1;
      return matched.map((r) => r.ratio).reduce((a, b) => a < b ? a : b);
    }

    final prioritized = grouped.values.toList()
      ..sort((a, b) {
        final ta = tierFor(a);
        final tb = tierFor(b);
        if (ta != tb) return ta.compareTo(tb);
        final ra = bestOrMinRatio(a);
        final rb = bestOrMinRatio(b);
        if (ra != rb) return ra.compareTo(rb);
        final mc = a.matiere.compareTo(b.matiere);
        if (mc != 0) return mc;
        return a.chapitre.compareTo(b.chapitre);
      });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Retain MPSI', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
        actions: [
          if (missedQuestionIds.isNotEmpty)
            TextButton.icon(
              onPressed: onStartCatchup,
              icon: const Icon(Icons.replay),
              label: Text('Rev. (${missedQuestionIds.length})', maxLines: 1, softWrap: false),
            ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Paramètres',
            onPressed: () {
              final targets = grouped.values.map((g) {
                final matched = <PackResult>[
                  for (final id in g.packIds)
                    if (results[id] != null && results[id]!.total > 0) results[id]!,
                ];
                int? pct;
                if (matched.isNotEmpty) {
                  final s = matched.fold<int>(0, (acc, r) => acc + r.score);
                  final t = matched.fold<int>(0, (acc, r) => acc + r.total);
                  pct = t > 0 ? ((s / t) * 100).round() : 0;
                }
                return ChapterResetTarget(
                  matiere: g.matiere,
                  chapitre: g.chapitre,
                  packIds: g.packIds,
                  questionCount: g.questionCount,
                  percent: pct,
                );
              }).toList();
              String exportJson() {
                return jsonEncode({
                  'results': {
                    for (final e in results.entries)
                      e.key: {
                        'pack_id': e.value.packId,
                        'matiere': e.value.matiere,
                        'chapitre': e.value.chapitre,
                        'score': e.value.score,
                        'total': e.value.total,
                      },
                  },
                  'missed': missedQuestionIds.toList(),
                });
              }
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    packs: packs,
                    results: results,
                    missedQuestionIds: missedQuestionIds,
                    chapters: targets,
                    initialManifestUrl: initialManifestUrl,
                    onPacksUpdated: onPacksUpdated,
                    onResetChapter: onResetChapter,
                    onClearMissedOnly: onClearMissedOnly,
                    onResetAll: onResetAll,
                    exportProgressJson: exportJson,
                    onImportProgressJson: onImportProgressJson,
                    onImportPackJson: onImportPackJson,
                    hiddenPackCount: hiddenPackCount,
                    onDeletePacks: onDeletePacks,
                    onRestoreHiddenPacks: onRestoreHiddenPacks,
                    useBestScore: useBestScore,
                    onToggleUseBestScore: onToggleUseBestScore,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Progression : $completedChapters / ${grouped.length} chapitres',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        grouped.isEmpty ? '—' : '${((completedChapters / grouped.length) * 100).round()} %',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _SegmentedScoreBar(
  correct: allResults.fold<int>(0, (s, r) => s + r.score),
  wrong: allResults.fold<int>(0, (s, r) => s + (r.total - r.score).clamp(0, r.total)),
  total: allResults.fold<int>(0, (s, r) => s + r.total),
  height: 8,
),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          const Text('Matières', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in matieres)
                ActionChip(
                  label: Text(
                    '$m (${packs.where((p) => p.matiere == m).fold<int>(0, (s, p) => s + p.questionCount)} Q)',
                  ),
                  onPressed: () {
                    final subjectChapters = grouped.values
                        .where((g) => _norm(g.matiere) == _norm(m))
                        .toList()
                      ..sort((a, b) => a.chapitre.compareTo(b.chapitre));
                    final totalQ = packs
                        .where((pk) => _norm(pk.matiere) == _norm(m))
                        .fold<int>(0, (s, pk) => s + pk.questionCount);
                    final sortByMatiere = <String, PackSortOption>{
                      'Maths': const PackSortOption(by: PackSortBy.chapterNumber),
                      'Physique': const PackSortOption(by: PackSortBy.chapterNumber),
                    };
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DefaultTabController(
                          length: 2,
                          child: Scaffold(
                            appBar: AppBar(
                              title: Text(m),
                              bottom: const TabBar(
                                tabs: [
                                  Tab(text: 'QCM / Chapitres'),
                                  Tab(text: 'Toutes les questions'),
                                ],
                              ),
                            ),
                            body: TabBarView(
                              children: [
                                StatefulBuilder(
                                builder: (tabCtx, setLocalState) {
                                  final opt = sortByMatiere[m] ?? const PackSortOption(by: PackSortBy.importedAt);
                                  final packMetaByChapter = <String, PackSummary>{
                                    for (final pk in packs)
                                      if (_norm(pk.matiere) == _norm(m)) pk.chapitre: pk,
                                  };
                                  final sortItems = subjectChapters.map((g) {
                                    final pk = packMetaByChapter[g.chapitre];
                                    return PackSortItem(
                                      packId: g.chapitre,
                                      matiere: g.matiere,
                                      chapitre: g.chapitre,
                                      questionCount: g.questionCount,
                                      difficulty: pk?.difficulty ?? 0,
                                      importedAt: pk?.importedAt,
                                      chapterNumber: pk?.chapterNumber,
                                      successRatio: progressFor(g).avgRatio,
                                    );
                                  }).toList();
                                  final hasChapters = sortItems.any(
                                    (it) => extractChapterNumber(it.chapitre, explicitNumber: it.chapterNumber) != null,
                                  );
                                  final sorted = sortPacks(sortItems, opt);
                                  final groupByChap = {for (final g in subjectChapters) g.chapitre: g};
                                  final orderedGroups = [
                                    for (final s in sorted)
                                      if (groupByChap[s.chapitre] != null) groupByChap[s.chapitre]!,
                                  ];
                                  return Column(
                                    children: [
                                      Material(
                                        type: MaterialType.transparency,
                                        child: PackSortBar(
                                                                                option: opt,
                                                                                hasAnyChapterNumber: hasChapters,
                                                                                onChanged: (next) => setLocalState(() => sortByMatiere[m] = next),
                                                                              ),
                                      ),
                                      Expanded(
                                        child: ListView.builder(
                                          padding: const EdgeInsets.all(16),
                                          itemCount: orderedGroups.length,
                                          itemBuilder: (_, i) {
                                            final item = orderedGroups[i];
                                            final prog = progressFor(item);
                                            return Card(
                                              child: ListTile(
                                                title: Text(item.chapitre),
                                                subtitle: Text('${item.questionCount} questions · ${prog.statusLabel}'),
                                                trailing: const Icon(Icons.play_arrow),
                                                onTap: () {
                                                  Navigator.of(context).pop();
                                                  onStartQuiz(item.matiere, item.chapitre);
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                              Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '$totalQ questions disponibles en $m',
                                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Session longue regroupant tous les chapitres de la matière.',
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 20),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              Navigator.of(context).pop();
                                              onStartQuiz(m, null, maxQuestions: 5);
                                            },
                                            icon: const Icon(Icons.flash_on),
                                            label: const Text('Session 5 Q'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              Navigator.of(context).pop();
                                              onStartQuiz(m, null, maxQuestions: 15);
                                            },
                                            icon: const Icon(Icons.bolt),
                                            label: const Text('Session 15 Q'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              Navigator.of(context).pop();
                                              onStartQuiz(m, null, maxQuestions: 30);
                                            },
                                            icon: const Icon(Icons.timer),
                                            label: const Text('Session 30 Q'),
                                          ),
                                          FilledButton.icon(
                                            onPressed: () {
                                              Navigator.of(context).pop();
                                              onStartQuiz(m, null);
                                            },
                                            icon: const Icon(Icons.play_arrow),
                                            label: const Text('Tout lancer'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            'Quiz peu réussis (< 70 %)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (weakPacks.isEmpty)
            const Text("Aucun pack sous 70 % pour l'instant.")
          else
            for (final p in weakPacks)
              Card(
                child: ListTile(
                  title: Text('${p.matiere} · ${p.chapitre}'),
                  subtitle: Builder(
                    builder: (_) {
                      final r = resultForPack(p)!;
                      return Text(
                        'Score : ${r.score}/${r.total} (${(r.ratio * 100).round()}%)',
                      );
                    },
                  ),
                  trailing: const Icon(Icons.play_arrow),
                  onTap: () => onStartQuiz(p.matiere, p.chapitre),
                ),
              ),
          const SizedBox(height: 24),
          const Text(
            'QCM prioritaires & nouveaux (Maths)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final item in prioritized)
            Builder(
              builder: (_) {
                final prog = progressFor(item);
                final pctText = prog.avgRatio == null
                    ? 'Non commencé'
                    : '${prog.statusLabel} · ${(prog.avgRatio! * 100).round()} % (${prog.scoreSum}/${prog.totalSum})';
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      title: Text('${item.matiere} · ${item.chapitre}'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${item.questionCount} questions · $pctText'),
                          const SizedBox(height: 6),
                          _SegmentedScoreBar(
  correct: prog.scoreSum,
  wrong: prog.avgRatio == null ? 0 : (prog.totalSum - prog.scoreSum).clamp(0, prog.totalSum),
  total: prog.totalSum > 0 ? prog.totalSum : item.questionCount,
  height: 6,
),
                        ],
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (val) async {
                          if (val == 'reset') {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Supprimer la progression'),
                                content: Text('Effacer la progression de ${item.matiere} · ${item.chapitre} ?'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await onResetChapter(item.packIds, item.matiere, item.chapitre, clearMissed: true);
                            }
                          } else if (val == 'delete' && onDeletePacks != null) {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Supprimer ce QCM ?'),
                                content: Text('« ${item.matiere} · ${item.chapitre} » sera masque de la liste et sa progression associee sera retiree. Tu pourras le restaurer dans Reglages.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await onDeletePacks!(item.packIds, clearProgress: true);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('QCM supprime : ${item.chapitre}')),
                                );
                              }
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'reset', child: Text('Supprimer la progression')),
                          if (onDeletePacks != null)
                                                        PopupMenuItem<String>(
                              value: 'delete',
                              child: Row(
                                children: [
                                  const Icon(Icons.delete_outline, size: 20),
                                  const SizedBox(width: 12),
                                  const Text('Supprimer ce QCM'),
                                ],
                              ),
                            ),
                        ],
                      ),
                      onTap: () => onStartQuiz(item.matiere, item.chapitre),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _SegmentedScoreBar extends StatelessWidget {
  const _SegmentedScoreBar({
    required this.correct,
    required this.wrong,
    required this.total,
this.height = 6,
  });

  final int correct;
  final int wrong;
  final int total;
final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neutralColor = isDark ? const Color(0xFF2A3244) : const Color(0xFFE2E8F0);
    const greenColor = Color(0xFF22C55E);
    const redColor = Color(0xFFEF4444);

    if (total <= 0 || (correct <= 0 && wrong <= 0)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(height: height, color: neutralColor),
      );
    }

    final safeCorrect = correct.clamp(0, total);
    final safeWrong = wrong.clamp(0, (total - safeCorrect).clamp(0, total));
    final remaining = (total - safeCorrect - safeWrong).clamp(0, total);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            if (safeCorrect > 0)
              Expanded(flex: safeCorrect, child: Container(color: greenColor)),
            if (safeWrong > 0)
              Expanded(flex: safeWrong, child: Container(color: redColor)),
            if (remaining > 0)
              Expanded(flex: remaining, child: Container(color: neutralColor)),
          ],
        ),
      ),
    );
  }
}


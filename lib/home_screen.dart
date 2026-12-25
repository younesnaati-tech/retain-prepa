import 'package:material_ui/material_ui.dart';

class PackSummary {
  final String packId;
  final String matiere;
  final String chapitre;
  final int questionCount;

  const PackSummary({
    required this.packId,
    required this.matiere,
    required this.chapitre,
    required this.questionCount,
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
  final Set<String> missedQuestionIds;
  final void Function(String? matiere, String? chapitre) onStartQuiz;
  final VoidCallback onStartCatchup;

  const HomeScreen({
    super.key,
    required this.packs,
    required this.results,
    required this.missedQuestionIds,
    required this.onStartQuiz,
    required this.onStartCatchup,
  });

  String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  @override
  Widget build(BuildContext context) {
    final matieres = <String>{for (final p in packs) p.matiere}.toList()
      ..sort((a, b) => a == 'Maths' ? -1 : (b == 'Maths' ? 1 : a.compareTo(b)));

    PackResult? resultForPack(PackSummary pack) {
      return results[pack.packId] ?? results['${pack.matiere}::${pack.chapitre}'];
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
        title: const Text('Retain MPSI · Accueil'),
        actions: [
          if (missedQuestionIds.isNotEmpty)
            TextButton.icon(
              onPressed: onStartCatchup,
              icon: const Icon(Icons.replay),
              label: Text('Rattrapage (${missedQuestionIds.length})'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
                  onPressed: () => onStartQuiz(m, null),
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
            'QCM prioritaires & nouveaux (Maths & PC)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final item in prioritized)
            Card(
              child: ListTile(
                title: Text('${item.matiere} · ${item.chapitre}'),
                subtitle: Text(
                  '${item.questionCount} questions · ${item.packIds.join(', ')}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onStartQuiz(item.matiere, item.chapitre),
              ),
            ),
        ],
      ),
    );
  }
}

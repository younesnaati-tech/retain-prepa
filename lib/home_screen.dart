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

  @override
  Widget build(BuildContext context) {
    final matieres = <String>{for (final p in packs) p.matiere}.toList()
      ..sort((a, b) => a == 'Maths' ? -1 : (b == 'Maths' ? 1 : a.compareTo(b)));

    final weakPacks = packs.where((p) {
      final r = results[p.packId];
      return r != null && r.ratio < 0.70;
    }).toList();

    final mathsPacks = packs.where((p) => p.matiere == 'Maths').toList();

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
                  subtitle: Text(
                    'Score : ${results[p.packId]!.score}/${results[p.packId]!.total} '
                    '(${(results[p.packId]!.ratio * 100).round()}%)',
                  ),
                  trailing: const Icon(Icons.play_arrow),
                  onTap: () => onStartQuiz(p.matiere, p.chapitre),
                ),
              ),
          const SizedBox(height: 24),
          const Text(
            'Cours de Maths (prioritaires)',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final p in mathsPacks)
            Card(
              child: ListTile(
                title: Text(p.chapitre),
                subtitle: Text('${p.questionCount} questions · ${p.packId}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onStartQuiz('Maths', p.chapitre),
              ),
            ),
        ],
      ),
    );
  }
}
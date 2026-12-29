import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

import '../data/review_queue_store.dart';

import '../data/pack_store.dart';

import '../theme/retain_theme_tokens.dart';

import '../widgets/math_text.dart';

import 'dart:math';



typedef QuizSessionFinishedCallback = void Function(

  String? packId,

  String matiere,

  String chapitre,

  int score,

  int total,

  List<String> missedIds,

);



class QuizScreen extends StatefulWidget {

  const QuizScreen({

    super.key,

    required this.store,

    required this.isDark,

    required this.onToggleTheme,

    this.filterMatiere,

    this.filterChapitre,

    this.filterPackId,

    this.catchupQuestionIds,

    this.reviewQueueStore,

    this.onSessionFinished,

    this.shuffleChoices = true,

    this.maxQuestions,
    this.onDeletePacks,

  });



  final PackStore store;

  final bool isDark;

  final VoidCallback onToggleTheme;

  final String? filterMatiere;

  final String? filterChapitre;

  final String? filterPackId;

  final Set<String>? catchupQuestionIds;

  final ReviewQueueStore? reviewQueueStore;

  final QuizSessionFinishedCallback? onSessionFinished;

  final bool shuffleChoices;

  final int? maxQuestions;
  final Future<void> Function(List<String> packIds, {bool clearProgress})? onDeletePacks;



  @override

  State<QuizScreen> createState() => _QuizScreenState();

}



class _QuizScreenState extends State<QuizScreen> {

  List<Question> _allQuestions = const [];

  List<Question> _questions = const [];

  final List<Question> _missed = [];

  int _index = 0;

  int? _selected;

  int _score = 0;
  int _answeredCount = 0;

  bool _loading = true;

  bool _reviewMode = false;

  bool _reportedFinished = false;

  String? _resolvedPackId;

  String _resolvedMatiere = 'Maths';

  String _resolvedChapitre = 'Session';



  @override

  void initState() {

    super.initState();

    _load();

  }



  Future<void> _load() async {

    final packs = await widget.store.loadPacks();

    String norm(String s) => s.trim().toLowerCase();

    final hasExplicitFilter = widget.filterPackId != null ||

        (widget.filterMatiere != null && widget.filterMatiere!.trim().isNotEmpty) ||

        (widget.filterChapitre != null && widget.filterChapitre!.trim().isNotEmpty);



    final filteredPacks = packs.where((p) {

      if (widget.filterPackId != null && p.id != widget.filterPackId) {

        return false;

      }

      if (widget.filterMatiere != null &&

          widget.filterMatiere!.trim().isNotEmpty &&

          norm(p.matiere) != norm(widget.filterMatiere!)) {

        return false;

      }

      if (widget.filterChapitre != null &&

          widget.filterChapitre!.trim().isNotEmpty &&

          norm(p.chapitre) != norm(widget.filterChapitre!)) {

        return false;

      }

      return true;

    }).toList();



    final targetPacks = filteredPacks.isNotEmpty

        ? filteredPacks

        : (hasExplicitFilter ? const <QCMPack>[] : packs);

    var all = targetPacks.expand((p) => p.questions).toList();

    final seen = <String>{};

    final deduped = <Question>[];

    for (final q in all) {

      final normEnonce = q.enonce.trim().toLowerCase().replaceAll(RegExp(r"\s+"), " ");

      if (seen.add(normEnonce)) {

        deduped.add(q);

      }

    }

    deduped.shuffle(Random());

    all = deduped;



    if (widget.catchupQuestionIds != null &&

        widget.catchupQuestionIds!.isNotEmpty) {

      final ids = widget.catchupQuestionIds!;

      all = all

          .where(

            (q) {

              final rawId = '${q.id}';

              if (q.questionHash.isNotEmpty && ids.contains(q.questionHash)) return true;

              if (ids.contains(rawId)) return true;

              final suffix = ':$rawId';

              return ids.any((k) => k.endsWith(suffix));

            },

          )

          .toList();

    }



    if (!mounted) return;

    setState(() {

      _resolvedPackId = widget.filterPackId ??

          (targetPacks.length == 1 ? targetPacks.first.id : null);

      _resolvedMatiere = widget.filterMatiere ??

          (targetPacks.isNotEmpty ? targetPacks.first.matiere : 'Maths');

      _resolvedChapitre = widget.filterChapitre ??

          (targetPacks.isNotEmpty ? targetPacks.first.chapitre : 'Session');

    if (widget.maxQuestions != null &&

        widget.maxQuestions! > 0 &&

        all.length > widget.maxQuestions!) {

      all = all.take(widget.maxQuestions!).toList();

    }

      _allQuestions = all;

      _questions = all;

      _rebuildChoiceOrders(_questions, newSeed: true);

      _missed.clear();

      _index = 0;

      _selected = null;

      _score = 0;

      _answeredCount = 0;

      _reviewMode = false;

      _reportedFinished = false;

      _loading = false;

    });

  }



  void _selectChoice(Question q, int i) {

    if (_selected != null) return;

    final isCorrect = i == q.bonneReponseIndex;

    final qHash = q.questionHash.isNotEmpty ? q.questionHash : '${q.id}';

    final packId = _resolvedPackId ?? widget.filterPackId ?? '';

    if (widget.reviewQueueStore != null && qHash.isNotEmpty) {

      Future<void>(() => widget.reviewQueueStore!.recordAnswer(

            packId: packId,

            questionHash: qHash,

            isCorrect: isCorrect,

          ));

    }

    setState(() {

      _selected = i;

      if (isCorrect) {
      _score += 1;
    } else if (!_missed.any(

        (m) => m.questionHash == q.questionHash && m.id == q.id,

      )) {

        _missed.add(q);

      }

    });

  }



  void _next() {

    if (_index + 1 < _questions.length) {

      setState(() {

        _index += 1;

        _selected = null;

      });

    } else {

      setState(() {

        _index = _questions.length;

        _selected = null;

      });

      _notifyFinishedIfNeeded();

    }

  }



  void _notifyFinishedIfNeeded() {

    if (_reportedFinished || _questions.isEmpty) return;

    _reportedFinished = true;

    final missedIds = _missed

        .map((m) => m.questionHash.isNotEmpty ? m.questionHash : '${m.id}')

        .toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {

      widget.onSessionFinished?.call(

        _resolvedPackId,

        _resolvedMatiere,

        _resolvedChapitre,

        _score,

        _questions.length,

        missedIds,

      );

    });

  }





  final Map<String, List<int>> _choiceOrders = {};

  int _sessionSeed = DateTime.now().millisecondsSinceEpoch;



  String _qKey(Question q, int fallbackIdx) => '${q.id}::$fallbackIdx';



  void _flushOnExit() {
    if (_reportedFinished || _answeredCount <= 0 || _questions.isEmpty) return;
    _reportedFinished = true;
    final missedIds = _missed
        .map((m) => m.questionHash.isNotEmpty ? m.questionHash : '${m.id}')
        .toList();
    widget.onSessionFinished?.call(
      _resolvedPackId,
      _resolvedMatiere,
      _resolvedChapitre,
      _score,
      _answeredCount,
      missedIds,
    );
  }

  @override
  void dispose() {
    _flushOnExit();
    super.dispose();
  }

  void _rebuildChoiceOrders(List<Question> qs, {bool newSeed = false}) {

    if (newSeed) {

      _sessionSeed = DateTime.now().millisecondsSinceEpoch;

    }

    _choiceOrders.clear();

    if (!widget.shuffleChoices) return;

    for (var i = 0; i < qs.length; i++) {

      final q = qs[i];

      final count = q.choix.length;

      if (count <= 1) continue;

      final order = List<int>.generate(count, (k) => k);

      final rng = Random(_sessionSeed ^ _qKey(q, i).hashCode);

      order.shuffle(rng);

      _choiceOrders[_qKey(q, i)] = order;

    }

  }



  List<int> _orderFor(Question q, int idx) {

    final count = q.choix.length;

    if (!widget.shuffleChoices) {

      return List<int>.generate(count, (k) => k);

    }

    final order = _choiceOrders[_qKey(q, idx)];

    if (order == null || order.length != count) {

      return List<int>.generate(count, (k) => k);

    }

    return order;

  }



  void _restartAll() {

    setState(() {

      _questions = List<Question>.from(_allQuestions);

      _rebuildChoiceOrders(_questions, newSeed: true);

      _missed.clear();

      _index = 0;

      _selected = null;

      _score = 0;

      _answeredCount = 0;

      _reviewMode = false;

      _reportedFinished = false;

    });

  }



  void _startMissedReview() {

    if (_missed.isEmpty) return;

    setState(() {

      _questions = List<Question>.from(_missed);

      _rebuildChoiceOrders(_questions, newSeed: true);

      _index = 0;

      _selected = null;

      _score = 0;

      _answeredCount = 0;

      _reviewMode = true;

      _reportedFinished = false;

    });

  }



  @override

  Widget build(BuildContext context) {

    final theme = Theme.of(context);

    final tokens = Theme.of(context).extension<RetainThemeTokens>() ?? RetainThemeTokens.light;

    final total = _questions.length;

    final remaining = total == 0

        ? 0

        : (total - _index - (_selected != null ? 1 : 0)).clamp(0, total);

    final completed = total == 0 ? 0.0 : (total - remaining) / total;

    final isFinished = !_loading && total > 0 && _index >= total;

    if (isFinished) {

      _notifyFinishedIfNeeded();

    }



    return Scaffold(

      appBar: AppBar(

        leading: IconButton(

          icon: const Icon(Icons.arrow_back_rounded),

          onPressed: () => Navigator.of(context).pop(),

        ),

        title: Column(

          crossAxisAlignment: CrossAxisAlignment.start,

          children: [

            Text(

              _reviewMode ? 'Revue des erreurs' : 'Retain MPSI',

              style: theme.textTheme.titleMedium,

            ),

            Text(

              total == 0 ? 'Session offline' : 'Score $_score/$total',

              style: theme.textTheme.bodySmall?.copyWith(

                color: tokens.metadataSlate,

              ),

            ),

          ],

        ),

        actions: [
          if (_resolvedPackId != null && widget.onDeletePacks != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Supprimer ce QCM',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Supprimer ce QCM ?'),
                    content: const Text('Ce QCM sera masque de la liste et sa progression associee sera retiree.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Supprimer')),
                    ],
                  ),
                );
                if (ok != true) return;
                await widget.onDeletePacks!([_resolvedPackId!], clearProgress: true);
                if (!context.mounted) return;
                Navigator.of(context).pop(true);
              },
            ),

          IconButton(

            tooltip: 'Recommencer',

            onPressed: _restartAll,

            icon: const Icon(Icons.refresh_rounded),

          ),

          IconButton(

            tooltip: widget.isDark ? 'Mode clair' : 'Mode sombre',

            onPressed: widget.onToggleTheme,

            icon: Icon(

              widget.isDark

                  ? Icons.light_mode_rounded

                  : Icons.dark_mode_rounded,

            ),

          ),

        ],

      ),

      body: Column(

        children: [

          _buildRemainingProgressHeader(

            context,

            theme,

            tokens,

            total,

            remaining,

            completed,

          ),

          Expanded(

            child: _loading

                ? const Center(child: CircularProgressIndicator())

                : total == 0

                    ? const Center(child: Text('Aucune question disponible.'))

                    : isFinished

                        ? _buildSummary(context, theme)

                        : _buildQuestionView(context, theme, tokens),

          ),

        ],

      ),

    );

  }



  Widget _buildRemainingProgressHeader(

    BuildContext context,

    ThemeData theme,

    RetainThemeTokens tokens,

    int total,

    int remaining,

    double completed,

  ) {

    return Container(

      width: double.infinity,

      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),

      decoration: BoxDecoration(

        color: theme.colorScheme.surface,

        border: Border(

          bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.25)),

        ),

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          Row(

            children: [

              Icon(

                Icons.layers_outlined,

                size: 16,

                color: theme.colorScheme.primary,

              ),

              const SizedBox(width: 6),

              Text(

                total == 0

                    ? '0 question restante'

                    : remaining == 1

                        ? '1 question restante'

                        : '$remaining questions restantes',

                style: theme.textTheme.labelLarge?.copyWith(

                  fontWeight: FontWeight.w600,

                ),

              ),

              const Spacer(),

              Text(

                total == 0

                    ? '0 / 0'

                    : '${(_index + 1).clamp(1, total)} / $total',

                style: theme.textTheme.labelMedium?.copyWith(

                  color: tokens.metadataSlate,

                ),

              ),

            ],

          ),

          const SizedBox(height: 8),

          ClipRRect(

            borderRadius: BorderRadius.circular(999),

            child: _QuizSegmentedBar(
            correct: _score,
            wrong: (_answeredCount - _score).clamp(0, total),
            total: total,
          ),

          ),

        ],

      ),

    );

  }



  Widget _buildQuestionView(

    BuildContext context,

    ThemeData theme,

    RetainThemeTokens tokens,

  ) {

    final q = _questions[_index];

    final letters = ['A', 'B', 'C', 'D', 'E'];



    return ListView(

      padding: const EdgeInsets.all(16),

      children: [

        Wrap(

          spacing: 8,

          runSpacing: 6,

          children: [

            Chip(label: Text(q.difficulte)),

            if (q.sourcePages.isNotEmpty)

              Chip(label: Text('p. ${q.sourcePages.join(', ')}')),

            for (final tag in q.tags.take(3)) Chip(label: Text('#$tag')),

          ],

        ),

        const SizedBox(height: 12),

        Container(

          padding: const EdgeInsets.all(16),

          decoration: BoxDecoration(

            color: theme.colorScheme.surface,

            borderRadius: BorderRadius.circular(14),

            border: Border(

              left: BorderSide(color: theme.colorScheme.primary, width: 4),

            ),

          ),

          child: MathText(q.enonce,

            style: theme.textTheme.titleMedium?.copyWith(

              fontWeight: FontWeight.w600,

            ),

          ),

        ),

        const SizedBox(height: 16),

        ..._buildShuffledChoiceTiles(context, theme, q, letters),

        if (_selected != null) ...[

          const SizedBox(height: 8),

          Card(

            child: Padding(

              padding: const EdgeInsets.all(14),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Text(

                    _selected == q.bonneReponseIndex

                        ? 'Bonne réponse'

                        : 'Réponse attendue : ${letters[_displayCorrectIndex(q, _index) % letters.length]}',

                    style: theme.textTheme.titleSmall?.copyWith(

                      fontWeight: FontWeight.w700,

                      color: _selected == q.bonneReponseIndex

                          ? tokens.success

                          : tokens.error,

                    ),

                  ),

                  if (q.explication.isNotEmpty) ...[

                    const SizedBox(height: 6),

                    Text(_formatMathText(q.explication)),

                  ],

                  if (q.pointsClesPieges.isNotEmpty) ...[

                    const SizedBox(height: 8),

                    Text(

                      'Piège : ${q.pointsClesPieges}',

                      style: theme.textTheme.bodySmall?.copyWith(

                        color: tokens.trapAmber,

                      ),

                    ),

                  ],

                ],

              ),

            ),

          ),

          const SizedBox(height: 12),

          FilledButton.icon(

            onPressed: _next,

            icon: Icon(

              _index + 1 < _questions.length

                  ? Icons.arrow_forward_rounded

                  : Icons.flag_rounded,

            ),

            label: Text(

              _index + 1 < _questions.length

                  ? 'Question suivante'

                  : 'Terminer la session',

            ),

          ),

        ],

      ],

    );

  }





  int _displayCorrectIndex(Question q, int idx) {

    final order = _orderFor(q, idx);

    final mapped = order.indexOf(q.bonneReponseIndex);

    return mapped >= 0 ? mapped : q.bonneReponseIndex;

  }



  List<Widget> _buildShuffledChoiceTiles(

    BuildContext context,

    ThemeData theme,

    Question q,

    List<String> letters,

  ) {

    final order = _orderFor(q, _index);

    final widgets = <Widget>[];

    for (var i = 0; i < order.length; i++) {

      final origIdx = order[i];

      widgets.add(

        _buildChoiceTile(

          context,

          theme,

          q,

          origIdx,

          letters[i % letters.length],

          onTap: () => _selectChoice(q, origIdx),

        ),

      );

      widgets.add(const SizedBox(height: 10));

    }

    return widgets;

  }



  Widget _buildChoiceTile(

    BuildContext context,

    ThemeData theme,

    Question q,

    int i,

    String letter, {

    VoidCallback? onTap,

  }) {

    final tokens = Theme.of(context).extension<RetainThemeTokens>() ?? RetainThemeTokens.light;

    final answered = _selected != null;

    final isSelected = _selected == i;

    final isCorrect = i == q.bonneReponseIndex;



    Color? borderColor;

    if (answered) {

      if (isCorrect) {

        borderColor = tokens.success;

      } else if (isSelected) {

        borderColor = tokens.error;

      }

    }



    return InkWell(

      onTap: answered ? null : (onTap ?? () => _selectChoice(q, i)),

      borderRadius: BorderRadius.circular(12),

      child: Container(

        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),

        decoration: BoxDecoration(

          color: theme.colorScheme.surface,

          borderRadius: BorderRadius.circular(12),

          border: Border.all(

            color: borderColor ?? theme.dividerColor.withValues(alpha: 0.35),

            width: borderColor != null ? 1.8 : 1,

          ),

        ),

        child: Row(

          children: [

            CircleAvatar(

              radius: 14,

              backgroundColor: theme.colorScheme.surfaceContainerHighest,

              child: Text(

                letter,

                style: theme.textTheme.labelMedium?.copyWith(

                  fontWeight: FontWeight.w700,

                ),

              ),

            ),

            const SizedBox(width: 12),

            Expanded(child: MathText(q.choix[i])),

          ],

        ),

      ),

    );

  }



  Widget _buildSummary(BuildContext context, ThemeData theme) {

    return Center(

      child: Padding(

        padding: const EdgeInsets.all(24),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Text(

              'Session terminée — Score : $_score / ${_questions.length}',

              textAlign: TextAlign.center,

              style: theme.textTheme.titleMedium?.copyWith(

                fontWeight: FontWeight.w700,

              ),

            ),

            const SizedBox(height: 16),

            if (_missed.isNotEmpty) ...[

              FilledButton.icon(

                onPressed: _startMissedReview,

                icon: const Icon(Icons.replay_rounded),

                label: Text('Revoir les ${_missed.length} erreurs'),

              ),

              const SizedBox(height: 10),

            ],

            OutlinedButton.icon(

              onPressed: _restartAll,

              icon: const Icon(Icons.refresh_rounded),

              label: const Text('Recommencer le pack'),

            ),

            const SizedBox(height: 10),

            TextButton(

              onPressed: () => Navigator.of(context).pop(),

              child: const Text('Retour à l\'accueil'),

            ),

          ],

        ),

      ),

    );

  }

}


String _formatMathText(String raw) {
  var s = raw;
  s = s.replaceAllMapped(RegExp(r'\\int_([^\s^]+)\^([^\s$]+)'), (m) => '∫_${m.group(1)}^${m.group(2)}');
  s = s.replaceAllMapped(RegExp(r'\\frac\{([^{}]+)\}\{([^{}]+)\}'), (m) => '(${m.group(1)})/(${m.group(2)})');
  s = s.replaceAll(r'\le', '≤');
  s = s.replaceAll(r'\ge', '≥');
  s = s.replaceAll(r'\ne', '≠');
  s = s.replaceAll(r'\times', '×');
  s = s.replaceAll(r'\cdot', '·');
  s = s.replaceAll(r'\infty', '∞');
  s = s.replaceAll(r'\to', '→');
  s = s.replaceAll(r'\mathbb{R}', 'ℝ');
  s = s.replaceAll(r'\mathbb{N}', 'ℕ');
  s = s.replaceAll(r'\mathbb{Z}', 'ℤ');
  s = s.replaceAll(r'\mathbb{Q}', 'ℚ');
  s = s.replaceAll(r'$$', '');
  s = s.replaceAll(r'$', '');
  s = s.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  return s.trim();
}

class _QuizSegmentedBar extends StatelessWidget {
  const _QuizSegmentedBar({
    required this.correct,
    required this.wrong,
    required this.total,
  });

  final int correct;
  final int wrong;
  final int total;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neutral = isDark ? const Color(0xFF2A3244) : const Color(0xFFE2E8F0);
    const green = Color(0xFF22C55E);
    const red = Color(0xFFEF4444);

    if (total <= 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(height: 6, color: neutral),
      );
    }

    final safeCorrect = correct.clamp(0, total);
    final safeWrong = wrong.clamp(0, (total - safeCorrect).clamp(0, total));
    final remaining = (total - safeCorrect - safeWrong).clamp(0, total);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 6,
        child: Row(
          children: [
            if (safeCorrect > 0) Expanded(flex: safeCorrect, child: Container(color: green)),
            if (safeWrong > 0) Expanded(flex: safeWrong, child: Container(color: red)),
            if (remaining > 0) Expanded(flex: remaining, child: Container(color: neutral)),
          ],
        ),
      ),
    );
  }
}


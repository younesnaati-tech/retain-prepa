import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'home_screen.dart';
import 'widgets/transfer_tab.dart';

class ChapterResetTarget {
  final String matiere;
  final String chapitre;
  final List<String> packIds;
  final int questionCount;
  final int? percent;

  const ChapterResetTarget({
    required this.matiere,
    required this.chapitre,
    required this.packIds,
    required this.questionCount,
    required this.percent,
  });
}

class SettingsScreen extends StatefulWidget {
  final List<PackSummary> packs;
  final Map<String, PackResult> results;
  final Set<String> missedQuestionIds;
  final List<ChapterResetTarget> chapters;
  final Future<void> Function(List<String> packIds, String matiere, String chapitre, {bool clearMissed}) onResetChapter;
  final Future<void> Function() onClearMissedOnly;
  final Future<void> Function() onResetAll;
  final String Function() exportProgressJson;
  final Future<void> Function(String rawJson) onImportProgressJson;
  final Future<void> Function(String rawJson)? onImportPackJson;
  final bool useBestScore;
  final ValueChanged<bool>? onToggleUseBestScore;
  final String initialManifestUrl;
  final VoidCallback? onPacksUpdated;
  final int hiddenPackCount;
  final Future<void> Function(List<String> packIds, {bool clearProgress})? onDeletePacks;
  final Future<void> Function()? onRestoreHiddenPacks;

  const SettingsScreen({
    super.key,
    required this.packs,
    required this.results,
    required this.missedQuestionIds,
    required this.chapters,
    required this.onResetChapter,
    required this.onClearMissedOnly,
    required this.onResetAll,
    required this.exportProgressJson,
    required this.onImportProgressJson,
    this.onImportPackJson,
    this.useBestScore = true,
    this.onToggleUseBestScore,
    this.initialManifestUrl = '',
    this.onPacksUpdated,
    this.hiddenPackCount = 0,
    this.onDeletePacks,
    this.onRestoreHiddenPacks,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final Set<String> _selectedKeys = {};
  final Set<String> _selectedPackIds = <String>{};
  bool _deleteAlsoProgress = true;
  late bool _useBestScore = widget.useBestScore;
  bool _clearMissedOnSelectiveReset = true;
  bool _busy = false;

  String _keyOf(ChapterResetTarget c) => '${c.matiere.toLowerCase()}::${c.chapitre.toLowerCase()}';

  Future<bool> _confirm(String title, String body) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer')),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _runBusy(Future<void> Function() fn, String snackMsg) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(snackMsg)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetSelected() async {
    if (_selectedKeys.isEmpty) return;
    final targets = widget.chapters.where((c) => _selectedKeys.contains(_keyOf(c))).toList();
    final ok = await _confirm(
      'Supprimer la sélection',
      'Réinitialiser ${targets.length} chapitre(s) sélectionné(s) ?',
    );
    if (!ok) return;

    await _runBusy(() async {
      for (final t in targets) {
        await widget.onResetChapter(
          t.packIds,
          t.matiere,
          t.chapitre,
          clearMissed: _clearMissedOnSelectiveReset,
        );
      }
      _selectedKeys.clear();
    }, 'Progression de la sélection supprimée.');
  }

  Future<void> _pickAndImportPackJson() async {
    if (widget.onImportPackJson == null || _busy) return;
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return;
    final file = files.first;
    final Uint8List bytes = await file.xFile.readAsBytes();
    if (bytes.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de lire le fichier JSON (fichier vide).')),
      );
      return;
    }
    try {
      final rawJson = utf8.decode(bytes);
      await _runBusy(() => widget.onImportPackJson!(rawJson), 'Pack JSON importe.');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import pack impossible : $e')),
      );
    }
  }
  Future<void> _openImportDialog() async {
    final controller = TextEditingController(text: widget.exportProgressJson());
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export / Import JSON'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: controller,
            maxLines: 10,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'Coller un JSON de progression...',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Importer'),
          ),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;
    try {
      jsonDecode(raw);
      await _runBusy(() => widget.onImportProgressJson(raw), 'Progression importée.');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('JSON invalide : import annulé.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalQuestions = widget.packs.fold<int>(0, (sum, p) => sum + p.questionCount);
    final completedResults = widget.results.values.length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Paramètres'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Réglages'),
              Tab(text: 'Transfert'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              title: const Text('Résumé des données'),
              trailing: widget.onImportPackJson == null
                  ? null
                  : FilledButton.tonalIcon(
                      onPressed: _busy ? null : _pickAndImportPackJson,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Importer pack'),
                    ),
              subtitle: Text(
                '${widget.packs.length} packs · $totalQuestions questions · $completedResults résultat(s) · ${widget.missedQuestionIds.length} en rattrapage',
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: SwitchListTile(
              value: _useBestScore,
              onChanged: widget.onToggleUseBestScore == null
                  ? null
                  : (v) {
                      setState(() => _useBestScore = v);
                      widget.onToggleUseBestScore!(v);
                    },
              title: const Text('Afficher le meilleur score'),
              subtitle: const Text('Désactiver pour afficher le dernier score enregistré'),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Actions globales', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.replay),
                  title: const Text('Réinitialiser le rattrapage uniquement'),
                  subtitle: Text('${widget.missedQuestionIds.length} question(s) ciblée(s)'),
                  enabled: !_busy && widget.missedQuestionIds.isNotEmpty,
                  onTap: () async {
                    final ok = await _confirm(
                      'Vider le rattrapage',
                      'Supprimer toutes les questions en attente de rattrapage ?',
                    );
                    if (!ok) return;
                    await _runBusy(widget.onClearMissedOnly, 'File de rattrapage vidée.');
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_forever),
                  title: const Text('Supprimer toute la progression'),
                  subtitle: const Text('Efface tous les scores et le rattrapage'),
                  enabled: !_busy && (widget.results.isNotEmpty || widget.missedQuestionIds.isNotEmpty),
                  onTap: () async {
                    final ok = await _confirm(
                      'Tout supprimer',
                      'Cette action efface définitivement toute votre progression.',
                    );
                    if (!ok) return;
                    await _runBusy(widget.onResetAll, 'Toute la progression a été supprimée.');
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.data_object),
                  title: const Text('Exporter / Importer la sauvegarde JSON'),
                  subtitle: const Text('Sauvegarder ou restaurer vos scores'),
                  enabled: !_busy,
                  onTap: _openImportDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Suppression sélective', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              FilledButton.tonal(
                onPressed: (!_busy && _selectedKeys.isNotEmpty) ? _resetSelected : null,
                child: Text('Supprimer (${_selectedKeys.length})'),
              ),
            ],
          ),
          SwitchListTile(
            value: _clearMissedOnSelectiveReset,
            onChanged: (v) => setState(() => _clearMissedOnSelectiveReset = v),
            title: const Text('Purger aussi les erreurs de rattrapage du chapitre'),
            contentPadding: EdgeInsets.zero,
          ),
          for (final c in widget.chapters) ...[
            Builder(
              builder: (_) {
                final k = _keyOf(c);
                final checked = _selectedKeys.contains(k);
                final pctLabel = c.percent == null ? 'Non commencé' : '${c.percent} %';
                return CheckboxListTile(
                  value: checked,
                  onChanged: _busy
                      ? null
                      : (v) {
                          setState(() {
                            if (v == true) {
                              _selectedKeys.add(k);
                            } else {
                              _selectedKeys.remove(k);
                            }
                          });
                        },
                  title: Text('${c.matiere} · ${c.chapitre}'),
                  subtitle: Text('${c.questionCount} Q · $pctLabel'),
                );
              },
            ),
          ],
          const SizedBox(height: 16),
          if (widget.onDeletePacks != null && widget.packs.isNotEmpty) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Masquer des packs (QCM au choix)'),
                subtitle: Text(
                  widget.hiddenPackCount > 0
                      ? '${widget.packs.length} visibles · ${widget.hiddenPackCount} masqué(s)'
                      : '${widget.packs.length} pack(s) disponible(s)',
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: CheckboxListTile(
                                value: _deleteAlsoProgress,
                                dense: true,
                                controlAffinity: ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Effacer la progression liée'),
                                onChanged: (v) => setState(() => _deleteAlsoProgress = v ?? true),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() {
                                  if (_selectedPackIds.length == widget.packs.length) {
                                    _selectedPackIds.clear();
                                  } else {
                                    _selectedPackIds
                                      ..clear()
                                      ..addAll(widget.packs.map((p) => p.packId));
                                  }
                                });
                              },
                              child: Text(
                                _selectedPackIds.length == widget.packs.length
                                    ? 'Aucun'
                                    : 'Tout',
                              ),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: widget.packs.length,
                            itemBuilder: (_, idx) {
                              final p = widget.packs[idx];
                              final checked = _selectedPackIds.contains(p.packId);
                              return CheckboxListTile(
                                value: checked,
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(' · '),
                                subtitle: Text(' Q · '),
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selectedPackIds.add(p.packId);
                                    } else {
                                      _selectedPackIds.remove(p.packId);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.visibility_off),
                              label: Text('Masquer ()'),
                              onPressed: (_busy || _selectedPackIds.isEmpty)
                                  ? null
                                  : () async {
                                      final ok = await _confirm(
                                        'Masquer des packs',
                                        'Masquer  pack(s) sélectionné(s) ?',
                                      );
                                      if (!ok) return;
                                      final ids = _selectedPackIds.toList();
                                      await _runBusy(
                                        () => widget.onDeletePacks!(ids, clearProgress: _deleteAlsoProgress),
                                        ' pack(s) masqué(s).',
                                      );
                                      if (mounted) setState(() => _selectedPackIds.clear());
                                    },
                            ),
                            if (widget.hiddenPackCount > 0 && widget.onRestoreHiddenPacks != null)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.restore),
                                label: Text('Restaurer ()'),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        await _runBusy(
                                          widget.onRestoreHiddenPacks!,
                                          'Packs masqués restaurés.',
                                        );
                                      },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ],
        ],
            ),
            TransferTab(
              initialManifestUrl: widget.initialManifestUrl,
              onPacksUpdated: widget.onPacksUpdated,
            ),
          ],
        ),
      ),
    );
  }
}












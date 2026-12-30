import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../services/pack_transfer_service.dart';

class TransferTab extends StatefulWidget {
final String initialManifestUrl;
final VoidCallback? onPacksUpdated;

const TransferTab({
super.key,
this.initialManifestUrl = PackTransferService.defaultManifestUrl,
this.onPacksUpdated,
});

@override
State<TransferTab> createState() => _TransferTabState();
}

class _TransferTabState extends State<TransferTab> {
late final TextEditingController _urlController;
bool _isSyncing = false;
String _status = 'Pret pour la synchronisation OTA des packs.';

@override
void initState() {
super.initState();
final rawSeed = widget.initialManifestUrl.trim();
final isLocal = rawSeed.contains('127.0.0.1') || rawSeed.contains('localhost');
final seedUrl = (rawSeed.isEmpty || isLocal)
    ? PackTransferService.defaultManifestUrl
    : rawSeed;
_urlController = TextEditingController(text: seedUrl);
}

@override
void dispose() {
_urlController.dispose();
super.dispose();
}

Future<void> _sync() async {
final raw = _urlController.text.trim();
final uri = Uri.tryParse(raw);
if (uri == null || !uri.hasScheme) {
  setState(() => _status = 'URL de manifeste invalide.');
  return;
}

setState(() {
  _isSyncing = true;
  _status = 'Verification du manifeste...';
});

try {
  final service = PackTransferService(uri);
  final updated = await service.syncPacks(
    onProgress: (msg) {
      if (mounted) setState(() => _status = msg);
    },
  );
  if (!mounted) return;
  setState(() => _status = 'Synchronisation terminee ($updated pack(s) mis a jour).');
  widget.onPacksUpdated?.call();
} catch (e) {
  if (!mounted) return;
  setState(() => _status = 'Erreur : $e');
} finally {
  if (mounted) setState(() => _isSyncing = false);
}
}

@override
Widget build(BuildContext context) {
return ListView(
  padding: const EdgeInsets.all(16),
  children: [
    if (kIsWeb) ...[
      const Card(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Synchronisation OTA indisponible sur le Web : utilisez l\'onglet Réglages pour importer un pack JSON local.',
          ),
        ),
      ),
      const SizedBox(height: 16),
    ] else ...[
      TextField(
        controller: _urlController,
        enabled: !_isSyncing,
        decoration: const InputDecoration(
          labelText: 'URL du manifest.json',
          hintText: PackTransferService.defaultManifestUrl,
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _isSyncing ? null : _sync,
        icon: _isSyncing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.sync),
        label: Text(_isSyncing ? 'Synchronisation...' : 'Synchroniser les packs'),
      ),
      const SizedBox(height: 16),
      Text(_status),
    ],
    const SizedBox(height: 24),
    const Text(
      'Note : seuls les packs JSON sont mis a jour en OTA. '
      'Les changements de code ou de signature APK necessitent une installation manuelle.',
      style: TextStyle(fontSize: 12),
    ),
  ],
);
}
}

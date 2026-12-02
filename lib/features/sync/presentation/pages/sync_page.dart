import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/ledger/refresh_all.dart';
import '../../../../core/utils/app_error_message.dart';
import '../../../../core/utils/external_activity_guard.dart';
import '../../../../core/utils/file_encryption.dart';
import '../../../backup/presentation/providers/backup_providers.dart';
import '../../../../core/navigation/app_back_button.dart';
import '../../../../core/widgets/panel.dart';
import '../../../../core/widgets/two_columns.dart';
import '../../../../core/navigation/app_menu_button.dart';
import '../providers/sync_providers.dart';
import 'package:intl/intl.dart';

class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key});

  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  final _ipController = TextEditingController();
  final _pinController = TextEditingController();
  bool _searching = false;
  bool _searchDone = false;
  List<String> _found = const [];
  bool _fileBusy = false;

  @override
  void dispose() {
    _ipController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncControllerProvider);
    final controller = ref.read(syncControllerProvider.notifier);

    final note = <Widget>[
          Card(
            color: Colors.amber.withValues(alpha: 0.15),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Par défaut, la synchronisation FUSIONNE les données des deux appareils : '
                      'rien n\'est perdu d\'un côté ni de l\'autre. Le remplacement complet reste '
                      'possible mais demande une confirmation. Une copie de sécurité est toujours '
                      'faite avant.\n\n'
                      'Le partage Wi-Fi n\'est actif que 10 minutes et n\'est pas chiffré : '
                      'utilise-le sur un Wi-Fi de confiance (domicile, bureau). Sur un réseau '
                      'public, préfère le transfert par fichier chiffré (section 3).',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
    ];
    final section1 = <Widget>[
          Text('1. Partager les données de cet appareil', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            'Utilise cette option sur l\'appareil qui a les données à jour.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (syncState.status == SyncStatus.serverRunning) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.wifi_tethering, color: Colors.green),
                        SizedBox(width: 8),
                        Text('Partage actif', style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Sur l\'autre appareil, saisis cette adresse :'),
                    const SizedBox(height: 8),
                    SelectableText(
                      syncState.serverIpAddress ?? 'Adresse introuvable',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    const Text('...et ce code (ne le communique qu\'à cet appareil) :'),
                    const SizedBox(height: 8),
                    SelectableText(
                      syncState.serverPin ?? '----',
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 4),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: controller.stopServer,
                      icon: const Icon(Icons.stop),
                      label: const Text('Arrêter le partage'),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: () => controller.startServer(),
              icon: const Icon(Icons.wifi_tethering),
              label: const Text('Démarrer le partage'),
            ),
          ],

    ];
    final section2 = <Widget>[
          Text('2. Recevoir les données d\'un autre appareil', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            'Utilise cette option sur l\'appareil à mettre à jour. '
            'Tu choisiras ensuite de fusionner (recommandé) ou de remplacer.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _searching ? null : _search,
            icon: _searching
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.travel_explore),
            label: Text(_searching ? 'Recherche en cours…' : 'Rechercher les appareils sur le Wi-Fi'),
          ),
          if (_searchDone && _found.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Aucun appareil trouvé. Vérifie que le partage est démarré sur l\'autre appareil, '
                'que les deux sont sur le même Wi-Fi (pare-feu Windows : autorise l\'application), '
                'ou saisis l\'adresse à la main.',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
            ),
          if (_found.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final ip in _found)
                    ChoiceChip(
                      avatar: const Icon(Icons.devices, size: 18),
                      label: Text(ip),
                      selected: _ipController.text.trim() == ip,
                      onSelected: (_) => setState(() => _ipController.text = ip),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _ipController,
            decoration: const InputDecoration(
              labelText: 'Adresse de l\'autre appareil',
              hintText: 'ex: 192.168.1.25',
              border: OutlineInputBorder(),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pinController,
            decoration: const InputDecoration(
              labelText: 'Code affiché sur l\'autre appareil',
              hintText: 'ex: 042712',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.number,
            maxLength: 6,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (syncState.status == SyncStatus.connecting || syncState.status == SyncStatus.syncing)
                ? null
                : () => _confirmAndSync(context, controller),
            icon: const Icon(Icons.download),
            label: const Text('Recevoir les données'),
          ),

    ];
    final section3 = <Widget>[
          Text('3. Transfert par fichier chiffré', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            'Sans réseau commun : exporte un fichier protégé par mot de passe, envoie-le toi-même '
            '(WhatsApp, e-mail, Drive…), puis importe-le sur l\'autre appareil. '
            'L\'import fusionne toujours : rien n\'est écrasé.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _fileBusy ? null : _exportFile,
                icon: const Icon(Icons.upload_file),
                label: const Text('Exporter un fichier'),
              ),
              OutlinedButton.icon(
                onPressed: _fileBusy ? null : _importFile,
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('Importer et fusionner'),
              ),
            ],
          ),
          if (_fileBusy)
            const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),

    ];
    final status = <Widget>[
          if (syncState.status == SyncStatus.connecting) ...[
            const _StatusCard(
              icon: Icons.search,
              color: Colors.blue,
              message: 'Recherche de l\'appareil...',
              loading: true,
            ),
          ] else if (syncState.status == SyncStatus.syncing) ...[
            const _StatusCard(
              icon: Icons.sync,
              color: Colors.blue,
              message: 'Synchronisation en cours, ne ferme pas l\'application...',
              loading: true,
            ),
          ] else if (syncState.status == SyncStatus.success) ...[
            _StatusCard(
              icon: Icons.check_circle,
              color: Colors.green,
              message: syncState.mergeSummary == null
                  ? 'Synchronisation réussie ! Redémarre l\'application pour voir les nouvelles données.'
                  : 'Fusion réussie ! ${_summarize(syncState.mergeSummary!)}',
              loading: false,
              onDismiss: controller.reset,
            ),
          ] else if (syncState.status == SyncStatus.error) ...[
            _StatusCard(
              icon: Icons.error_outline,
              color: Colors.red,
              message: syncState.errorMessage ?? 'Une erreur est survenue.',
              loading: false,
              onDismiss: controller.reset,
            ),
          ],
    ];

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Synchronisation Wi-Fi'),
        actions: const [AppMenuButton()],
      ),
      body: isDesktopLayout
          // Windows : deux colonnes compactes.
          ? CompactTheme(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  ...note,
                  const SizedBox(height: 10),
                  ...status,
                  const SizedBox(height: 10),
                  TwoColumns(gap: 10, children: [
              Panel(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: section1),
              ),
              Panel(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: section2),
              ),
              Panel(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: section3),
              ),
                  ]),
                ],
              ),
            )
          // Téléphone : affichage d'origine, une colonne.
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ...note,
                const SizedBox(height: 24),
                ...section1,
                const SizedBox(height: 32),
                const Divider(),
                const SizedBox(height: 24),
                ...section2,
                const SizedBox(height: 32),
                const Divider(),
                const SizedBox(height: 24),
                ...section3,
                const SizedBox(height: 24),
                ...status,
              ],
            ),
    );
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _searchDone = false;
    });
    List<String> found = const [];
    try {
      found = await ref.read(syncClientServiceProvider).discover();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searchDone = true;
      _found = found;
      if (found.length == 1) _ipController.text = found.first;
    });
  }

  Future<String?> _askPassword(String title, {bool confirm = false}) {
    final controller = TextEditingController();
    final confirmController = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Mot de passe (4 caractères minimum)'),
            ),
            if (confirm)
              TextField(
                controller: confirmController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Confirmer le mot de passe'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final pw = controller.text.trim();
              if (pw.length < 4 || (confirm && pw != confirmController.text.trim())) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(
                  content: Text(pw.length < 4
                      ? 'Le mot de passe doit faire au moins 4 caractères.'
                      : 'Les deux mots de passe ne sont pas identiques.'),
                ));
                return;
              }
              Navigator.of(dialogContext).pop(pw);
            },
            child: const Text('Valider'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportFile() async {
    final password = await _askPassword('Protéger le fichier', confirm: true);
    if (password == null || !mounted) return;
    setState(() => _fileBusy = true);
    try {
      await ref.read(backupServiceProvider).exportBackup(password: password);
      ref.invalidate(lastExportDateProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Fichier chiffré prêt. Retiens bien le mot de passe : il sera demandé à l\'import.'),
        ));
      }
    } catch (e) {
      if (mounted) AppErrorMessage.showSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _fileBusy = false);
    }
  }

  Future<void> _importFile() async {
    final picked = await ExternalActivityGuard.run(() => FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['enc', 'db'],
          dialogTitle: 'Choisir le fichier exporté par l\'autre appareil',
        ));
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    setState(() => _fileBusy = true);
    try {
      Uint8List bytes = await File(path).readAsBytes();
      if (path.toLowerCase().endsWith('.enc')) {
        setState(() => _fileBusy = false);
        final password = await _askPassword('Mot de passe du fichier');
        if (password == null || !mounted) return;
        setState(() => _fileBusy = true);
        bytes = FileEncryption.decryptBytes(bytes, password);
      }
      final added = await ref
          .read(syncClientServiceProvider)
          .mergeFromBytes(bytes, ref.read(appDatabaseProvider), source: 'fichier');
      ref.invalidate(appDatabaseProvider);
      refreshEverythingWith(ref.invalidate);
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Fusion réussie'),
          content: Text(_summarize(added)),
          actions: [
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('OK')),
          ],
        ),
      );
    } on FileEncryptionException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) AppErrorMessage.showSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _fileBusy = false);
    }
  }

  String _summarize(Map<String, int> added) {
    const labels = {
      'transactions': 'transaction(s)',
      'debt_payments': 'paiement(s) de dette',
      'savings_transactions': 'mouvement(s) d\'épargne',
      'credit_installments': 'échéance(s) de crédit',
      'accounts': 'compte(s)',
      'debts': 'dette(s)/créance(s)',
      'credits': 'crédit(s)',
      'savings': 'épargne(s)',
      'patrimoine_items': 'bien(s)',
      'budgets': 'budget(s)',
      'recurring_transactions': 'récurrence(s)',
      'categories': 'catégorie(s)',
      'business_entities': 'entité(s)',
    };
    final parts = <String>[];
    for (final entry in added.entries) {
      if (entry.value <= 0) continue;
      parts.add('${entry.value} ${labels[entry.key] ?? entry.key}');
    }
    return parts.isEmpty
        ? 'Aucune nouveauté à ajouter, tout était déjà à jour.'
        : '${parts.join(', ')} ajouté(e)s.';
  }

  Future<void> _confirmAndSync(BuildContext context, SyncController controller) async {
    final ip = _ipController.text.trim();
    final pin = _pinController.text.trim();
    if (ip.isEmpty) return;
    if (pin.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saisis le code à 6 chiffres affiché sur l\'autre appareil.')),
      );
      return;
    }

    // Compare les dates de dernière modification : si CET appareil est plus
    // à jour que l'autre, on prévient explicitement (risque de perdre des
    // saisies récentes, la synchronisation étant un remplacement complet).
    final client = ref.read(syncClientServiceProvider);
    final remoteModified = await client.fetchRemoteModified(ip);
    final localModified = await client.localModified();
    if (!mounted) return;
    final fmt = DateFormat('dd/MM/yyyy HH:mm');
    final localIsNewer =
        remoteModified != null && localModified != null && localModified.isAfter(remoteModified);
    final warning = localIsNewer
        ? '\n\n⚠️ Les données de cet appareil sont plus récentes '
            '(${fmt.format(localModified)}) que celles de l\'autre appareil '
            '(${fmt.format(remoteModified)}). Avec la fusion, rien n\'est perdu ici ; '
            'avec le remplacement complet, tu perdrais les saisies faites ici depuis.'
        : '';

    final mode = await showDialog<SyncMode>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Comment synchroniser ?'),
        content: Text(
          'Avec l\'appareil à l\'adresse $ip :\n\n'
          '• Fusionner (recommandé) : combine les données des deux appareils, '
          'rien n\'est perdu d\'un côté ni de l\'autre. Demande que les deux appareils '
          'aient la même version de l\'app.\n\n'
          '• Remplacer : efface toutes les données de CET appareil et les remplace '
          'par celles de l\'autre.\n\n'
          'Une copie de sécurité de tes données actuelles est conservée avant, quel '
          'que soit le choix.$warning',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(SyncMode.replace),
            child: const Text('Remplacer mes données', style: TextStyle(color: Colors.red)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(SyncMode.merge),
            child: const Text('Fusionner'),
          ),
        ],
      ),
    );

    if (mode != null) {
      await controller.syncFromServer(ip, pin, mode: mode);
    }
  }
}

class _StatusCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String message;
  final bool loading;
  final VoidCallback? onDismiss;

  const _StatusCard({
    required this.icon,
    required this.color,
    required this.message,
    required this.loading,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color.withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (loading)
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
            if (onDismiss != null)
              IconButton(icon: const Icon(Icons.close), onPressed: onDismiss),
          ],
        ),
      ),
    );
  }
}

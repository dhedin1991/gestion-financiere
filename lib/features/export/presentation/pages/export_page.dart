import '../../../../core/widgets/two_columns.dart';
import '../../../../core/widgets/panel.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/navigation/app_back_button.dart';
import '../../../../core/navigation/app_menu_button.dart';
import '../../../../core/utils/app_error_message.dart';
import '../../../accounts/presentation/providers/account_providers.dart';
import '../../../categories/presentation/providers/category_providers.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../providers/export_providers.dart';
import '../../../../core/utils/external_activity_guard.dart';

enum _Period { moisEnCours, trenteJours, tout, personnalise }

/// Écran permettant d'exporter les transactions en CSV ou PDF, sur une
/// période choisie (mois en cours, 30 derniers jours, tout, ou plage
/// personnalisée).
class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  _Period _period = _Period.moisEnCours;
  DateTimeRange? _customRange;
  bool _exporting = false;
  bool _protectWithPassword = false;
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?) _resolveRange() {
    final now = DateTime.now();
    switch (_period) {
      case _Period.moisEnCours:
        return (DateTime(now.year, now.month, 1), now);
      case _Period.trenteJours:
        return (now.subtract(const Duration(days: 30)), now);
      case _Period.tout:
        return (null, null);
      case _Period.personnalise:
        return (_customRange?.start, _customRange?.end);
    }
  }

  Future<void> _pickCustomRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
      initialDateRange: _customRange,
      locale: const Locale('fr', 'FR'),
    );
    if (range != null) {
      setState(() {
        _customRange = range;
        _period = _Period.personnalise;
      });
    }
  }

  Future<void> _export({required bool asPdf}) async {
    if (_protectWithPassword && _passwordController.text.trim().length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Le mot de passe doit faire au moins 4 caractères.')),
      );
      return;
    }
    final password = _protectWithPassword ? _passwordController.text.trim() : null;

    setState(() => _exporting = true);
    try {
      final (from, to) = _resolveRange();
      final repository = ref.read(transactionRepositoryProvider);
      final transactions = await repository.getTransactions(
        from: from,
        to: to,
        limit: 100000,
      );

      if (transactions.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Aucune transaction sur cette période.')),
          );
        }
        return;
      }

      final accounts = await ref.read(allAccountsIncludingArchivedProvider.future);
      final categories = await ref.read(allCategoriesProvider.future);
      final service = ref.read(statementExportServiceProvider);

      if (asPdf) {
        await service.exportPdf(
          transactions: transactions,
          accounts: accounts,
          categories: categories,
          periodFrom: from,
          periodTo: to,
          password: password,
        );
      } else {
        await service.exportCsv(
          transactions: transactions,
          accounts: accounts,
          categories: categories,
          password: password,
        );
      }
    } catch (e) {
      if (mounted) {
        AppErrorMessage.showSnackBar(context, e);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _importCsv() async {
    final result = await ExternalActivityGuard.run(() => FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      dialogTitle: 'Choisir un fichier CSV à importer',
    ));
    if (result == null || result.files.single.path == null) return;

    setState(() => _exporting = true);
    try {
      final accounts = await ref.read(allAccountsIncludingArchivedProvider.future);
      final categories = await ref.read(allCategoriesProvider.future);
      final service = ref.read(statementImportServiceProvider);

      final importResult = await service.importCsv(
        file: File(result.files.single.path!),
        accounts: accounts,
        categories: categories,
      );

      if (mounted) {
        showDialog(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Import terminé'),
            content: Text(
              '${importResult.imported} transaction(s) importée(s), '
              '${importResult.skipped} ignorée(s).'
              '${importResult.errors.isNotEmpty ? '\n\n${importResult.errors.take(5).join('\n')}' : ''}',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('OK')),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppErrorMessage.showSnackBar(context, e);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _periodLabel(_Period p) {
    switch (p) {
      case _Period.moisEnCours:
        return 'Mois en cours';
      case _Period.trenteJours:
        return '30 derniers jours';
      case _Period.tout:
        return 'Toutes les transactions';
      case _Period.personnalise:
        if (_customRange == null) return 'Période personnalisée';
        final fmt = DateFormat('dd/MM/yyyy');
        return '${fmt.format(_customRange!.start)} → ${fmt.format(_customRange!.end)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Exporter mes données'),
        actions: const [AppMenuButton()],
      ),
      body: isDesktopLayout
          // Windows : deux colonnes compactes.
          ? CompactTheme(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            TwoColumns(gap: 10, children: [
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Période', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  ...[_Period.moisEnCours, _Period.trenteJours, _Period.tout].map(
                    (p) => RadioListTile<_Period>(
                      value: p,
                      groupValue: _period,
                      title: Text(_periodLabel(p)),
                      onChanged: (v) => setState(() => _period = v!),
                    ),
                  ),
                  RadioListTile<_Period>(
                    value: _Period.personnalise,
                    groupValue: _period,
                    title: Text(_periodLabel(_Period.personnalise)),
                    onChanged: (_) => _pickCustomRange(),
                  ),
                ]),
              ),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Format', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  CheckboxListTile(
                    value: _protectWithPassword,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Protéger par mot de passe'),
                    subtitle: const Text(
                      'Fichier chiffré (.enc), à déchiffrer dans l\'app (Sauvegarde > Déchiffrer un fichier).',
                      style: TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) => setState(() => _protectWithPassword = v ?? false),
                  ),
                  if (_protectWithPassword) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Mot de passe (au moins 4 caractères)'),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (_exporting)
                    const Center(child: Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    ))
                  else ...[
                    FilledButton.icon(
                      onPressed: () => _export(asPdf: true),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Exporter en PDF (relevé imprimable)'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _export(asPdf: false),
                      icon: const Icon(Icons.table_chart_outlined),
                      label: const Text('Exporter en CSV (pour tableur / comptable)'),
                    ),
                  ],
                ]),
              ),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Import', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  const Text(
                    'Importe des transactions depuis un fichier CSV au même format que l\'export '
                    '(les comptes et catégories doivent déjà exister dans l\'app).',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _exporting ? null : _importCsv,
                    icon: const Icon(Icons.file_upload_outlined),
                    label: const Text('Importer depuis un CSV'),
                  ),
                ]),
              ),
            ]),
          ],
        ),
      )
          // Téléphone : affichage d'origine, une colonne.
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Période', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...[_Period.moisEnCours, _Period.trenteJours, _Period.tout].map(
            (p) => RadioListTile<_Period>(
              value: p,
              groupValue: _period,
              title: Text(_periodLabel(p)),
              onChanged: (v) => setState(() => _period = v!),
            ),
          ),
          RadioListTile<_Period>(
            value: _Period.personnalise,
            groupValue: _period,
            title: Text(_periodLabel(_Period.personnalise)),
            onChanged: (_) => _pickCustomRange(),
          ),
          const SizedBox(height: 24),
          Text('Format', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _protectWithPassword,
            contentPadding: EdgeInsets.zero,
            title: const Text('Protéger par mot de passe'),
            subtitle: const Text(
              'Fichier chiffré (.enc), à déchiffrer dans l\'app (Sauvegarde > Déchiffrer un fichier).',
              style: TextStyle(fontSize: 12),
            ),
            onChanged: (v) => setState(() => _protectWithPassword = v ?? false),
          ),
          if (_protectWithPassword) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe (au moins 4 caractères)'),
            ),
          ],
          const SizedBox(height: 12),
          if (_exporting)
            const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          else ...[
            FilledButton.icon(
              onPressed: () => _export(asPdf: true),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Exporter en PDF (relevé imprimable)'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _export(asPdf: false),
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Exporter en CSV (pour tableur / comptable)'),
            ),
            const SizedBox(height: 24),
            Text('Import', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'Importe des transactions depuis un fichier CSV au même format que l\'export '
              '(les comptes et catégories doivent déjà exister dans l\'app).',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _importCsv,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Importer depuis un CSV'),
            ),
          ],
        ],
      ),
    );
  }
}

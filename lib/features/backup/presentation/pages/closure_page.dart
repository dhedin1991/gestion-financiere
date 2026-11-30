import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/ledger/ledger_guard.dart';
import '../../../../core/navigation/app_back_button.dart';

/// Clôture de période : plus aucune opération datée jusqu'à ce jour ne peut
/// être créée, modifiée ou supprimée, tant que la période n'est pas rouverte.
class ClosurePage extends ConsumerStatefulWidget {
  const ClosurePage({super.key});

  @override
  ConsumerState<ClosurePage> createState() => _ClosurePageState();
}

class _ClosurePageState extends ConsumerState<ClosurePage> {
  DateTime? _until;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await ref.read(appDatabaseProvider).database;
    final d = await LedgerGuard.closedUntil(db);
    if (mounted) setState(() {
      _until = d;
      _loaded = true;
    });
  }

  Future<void> _set(DateTime? d) async {
    final db = await ref.read(appDatabaseProvider).database;
    await LedgerGuard.setClosedUntil(db, d);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd/MM/yyyy');
    final now = DateTime.now();
    final endLastMonth = DateTime(now.year, now.month, 0);
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(), title: const Text('Clôture de période')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(_until == null ? Icons.lock_open_outlined : Icons.lock_clock),
                    title: Text(_until == null
                        ? 'Aucune période clôturée'
                        : 'Clôturé jusqu’au ${fmt.format(_until!)}'),
                    subtitle: const Text(
                      'Une période clôturée protège tes mois déjà vérifiés : plus aucune opération '
                      'de ces dates ne peut être ajoutée, modifiée ni supprimée (par erreur ou par un paiement automatique).',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.lock_clock),
                  label: Text('Clôturer jusqu’à fin du mois dernier (${fmt.format(endLastMonth)})'),
                  onPressed: () => _set(endLastMonth),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event),
                  label: const Text('Choisir une autre date de clôture'),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _until ?? endLastMonth,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(now.year + 1, 12, 31),
                    );
                    if (d != null) await _set(d);
                  },
                ),
                if (_until != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    icon: const Icon(Icons.lock_open),
                    label: const Text('Rouvrir toutes les périodes'),
                    onPressed: () => _set(null),
                  ),
                ],
              ],
            ),
    );
  }
}

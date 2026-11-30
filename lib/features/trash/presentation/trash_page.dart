import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/navigation/app_back_button.dart';
import '../../../core/navigation/app_menu_button.dart';
import '../../../core/utils/app_error_message.dart';
import '../../transactions/presentation/providers/transaction_providers.dart';
import '../trash_service.dart';

/// Corbeille : opérations supprimées, restaurables pendant 30 jours.
class TrashPage extends ConsumerStatefulWidget {
  const TrashPage({super.key});

  @override
  ConsumerState<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends ConsumerState<TrashPage> {
  late Future<List<TrashItem>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<TrashItem>> _load() async {
    final db = await ref.read(appDatabaseProvider).database;
    return TrashService.list(db);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _restore(TrashItem item) async {
    try {
      final db = await ref.read(appDatabaseProvider).database;
      await TrashService.restore(db, item);
      ref.read(transactionActionsProvider).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Opération restaurée')));
      }
    } catch (e) {
      if (mounted) AppErrorMessage.showSnackBar(context, e);
    }
    _reload();
  }

  Future<void> _empty() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Vider la corbeille ?'),
        content: const Text('Les opérations supprimées ne pourront plus être restaurées.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Vider')),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(appDatabaseProvider).database;
    await TrashService.empty(db);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd/MM/yyyy HH:mm');
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Corbeille'),
        actions: [
          IconButton(icon: const Icon(Icons.delete_sweep_outlined), tooltip: 'Vider', onPressed: _empty),
          const AppMenuButton(),
        ],
      ),
      body: FutureBuilder<List<TrashItem>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data ?? const <TrashItem>[];
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'La corbeille est vide.\nLes opérations supprimées y restent 30 jours.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, i) {
              final t = items[i];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(t.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('Supprimée le ${fmt.format(t.deletedAt)}'),
                  trailing: TextButton(onPressed: () => _restore(t), child: const Text('Restaurer')),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

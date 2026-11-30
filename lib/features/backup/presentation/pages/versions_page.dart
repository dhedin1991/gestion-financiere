import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/navigation/app_back_button.dart';
import '../../../../core/utils/app_error_message.dart';
import '../../data/version_history_service.dart';
import '../providers/backup_providers.dart';

/// Versions automatiques de la base : retour en arrière en un clic.
class VersionsPage extends ConsumerStatefulWidget {
  const VersionsPage({super.key});

  @override
  ConsumerState<VersionsPage> createState() => _VersionsPageState();
}

class _VersionsPageState extends ConsumerState<VersionsPage> {
  late Future<List<DbVersion>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = VersionHistoryService.listVersions();
  }

  Future<void> _restore(DbVersion v) async {
    final when = DateFormat('dd/MM/yyyy à HH:mm:ss').format(v.time);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Revenir à cette version ?'),
        content: Text(
          'Tes données seront remplacées par celles du $when.\n\n'
          'Une copie de l’état actuel est faite juste avant : rien n’est définitif.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restaurer')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final appDatabase = ref.read(appDatabaseProvider);
    try {
      // Copie de l'état actuel avant de revenir en arrière.
      await VersionHistoryService.snapshotNow(appDatabase);
      await appDatabase.close();
      await ref.read(backupServiceProvider).restoreDecryptedDbFile(File(v.file.path));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Version restaurée. Redémarre l’app pour l’appliquer.')),
        );
      }
    } catch (e) {
      if (mounted) AppErrorMessage.showSnackBar(context, e);
    } finally {
      ref.invalidate(appDatabaseProvider);
      if (mounted) {
        setState(() {
          _busy = false;
          _future = VersionHistoryService.listVersions();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('EEEE dd/MM/yyyy · HH:mm:ss', 'fr_FR');
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(), title: const Text('Versions précédentes')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : FutureBuilder<List<DbVersion>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data ?? const <DbVersion>[];
                if (items.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Aucune version pour le moment.\nUne copie est prise automatiquement quelques secondes après chaque opération.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Copies automatiques : 20 dernières des dernières 24 h, puis une par jour pendant 30 jours. '
                          'Elles restent sur cet appareil : pense aussi à exporter vers Drive ou une clé USB.',
                          style: TextStyle(fontSize: 12),
                        ),
                      );
                    }
                    final v = items[i - 1];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.history),
                        title: Text(fmt.format(v.time)),
                        subtitle: FutureBuilder<int?>(
                          future: VersionHistoryService.countOperations(v.file),
                          builder: (context, s) {
                            final n = s.data;
                            final size = '${(v.sizeBytes / 1024).round()} Ko';
                            return Text(n == null ? size : '$n opérations · $size');
                          },
                        ),
                        trailing: TextButton(onPressed: () => _restore(v), child: const Text('Restaurer')),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

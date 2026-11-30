import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_logger.dart';

/// Une version restaurable de la base (copie prise après un changement).
class DbVersion {
  final File file;
  final DateTime time;
  final int sizeBytes;
  const DbVersion(this.file, this.time, this.sizeBytes);
}

/// Historique de versions : une copie légère de la base est prise
/// automatiquement quelques secondes après chaque changement (saisie,
/// modification, suppression). Conservation : les [keepRecent] dernières
/// copies des dernières 24 h, puis une copie par jour pendant [keepDays] jours.
///
/// Ces copies vivent dans le dossier de l'app : elles protègent des erreurs de
/// saisie et des bugs, PAS de la perte du téléphone ou d'une désinstallation
/// (pour cela, l'export vers Drive/WhatsApp/clé USB reste nécessaire).
class VersionHistoryService {
  static const prefix = 'version_';
  static const keepRecent = 20;
  static const keepDays = 30;
  static const debounce = Duration(seconds: 5);

  static Timer? _timer;

  /// À appeler après toute modification : regroupe les rafales en une copie.
  static void scheduleSnapshot(AppDatabase db) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return; // pas de minuteur en test
    _timer?.cancel();
    _timer = Timer(debounce, () => snapshotNow(db));
  }

  /// Prend une copie immédiatement. Ne lève jamais d'exception.
  static Future<void> snapshotNow(AppDatabase db, {DateTime? now}) async {
    try {
      final database = await db.database;
      try {
        // Intègre le journal (WAL) dans le fichier principal avant la copie.
        await database.rawQuery('PRAGMA wal_checkpoint(FULL)');
      } catch (_) {}
      final dir = await getApplicationDocumentsDirectory();
      final dbFile = File(p.join(dir.path, 'gestion_financiere.db'));
      if (!await dbFile.exists()) return;
      final t = now ?? DateTime.now();
      final stamp = t.toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      await dbFile.copy(p.join(dir.path, '$prefix$stamp.db'));
      await prune(dir, now: t);
    } catch (e, st) {
      AppLogger.error('Copie de version impossible', name: 'version_history', error: e, stackTrace: st);
    }
  }

  /// Fichiers à supprimer parmi [times] (du plus récent au plus ancien).
  /// Pure : testable sans disque.
  static Set<int> indexesToDelete(List<DateTime> times, DateTime now) {
    final remove = <int>{};
    final seenDays = <String>{};
    var recentKept = 0;
    for (var i = 0; i < times.length; i++) {
      final t = times[i];
      final age = now.difference(t);
      if (age < const Duration(hours: 24) && recentKept < keepRecent) {
        recentKept++;
        seenDays.add('${t.year}-${t.month}-${t.day}');
        continue;
      }
      if (age > const Duration(days: keepDays)) {
        remove.add(i);
        continue;
      }
      final day = '${t.year}-${t.month}-${t.day}';
      if (seenDays.add(day)) continue; // la plus récente de ce jour
      remove.add(i);
    }
    return remove;
  }

  static Future<void> prune(Directory dir, {DateTime? now}) async {
    try {
      final versions = await listVersions(dir: dir);
      final del = indexesToDelete(versions.map((v) => v.time).toList(), now ?? DateTime.now());
      for (final i in del) {
        try {
          await versions[i].file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Versions disponibles, de la plus récente à la plus ancienne.
  static Future<List<DbVersion>> listVersions({Directory? dir}) async {
    final d = dir ?? await getApplicationDocumentsDirectory();
    final out = <DbVersion>[];
    for (final e in d.listSync()) {
      if (e is! File) continue;
      final name = p.basename(e.path);
      if (!name.startsWith(prefix) || !name.endsWith('.db')) continue;
      final stat = e.statSync();
      out.add(DbVersion(e, stat.modified, stat.size));
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  /// Nombre d'opérations contenues dans une version (null si illisible).
  static Future<int?> countOperations(File file) async {
    Database? db;
    try {
      db = await openDatabase(file.path, readOnly: true);
      final r = await db.rawQuery('SELECT COUNT(*) AS n FROM transactions');
      return (r.first['n'] as num).toInt();
    } catch (_) {
      return null;
    } finally {
      try {
        await db?.close();
      } catch (_) {}
    }
  }
}

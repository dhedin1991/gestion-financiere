import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../data/notes_dao.dart';
import '../domain/note.dart';

final notesDaoProvider = Provider<NotesDao>((ref) => NotesDao(ref.watch(appDatabaseProvider)));

/// Toutes les notes (épinglées d'abord, puis les plus récentes).
final notesListProvider = FutureProvider.autoDispose<List<Note>>((ref) async {
  final all = await ref.watch(notesDaoProvider).getAll();
  return sortNotes(all);
});

final notesSearchProvider = StateProvider.autoDispose<String>((ref) => '');
final notesShowArchivedProvider = StateProvider.autoDispose<bool>((ref) => false);

final notesActionsProvider = Provider<NotesActions>((ref) => NotesActions(ref));

class NotesActions {
  final Ref _ref;
  NotesActions(this._ref);

  NotesDao get _dao => _ref.read(notesDaoProvider);

  /// Crée ou met à jour. Une note entièrement vide n'est jamais enregistrée
  /// (et supprimée si elle existait). Retourne l'id (null si rien n'est gardé).
  Future<int?> save(Note n) async {
    if (n.isEmpty) {
      if (n.id != null) await _dao.delete(n.id!);
      _ref.invalidate(notesListProvider);
      return null;
    }
    final now = DateTime.now();
    int? id = n.id;
    if (id == null) {
      id = await _dao.insert(n.copyWith(createdAt: now, updatedAt: now));
    } else {
      await _dao.update(n.copyWith(updatedAt: now));
    }
    _ref.invalidate(notesListProvider);
    return id;
  }

  Future<void> setPinned(Note n, bool v) async {
    await _dao.update(n.copyWith(isPinned: v));
    _ref.invalidate(notesListProvider);
  }

  Future<void> setArchived(Note n, bool v) async {
    await _dao.update(n.copyWith(isArchived: v, isPinned: v ? false : n.isPinned));
    _ref.invalidate(notesListProvider);
  }

  Future<void> delete(int id) async {
    await _dao.delete(id);
    _ref.invalidate(notesListProvider);
  }
}

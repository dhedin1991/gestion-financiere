import '../../../core/database/app_database.dart';
import '../domain/note.dart';

/// Accès à la table `notes`.
class NotesDao {
  final AppDatabase appDatabase;
  NotesDao(this.appDatabase);

  Future<List<Note>> getAll() async {
    final db = await appDatabase.database;
    final rows = await db.query('notes');
    return rows.map(Note.fromMap).toList();
  }

  Future<int> insert(Note n) async {
    final db = await appDatabase.database;
    return db.insert('notes', n.toMap()..remove('id'));
  }

  Future<void> update(Note n) async {
    if (n.id == null) throw ArgumentError('Note sans id');
    final db = await appDatabase.database;
    await db.update('notes', n.toMap(), where: 'id = ?', whereArgs: [n.id]);
  }

  Future<void> delete(int id) async {
    final db = await appDatabase.database;
    await db.delete('notes', where: 'id = ?', whereArgs: [id]);
  }
}

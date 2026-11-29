import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/database/app_database.dart';
import 'package:gestion_financiere/features/notes/data/notes_dao.dart';
import 'package:gestion_financiere/features/notes/domain/note.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Note n(String title, String content,
          {bool pinned = false, DateTime? at, int color = 0, bool archived = false}) =>
      Note(
        title: title,
        content: content,
        color: color,
        isPinned: pinned,
        isArchived: archived,
        createdAt: at ?? DateTime(2026, 11, 1),
        updatedAt: at ?? DateTime(2026, 11, 1),
      );

  test('titre affiché : le titre, sinon la première ligne', () {
    expect(n('Courses', 'riz').displayTitle, 'Courses');
    expect(n('', 'Appeler Djimy\nplus tard').displayTitle, 'Appeler Djimy');
    expect(n('', '').displayTitle, 'Note sans titre');
    expect(n(' ', '  ').isEmpty, isTrue);
  });

  test('recherche : titre et contenu, sans casse', () {
    final note = n('Loyer', 'Payer le 5 du mois');
    expect(note.matches('loyer'), isTrue);
    expect(note.matches('PAYER'), isTrue);
    expect(note.matches('électricité'), isFalse);
    expect(note.matches('  '), isTrue);
  });

  test('tri : épinglées d\'abord, puis les plus récentes', () {
    final sorted = sortNotes([
      n('ancienne', '', at: DateTime(2026, 1, 1)),
      n('récente', '', at: DateTime(2026, 11, 1)),
      n('épinglée', '', pinned: true, at: DateTime(2025, 1, 1)),
    ]);
    expect(sorted.map((x) => x.title), ['épinglée', 'récente', 'ancienne']);
  });

  test('aller-retour base de données', () {
    final note = n('Idée', 'contenu', pinned: true, color: 3, archived: true);
    final back = Note.fromMap({...note.toMap(), 'id': 7});
    expect(back.id, 7);
    expect(back.title, 'Idée');
    expect(back.isPinned, isTrue);
    expect(back.isArchived, isTrue);
    expect(back.color, 3);
  });

  test('DAO : créer, modifier, supprimer', () async {
    final dir = Directory.systemTemp.createTempSync('gf_notes_test_');
    final appDb = AppDatabase(directoryOverride: dir);
    try {
      final dao = NotesDao(appDb);
      final id = await dao.insert(n('A', 'un'));
      var all = await dao.getAll();
      expect(all, hasLength(1));
      expect(all.single.id, id);

      await dao.update(all.single.copyWith(content: 'deux', isPinned: true));
      all = await dao.getAll();
      expect(all.single.content, 'deux');
      expect(all.single.isPinned, isTrue);

      await dao.delete(id);
      expect(await dao.getAll(), isEmpty);
    } finally {
      await appDb.close();
      dir.deleteSync(recursive: true);
    }
  });
}

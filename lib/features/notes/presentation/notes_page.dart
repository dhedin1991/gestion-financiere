import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/navigation/app_back_button.dart';
import '../../../core/navigation/app_menu_button.dart';
import '../../../core/utils/app_error_message.dart';
import '../../../core/widgets/classeur.dart';
import '../../../core/widgets/empty_state.dart';
import '../domain/note.dart';
import 'note_editor_page.dart';
import 'notes_providers.dart';

/// Bloc-notes : notes libres (idées, rappels, numéros…), en grille ou en
/// liste, avec recherche, couleurs, épinglage et archives.
class NotesPage extends ConsumerWidget {
  const NotesPage({super.key});

  void _open(BuildContext context, [Note? n]) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoteEditorPage(note: n)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(notesListProvider);
    final query = ref.watch(notesSearchProvider);
    final archived = ref.watch(notesShowArchivedProvider);
    final mode = ref.watch(viewModeProvider('notes'));
    final asList = mode == ViewMode.liste;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: Text(archived ? 'Notes archivées' : 'Bloc-notes'),
        actions: [
          IconButton(
            tooltip: asList ? 'Afficher en grille' : 'Afficher en liste',
            icon: Icon(asList ? Icons.grid_view : Icons.view_list),
            onPressed: () => ref
                .read(viewModeProvider('notes').notifier)
                .set(asList ? ViewMode.grille : ViewMode.liste),
          ),
          IconButton(
            tooltip: archived ? 'Voir les notes' : 'Voir les archives',
            icon: Icon(archived ? Icons.notes : Icons.archive_outlined),
            onPressed: () => ref.read(notesShowArchivedProvider.notifier).state = !archived,
          ),
          const AppMenuButton(),
        ],
      ),
      floatingActionButton: archived
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _open(context),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle note'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Rechercher dans mes notes',
                isDense: true,
              ),
              onChanged: (v) => ref.read(notesSearchProvider.notifier).state = v,
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(AppErrorMessage.friendly(e))),
              data: (all) {
                final items = all.where((n) => n.isArchived == archived && n.matches(query)).toList();
                if (items.isEmpty) {
                  return EmptyState(
                    icon: archived ? Icons.archive_outlined : Icons.sticky_note_2_outlined,
                    message: query.trim().isNotEmpty
                        ? 'Aucune note trouvée'
                        : (archived ? 'Aucune note archivée' : 'Aucune note pour le moment'),
                    subtitle: query.trim().isNotEmpty || archived
                        ? null
                        : 'Touche « Nouvelle note » : tout s’enregistre automatiquement.',
                  );
                }
                return LayoutBuilder(builder: (context, box) {
                  if (asList) {
                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _NoteCard(note: items[i], compact: true, onOpen: (n) => _open(context, n)),
                    );
                  }
                  final cols = box.maxWidth >= 1100 ? 4 : (box.maxWidth >= 760 ? 3 : 2);
                  const gap = 10.0;
                  final w = (box.maxWidth - 32 - gap * (cols - 1)) / cols;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final n in items)
                          SizedBox(width: w, child: _NoteCard(note: n, compact: false, onOpen: (n) => _open(context, n))),
                      ],
                    ),
                  );
                });
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _NoteCard extends ConsumerWidget {
  final Note note;
  final bool compact;
  final void Function(Note) onOpen;
  const _NoteCard({required this.note, required this.compact, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final accent = note.color == 0 ? scheme.outlineVariant : Color(kNoteColors[note.color]);
    final bg = note.color == 0 ? scheme.surfaceContainerLow : Color(kNoteColors[note.color]).withValues(alpha: 0.16);
    final body = note.title.trim().isEmpty
        ? note.content.trim().split('\n').skip(1).join('\n').trim()
        : note.content.trim();
    final actions = ref.read(notesActionsProvider);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onOpen(note),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent, width: note.color == 0 ? 1 : 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(note.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              if (note.isPinned) Icon(Icons.push_pin, size: 16, color: scheme.primary),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                iconSize: 18,
                onSelected: (v) async {
                  try {
                    if (v == 'pin') await actions.setPinned(note, !note.isPinned);
                    if (v == 'archive') await actions.setArchived(note, !note.isArchived);
                    if (v == 'delete') {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Supprimer cette note ?'),
                          content: const Text('Cette action est définitive.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
                          ],
                        ),
                      );
                      if (ok == true && note.id != null) await actions.delete(note.id!);
                    }
                  } catch (e) {
                    if (context.mounted) AppErrorMessage.showSnackBar(context, e);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'pin', child: Text(note.isPinned ? 'Désépingler' : 'Épingler')),
                  PopupMenuItem(value: 'archive', child: Text(note.isArchived ? 'Désarchiver' : 'Archiver')),
                  const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                ],
              ),
            ]),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(body, maxLines: compact ? 2 : 6, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 8),
            Text(DateFormat('dd/MM/yyyy HH:mm').format(note.updatedAt),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

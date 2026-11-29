import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/note.dart';
import 'notes_providers.dart';

/// Éditeur de note : enregistrement automatique (rien à valider), couleur,
/// épinglage, copie, partage (WhatsApp, e-mail…) et suppression.
class NoteEditorPage extends ConsumerStatefulWidget {
  final Note? note;
  const NoteEditorPage({super.key, this.note});

  @override
  ConsumerState<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends ConsumerState<NoteEditorPage> {
  late final TextEditingController _title;
  late final TextEditingController _content;
  late final NotesActions _actions;
  Timer? _debounce;
  int? _id;
  late int _color;
  late bool _pinned;
  late bool _archived;
  late DateTime _createdAt;
  bool _saved = true;
  bool _deleted = false;

  @override
  void initState() {
    super.initState();
    final n = widget.note;
    _actions = ref.read(notesActionsProvider);
    _id = n?.id;
    _title = TextEditingController(text: n?.title ?? '');
    _content = TextEditingController(text: n?.content ?? '');
    _color = n?.color ?? 0;
    _pinned = n?.isPinned ?? false;
    _archived = n?.isArchived ?? false;
    _createdAt = n?.createdAt ?? DateTime.now();
  }

  Note _current() => Note(
        id: _id,
        title: _title.text,
        content: _content.text,
        color: _color,
        isPinned: _pinned,
        isArchived: _archived,
        createdAt: _createdAt,
        updatedAt: DateTime.now(),
      );

  void _changed() {
    setState(() => _saved = false);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _save);
  }

  Future<void> _save() async {
    if (_deleted) return;
    _debounce?.cancel();
    _id = await _actions.save(_current());
    if (mounted) setState(() => _saved = true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (!_saved && !_deleted) {
      // Dernier enregistrement à la fermeture (retour, changement d'onglet…).
      unawaited(_actions.save(_current()));
    }
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  String get _shareText {
    final t = _title.text.trim();
    return t.isEmpty ? _content.text.trim() : '$t\n\n${_content.text.trim()}';
  }

  Future<void> _share() async {
    try {
      await Share.share(_shareText, subject: _title.text.trim().isEmpty ? null : _title.text.trim());
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: _shareText));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Note copiée dans le presse-papiers')));
      }
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _shareText));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Note copiée')));
    }
  }

  Future<void> _delete() async {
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
    if (ok != true) return;
    _deleted = true;
    _debounce?.cancel();
    if (_id != null) await _actions.delete(_id!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = _color == 0 ? null : Color(kNoteColors[_color]).withValues(alpha: 0.14);
    final fmt = DateFormat('dd/MM/yyyy HH:mm');
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text(widget.note == null && _id == null ? 'Nouvelle note' : 'Note'),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(_saved ? 'Enregistré' : 'Enregistrement…',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
          ),
          IconButton(
            tooltip: _pinned ? 'Désépingler' : 'Épingler en haut',
            icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () {
              setState(() => _pinned = !_pinned);
              _changed();
            },
          ),
          IconButton(tooltip: 'Copier', icon: const Icon(Icons.copy_outlined), onPressed: _copy),
          IconButton(tooltip: 'Partager', icon: const Icon(Icons.share_outlined), onPressed: _share),
          IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(hintText: 'Titre', border: InputBorder.none),
                onChanged: (_) => _changed(),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _content,
                  autofocus: widget.note == null,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(hintText: 'Écris ta note ici…', border: InputBorder.none),
                  onChanged: (_) => _changed(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (var i = 0; i < kNoteColors.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                setState(() => _color = i);
                                _changed();
                              },
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == 0 ? scheme.surfaceContainerHighest : Color(kNoteColors[i]),
                                  border: Border.all(
                                    color: _color == i ? scheme.primary : scheme.outlineVariant,
                                    width: _color == i ? 3 : 1,
                                  ),
                                ),
                                child: i == 0 ? const Icon(Icons.format_color_reset, size: 16) : null,
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ),
                  Text('Créée ${fmt.format(_createdAt)}',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

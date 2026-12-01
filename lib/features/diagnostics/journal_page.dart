import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/navigation/app_back_button.dart';
import '../../core/utils/app_logger.dart';

/// Journal technique : les erreurs de l'app sont enregistrées ici. En cas de
/// plantage ou d'affichage anormal, on le copie/partage pour le diagnostiquer.
class JournalPage extends StatefulWidget {
  const JournalPage({super.key});

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  String _text = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String t;
    try {
      final path = AppLogger.logFilePath;
      t = (path == null || !File(path).existsSync()) ? '' : await File(path).readAsString();
    } catch (e) {
      t = 'Lecture impossible : $e';
    }
    if (mounted) {
      setState(() {
        _text = t.trim().isEmpty ? 'Aucune erreur enregistrée.' : t;
        _loading = false;
      });
    }
  }

  Future<void> _clear() async {
    try {
      final path = AppLogger.logFilePath;
      if (path != null) await File(path).writeAsString('');
    } catch (_) {}
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Journal technique'),
        actions: [
          IconButton(
            tooltip: 'Copier',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _text));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Journal copié')));
              }
            },
          ),
          IconButton(
            tooltip: 'Partager',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => Share.share(_text, subject: 'Journal technique'),
          ),
          IconButton(tooltip: 'Effacer', icon: const Icon(Icons.delete_sweep_outlined), onPressed: _clear),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(10),
              child: SelectableText(_text, style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5)),
            ),
    );
  }
}

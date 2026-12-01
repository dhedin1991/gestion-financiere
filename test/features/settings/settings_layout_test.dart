import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/widgets/two_columns.dart';
import 'package:gestion_financiere/features/backup/presentation/pages/backup_page.dart';
import 'package:gestion_financiere/features/help/presentation/pages/help_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/chart_settings_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/display_settings_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/settings_page.dart';
import 'package:gestion_financiere/features/sync/presentation/pages/sync_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les pages de Paramètres doivent s'afficher sans débordement (« overflow »)
/// en deux colonnes compactes, sur téléphone comme sur grand écran.
void main() {
  const sizes = {'téléphone': Size(360, 740), 'grand écran': Size(1200, 800)};

  final pages = <String, Widget Function()>{
    'Paramètres': () => const SettingsPage(),
    'Affichage': () => const DisplaySettingsPage(),
    'Graphiques': () => const ChartSettingsPage(),
    'Mode d\'emploi': () => const HelpPage(),
    'Synchronisation': () => const SyncPage(),
    'Sauvegarde': () => const BackupPage(),
  };

  for (final size in sizes.entries) {
    for (final page in pages.entries) {
      testWidgets('${page.key} — ${size.key} : pas de débordement', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(home: page.value()),
        ));
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('TwoColumns : deux colonnes, ordre ligne par ligne', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TwoColumns(children: const [Text('A'), Text('B'), Text('C')]),
      ),
    ));
    final a = tester.getTopLeft(find.text('A'));
    final b = tester.getTopLeft(find.text('B'));
    final c = tester.getTopLeft(find.text('C'));
    expect(b.dx, greaterThan(a.dx));
    expect(c.dx, a.dx);
    expect(c.dy, greaterThan(a.dy));
  });
}

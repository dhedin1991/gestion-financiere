import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_financiere/core/widgets/panel.dart';
import 'package:gestion_financiere/core/widgets/two_columns.dart';
import 'package:gestion_financiere/features/backup/presentation/pages/backup_page.dart';
import 'package:gestion_financiere/features/help/presentation/pages/help_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/chart_settings_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/display_settings_page.dart';
import 'package:gestion_financiere/features/settings/presentation/pages/settings_page.dart';
import 'package:gestion_financiere/features/sync/presentation/pages/sync_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Règle d'affichage :
///  - Windows (ordinateur) : pages de Paramètres en deux colonnes compactes ;
///  - Android (téléphone) : pages de Paramètres inchangées, une colonne
///    (seule la page principale garde ses tuiles sur deux colonnes).
/// Dans les deux cas, aucun débordement, quelle que soit la largeur.
void main() {
  tearDown(() => debugDesktopLayout = null);

  final pages = <String, Widget Function()>{
    'Paramètres': () => const SettingsPage(),
    'Affichage': () => const DisplaySettingsPage(),
    'Graphiques': () => const ChartSettingsPage(),
    'Mode d\'emploi': () => const HelpPage(),
    'Synchronisation': () => const SyncPage(),
    'Sauvegarde': () => const BackupPage(),
  };
  const sizes = {'étroit': Size(360, 740), 'moyen': Size(720, 800), 'large': Size(1280, 800)};

  Future<void> show(WidgetTester tester, Widget page, Size size) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: page)));
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final desktop in [true, false]) {
    for (final size in sizes.entries) {
      for (final page in pages.entries) {
        testWidgets(
          '${desktop ? 'Windows' : 'Android'} — ${page.key} (${size.key}) : pas de débordement',
          (tester) async {
            debugDesktopLayout = desktop;
            await show(tester, page.value(), size.value);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('Windows : Graphiques en deux colonnes', (tester) async {
    debugDesktopLayout = true;
    await show(tester, const ChartSettingsPage(), sizes['large']!);
    final palettes = tester.getTopLeft(find.text('Palettes prêtes à l’emploi'));
    final couleurs = tester.getTopLeft(find.text('Couleurs'));
    expect(couleurs.dx, greaterThan(palettes.dx + 100), reason: 'deux colonnes côte à côte');
  });

  testWidgets('Android : Graphiques en une seule colonne, comme avant', (tester) async {
    debugDesktopLayout = false;
    await show(tester, const ChartSettingsPage(), sizes['large']!);
    final palettes = tester.getTopLeft(find.text('Palettes prêtes à l’emploi'));
    final couleurs = tester.getTopLeft(find.text('Couleurs'));
    expect(couleurs.dx, palettes.dx);
    expect(couleurs.dy, greaterThan(palettes.dy));
    // Sélecteur d'origine (boutons segmentés) conservé sur téléphone.
    expect(find.byWidgetPredicate((w) => w is SegmentedButton), findsWidgets);
  });

  testWidgets('Android : page Paramètres garde ses tuiles sur deux colonnes', (tester) async {
    debugDesktopLayout = false;
    await show(tester, const SettingsPage(), sizes['étroit']!);
    final a = tester.getTopLeft(find.text('Affichage'));
    final b = tester.getTopLeft(find.text('Graphiques'));
    expect(b.dx, greaterThan(a.dx), reason: 'tuiles Affichage et Graphiques côte à côte');
  });

  testWidgets('Sélecteur de période (Accueil) : reste une ligne simple, sans retour à la ligne', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.centerLeft,
          child: SegmentedChips<int>(
            values: const [1, 2, 3, 4, 5],
            selected: 1,
            labelOf: (v) => ['Semaine', 'Mois', '3 mois', '6 mois', '1 an'][v - 1],
            onChanged: (_) {},
          ),
        ),
      ),
    ));
    expect(find.descendant(of: find.byType(SegmentedChips<int>), matching: find.byType(Wrap)), findsNothing);
    final first = tester.getTopLeft(find.text('Semaine'));
    final last = tester.getTopLeft(find.text('1 an'));
    expect(last.dy, first.dy, reason: 'tous les choix sur la même ligne');
  });

  testWidgets('TwoColumns : deux colonnes sur Windows, une colonne sur Android', (tester) async {
    Future<List<Offset>> layout(bool desktop) async {
      debugDesktopLayout = desktop;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: TwoColumns(children: const [Text('A'), Text('B'), Text('C')])),
      ));
      return [for (final t in ['A', 'B', 'C']) tester.getTopLeft(find.text(t))];
    }

    final win = await layout(true);
    expect(win[1].dx, greaterThan(win[0].dx));
    expect(win[2].dx, win[0].dx);
    expect(win[2].dy, greaterThan(win[0].dy));

    final android = await layout(false);
    expect(android[1].dx, android[0].dx);
    expect(android[1].dy, greaterThan(android[0].dy));
  });
}

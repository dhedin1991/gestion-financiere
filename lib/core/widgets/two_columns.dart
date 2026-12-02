import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';

import 'panel.dart';

/// Vaut `true` quand l'affichage « ordinateur » (Windows) doit s'appliquer :
/// pages de Paramètres en deux colonnes compactes. Sur téléphone (Android),
/// les pages gardent leur affichage d'origine, en une colonne.
bool get isDesktopLayout => debugDesktopLayout ?? (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Force l'affichage ordinateur (true) ou téléphone (false) dans les tests.
@visibleForTesting
bool? debugDesktopLayout;

/// Range des blocs indépendants (panneaux, cartes) sur **deux colonnes**
/// quand la place le permet, sur une seule colonne sinon (petit écran).
///
/// L'ordre de lecture est conservé ligne par ligne : 1er à gauche, 2e à
/// droite, 3e à gauche, etc. Chaque colonne prend la hauteur de son contenu,
/// donc aucun bloc n'est étiré ni coupé.
class TwoColumns extends StatelessWidget {
  final List<Widget> children;
  final double gap;

  /// Largeur minimale disponible pour passer en deux colonnes.
  final double breakpoint;

  const TwoColumns({
    super.key,
    required this.children,
    this.gap = 12,
    this.breakpoint = 0,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      Widget stack(List<Widget> items) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) SizedBox(height: gap),
                items[i],
              ],
            ],
          );

      if (!isDesktopLayout || box.maxWidth < breakpoint || children.length < 2) return stack(children);

      final left = <Widget>[];
      final right = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        (i.isEven ? left : right).add(children[i]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: stack(left)),
          SizedBox(width: gap),
          Expanded(child: stack(right)),
        ],
      );
    });
  }
}

/// Grille de petites tuiles sur deux colonnes (toujours, même sur téléphone) :
/// sert aux listes de raccourcis compactes comme la page Paramètres.
class TwoColumnGrid extends StatelessWidget {
  final List<Widget> children;
  final double gap;

  const TwoColumnGrid({super.key, required this.children, this.gap = 8});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final width = (box.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final c in children) SizedBox(width: width, child: c)],
      );
    });
  }
}

/// Applique un style compact (espacements et textes réduits) à toute une page
/// de réglages : indispensable pour que deux colonnes restent lisibles.
class CompactTheme extends StatelessWidget {
  final Widget child;
  const CompactTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!isDesktopLayout) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        visualDensity: VisualDensity.compact,
        textTheme: theme.textTheme.apply(fontSizeFactor: 0.9),
        listTileTheme: const ListTileThemeData(
          dense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 6),
          minVerticalPadding: 0,
          horizontalTitleGap: 8,
        ),
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(isDense: true),
      ),
      child: child,
    );
  }
}

/// Page de réglages : sur Windows, deux colonnes compactes (style compact,
/// blocs rangés ligne par ligne, séparateurs et espaceurs vides ignorés,
/// chaque bloc entouré d'une carte). Sur téléphone, la page garde EXACTEMENT
/// son affichage d'origine : une `ListView` avec les éléments tels quels.
class CompactTwoColumnList extends StatelessWidget {
  final List<Widget> children;

  /// Blocs pleine largeur affichés au-dessus des deux colonnes.
  final List<Widget> header;

  /// Blocs pleine largeur affichés sous les deux colonnes.
  final List<Widget> footer;

  /// Marge de la liste sur téléphone (celle d'origine de la page).
  final EdgeInsets mobilePadding;

  const CompactTwoColumnList({
    super.key,
    required this.children,
    this.header = const [],
    this.footer = const [],
    this.mobilePadding = const EdgeInsets.all(16),
  });

  static bool _isSpacer(Widget w) => w is Divider || (w is SizedBox && w.child == null);

  @override
  Widget build(BuildContext context) {
    if (!isDesktopLayout) {
      return ListView(padding: mobilePadding, children: [...header, ...children, ...footer]);
    }
    final blocks = <Widget>[
      for (final w in children)
        if (!_isSpacer(w)) (w is Card || w is Panel) ? w : Card(margin: EdgeInsets.zero, child: w),
    ];
    return CompactTheme(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final h in header)
            if (!_isSpacer(h)) Padding(padding: const EdgeInsets.only(bottom: 10), child: h),
          TwoColumns(gap: 10, children: blocks),
          for (final f in footer)
            if (!_isSpacer(f)) Padding(padding: const EdgeInsets.only(top: 10), child: f),
        ],
      ),
    );
  }
}

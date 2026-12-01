import 'package:flutter/material.dart';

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
    this.breakpoint = 640,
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

      if (box.maxWidth < breakpoint || children.length < 2) return stack(children);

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

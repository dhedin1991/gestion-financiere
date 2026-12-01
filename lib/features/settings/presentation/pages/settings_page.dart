import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/navigation/app_back_button.dart';
import '../../../../core/navigation/app_menu_button.dart';
import '../../../../core/widgets/panel.dart';
import '../../../../core/widgets/two_columns.dart';

/// Page **Paramètres** : réglages regroupés en panneaux par thème.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        title: const Text('Paramètres'),
        actions: const [AppMenuButton()],
      ),
      body: LayoutBuilder(builder: (context, box) {
        // Écran large (Windows, tablette) : les groupes sont rangés sur deux
        // colonnes. Téléphone : chaque groupe est pleine largeur mais ses
        // réglages sont en tuiles compactes sur deux colonnes.
        final wide = box.maxWidth >= 900;
        final groups = <Widget>[
          _Group(wide: wide, 'Sécurité', [
            _Row(Icons.shield_outlined, 'Sécurité et verrouillage',
                'Mot de passe, délai de verrouillage automatique', '/security'),
            _Row(Icons.fact_check_outlined, 'Contrôle d\'intégrité',
                'Vérifier que chaque solde correspond à l\'historique', '/integrity'),
          ]),
          _Group(wide: wide, 'Apparence', [
            _Row(Icons.palette_outlined, 'Affichage',
                'Zoom, thèmes, polices, fenêtres, recherche', '/display-settings'),
            _Row(Icons.auto_graph, 'Graphiques',
                'Couleurs, palettes et styles des courbes, barres et anneaux', '/chart-settings'),
          ]),
          _Group(wide: wide, 'Données', [
            _Row(Icons.ios_share_outlined, 'Exporter mes données', null, '/export'),
            _Row(Icons.backup_outlined, 'Sauvegarde & restauration', null, '/backup'),
            _Row(Icons.bug_report_outlined, 'Journal technique', 'Trace des erreurs, à m\u2019envoyer en cas de plantage', '/journal'),
            _Row(Icons.wifi_tethering, 'Synchronisation Wi-Fi',
                'Fusionne les données de deux appareils', '/sync'),
            _Row(Icons.currency_exchange, 'Taux de change',
                'Pour le solde global toutes devises confondues', '/exchange-rates'),
            _Row(Icons.archive_outlined, 'Archives', null, '/archives'),
            _Row(Icons.history, 'Historique des mouvements', null, '/audit-log'),
          ]),
          _Group(wide: wide, 'Assistance', [
            _Row(Icons.help_outline, 'Mode d\'emploi', null, '/help'),
            _Row(Icons.info_outline, 'Infos application', null, '/app-info'),
          ]),
        ];
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (wide) TwoColumns(children: groups, gap: 12, breakpoint: 0) else ...[
              for (final g in groups) Padding(padding: const EdgeInsets.only(bottom: 10), child: g),
            ],
          const SizedBox(height: 8),
            Center(
            child: Text(
              kAppName,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
            ),
          ),
          const SizedBox(height: 24),
          ],
        );
      }),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final List<_Row> rows;
  final bool wide;
  const _Group(this.title, this.rows, {this.wide = false});

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: title,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: wide
          ? Column(children: rows)
          : TwoColumnGrid(children: [for (final r in rows) _Tile(r)]),
    );
  }
}

/// Tuile compacte (icône, titre, courte description) pour la grille à deux
/// colonnes du téléphone.
class _Tile extends StatelessWidget {
  final _Row row;
  const _Tile(this.row);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => context.push(row.route),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: scheme.primary.withValues(alpha: 0.12),
              child: Icon(row.icon, size: 16, color: scheme.primary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                  if (row.subtitle != null)
                    Text(row.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String route;
  const _Row(this.icon, this.title, this.subtitle, this.route);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: scheme.primary.withValues(alpha: 0.12),
        child: Icon(icon, size: 18, color: scheme.primary),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(route),
    );
  }
}

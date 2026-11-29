/// Types de comptes personnalisables (l'utilisateur peut en créer d'autres
/// via les paramètres de personnalisation prévus au cahier des charges).
enum AccountType { courant, epargne, mobileMoney, especes, autre }

/// Entité métier "Compte".
///
/// IMPORTANT (Clean Architecture) : cette classe ne connaît RIEN de SQLite,
/// ni de Flutter. C'est un objet Dart pur. C'est ce qui permet de tester
/// le métier sans base de données, et de changer de moteur de stockage
/// plus tard sans toucher au Domain.
class Account {
  /// Compte Liquide (caisse) : reconnu par son rôle, son type Espèces ou son nom.
  bool get isLiquid =>
      role == 'caisse' || type == AccountType.especes || name.toLowerCase().contains('liquide');

  /// Peut-on débiter ce compte ? (verrou manuel, jamais sur Liquide)
  bool get canBeDebited => isLiquid || !isLocked;

  final int? id;
  final String name;
  final String? bankName;
  final AccountType type;
  final String currency; // XOF, EUR, USD, NGN, GHS...
  final double initialBalance;
  final double currentBalance;
  final int? color;
  final String? icon;
  final bool isArchived;
  final int? entityId;

  /// Rôle particulier : 'caisse' (caisse principale, reçoit les retraits
  /// Mobile Money) ou 'epargne' (compte d'épargne immédiate).
  final String? role;

  /// Verrou manuel : un compte verrouillé ne peut plus être débité (jamais
  /// appliqué au compte Liquide).
  final bool isLocked;

  /// Seuils d'alerte de solde faible, propres au compte (null = seuils par
  /// défaut de l'application).
  final double? alertWarning;
  final double? alertCritical;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Account({
    this.id,
    required this.name,
    this.bankName,
    required this.type,
    this.currency = 'XOF',
    required this.initialBalance,
    required this.currentBalance,
    this.color,
    this.icon,
    this.isArchived = false,
    this.entityId,
    this.role,
    this.isLocked = false,
    this.alertWarning,
    this.alertCritical,
    required this.createdAt,
    required this.updatedAt,
  });

  Account copyWith({
    int? id,
    String? name,
    String? bankName,
    AccountType? type,
    String? currency,
    double? initialBalance,
    double? currentBalance,
    int? color,
    String? icon,
    bool? isArchived,
    int? entityId,
    String? role,
    bool clearRole = false,
    bool? isLocked,
    double? alertWarning,
    double? alertCritical,
    bool clearAlerts = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Account(
      id: id ?? this.id,
      name: name ?? this.name,
      bankName: bankName ?? this.bankName,
      type: type ?? this.type,
      currency: currency ?? this.currency,
      initialBalance: initialBalance ?? this.initialBalance,
      currentBalance: currentBalance ?? this.currentBalance,
      color: color ?? this.color,
      icon: icon ?? this.icon,
      isArchived: isArchived ?? this.isArchived,
      entityId: entityId ?? this.entityId,
      role: clearRole ? null : (role ?? this.role),
      isLocked: isLocked ?? this.isLocked,
      alertWarning: clearAlerts ? null : (alertWarning ?? this.alertWarning),
      alertCritical: clearAlerts ? null : (alertCritical ?? this.alertCritical),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }
}

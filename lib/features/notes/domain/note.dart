/// Une note du bloc-notes.
class Note {
  final int? id;
  final String title;
  final String content;

  /// Index dans [kNoteColors] (0 = sans couleur).
  final int color;
  final bool isPinned;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Note({
    this.id,
    this.title = '',
    this.content = '',
    this.color = 0,
    this.isPinned = false,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isEmpty => title.trim().isEmpty && content.trim().isEmpty;

  /// Titre affiché : le titre, sinon la première ligne du contenu.
  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    final first = content.trim().split('\n').first.trim();
    return first.isEmpty ? 'Note sans titre' : first;
  }

  Note copyWith({
    int? id,
    String? title,
    String? content,
    int? color,
    bool? isPinned,
    bool? isArchived,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      Note(
        id: id ?? this.id,
        title: title ?? this.title,
        content: content ?? this.content,
        color: color ?? this.color,
        isPinned: isPinned ?? this.isPinned,
        isArchived: isArchived ?? this.isArchived,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'title': title,
        'content': content,
        'color': color,
        'is_pinned': isPinned ? 1 : 0,
        'is_archived': isArchived ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Note.fromMap(Map<String, Object?> m) => Note(
        id: (m['id'] as num?)?.toInt(),
        title: (m['title'] as String?) ?? '',
        content: (m['content'] as String?) ?? '',
        color: (m['color'] as num?)?.toInt() ?? 0,
        isPinned: (m['is_pinned'] as num?)?.toInt() == 1,
        isArchived: (m['is_archived'] as num?)?.toInt() == 1,
        createdAt: DateTime.tryParse((m['created_at'] as String?) ?? '') ?? DateTime.now(),
        updatedAt: DateTime.tryParse((m['updated_at'] as String?) ?? '') ?? DateTime.now(),
      );

  /// Filtre de recherche (titre + contenu, sans tenir compte de la casse).
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) || content.toLowerCase().contains(q);
  }
}

/// Couleurs de fond proposées (ARGB, 0 = aucune). Pastels lisibles en
/// thème clair comme sombre grâce à une opacité appliquée à l'affichage.
const List<int> kNoteColors = [
  0x00000000,
  0xFFFFD54F, // jaune
  0xFFFF8A65, // orange
  0xFFE57373, // rouge
  0xFFBA68C8, // violet
  0xFF64B5F6, // bleu
  0xFF4DB6AC, // turquoise
  0xFF81C784, // vert
];

/// Tri : épinglées d'abord, puis les plus récemment modifiées.
List<Note> sortNotes(Iterable<Note> notes) {
  final list = notes.toList();
  list.sort((a, b) {
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
    return b.updatedAt.compareTo(a.updatedAt);
  });
  return list;
}

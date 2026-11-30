import 'dart:convert';

/// Klasör. `parent` boşsa en üst seviyededir.
class Folder {
  final String id;
  String name;
  String? parent;
  String color;
  double sortOrder;
  String? deletedAt; // çöp kutusundaysa dolu
  int modified; // son yerel değişiklik (ms)
  bool dirty; // sunucuya gönderilmeyi bekliyor mu

  Folder({
    required this.id,
    required this.name,
    this.parent,
    this.color = '',
    this.sortOrder = 0,
    this.deletedAt,
    required this.modified,
    this.dirty = false,
  });

  bool get isDeleted => deletedAt != null;

  factory Folder.fromRow(Map<String, Object?> r) => Folder(
        id: r['id'] as String,
        name: r['name'] as String? ?? '',
        parent: _nullIfEmpty(r['parent'] as String?),
        color: r['color'] as String? ?? '',
        sortOrder: (r['sort_order'] as num?)?.toDouble() ?? 0,
        deletedAt: _nullIfEmpty(r['deleted_at'] as String?),
        modified: r['modified'] as int? ?? 0,
        dirty: (r['dirty'] as int? ?? 0) == 1,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'parent': parent,
        'color': color,
        'sort_order': sortOrder,
        'deleted_at': deletedAt,
        'modified': modified,
        'dirty': dirty ? 1 : 0,
      };

  Map<String, dynamic> toServer(String owner) => {
        'id': id,
        'owner': owner,
        'name': name,
        'parent': parent ?? '',
        'color': color,
        'sort_order': sortOrder,
        'deleted_at': deletedAt ?? '',
      };
}

/// Not. İçerik bloklardan oluşur (README'deki formata bakın).
class Note {
  final String id;
  String? folder;
  String title;
  Map<String, dynamic> content;
  String plainText;
  bool pinned;
  bool favorite;
  String color;
  String? deletedAt;
  int modified;
  bool dirty;

  Note({
    required this.id,
    this.folder,
    this.title = '',
    Map<String, dynamic>? content,
    this.plainText = '',
    this.pinned = false,
    this.favorite = false,
    this.color = '',
    this.deletedAt,
    required this.modified,
    this.dirty = false,
  }) : content = content ?? NoteContent.empty();

  bool get isDeleted => deletedAt != null;
  String get body => NoteContent.bodyOf(content);
  bool get isEmpty => title.trim().isEmpty && plainText.trim().isEmpty;

  factory Note.fromRow(Map<String, Object?> r) => Note(
        id: r['id'] as String,
        folder: _nullIfEmpty(r['folder'] as String?),
        title: r['title'] as String? ?? '',
        content: NoteContent.decode(r['content'] as String?),
        plainText: r['plain_text'] as String? ?? '',
        pinned: (r['pinned'] as int? ?? 0) == 1,
        favorite: (r['favorite'] as int? ?? 0) == 1,
        color: r['color'] as String? ?? '',
        deletedAt: _nullIfEmpty(r['deleted_at'] as String?),
        modified: r['modified'] as int? ?? 0,
        dirty: (r['dirty'] as int? ?? 0) == 1,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'folder': folder,
        'title': title,
        'content': jsonEncode(content),
        'plain_text': plainText,
        'pinned': pinned ? 1 : 0,
        'favorite': favorite ? 1 : 0,
        'color': color,
        'deleted_at': deletedAt,
        'modified': modified,
        'dirty': dirty ? 1 : 0,
      };

  Map<String, dynamic> toServer(String owner) => {
        'id': id,
        'owner': owner,
        'folder': folder ?? '',
        'title': title,
        'content': content,
        'plain_text': plainText,
        'pinned': pinned,
        'favorite': favorite,
        'color': color,
        'deleted_at': deletedAt ?? '',
      };
}

/// Nota eklenmiş dosya (foto, dosya, ses, çizim).
/// Dosyanın kendisi cihazda `localPath`'te, sunucuda `remoteFile` adıyla durur.
class Attachment {
  final String id;
  final String note;
  final String kind; // image | file | audio | drawing
  String originalName;
  String mime;
  int size;
  String? localPath; // cihazdaki kopya (henüz indirilmediyse null)
  String? remoteFile; // sunucudaki dosya adı (henüz yüklenmediyse null)
  int modified;
  bool dirty;

  Attachment({
    required this.id,
    required this.note,
    required this.kind,
    this.originalName = '',
    this.mime = '',
    this.size = 0,
    this.localPath,
    this.remoteFile,
    required this.modified,
    this.dirty = false,
  });

  bool get isImage => kind == 'image';

  factory Attachment.fromRow(Map<String, Object?> r) => Attachment(
        id: r['id'] as String,
        note: r['note'] as String,
        kind: r['kind'] as String? ?? 'file',
        originalName: r['original_name'] as String? ?? '',
        mime: r['mime'] as String? ?? '',
        size: r['size'] as int? ?? 0,
        localPath: _nullIfEmpty(r['local_path'] as String?),
        remoteFile: _nullIfEmpty(r['remote_file'] as String?),
        modified: r['modified'] as int? ?? 0,
        dirty: (r['dirty'] as int? ?? 0) == 1,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'note': note,
        'kind': kind,
        'original_name': originalName,
        'mime': mime,
        'size': size,
        'local_path': localPath,
        'remote_file': remoteFile,
        'modified': modified,
        'dirty': dirty ? 1 : 0,
      };

  Map<String, dynamic> toServer(String owner) => {
        'id': id,
        'owner': owner,
        'note': note,
        'kind': kind,
        'original_name': originalName,
        'mime': mime,
        'size': size,
      };
}

/// Not içeriği (blok listesi) yardımcıları.
class NoteContent {
  static Map<String, dynamic> empty() => {
        'v': 1,
        'blocks': [
          {'id': 'b1', 'type': 'text', 'text': ''}
        ],
      };

  static Map<String, dynamic> decode(String? s) {
    if (s == null || s.isEmpty) return empty();
    try {
      final v = jsonDecode(s);
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return empty();
  }

  static List<Map<String, dynamic>> blocks(Map<String, dynamic> c) {
    final b = c['blocks'];
    if (b is List) {
      return b.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  /// İlk yazı bloğunun metni (Aşama 1 editörü yalnızca bunu düzenler).
  static String bodyOf(Map<String, dynamic> c) {
    for (final b in blocks(c)) {
      if (b['type'] == 'text') return b['text'] as String? ?? '';
    }
    return '';
  }

  /// İlk yazı bloğunu günceller, diğer blokları (foto, checklist...) korur.
  static Map<String, dynamic> withBody(Map<String, dynamic> c, String body) {
    final list = blocks(c);
    final i = list.indexWhere((b) => b['type'] == 'text');
    if (i == -1) {
      list.insert(0, {'id': 'b1', 'type': 'text', 'text': body});
    } else {
      list[i] = {...list[i], 'text': body};
    }
    return {'v': 1, 'blocks': list};
  }

  /// Arama için düz metin.
  static String plainText(String title, Map<String, dynamic> c) {
    final parts = <String>[title];
    for (final b in blocks(c)) {
      if (b['type'] == 'text') parts.add(b['text'] as String? ?? '');
      if (b['type'] == 'checklist') {
        for (final it in (b['items'] as List? ?? const [])) {
          if (it is Map) parts.add(it['text'] as String? ?? '');
        }
      }
      if (b['type'] == 'location') {
        parts.add('${b['label'] ?? ''} ${b['address'] ?? ''}');
      }
      if (b['type'] == 'contact') {
        parts.add('${b['name'] ?? ''} ${(b['phones'] as List? ?? const []).join(' ')}');
      }
      if (b['type'] == 'image' || b['type'] == 'file') {
        parts.add(b['caption'] as String? ?? b['name'] as String? ?? '');
      }
    }
    return parts.where((p) => p.trim().isNotEmpty).join('\n');
  }
}

String? _nullIfEmpty(String? s) => (s == null || s.isEmpty) ? null : s;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
// Android'de varsayılan veritabanı fabrikası bu paketten gelir.
// ignore: unnecessary_import
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'models.dart';

/// Cihazdaki SQLite veritabanı. Uygulama her zaman buradan okur/yazar;
/// sunucuyla eşitlemeyi SyncService arka planda yapar.
class LocalDb {
  final Database db;
  LocalDb._(this.db);

  static Future<LocalDb> open(String fileName) async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dir = await getApplicationSupportDirectory();
    final db = await openDatabase(
      p.join(dir.path, fileName),
      version: 1,
      onCreate: (db, version) async {
        await _createAttachments(db);
        // Kalıcı silinen kayıtlar: diğer cihazlara "bunu sil" demek için saklanır
        await db.execute(
            'CREATE TABLE tombstones (collection TEXT, id TEXT, at INTEGER, PRIMARY KEY (collection, id))');
        await db.execute('''
          CREATE TABLE folders (
            id TEXT PRIMARY KEY, name TEXT, parent TEXT, color TEXT,
            sort_order REAL, deleted_at TEXT, modified INTEGER, dirty INTEGER
          )''');
        await db.execute('''
          CREATE TABLE notes (
            id TEXT PRIMARY KEY, folder TEXT, title TEXT, content TEXT,
            plain_text TEXT, pinned INTEGER, favorite INTEGER, color TEXT,
            deleted_at TEXT, modified INTEGER, dirty INTEGER
          )''');
        await db.execute(
            'CREATE TABLE pending_deletes (collection TEXT, id TEXT, PRIMARY KEY (collection, id))');
        await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
      },
    );
    return LocalDb._(db);
  }

  static Future<void> _createAttachments(Database db) => db.execute('''
    CREATE TABLE attachments (
      id TEXT PRIMARY KEY, note TEXT, kind TEXT, original_name TEXT, mime TEXT,
      size INTEGER, local_path TEXT, remote_file TEXT, modified INTEGER, dirty INTEGER
    )''');

  /// Eklerin cihazda saklandığı klasör.
  static Future<String> attachmentsDir() async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'ekler'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  Future<void> close() => db.close();

  // --- silinenler (tombstone) ---
  Future<void> addTombstone(String collection, String id, [int? at]) => db.insert(
      'tombstones', {'collection': collection, 'id': id, 'at': at ?? DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace);

  /// "koleksiyon:id" -> silinme zamanı
  Future<Map<String, int>> tombstones() async => {
        for (final r in await db.query('tombstones'))
          '${r['collection']}:${r['id']}': r['at'] as int,
      };

  /// Eşitleme için özet: koleksiyon -> (id -> son değişiklik zamanı)
  Future<Map<String, Map<String, int>>> manifest() async => {
        for (final t in syncTables)
          t: {
            for (final r in await db.query(t, columns: ['id', 'modified']))
              r['id'] as String: (r['modified'] as int?) ?? 0,
          },
      };

  static const syncTables = ['folders', 'notes', 'attachments'];

  Future<Map<String, Object?>?> row(String table, String id) async {
    final r = await db.query(table, where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<List<Attachment>> allAttachments() async =>
      (await db.query('attachments')).map(Attachment.fromRow).toList();

  Future<Attachment?> attachment(String id) async {
    final r = await db.query('attachments', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : Attachment.fromRow(r.first);
  }

  Future<List<Attachment>> dirtyAttachments() async =>
      (await db.query('attachments', where: 'dirty = 1')).map(Attachment.fromRow).toList();

  Future<void> putAttachment(Attachment a) =>
      db.insert('attachments', a.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  // --- okuma ---
  Future<List<Folder>> allFolders() async =>
      (await db.query('folders')).map(Folder.fromRow).toList();

  Future<List<Note>> allNotes() async =>
      (await db.query('notes')).map(Note.fromRow).toList();

  Future<Folder?> folder(String id) async {
    final r = await db.query('folders', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : Folder.fromRow(r.first);
  }

  Future<Note?> note(String id) async {
    final r = await db.query('notes', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : Note.fromRow(r.first);
  }

  Future<List<Folder>> dirtyFolders() async =>
      (await db.query('folders', where: 'dirty = 1')).map(Folder.fromRow).toList();

  Future<List<Note>> dirtyNotes() async =>
      (await db.query('notes', where: 'dirty = 1')).map(Note.fromRow).toList();

  // --- yazma ---
  Future<void> putFolder(Folder f) =>
      db.insert('folders', f.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> putNote(Note n) =>
      db.insert('notes', n.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Gönderim başarılı olunca kaydı "temiz" işaretle — ama sadece gönderim
  /// sırasında kullanıcı kaydı tekrar değiştirmediyse.
  Future<void> markClean(String table, String id, int modifiedWhenSent) => db.update(
      table, {'dirty': 0},
      where: 'id = ? AND modified = ?', whereArgs: [id, modifiedWhenSent]);

  Future<void> deleteLocal(String table, String id) =>
      db.delete(table, where: 'id = ?', whereArgs: [id]);

  // --- kalıcı silme kuyruğu ---
  Future<void> addPendingDelete(String collection, String id) => db.insert(
      'pending_deletes', {'collection': collection, 'id': id},
      conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<List<(String, String)>> pendingDeletes() async {
    final rows = await db.query('pending_deletes');
    return rows.map((r) => (r['collection'] as String, r['id'] as String)).toList();
  }

  Future<bool> isPendingDelete(String collection, String id) async {
    final r = await db.query('pending_deletes',
        where: 'collection = ? AND id = ?', whereArgs: [collection, id]);
    return r.isNotEmpty;
  }

  Future<void> removePendingDelete(String collection, String id) => db.delete(
      'pending_deletes', where: 'collection = ? AND id = ?', whereArgs: [collection, id]);

  // --- meta ---
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) => db.insert(
      'meta', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);
}

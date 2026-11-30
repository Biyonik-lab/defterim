import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'backup.dart';
import 'home_widgets.dart';
import 'crypto_box.dart';
import 'local_db.dart';
import 'models.dart';
import 'sync_service.dart';
import 'util.dart';

/// Uygulamanın tüm durumunu tutar: cihaz/ağ ayarı, klasörler, notlar, eşitleme.
/// Sunucu yoktur; notlar aynı ağ kodunu kullanan cihazlar arasında eşitlenir.
class AppState extends ChangeNotifier {
  late SharedPreferences _prefs;
  LocalDb? _db;
  LanSync? _sync;

  bool loading = true;
  List<Folder> folders = [];
  List<Note> notes = [];
  Map<String, Attachment> attachments = {};

  SyncState syncState = SyncState.idle;
  String? syncError;
  DateTime? lastSync;

  /// Kurulum yapıldı mı (cihaz adı + ağ kodu girildi mi)
  bool get loggedIn => _db != null;

  /// Tema: 'light' (varsayılan), 'dark' veya 'system'
  String get themeName => _prefs.getString('theme') ?? 'light';
  ThemeMode get themeMode => switch (themeName) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
  Future<void> setTheme(String name) async {
    await _prefs.setString('theme', name);
    notifyListeners();
  }

  String get deviceName => _prefs.getString('device_name') ?? '';
  String get groupCode => _prefs.getString('group_code') ?? '';
  String get deviceId {
    var id = _prefs.getString('device_id');
    if (id == null) {
      id = newId();
      _prefs.setString('device_id', id);
    }
    return id;
  }

  List<Peer> get peers {
    final list = _sync?.peers.values.toList() ?? <Peer>[];
    list.sort((a, b) {
      if (a.online != b.online) return a.online ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return list;
  }

  int get onlinePeers => peers.where((p) => p.online).length;
  List<String> get localIps => _sync?.localIps ?? const [];
  int get syncPortInUse => _sync?.port ?? 0;

  /// Yerel ağ sürümünde "gönderilmeyi bekleyen" kavramı yok
  int get pendingChanges => 0;

  static String defaultDeviceName() {
    if (Platform.isAndroid) return 'Android telefon';
    if (Platform.isIOS) return 'iPhone';
    if (Platform.isWindows) return 'Windows bilgisayar';
    if (Platform.isMacOS) return 'Mac';
    return 'Bilgisayar';
  }

  /// Kurulum ekranında gösterilen yeni ağ kodu (bir kez üretilip saklanır)
  String draftCode() {
    var c = _prefs.getString('draft_code');
    if (c == null) {
      c = generateGroupCode();
      _prefs.setString('draft_code', c);
    }
    return c;
  }

  void saveDraftCode(String c) => _prefs.setString('draft_code', c);

  // ---------------- kurulum ----------------

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    if (groupCode.isNotEmpty) await _startSession();
    loading = false;
    notifyListeners();
  }

  /// İlk kurulum: cihaz adı ve ağ kodu.
  Future<void> setup(String name, String code) async {
    await _prefs.setString('device_name', name.trim().isEmpty ? defaultDeviceName() : name.trim());
    await _prefs.setString('group_code', code.trim().toUpperCase());
    await _prefs.remove('draft_code');
    await _startSession();
    notifyListeners();
  }

  Future<void> renameDevice(String name) async {
    if (name.trim().isEmpty) return;
    await _prefs.setString('device_name', name.trim());
    _sync?.deviceName = name.trim();
    notifyListeners();
  }

  /// Ağdan ayrıl: notlar bu cihazda kalır, ama artık eşitlenmez.
  Future<void> logout() async {
    await _sync?.stop();
    _sync = null;
    await _db?.close();
    _db = null;
    await _prefs.remove('group_code');
    folders = [];
    notes = [];
    attachments = {};
    syncState = SyncState.idle;
    notifyListeners();
  }

  Future<void> _startSession() async {
    final box = await CryptoBox.fromCode(groupCode);
    // Her ağ kodu için ayrı yerel veritabanı
    _db = await LocalDb.open('notlar_yerel_${box.groupId}.db');
    await _reload();
    _maybeAutoBackup();
    _sync = LanSync(
      db: _db!,
      box: box,
      deviceId: deviceId,
      deviceName: deviceName.isEmpty ? defaultDeviceName() : deviceName,
      onDataChanged: () async {
        await _reload();
        notifyListeners();
      },
      onPeersChanged: notifyListeners,
      onState: (s, err) {
        syncState = s;
        syncError = err;
        if (s == SyncState.ok) lastSync = DateTime.now();
        notifyListeners();
      },
    );
    await _sync!.start();
  }

  // ---------------- yedekleme ----------------

  bool get autoBackupEnabled => _prefs.getBool('auto_backup') ?? true;

  Future<void> setAutoBackup(bool v) async {
    await _prefs.setBool('auto_backup', v);
    notifyListeners();
    if (v) _maybeAutoBackup();
  }

  Future<void> _maybeAutoBackup() async {
    if (!autoBackupEnabled || _db == null) return;
    try {
      await Backup.autoBackup(_db!, appTitle);
    } catch (e) {
      debugPrint('Otomatik yedek alınamadı: $e');
    }
  }

  Future<Uint8List> buildBackup() => Backup.create(_db!, appName: appTitle);

  /// Geri yüklenen kayıtlar diğer cihazlara da yayılır (zamanları "şimdi" yapılır)
  Future<RestoreResult> restoreBackup(Uint8List bytes) async {
    final r = await Backup.restore(_db!, bytes, markDirty: false);
    await _reload();
    _changed();
    return r;
  }

  Future<void> _reload() async {
    folders = await _db!.allFolders();
    notes = await _db!.allNotes();
    attachments = {for (final a in await _db!.allAttachments()) a.id: a};
  }

  Future<void> syncNow() async {
    final s = _sync;
    if (s == null) return;
    if (!s.peers.values.any((p) => p.online)) await s.scan();
    await s.syncNow();
  }

  Future<String?> addPeerByAddress(String address) async {
    final r = await _sync?.addPeerByAddress(address);
    notifyListeners();
    return r;
  }

  void forgetPeer(String id) => _sync?.forgetPeer(id);

  void _changed() {
    notifyListeners();
    _sync?.schedule();
  }

  /// Her değişiklikte Android ana ekran widget'ı da güncellensin
  @override
  void notifyListeners() {
    super.notifyListeners();
    HomeWidgets.schedule(appTitle, () => notes, () => folders);
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---------------- sorgular ----------------

  Folder? folderById(String? id) {
    if (id == null) return null;
    for (final f in folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  Note? noteById(String? id) {
    if (id == null) return null;
    for (final n in notes) {
      if (n.id == id) return n;
    }
    return null;
  }

  List<Folder> childFolders(String? parent) {
    final list = folders.where((f) => !f.isDeleted && f.parent == parent).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  List<Note> notesIn(String? folder) {
    final list = notes.where((n) => !n.isDeleted && n.folder == folder).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.modified.compareTo(a.modified);
      });
    return list;
  }


  int noteCount(String folderId) =>
      notes.where((n) => !n.isDeleted && n.folder == folderId).length;

  /// Klasörün yolu (en üstten kendisine kadar)
  List<Folder> pathOf(String? folderId) {
    final path = <Folder>[];
    var cur = folderById(folderId);
    final seen = <String>{};
    while (cur != null && seen.add(cur.id)) {
      path.insert(0, cur);
      cur = folderById(cur.parent);
    }
    return path;
  }

  Set<String> _subtree(String folderId) {
    final ids = <String>{folderId};
    var added = true;
    while (added) {
      added = false;
      for (final f in folders) {
        if (f.parent != null && ids.contains(f.parent) && ids.add(f.id)) added = true;
      }
    }
    return ids;
  }

  List<Folder> get trashedFolders => folders
      .where((f) => f.isDeleted && !(folderById(f.parent)?.isDeleted ?? false))
      .toList();

  List<Note> get trashedNotes => notes
      .where((n) => n.isDeleted && !(folderById(n.folder)?.isDeleted ?? false))
      .toList()
    ..sort((a, b) => b.modified.compareTo(a.modified));

  // ---------------- klasör işlemleri ----------------

  Future<Folder> createFolder(String name, String? parent) async {
    final f = Folder(id: newId(), name: name.trim(), parent: parent, modified: _now);
    await _db!.putFolder(f);
    folders.add(f);
    _changed();
    return f;
  }

  Future<void> renameFolder(Folder f, String name) async {
    f
      ..name = name.trim()
      ..modified = _now
      ..dirty = false;
    await _db!.putFolder(f);
    _changed();
  }

  /// Klasörü, içindeki alt klasörler ve notlarla birlikte çöpe atar.
  Future<void> trashFolder(Folder folder) async {
    final ts = pbNow();
    final ids = _subtree(folder.id);
    for (final f in folders.where((f) => ids.contains(f.id) && !f.isDeleted)) {
      f
        ..deletedAt = ts
        ..modified = _now
        ..dirty = false;
      await _db!.putFolder(f);
    }
    for (final n in notes.where((n) => ids.contains(n.folder) && !n.isDeleted)) {
      n
        ..deletedAt = ts
        ..modified = _now
        ..dirty = false;
      await _db!.putNote(n);
    }
    _changed();
  }

  Future<void> restoreFolder(Folder folder) async {
    final ts = folder.deletedAt;
    final ids = _subtree(folder.id);
    for (final f in folders.where((f) => ids.contains(f.id) && f.deletedAt == ts)) {
      f
        ..deletedAt = null
        ..modified = _now
        ..dirty = false;
      await _db!.putFolder(f);
    }
    // Üst klasörü yoksa veya çöpteyse en üste taşı
    final parent = folderById(folder.parent);
    if (parent == null || parent.isDeleted) {
      folder.parent = null;
      await _db!.putFolder(folder);
    }
    for (final n in notes.where((n) => ids.contains(n.folder) && n.deletedAt == ts)) {
      n
        ..deletedAt = null
        ..modified = _now
        ..dirty = false;
      await _db!.putNote(n);
    }
    _changed();
  }

  Future<void> deleteFolderForever(Folder folder) async {
    final ids = _subtree(folder.id);
    for (final n in notes.where((n) => ids.contains(n.folder)).toList()) {
      await _deleteNoteRecord(n);
    }
    for (final id in ids) {
      await _db!.addTombstone('folders', id);
      await _db!.deleteLocal('folders', id);
    }
    folders.removeWhere((f) => ids.contains(f.id));
    _changed();
  }

  // ---------------- not işlemleri ----------------

  Future<Note> createNote(String? folder) async {
    final n = Note(id: newId(), folder: folder, modified: _now);
    await _db!.putNote(n);
    notes.add(n);
    _changed();
    return n;
  }

  Future<void> saveNote(Note n, {required String title, required String body}) async {
    if (n.title == title && n.body == body) return;
    n
      ..title = title
      ..content = NoteContent.withBody(n.content, body)
      ..modified = _now
      ..dirty = false;
    n.plainText = NoteContent.plainText(n.title, n.content);
    await _db!.putNote(n);
    _changed();
  }

  Future<void> setNoteColor(Note n, String color) async {
    n
      ..color = color
      ..modified = _now
      ..dirty = false;
    await _db!.putNote(n);
    _changed();
  }

  Future<void> setFolderColor(Folder f, String color) async {
    f
      ..color = color
      ..modified = _now
      ..dirty = false;
    await _db!.putFolder(f);
    _changed();
  }

  Future<void> togglePin(Note n) async {
    n
      ..pinned = !n.pinned
      ..modified = _now
      ..dirty = false;
    await _db!.putNote(n);
    _changed();
  }

  Future<void> trashNote(Note n) async {
    n
      ..deletedAt = pbNow()
      ..modified = _now
      ..dirty = false;
    await _db!.putNote(n);
    _changed();
  }

  Future<void> restoreNote(Note n) async {
    final f = folderById(n.folder);
    if (f == null || f.isDeleted) n.folder = null;
    n
      ..deletedAt = null
      ..modified = _now
      ..dirty = false;
    await _db!.putNote(n);
    _changed();
  }

  Future<void> deleteNoteForever(Note n) async {
    await _deleteNoteRecord(n);
    _changed();
  }

  Future<void> _deleteNoteRecord(Note n) async {
    await _db!.addTombstone('notes', n.id);
    await _db!.deleteLocal('notes', n.id);
    notes.removeWhere((x) => x.id == n.id);
    // Sunucu notun eklerini kendisi siler; burada sadece cihazdakileri temizle
    for (final a in attachments.values.where((a) => a.note == n.id).toList()) {
      await _deleteAttachmentFile(a);
      await _db!.deleteLocal('attachments', a.id);
      attachments.remove(a.id);
    }
  }

  /// Not içeriğini (bloklar dahil) kaydeder.
  Future<void> saveNoteContent(Note n,
      {required String title, required Map<String, dynamic> content}) async {
    n
      ..title = title
      ..content = content
      ..modified = _now
      ..dirty = false;
    n.plainText = NoteContent.plainText(title, content);
    await _db!.putNote(n);
    _changed();
  }

  // ---------------- ekler (foto, dosya) ----------------

  /// Seçilen dosyayı uygulama klasörüne kopyalar ve ek kaydı oluşturur.
  Future<Attachment> addAttachment(String noteId, String sourcePath,
      {required String kind, String? name}) async {
    final id = newId();
    final fileName = name ?? p.basename(sourcePath);
    final dir = await LocalDb.attachmentsDir();
    final dest = p.join(dir, '${id}_${_safeName(fileName)}');
    await File(sourcePath).copy(dest);
    final a = Attachment(
      id: id,
      note: noteId,
      kind: kind,
      originalName: fileName,
      mime: guessMime(fileName),
      size: await File(dest).length(),
      localPath: dest,
      modified: _now,
    );
    await _db!.putAttachment(a);
    attachments[id] = a;
    _changed();
    return a;
  }

  Future<void> removeAttachment(String id) async {
    final a = attachments.remove(id);
    if (a == null) return;
    await _db!.addTombstone('attachments', id);
    await _deleteAttachmentFile(a);
    await _db!.deleteLocal('attachments', id);
    _changed();
  }

  Future<void> _deleteAttachmentFile(Attachment a) async {
    final path = a.localPath;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Ekin cihazdaki dosya yolunu döndürür; yoksa sunucudan indirir.
  Future<String?> ensureLocalFile(String attachmentId) async {
    final a = attachments[attachmentId];
    if (a == null) return null;
    if (a.localPath != null && await File(a.localPath!).exists()) return a.localPath;
    // Dosya bu cihazda yok: ağdaki diğer cihazlardan iste
    final path = await _sync?.fetchFile(a.id);
    if (path == null) throw Exception('Dosya ağdaki cihazlarda bulunamadı');
    a.localPath = path;
    return path;
  }

  static String _safeName(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

  Future<void> emptyTrash() async {
    for (final f in trashedFolders) {
      await deleteFolderForever(f);
    }
    for (final n in trashedNotes) {
      await _deleteNoteRecord(n);
    }
    _changed();
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'local_db.dart';

/// Geri yükleme sonucu
class RestoreResult {
  final int folders, notes, attachments, skipped;
  const RestoreResult(this.folders, this.notes, this.attachments, this.skipped);
  int get total => folders + notes + attachments;
}

/// Yerel yedekleme: tüm klasörler, notlar ve ekler (dosyalarıyla) tek bir .zip dosyasına.
///
/// Zip içeriği:
///   notlarim-yedek.json   -> kayıtlar (klasörler, notlar, ek bilgileri)
///   ekler/<ek-id>         -> eklerin dosyaları
class Backup {
  static const _dataFile = 'notlarim-yedek.json';
  static const _tables = ['folders', 'notes', 'attachments'];

  /// Yedek dosyası oluşturur (zip baytları)
  static Future<Uint8List> create(LocalDb db, {required String appName}) async {
    final archive = Archive();
    final data = <String, dynamic>{
      'format': 1,
      'app': appName,
      'created': DateTime.now().toIso8601String(),
    };
    for (final t in _tables) {
      final rows = <Map<String, Object?>>[];
      for (final r in await db.db.query(t)) {
        final row = Map<String, Object?>.from(r);
        if (t == 'attachments') {
          final path = row.remove('local_path') as String?;
          row.remove('remote_file');
          if (path != null && await File(path).exists()) {
            archive.addFile(ArchiveFile.bytes('ekler/${row['id']}', await File(path).readAsBytes()));
            row['has_file'] = 1;
          }
        }
        rows.add(row);
      }
      data[t] = rows;
    }
    archive.addFile(ArchiveFile.bytes(_dataFile, utf8.encode(const JsonEncoder.withIndent(' ').convert(data))));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Yedeği mevcut notlarla birleştirir. Hiçbir şey silinmez; aynı kayıt iki
  /// tarafta da varsa daha yeni olan kalır.
  /// [markDirty]: sunuculu sürümde geri yüklenenler sunucuya gönderilsin diye işaretlenir.
  static Future<RestoreResult> restore(LocalDb db, Uint8List bytes, {required bool markDirty}) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw Exception('Bu dosya geçerli bir yedek değil.');
    }
    final dataFile = archive.files.where((f) => f.name == _dataFile).firstOrNull;
    if (dataFile == null) throw Exception('Bu dosya bir not yedeği değil.');
    final data = jsonDecode(utf8.decode(dataFile.content)) as Map<String, dynamic>;
    final files = {for (final f in archive.files) if (f.isFile) f.name: f};

    final now = DateTime.now().millisecondsSinceEpoch;
    final counts = {'folders': 0, 'notes': 0, 'attachments': 0};
    var skipped = 0;
    final attDir = await LocalDb.attachmentsDir();

    for (final t in _tables) {
      final columns = (await db.db.rawQuery('PRAGMA table_info($t)')).map((c) => c['name'] as String).toSet();
      for (final raw in (data[t] as List? ?? const [])) {
        final row = Map<String, Object?>.from(raw as Map);
        final id = row['id'] as String?;
        if (id == null) continue;
        final mod = (row['modified'] as num?)?.toInt() ?? 0;
        final local = (await db.db.query(t, where: 'id = ?', whereArgs: [id])).firstOrNull;
        if (local != null && ((local['modified'] as int?) ?? 0) >= mod) {
          skipped++;
          continue;
        }
        final hasFile = row.remove('has_file') == 1;
        row.removeWhere((k, _) => !columns.contains(k));
        row['modified'] = now; // geri yüklenen kayıt "en yeni" olsun ki her yere yayılsın
        row['dirty'] = markDirty ? 1 : 0;
        if (t == 'attachments') {
          row['remote_file'] = null; // sunucuya yeniden yüklensin
          final f = files['ekler/$id'];
          if (hasFile && f != null) {
            final name = (row['original_name'] as String? ?? 'dosya').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
            final dest = p.join(attDir, '${id}_$name');
            await File(dest).writeAsBytes(f.content);
            row['local_path'] = dest;
          } else {
            row['local_path'] = local?['local_path'];
          }
        }
        await db.db.insert(t, row, conflictAlgorithm: ConflictAlgorithm.replace);
        // Yerel ağ sürümünde: bu kayıt için "silindi" işareti varsa kaldır
        try {
          await db.db.delete('tombstones', where: 'collection = ? AND id = ?', whereArgs: [t, id]);
        } catch (_) {}
        counts[t] = counts[t]! + 1;
      }
    }
    return RestoreResult(counts['folders']!, counts['notes']!, counts['attachments']!, skipped);
  }

  // ---------------- otomatik yedek ----------------

  /// Otomatik yedeklerin klasörü:
  ///  Windows: Belgeler\<Uygulama> Yedekleri
  ///  Android: Android/data/<paket>/files/Yedekler (USB ile bilgisayardan erişilebilir)
  static Future<Directory> autoDir(String appName) async {
    Directory base;
    if (Platform.isAndroid) {
      base = (await getExternalStorageDirectory()) ?? await getApplicationSupportDirectory();
      base = Directory(p.join(base.path, 'Yedekler'));
    } else {
      base = Directory(p.join((await getApplicationDocumentsDirectory()).path, '$appName Yedekleri'));
    }
    if (!await base.exists()) await base.create(recursive: true);
    return base;
  }

  static Future<List<File>> autoBackups(String appName) async {
    final dir = await autoDir(appName);
    final list = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zip')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return list;
  }

  /// Bugün için yedek yoksa alır; en yeni [keep] yedeği saklar.
  static Future<File?> autoBackup(LocalDb db, String appName, {int keep = 7}) async {
    final dir = await autoDir(appName);
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final file = File(p.join(dir.path, 'otomatik_${d.year}-${two(d.month)}-${two(d.day)}.zip'));
    if (await file.exists()) return null;
    // Boş veritabanını yedekleme
    final count = Sqflite.firstIntValue(await db.db.rawQuery('SELECT COUNT(*) FROM notes')) ?? 0;
    if (count == 0) return null;
    await file.writeAsBytes(await create(db, appName: appName));
    final all = await autoBackups(appName);
    for (final old in all.skip(keep)) {
      try {
        await old.delete();
      } catch (_) {}
    }
    return file;
  }

  static String fileNameNow(String appName) {
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final slug = appName.replaceAll('ı', 'i').replaceAll(' ', '');
    return '$slug-yedek-${d.year}-${two(d.month)}-${two(d.day)}_${two(d.hour)}${two(d.minute)}.zip';
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as pth;
import 'package:sqflite/sqflite.dart';

import '../config.dart';
import 'crypto_box.dart';
import 'local_db.dart';

enum SyncState { idle, syncing, ok, offline, error }

/// Aynı ağ kodunu kullanan, ağda bulunan başka bir cihaz.
class Peer {
  final String id;
  String name;
  String host;
  int port;
  DateTime lastSeen;
  DateTime? lastSync;
  String? error;

  Peer({required this.id, required this.name, required this.host, required this.port, DateTime? lastSeen})
      : lastSeen = lastSeen ?? DateTime.fromMillisecondsSinceEpoch(0);

  bool get online => DateTime.now().difference(lastSeen) < const Duration(seconds: 90);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'host': host, 'port': port};
}

/// Sunucusuz eşitleme: her cihaz hem küçük bir HTTP sunucusu çalıştırır hem de
/// ağdaki diğer cihazlara bağlanır. Tüm veri ağ koduyla şifrelenir.
///
/// Bir eşitleme turu (A, B'ye bağlanır):
///   1) A -> B: "elimdeki kayıtlar ve silinenler" listesi
///   2) B: A'nın silinenlerini uygular, A'da olmayan / eski olanları geri yollar,
///      kendisinde olmayan / eski olanların listesini ister
///   3) A: gelenleri uygular, istenenleri B'ye gönderir
/// Çakışmada (aynı kayıt iki yerde değişmişse) en son değiştirilen kazanır.
class LanSync {
  final LocalDb db;
  final CryptoBox box;
  final String deviceId;
  String deviceName;
  final VoidCallback onDataChanged;
  final VoidCallback onPeersChanged;
  final void Function(SyncState state, String? error) onState;

  HttpServer? _server;
  RawDatagramSocket? _udp;
  final _timers = <Timer>[];
  Timer? _debounce;
  bool _running = false;
  bool _again = false;
  bool _stopped = false;

  final Map<String, Peer> peers = {};
  int port = syncPort;
  List<String> localIps = [];

  LanSync({
    required this.db,
    required this.box,
    required this.deviceId,
    required this.deviceName,
    required this.onDataChanged,
    required this.onPeersChanged,
    required this.onState,
  });

  // ================= başlat / durdur =================

  Future<void> start() async {
    await _loadKnownPeers();
    await _refreshLocalIps();
    await _startServer();
    await _startDiscovery();
    _timers.add(Timer.periodic(const Duration(seconds: 15), (_) => syncNow()));
    _timers.add(Timer.periodic(const Duration(seconds: 10), (_) => _broadcast()));
    _timers.add(Timer.periodic(const Duration(minutes: 2), (_) {
      if (!peers.values.any((p) => p.online)) scan();
    }));
    // Bilinen cihazlara hemen bir merhaba de, sonra ağı tara
    for (final p in peers.values.toList()) {
      _hello(p.host, p.port);
    }
    scan();
  }

  Future<void> stop() async {
    _stopped = true;
    _debounce?.cancel();
    for (final t in _timers) {
      t.cancel();
    }
    _udp?.close();
    await _server?.close(force: true);
  }

  /// Yerel değişiklikten kısa süre sonra eşitle
  void schedule([Duration delay = const Duration(milliseconds: 1500)]) {
    _debounce?.cancel();
    _debounce = Timer(delay, syncNow);
  }

  Future<void> _refreshLocalIps() async {
    try {
      final ips = <String>[];
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (_isPrivate(a.address)) ips.add(a.address);
        }
      }
      localIps = ips;
    } catch (_) {}
  }

  static bool _isPrivate(String ip) =>
      ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);

  // ================= cihaz bulma =================

  Future<void> _startDiscovery() async {
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udp!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = _udp?.receive();
        if (dg == null) return;
        try {
          final m = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          if (m['app'] == appId && m['group'] == box.groupId && m['device'] != deviceId) {
            _seen(m['device'] as String, m['name'] as String? ?? '', dg.address.address,
                (m['port'] as num?)?.toInt() ?? syncPort);
          }
        } catch (_) {}
      });
      _broadcast();
    } catch (e) {
      debugPrint('UDP keşif başlatılamadı: $e');
    }
  }

  void _broadcast() {
    final udp = _udp;
    if (udp == null) return;
    final msg = utf8.encode(jsonEncode(_helloJson()));
    final targets = <String>{'255.255.255.255'};
    for (final ip in localIps) {
      targets.add('${ip.substring(0, ip.lastIndexOf('.'))}.255');
    }
    for (final t in targets) {
      try {
        udp.send(msg, InternetAddress(t), discoveryPort);
      } catch (_) {}
    }
  }

  Map<String, dynamic> _helloJson() =>
      {'app': appId, 'group': box.groupId, 'device': deviceId, 'name': deviceName, 'port': port};

  void _seen(String id, String name, String host, int port) {
    final known = peers[id];
    final isNew = known == null || !known.online;
    if (known == null) {
      peers[id] = Peer(id: id, name: name, host: host, port: port, lastSeen: DateTime.now());
    } else {
      known
        ..name = name
        ..host = host
        ..port = port
        ..lastSeen = DateTime.now();
    }
    if (isNew) {
      _saveKnownPeers();
      onPeersChanged();
      schedule(const Duration(milliseconds: 300));
    }
  }

  /// Bir adreste aynı gruptan bir cihaz var mı? Varsa listeye ekler.
  /// Dönüş: null = bulundu, aksi halde Türkçe hata mesajı
  Future<String?> _hello(String host, int port) async {
    try {
      final res = await http
          .get(Uri.parse('http://$host:$port/v1/hello'))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return 'Cihaz yanıt vermedi';
      final m = jsonDecode(res.body) as Map<String, dynamic>;
      if (m['app'] != appId) return 'Bu adreste Defterim çalışmıyor';
      if (m['device'] == deviceId) return 'Bu adres bu cihazın kendisi';
      if (m['group'] != box.groupId) return 'O cihaz farklı bir ağ kodu kullanıyor';
      _seen(m['device'] as String, m['name'] as String? ?? '', host, (m['port'] as num?)?.toInt() ?? port);
      return null;
    } catch (_) {
      return 'Cihaza ulaşılamadı';
    }
  }

  /// Elle IP ile cihaz ekleme
  Future<String?> addPeerByAddress(String address) {
    final parts = address.trim().split(':');
    final host = parts.first;
    final port = parts.length > 1 ? int.tryParse(parts[1]) ?? syncPort : syncPort;
    return _hello(host, port);
  }

  void forgetPeer(String id) {
    peers.remove(id);
    _saveKnownPeers();
    onPeersChanged();
  }

  /// Ağdaki tüm adresleri tarar (yayınların engellendiği ağlar için yedek yol)
  Future<void> scan() async {
    await _refreshLocalIps();
    final jobs = <Future<void>>[];
    for (final ip in localIps) {
      final prefix = ip.substring(0, ip.lastIndexOf('.'));
      for (var i = 1; i < 255; i++) {
        final host = '$prefix.$i';
        if (host == ip) continue;
        jobs.add(() async {
          try {
            final s = await Socket.connect(host, syncPort, timeout: const Duration(milliseconds: 500));
            s.destroy();
            await _hello(host, syncPort);
          } catch (_) {}
        }());
      }
    }
    await Future.wait(jobs);
  }

  Future<void> _loadKnownPeers() async {
    try {
      final s = await db.getMeta('peers');
      if (s == null) return;
      for (final m in (jsonDecode(s) as List).cast<Map<String, dynamic>>()) {
        peers[m['id'] as String] = Peer(
            id: m['id'] as String, name: m['name'] as String? ?? '', host: m['host'] as String, port: m['port'] as int);
      }
    } catch (_) {}
  }

  Future<void> _saveKnownPeers() =>
      db.setMeta('peers', jsonEncode(peers.values.map((p) => p.toJson()).toList()));

  // ================= sunucu tarafı =================

  Future<void> _startServer() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, syncPort);
    } catch (_) {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0); // port doluysa rastgele
    }
    port = _server!.port;
    _server!.listen(_handle, onError: (_) {});
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method == 'GET' && req.uri.path == '/v1/hello') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(_helloJson()));
        return;
      }
      if (req.method != 'POST') {
        res.statusCode = 404;
        return;
      }
      final body = await req.fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d));
      Map<String, dynamic> m;
      try {
        m = await box.decryptJson(body.takeBytes());
      } catch (_) {
        res.statusCode = 403; // yanlış ağ kodu
        return;
      }
      final remote = req.connectionInfo?.remoteAddress.address;
      if (m['device'] is String && remote != null) {
        _seen(m['device'] as String, m['name'] as String? ?? '', remote, (m['port'] as num?)?.toInt() ?? syncPort);
      }

      Object reply;
      switch (req.uri.path) {
        case '/v1/sync':
          final (out, changed) = await _answerSync(m);
          reply = out;
          if (changed) onDataChanged();
        case '/v1/push':
          final changed = await _applyIncoming(
              (m['records'] as Map?)?.cast<String, dynamic>() ?? {}, const {});
          reply = {'ok': true};
          if (changed) {
            onDataChanged();
            _fetchMissingFiles();
          }
        case '/v1/file':
          final bytes = await _readLocalFile(m['id'] as String? ?? '');
          if (bytes == null) {
            res.statusCode = 404;
            return;
          }
          res.add(await box.encrypt(bytes));
          return;
        default:
          res.statusCode = 404;
          return;
      }
      res.add(await box.encryptJson(reply));
    } catch (e) {
      res.statusCode = 500;
    } finally {
      await res.close();
    }
  }

  Future<(Map<String, dynamic>, bool)> _answerSync(Map<String, dynamic> m) async {
    final theirTombs = (m['tombstones'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toInt())) ?? {};
    final theirMan = (m['manifest'] as Map?)?.cast<String, dynamic>() ?? {};
    final changed = await _applyTombstones(theirTombs);

    final myMan = await db.manifest();
    final myTombs = await db.tombstones();
    final records = <String, List<Map<String, Object?>>>{};
    final want = <String, List<String>>{};
    for (final t in LocalDb.syncTables) {
      final theirs = (theirMan[t] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toInt())) ?? {};
      final mine = myMan[t] ?? {};
      for (final e in mine.entries) {
        final tomb = theirTombs['$t:${e.key}'];
        if (tomb != null && tomb >= e.value) continue;
        final tm = theirs[e.key];
        if (tm == null || e.value > tm) (records[t] ??= []).add(await _export(t, e.key));
      }
      for (final e in theirs.entries) {
        final tomb = myTombs['$t:${e.key}'];
        if (tomb != null && tomb >= e.value) continue;
        final mm = mine[e.key];
        if (mm == null || e.value > mm) (want[t] ??= []).add(e.key);
      }
    }
    return ({'device': deviceId, 'records': records, 'tombstones': myTombs, 'want': want}, changed);
  }

  Future<Map<String, Object?>> _export(String table, String id) async {
    final r = Map<String, Object?>.from((await db.row(table, id))!);
    if (table == 'attachments') {
      r.remove('local_path'); // cihaza özel
      r.remove('remote_file');
    }
    r['dirty'] = 0;
    return r;
  }

  Future<List<int>?> _readLocalFile(String attachmentId) async {
    final r = await db.row('attachments', attachmentId);
    final path = r?['local_path'] as String?;
    if (path == null || !await File(path).exists()) return null;
    return File(path).readAsBytes();
  }

  // ================= gelen veriyi uygulama =================

  static const _columns = {
    'folders': {'id', 'name', 'parent', 'color', 'sort_order', 'deleted_at', 'modified', 'dirty'},
    'notes': {
      'id', 'folder', 'title', 'content', 'plain_text', 'pinned', 'favorite', 'color', 'deleted_at', 'modified', 'dirty'
    },
    'attachments': {'id', 'note', 'kind', 'original_name', 'mime', 'size', 'modified', 'dirty'},
  };

  Future<bool> _applyTombstones(Map<String, int> tombs) async {
    if (tombs.isEmpty) return false;
    final mine = await db.tombstones();
    var changed = false;
    for (final e in tombs.entries) {
      final i = e.key.indexOf(':');
      if (i < 0) continue;
      final table = e.key.substring(0, i), id = e.key.substring(i + 1);
      if (!LocalDb.syncTables.contains(table)) continue;
      final local = await db.row(table, id);
      if (local != null && ((local['modified'] as int?) ?? 0) > e.value) continue; // silindikten sonra değişmiş
      if (local != null) {
        if (table == 'attachments') await _deleteFile(local['local_path'] as String?);
        await db.deleteLocal(table, id);
        changed = true;
      }
      if ((mine[e.key] ?? 0) < e.value) await db.addTombstone(table, id, e.value);
    }
    return changed;
  }

  Future<bool> _applyIncoming(Map<String, dynamic> records, Map<String, int> tombs) async {
    var changed = await _applyTombstones(tombs);
    final myTombs = await db.tombstones();
    for (final t in LocalDb.syncTables) {
      for (final raw in (records[t] as List? ?? const [])) {
        final row = Map<String, Object?>.from(raw as Map)..removeWhere((k, _) => !_columns[t]!.contains(k));
        final id = row['id'] as String?;
        final mod = (row['modified'] as num?)?.toInt() ?? 0;
        if (id == null) continue;
        final tomb = myTombs['$t:$id'];
        if (tomb != null && tomb >= mod) continue;
        final local = await db.row(t, id);
        if (local != null && ((local['modified'] as int?) ?? 0) >= mod) continue;
        row['dirty'] = 0;
        if (t == 'attachments') row['local_path'] = local?['local_path'];
        await db.db.insert(t, row, conflictAlgorithm: ConflictAlgorithm.replace);
        changed = true;
      }
    }
    return changed;
  }

  Future<void> _deleteFile(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  // ================= istemci tarafı =================

  Future<List<int>> _post(Peer p, String path, Object body, {Duration timeout = const Duration(seconds: 20)}) async {
    final res = await http
        .post(Uri.parse('http://${p.host}:${p.port}$path'), body: await box.encryptJson(body))
        .timeout(timeout);
    if (res.statusCode == 403) throw Exception('${p.name}: ağ kodu uyuşmuyor');
    if (res.statusCode != 200) throw Exception('${p.name}: hata ${res.statusCode}');
    return res.bodyBytes;
  }

  Map<String, dynamic> _me() => {'device': deviceId, 'name': deviceName, 'port': port};

  Future<void> syncNow() async {
    if (_stopped) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final targets = peers.values.toList();
    if (targets.isEmpty) {
      onState(SyncState.offline, 'Ağda başka cihaz bulunamadı');
      _running = false;
      return;
    }
    onState(SyncState.syncing, null);
    var ok = 0;
    var changed = false;
    String? lastError;
    for (final p in targets) {
      // Uzun süredir görülmeyen cihazı her turda yorma
      if (!p.online && p.lastSync != null && DateTime.now().difference(p.lastSync!) < const Duration(minutes: 1)) {
        continue;
      }
      try {
        changed |= await _syncWith(p);
        p
          ..lastSync = DateTime.now()
          ..lastSeen = DateTime.now()
          ..error = null;
        ok++;
      } catch (e) {
        p.error = e.toString().replaceFirst('Exception: ', '');
        lastError = p.error;
      }
    }
    onPeersChanged();
    if (changed) {
      onDataChanged();
      _fetchMissingFiles();
    }
    if (ok > 0) {
      onState(SyncState.ok, null);
    } else {
      onState(SyncState.offline, lastError ?? 'Diğer cihazlara ulaşılamadı');
    }
    _running = false;
    if (_again && !_stopped) {
      _again = false;
      scheduleMicrotask(syncNow);
    }
  }

  Future<bool> _syncWith(Peer p) async {
    final reply = await box.decryptJson(await _post(p, '/v1/sync', {
      ..._me(),
      'manifest': await db.manifest(),
      'tombstones': await db.tombstones(),
    }));
    final tombs = (reply['tombstones'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toInt())) ?? {};
    final changed = await _applyIncoming((reply['records'] as Map?)?.cast<String, dynamic>() ?? {}, tombs);

    final want = (reply['want'] as Map?)?.cast<String, dynamic>() ?? {};
    final out = <String, List<Map<String, Object?>>>{};
    for (final t in LocalDb.syncTables) {
      for (final id in (want[t] as List? ?? const []).cast<String>()) {
        if (await db.row(t, id) != null) (out[t] ??= []).add(await _export(t, id));
      }
    }
    if (out.isNotEmpty) await _post(p, '/v1/push', {..._me(), 'records': out});
    return changed;
  }

  // ================= dosyalar =================

  /// Bu cihazda dosyası olmayan ekleri diğer cihazlardan indir
  Future<void> _fetchMissingFiles() async {
    final rows = await db.db.query('attachments');
    for (final r in rows) {
      final path = r['local_path'] as String?;
      if (path != null && await File(path).exists()) continue;
      await fetchFile(r['id'] as String);
    }
  }

  /// Eki ağdaki cihazlardan indirir; başarılıysa dosya yolunu döndürür.
  Future<String?> fetchFile(String attachmentId) async {
    final r = await db.row('attachments', attachmentId);
    if (r == null) return null;
    for (final p in peers.values.where((p) => p.online || p.lastSync != null).toList()) {
      try {
        final enc = await _post(p, '/v1/file', {..._me(), 'id': attachmentId},
            timeout: const Duration(minutes: 2));
        final bytes = await box.decrypt(enc);
        final dir = await LocalDb.attachmentsDir();
        final name = (r['original_name'] as String? ?? 'dosya').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final dest = pth.join(dir, '${attachmentId}_$name');
        await File(dest).writeAsBytes(bytes);
        await db.db.update('attachments', {'local_path': dest}, where: 'id = ?', whereArgs: [attachmentId]);
        return dest;
      } catch (_) {}
    }
    return null;
  }
}

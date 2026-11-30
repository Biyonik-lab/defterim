import 'dart:math';

final _rand = Random.secure();
const _idChars = 'abcdefghijklmnopqrstuvwxyz0123456789';

/// PocketBase uyumlu 15 karakterlik kimlik üretir.
/// Kimlikleri cihazda ürettiğimiz için not çevrimdışıyken de oluşturulabilir.
String newId() =>
    List.generate(15, (_) => _idChars[_rand.nextInt(_idChars.length)]).join();

/// PocketBase'in tarih formatında şu anki zaman: "2026-11-30 12:00:00.000Z"
String pbNow() {
  final s = DateTime.now().toUtc().toIso8601String().replaceFirst('T', ' ');
  // mikro saniyeleri at: ...00.123456Z -> ...00.123Z
  final dot = s.indexOf('.');
  return dot == -1 ? s : '${s.substring(0, min(dot + 4, s.length - 1))}Z';
}

int parsePbDate(String? s) {
  if (s == null || s.isEmpty) return 0;
  return DateTime.tryParse(s.replaceFirst(' ', 'T'))?.millisecondsSinceEpoch ?? 0;
}

String guessMime(String name) {
  final ext = name.split('.').last.toLowerCase();
  const map = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif',
    'webp': 'image/webp', 'heic': 'image/heic', 'pdf': 'application/pdf',
    'txt': 'text/plain', 'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'zip': 'application/zip', 'mp3': 'audio/mpeg', 'm4a': 'audio/mp4', 'mp4': 'video/mp4',
  };
  return map[ext] ?? 'application/octet-stream';
}

bool isImageName(String name) =>
    const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(name.split('.').last.toLowerCase());

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

String formatDate(int ms) {
  if (ms == 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(d.hour)}:${two(d.minute)}';
  if (d.year == now.year && d.month == now.month && d.day == now.day) {
    return 'Bugün $time';
  }
  return '${two(d.day)}.${two(d.month)}.${d.year} $time';
}

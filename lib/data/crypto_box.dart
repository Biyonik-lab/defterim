import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Ağ koduna bağlı şifreleme. Aynı kodu bilen cihazlar birbirinin verisini
/// açabilir; bilmeyen biri (aynı Wi-Fi'de olsa bile) hiçbir şey okuyamaz.
class CryptoBox {
  final SecretKey _key;
  final String groupId; // grubu tanıtan, anahtarı açığa vermeyen kısa kimlik
  static final _aes = AesGcm.with256bits();

  CryptoBox._(this._key, this.groupId);

  static Future<CryptoBox> fromCode(String code) async {
    final normalized = code.trim().toUpperCase();
    // Anahtar: PBKDF2 (tahmin denemelerini yavaşlatır)
    final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 60000, bits: 256);
    final key = await pbkdf2.deriveKeyFromPassword(
      password: normalized,
      nonce: utf8.encode('notlarim-yerel-anahtar'),
    );
    // Grup kimliği: ayrı bir tuzla özet, ilk 16 karakter
    final h = await Sha256().hash(utf8.encode('notlarim-yerel-grup:$normalized'));
    final gid = h.bytes.take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return CryptoBox._(key, gid);
  }

  Future<Uint8List> encrypt(List<int> clear) async {
    final box = await _aes.encrypt(clear, secretKey: _key);
    return Uint8List.fromList(box.concatenation());
  }

  /// Yanlış anahtarla şifrelenmiş veri gelirse hata fırlatır.
  Future<List<int>> decrypt(List<int> data) async {
    final box = SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16, copy: false);
    return _aes.decrypt(box, secretKey: _key);
  }

  Future<Uint8List> encryptJson(Object value) => encrypt(utf8.encode(jsonEncode(value)));

  Future<Map<String, dynamic>> decryptJson(List<int> data) async =>
      jsonDecode(utf8.decode(await decrypt(data))) as Map<String, dynamic>;
}

/// Kolay okunur rastgele ağ kodu üretir: örn. "K7QM-29XP-H4TC"
String generateGroupCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // karışan harfler (O/0, I/1) yok
  final rnd = SecretKeyData.random(length: 12).bytes;
  final s = rnd.map((b) => chars[b % chars.length]).join();
  return '${s.substring(0, 4)}-${s.substring(4, 8)}-${s.substring(8, 12)}';
}

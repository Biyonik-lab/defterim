import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../theme.dart';
import 'models.dart';
import 'util.dart';

/// Android ana ekran widget'ları ile köprü.
///  - "Son notlar" widget'ı: sabitlenenler önce, en son değişen 5 not
///  - "Yeni not" widget'ı: tek dokunuşla yeni not açar
/// Widget'a dokununca uygulama `<şema>://note?id=...` veya `<şema>://new` adresiyle açılır.
class HomeWidgets {
  static const _notesProvider = 'com.notsunucu.notlarim.NotesWidgetProvider';
  static const _quickProvider = 'com.notsunucu.notlarim.QuickNoteWidgetProvider';
  static const rows = 5;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Timer? _debounce;
  static String _last = '';

  /// Not listesi değişince çağrılır; art arda değişikliklerde bir kez günceller.
  static void schedule(String appName, List<Note> Function() notes) {
    if (!supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () => _update(appName, notes()));
  }

  static Future<void> _update(String appName, List<Note> all) async {
    final list = all.where((n) => !n.isDeleted).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.modified.compareTo(a.modified);
      });
    final data = <String, String>{
      'app_name': appName,
      'count': '${list.length}',
      'shown': '${list.length < rows ? list.length : rows}',
    };
    for (var i = 0; i < rows; i++) {
      final n = i < list.length ? list[i] : null;
      data['n${i}_id'] = n?.id ?? '';
      data['n${i}_title'] = n == null ? '' : _title(n);
      data['n${i}_sub'] = n == null ? '' : _subtitle(n);
      data['n${i}_time'] = n == null ? '' : formatDate(n.modified);
      data['n${i}_pin'] = n?.pinned == true ? '1' : '';
      final c = n == null ? null : labelColor(n.color);
      data['n${i}_color'] = c == null ? '' : '${c.toARGB32()}';
    }
    final sig = data.toString();
    if (sig == _last) return; // değişiklik yoksa widget'ı yorma
    _last = sig;
    try {
      for (final e in data.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
      await HomeWidget.updateWidget(qualifiedAndroidName: _notesProvider);
      await HomeWidget.updateWidget(qualifiedAndroidName: _quickProvider);
    } catch (e) {
      debugPrint('Widget güncellenemedi: $e');
    }
  }

  static String _title(Note n) {
    if (n.title.trim().isNotEmpty) return n.title.trim();
    final first = _texts(n).firstOrNull;
    if (first != null) return first.split('\n').first;
    return 'Başlıksız not';
  }

  static Iterable<String> _texts(Note n) => NoteContent.blocks(n.content)
      .where((b) => b['type'] == 'text')
      .map((b) => (b['text'] as String? ?? '').trim())
      .where((s) => s.isNotEmpty);

  static String _subtitle(Note n) {
    final blocks = NoteContent.blocks(n.content);
    // Başlık yoksa ilk satır başlık oldu: önizlemede sonrakileri göster
    final texts = _texts(n).toList();
    final preview = (n.title.trim().isEmpty ? texts.skip(1) : texts).join('  ').replaceAll('\n', ' ');
    if (preview.isNotEmpty) return preview;
    for (final b in blocks) {
      if (b['type'] == 'checklist') {
        final items = (b['items'] as List? ?? const []);
        final done = items.where((i) => i is Map && i['done'] == true).length;
        return '☑ $done/${items.length} tamamlandı';
      }
    }
    if (blocks.any((b) => b['type'] == 'image')) return '📷 Fotoğraf';
    if (blocks.any((b) => b['type'] == 'file')) return '📎 Dosya';
    if (blocks.any((b) => b['type'] == 'location')) return '📍 Konum';
    if (blocks.any((b) => b['type'] == 'contact')) return '👤 Kişi';
    return '';
  }

  /// Widget'tan gelen dokunuşları dinler: uygulama kapalıyken açıldıysa ilkini de verir.
  static StreamSubscription<Uri?>? listen(void Function(Uri uri) onUri) {
    if (!supported) return null;
    HomeWidget.initiallyLaunchedFromHomeWidget().then((u) {
      if (u != null) onUri(u);
    });
    return HomeWidget.widgetClicked.listen((u) {
      if (u != null) onUri(u);
    });
  }
}

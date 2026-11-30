import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../theme.dart';
import 'models.dart';
import 'util.dart';

/// Android ana ekran widget'ları ile köprü.
///  - "Son notlar" widget'ı: sabitlenenler önce, en son değişen 5 not
///  - "Yeni not" widget'ı: tek dokunuşla yeni not açar
///  - "Seçili not / klasör" widget'ı: eklerken seçilen notun içeriğini veya klasördeki notları gösterir.
///    Bunun için tüm not ve klasörlerin kısa özeti bir katalog olarak saklanır (uygulama kapalıyken de çalışsın).
/// Widget'a dokununca uygulama `<şema>://note?id=...` veya `<şema>://new` adresiyle açılır.
class HomeWidgets {
  static const _notesProvider = 'com.notsunucu.notlarim.NotesWidgetProvider';
  static const _quickProvider = 'com.notsunucu.notlarim.QuickNoteWidgetProvider';
  static const _selectedProvider = 'com.notsunucu.notlarim.SelectedWidgetProvider';
  static const _catalogNotes = 300; // katalogdaki en fazla not (sabitlenenler + en yeniler)
  static const _lines = 10; // bir not için widget'ta gösterilecek en fazla satır
  static const rows = 5;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Timer? _debounce;
  static String _last = '';

  /// Not listesi değişince çağrılır; art arda değişikliklerde bir kez günceller.
  static void schedule(String appName, List<Note> Function() notes, List<Folder> Function() folders) {
    if (!supported) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () => _update(appName, notes(), folders()));
  }

  static Future<void> _update(String appName, List<Note> all, List<Folder> folders) async {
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
    data['catalog'] = _catalog(list, folders);
    final sig = data.toString();
    if (sig == _last) return; // değişiklik yoksa widget'ı yorma
    _last = sig;
    try {
      for (final e in data.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
      await HomeWidget.updateWidget(qualifiedAndroidName: _notesProvider);
      await HomeWidget.updateWidget(qualifiedAndroidName: _quickProvider);
      await HomeWidget.updateWidget(qualifiedAndroidName: _selectedProvider);
    } catch (e) {
      debugPrint('Widget güncellenemedi: $e');
    }
  }

  /// Seçili not/klasör widget'ı için tüm klasörlerin ve notların kısa özeti (JSON).
  static String _catalog(List<Note> sorted, List<Folder> folders) {
    int? colorOf(String name) => labelColor(name)?.toARGB32();
    final notes = sorted.take(_catalogNotes);
    return jsonEncode({
      'folders': {
        for (final f in folders.where((f) => !f.isDeleted))
          f.id: {'name': f.name, 'parent': f.parent, 'color': colorOf(f.color)},
      },
      'notes': {
        for (final n in notes)
          n.id: {
            'title': _title(n),
            'sub': _subtitle(n),
            'time': formatDate(n.modified),
            'folder': n.folder,
            'color': colorOf(n.color),
            'pin': n.pinned,
            'mod': n.modified,
            'lines': _noteLines(n),
          },
      },
    });
  }

  /// Notun içeriği satır satır: yazılar, liste maddeleri (☐/☑), ekler.
  static List<String> _noteLines(Note n) {
    final out = <String>[];
    for (final b in NoteContent.blocks(n.content)) {
      if (out.length >= _lines) break;
      switch (b['type']) {
        case 'text':
          for (final l in (b['text'] as String? ?? '').split('\n')) {
            if (l.trim().isNotEmpty) out.add(l.trim());
          }
        case 'checklist':
          for (final i in (b['items'] as List? ?? const [])) {
            if (i is! Map) continue;
            final t = (i['text'] as String? ?? '').trim();
            if (t.isNotEmpty) out.add('${i['done'] == true ? '☑' : '☐'} $t');
          }
        case 'image':
          final cap = (b['caption'] as String? ?? '').trim();
          out.add('📷 ${cap.isEmpty ? 'Fotoğraf' : cap}');
        case 'file':
          out.add('📎 ${b['name'] ?? 'Dosya'}');
        case 'location':
          final label = (b['label'] as String? ?? '').trim();
          out.add('📍 ${label.isNotEmpty ? label : (b['address'] as String? ?? 'Konum')}');
        case 'contact':
          out.add('👤 ${b['name'] ?? 'Kişi'}');
      }
    }
    return out.take(_lines).toList();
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

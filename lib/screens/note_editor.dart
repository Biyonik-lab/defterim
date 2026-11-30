import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart' hide Note;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/permissions.dart';
import '../data/util.dart';
import '../theme.dart';
import 'blocks.dart';
import 'dictation_sheet.dart';

/// Nottaki bir "mesaj" (blok). Checklist maddeleri düzenlenebilir olduğu için
/// controller'ları burada tutulur; diğer bloklar veriyi olduğu gibi taşır.
class _Block {
  final String id;
  final String type;
  Map<String, dynamic> data;
  List<_Item>? items;

  _Block(this.id, this.type, this.data) {
    if (type == 'checklist') {
      items = [
        for (final it in (data['items'] as List? ?? const []))
          if (it is Map) _Item(it['id'] as String? ?? newId(), it['text'] as String? ?? '', it['done'] == true),
      ];
    }
  }

  factory _Block.fromMap(Map<String, dynamic> m) =>
      _Block(m['id'] as String? ?? newId(), m['type'] as String? ?? 'text', Map<String, dynamic>.from(m));

  /// Yeni mesaj: oluşturulma zamanıyla birlikte
  factory _Block.create(String type, Map<String, dynamic> data) => _Block(
      newId(), type, {...data, 'at': DateTime.now().millisecondsSinceEpoch});

  int get at => (data['at'] as num?)?.toInt() ?? 0;
  String get text => data['text'] as String? ?? '';
  bool get isEmptyText => type == 'text' && text.trim().isEmpty;

  Map<String, dynamic> toMap() {
    final m = {...data, 'id': id, 'type': type};
    if (type == 'checklist') {
      m['items'] = [for (final i in items!) {'id': i.id, 'text': i.ctrl.text, 'done': i.done}];
    }
    return m;
  }

  void dispose() {
    for (final i in items ?? const <_Item>[]) {
      i.dispose();
    }
  }
}

class _Item {
  final String id;
  bool done;
  final TextEditingController ctrl;
  final FocusNode focus = FocusNode();
  _Item(this.id, String text, this.done) : ctrl = TextEditingController(text: text);
  void dispose() {
    ctrl.dispose();
    focus.dispose();
  }
}

/// Mesajlaşma düzeninde not ekranı: alttaki kutudan yazılan veya eklenen her
/// şey nota ayrı bir balon olarak eklenir. Değişiklikler otomatik kaydedilir.
class NoteEditor extends StatefulWidget {
  final String noteId;
  final VoidCallback? onClosed;

  const NoteEditor({super.key, required this.noteId, this.onClosed});

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  final _title = TextEditingController();
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  List<_Block> _blocks = [];
  Timer? _saveTimer;
  int _loadedModified = 0;
  String _savedJson = '';
  bool _busy = false;
  bool _saving = false;
  late final AppState _state;

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    final n = _state.noteById(widget.noteId);
    if (n != null) _load(n);
    _state.addListener(_onStateChanged);
    _composer.addListener(() => setState(() {})); // mikrofon/gönder butonu değişsin
    _scrollToEnd(jump: true);
  }

  void _load(Note n) {
    for (final b in _blocks) {
      b.dispose();
    }
    _title.text = n.title;
    _blocks = NoteContent.blocks(n.content).map(_Block.fromMap).where((b) => !b.isEmptyText).toList();
    _loadedModified = n.modified;
    _savedJson = jsonEncode(_content());
  }

  Map<String, dynamic> _content() => {'v': 1, 'blocks': [for (final b in _blocks) b.toMap()]};

  /// Not başka bir cihazda değiştiyse ve biz yazmıyorsak ekranı güncelle.
  void _onStateChanged() {
    final n = _state.noteById(widget.noteId);
    if (n == null || _saveTimer != null || _saving || !mounted) return;
    // Bir liste maddesi yazılırken yeniden yükleme imleci kaybettirir
    if (_isEditingItem()) return;
    if (n.modified != _loadedModified &&
        (n.title != _title.text || _canon(n.content) != _canon(_content()))) {
      setState(() => _load(n));
    }
  }

  bool _isEditingItem() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null) return false;
    for (final b in _blocks) {
      for (final i in b.items ?? const <_Item>[]) {
        if (i.focus == f) return true;
      }
    }
    return false;
  }

  /// Sunucu JSON anahtarlarını farklı sırada döndürebilir: sıradan bağımsız karşılaştırma
  static String _canon(Object? v) {
    Object? norm(Object? x) {
      if (x is Map) {
        final keys = x.keys.map((k) => k.toString()).toList()..sort();
        return {for (final k in keys) k: norm(x[k])};
      }
      if (x is List) return x.map(norm).toList();
      return x;
    }

    return jsonEncode(norm(v));
  }

  void _changed() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _save);
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final n = _state.noteById(widget.noteId);
    if (n == null) return;
    final content = _content();
    final json = jsonEncode(content);
    if (json == _savedJson && n.title == _title.text) return;
    _saving = true;
    try {
      await _state.saveNoteContent(n, title: _title.text, content: content);
    } finally {
      _saving = false;
    }
    _savedJson = json;
    _loadedModified = n.modified;
  }

  void _scrollToEnd({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      jump ? _scroll.jumpTo(end) : _scroll.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _state.removeListener(_onStateChanged);
    // Gönderilmemiş yazı kaybolmasın
    if (_composer.text.trim().isNotEmpty) {
      _blocks.add(_Block.create('text', {'text': _composer.text.trim()}));
      _saveTimer ??= Timer(Duration.zero, () {});
    }
    final pending = _saveTimer != null;
    _saveTimer?.cancel();
    final n = _state.noteById(widget.noteId);
    if (n != null) {
      if (_title.text.trim().isEmpty && _blocks.isEmpty) {
        _state.deleteNoteForever(n); // hiçbir şey yazılmamış boş notu saklama
      } else if (pending) {
        _state.saveNoteContent(n, title: _title.text, content: _content());
      }
    }
    _title.dispose();
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    for (final b in _blocks) {
      b.dispose();
    }
    super.dispose();
  }

  // ---------------- mesaj ekleme ----------------

  void _add(_Block b) {
    setState(() => _blocks.add(b));
    _changed();
    _scrollToEnd();
  }

  void _send() {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    _add(_Block.create('text', {'text': text}));
    _composer.clear();
    if (!_mobile) _composerFocus.requestFocus();
  }

  /// Yazı mesajını tam ekran, geniş bir düzenleyicide açar.
  Future<void> _startEdit(_Block b) async {
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _TextEditPage(initial: b.text),
    ));
    if (text == null || !mounted) return;
    if (text.trim().isEmpty) {
      _remove(b);
      return;
    }
    if (text.trim() == b.text) return;
    setState(() {
      b.data['text'] = text.trim();
      b.data['edited'] = DateTime.now().millisecondsSinceEpoch;
    });
    _changed();
  }

  void _remove(_Block b) {
    if (b.type == 'image' || b.type == 'file') {
      final id = b.data['attachment'] as String?;
      if (id != null) _state.removeAttachment(id);
    }
    setState(() => _blocks.remove(b));
    b.dispose();
    _changed();
  }

  /// Mesaj kutusunda yazı varsa her satırı bir madde yapar.
  void _addChecklist() {
    final lines = _composer.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final b = _Block.create('checklist', {
      'items': lines.isEmpty
          ? [{'id': newId(), 'text': '', 'done': false}]
          : [for (final l in lines) {'id': newId(), 'text': l, 'done': false}],
    });
    _composer.clear();
    _add(b);
    if (lines.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => b.items!.first.focus.requestFocus());
    }
  }

  Future<void> _withBusy(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addImage(ImageSource source) async {
    if (source == ImageSource.camera && !await ensurePermission(context, Permission.camera, 'Fotoğraf çekmek')) {
      return;
    }
    await _withBusy(() async {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 2048, imageQuality: 85);
      if (x == null) return;
      final a = await _state.addAttachment(widget.noteId, x.path, kind: 'image', name: x.name);
      _add(_Block.create('image', {'attachment': a.id, 'caption': ''}));
    });
  }

  Future<void> _addFile() => _withBusy(() async {
        final files = await FilePicker.pickFiles();
        if (files.isEmpty || files.first.path == null) return;
        final f = files.first;
        final kind = isImageName(f.name) ? 'image' : 'file';
        final a = await _state.addAttachment(widget.noteId, f.path!, kind: kind, name: f.name);
        _add(_Block.create(kind,
            kind == 'image' ? {'attachment': a.id, 'caption': ''} : {'attachment': a.id, 'name': f.name}));
      });

  /// Sesle yazma: konuşulan metin mesaj kutusuna gelir, istersen düzeltip gönderirsin.
  Future<void> _dictate() async {
    if (!await ensurePermission(context, Permission.microphone, 'Sesle yazmak')) return;
    if (!mounted) return;
    final text = await DictationSheet.show(context);
    if (text == null || text.trim().isEmpty) return;
    final cur = _composer.text.trimRight();
    _composer.text = cur.isEmpty ? text.trim() : '$cur ${text.trim()}';
    _composer.selection = TextSelection.collapsed(offset: _composer.text.length);
    _composerFocus.requestFocus();
  }

  Future<void> _addLocation() async {
    if (!await ensurePermission(context, Permission.locationWhenInUse, 'Konum eklemek')) return;
    await _withBusy(() async {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Konum servisi kapalı. Telefonun konum ayarını aç.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Konum izni verilmedi.');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      final address = await _reverseGeocode(pos.latitude, pos.longitude);
      if (!mounted) return;
      final label = await _askText('Konuma bir ad ver', hint: 'Örn: Ev, Ofis, Kafe...');
      _add(_Block.create('location', {
        'lat': pos.latitude,
        'lng': pos.longitude,
        'label': label ?? '',
        'address': address,
      }));
    });
  }

  /// Koordinatı adrese çevirir (OpenStreetMap). İnternet yoksa boş döner.
  Future<String> _reverseGeocode(double lat, double lng) async {
    try {
      final res = await http.get(
        Uri.https('nominatim.openstreetmap.org', '/reverse',
            {'format': 'jsonv2', 'lat': '$lat', 'lon': '$lng', 'accept-language': 'tr'}),
        headers: {'User-Agent': 'Notlarim/1.0 (kisisel not uygulamasi)'},
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) return (jsonDecode(res.body)['display_name'] as String?) ?? '';
    } catch (_) {}
    return '';
  }

  Future<void> _addContact() async {
    if (_mobile && !await ensurePermission(context, Permission.contacts, 'Rehberden kişi eklemek')) return;
    await _withBusy(() async {
      Map<String, dynamic>? data;
      if (_mobile) {
        final c = await FlutterContacts.native.showPicker(
          properties: {ContactProperty.name, ContactProperty.phone, ContactProperty.email},
        );
        if (c == null) return;
        data = {
          'name': c.displayName ?? '',
          'phones': [for (final p in c.phones) p.number],
          'emails': [for (final e in c.emails) e.address],
        };
      } else {
        data = await _askContact(); // Windows'ta rehber yok: elle gir
        if (data == null) return;
      }
      _add(_Block.create('contact', data));
    });
  }

  void _showAttachMenu() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        Widget item(IconData icon, String label, Color color, VoidCallback onTap) => InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                Navigator.pop(ctx);
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(radius: 28, backgroundColor: color, child: Icon(icon, color: Colors.white)),
                  const SizedBox(height: 6),
                  Text(label, textAlign: TextAlign.center),
                ]),
              ),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: 8,
              runSpacing: 12,
              children: [
                if (_mobile)
                  item(Icons.photo_camera, 'Kamera', Colors.pink, () => _addImage(ImageSource.camera)),
                item(Icons.photo, 'Galeri', Colors.purple, () => _addImage(ImageSource.gallery)),
                item(Icons.insert_drive_file, 'Dosya', Colors.indigo, _addFile),
                item(Icons.checklist, 'Liste', Colors.teal, _addChecklist),
                item(Icons.location_on, 'Konum', Colors.green, _addLocation),
                item(Icons.person, 'Kişi', Colors.blue, _addContact),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showMessageMenu(_Block b) {
    return showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          if (b.type == 'text')
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Düzenle'),
              onTap: () {
                Navigator.pop(ctx);
                _startEdit(b);
              },
            ),
          if (b.type == 'text')
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Kopyala'),
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: b.text));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kopyalandı')));
              },
            ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
            title: Text('Sil', style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            onTap: () {
              Navigator.pop(ctx);
              _remove(b);
            },
          ),
        ]),
      ),
    );
  }

  Future<String?> _askText(String title, {String hint = ''}) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Atla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Tamam')),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _askContact() {
    final name = TextEditingController(), phone = TextEditingController(), mail = TextEditingController();
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kişi ekle'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Ad Soyad')),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefon')),
          TextField(
              controller: mail,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-posta')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'name': name.text.trim(),
              'phones': [if (phone.text.trim().isNotEmpty) phone.text.trim()],
              'emails': [if (mail.text.trim().isNotEmpty) mail.text.trim()],
            }),
            child: const Text('Ekle'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteNote() async {
    final n = _state.noteById(widget.noteId);
    if (n == null) return;
    _saveTimer?.cancel();
    _saveTimer = null;
    await _save();
    await _state.trashNote(n);
    widget.onClosed?.call();
  }

  // ---------------- görünüm ----------------

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final n = state.noteById(widget.noteId);
    final theme = Theme.of(context);
    if (n == null) return const Center(child: Text('Not bulunamadı'));
    final folderName = state.folderById(n.folder)?.name ?? appTitle;

    // Mesajlar + gün ayraçları
    final children = <Widget>[];
    DateTime? lastDay;
    for (final b in _blocks) {
      if (b.at > 0) {
        final d = DateTime.fromMillisecondsSinceEpoch(b.at);
        final day = DateTime(d.year, d.month, d.day);
        if (lastDay != day) {
          children.add(_DayChip(day: day));
          lastDay = day;
        }
      }
      children.add(_bubble(b));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Başlık satırı
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _title,
                onChanged: (_) => _changed(),
                style: theme.textTheme.titleLarge,
                decoration: const InputDecoration(hintText: 'Başlık', border: InputBorder.none),
              ),
            ),
            IconButton(
              tooltip: n.pinned ? 'Sabitlemeyi kaldır' : 'Sabitle',
              icon: Icon(n.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () => state.togglePin(n),
            ),
            IconButton(
              tooltip: 'Renk',
              icon: Icon(labelColor(n.color) != null ? Icons.circle : Icons.palette_outlined,
                  color: labelColor(n.color)),
              onPressed: () async {
                final c = await pickLabelColor(context, n.color);
                if (c != null) await state.setNoteColor(n, c);
              },
            ),
            IconButton(
              tooltip: 'Notu çöp kutusuna taşı',
              icon: const Icon(Icons.delete_outline),
              onPressed: _deleteNote,
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            '$folderName${n.dirty ? ' • gönderilmeyi bekliyor' : ''}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        // Mesajlar
        Expanded(
          child: Container(
            color: theme.colorScheme.surfaceContainerLowest,
            child: _blocks.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'Aşağıdan yazmaya başla.\n📎 ile fotoğraf, dosya, liste, konum veya kişi ekle,\n🎤 ile sesle yaz.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.hintColor),
                      ),
                    ),
                  )
                : ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    children: children,
                  ),
          ),
        ),
        // Mesaj kutusu
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Ekle',
                  icon: const Icon(Icons.attach_file),
                  onPressed: _busy ? null : _showAttachMenu,
                ),
                Expanded(
                  child: Focus(
                    // Bilgisayarda Enter gönderir, Shift+Enter yeni satır
                    onKeyEvent: (node, e) {
                      if (!_mobile &&
                          e is KeyDownEvent &&
                          e.logicalKey == LogicalKeyboardKey.enter &&
                          !HardwareKeyboard.instance.isShiftPressed) {
                        _send();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: _composer,
                      focusNode: _composerFocus,
                      minLines: 1,
                      maxLines: 6,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Not yaz...',
                        filled: true,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _composer.text.trim().isEmpty
                    ? IconButton.filled(
                        tooltip: 'Sesle yaz',
                        icon: const Icon(Icons.mic),
                        onPressed: _busy ? null : _dictate,
                      )
                    : IconButton.filled(
                        tooltip: 'Gönder',
                        icon: const Icon(Icons.send),
                        onPressed: _send,
                      ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bubble(_Block b) {
    final theme = Theme.of(context);
    final maxW = min(560.0, MediaQuery.sizeOf(context).width * 0.85);
    final time = b.at > 0 ? _hhmm(b.at) : '';
    final edited = b.data['edited'] != null;

    Widget content;
    var pad = const EdgeInsets.fromLTRB(12, 8, 12, 4);
    switch (b.type) {
      case 'text':
        content = GestureDetector(
          onDoubleTap: () => _startEdit(b),
          child: Text(b.text, style: theme.textTheme.bodyLarge),
        );
      case 'checklist':
        content = _ChecklistView(
          block: b,
          onChanged: () {
            setState(() {});
            _changed();
          },
          onEmpty: () => _remove(b),
        );
        pad = const EdgeInsets.fromLTRB(4, 6, 8, 4);
      case 'image':
        content = ImageBlockView(attachmentId: b.data['attachment'] as String? ?? '');
        pad = const EdgeInsets.all(4);
      case 'file':
        content = FileBlockView(attachmentId: b.data['attachment'] as String? ?? '');
        pad = const EdgeInsets.all(4);
      case 'location':
        content = LocationBlockView(data: b.data);
        pad = const EdgeInsets.all(4);
      case 'contact':
        content = ContactBlockView(data: b.data);
        pad = const EdgeInsets.all(4);
      default:
        content = Text('Desteklenmeyen içerik: ${b.type}', style: TextStyle(color: theme.hintColor));
    }

    return Align(
      key: ValueKey(b.id),
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW, minWidth: 80),
        child: _Pressable(
          onLongPress: () => _showMessageMenu(b),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: pad,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                content,
                if (time.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 2, right: pad.left < 8 ? 6 : 0, bottom: pad.left < 8 ? 2 : 0),
                    child: Text(
                      edited ? 'düzenlendi $time' : time,
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.hintColor),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _hhmm(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// Basılı tutunca hafifçe küçülüp soluklaşan sarmalayıcı. Uzun basma algılanınca
/// titreşim verir ve menü kapanana kadar seçili görünür. Bilgisayarda sağ tık da çalışır.
class _Pressable extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onLongPress;
  const _Pressable({required this.child, required this.onLongPress});

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;
  bool _menuOpen = false;

  void _set(bool v) {
    if (mounted && _down != v) setState(() => _down = v);
  }

  Future<void> _open() async {
    HapticFeedback.mediumImpact();
    setState(() {
      _menuOpen = true;
      _down = true;
    });
    await widget.onLongPress();
    if (mounted) {
      setState(() {
        _menuOpen = false;
        _down = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _down || _menuOpen;
    return GestureDetector(
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () {
        if (!_menuOpen) _set(false);
      },
      onLongPress: _open,
      onSecondaryTap: _open,
      child: AnimatedScale(
        scale: active ? 0.94 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: active ? 0.7 : 1,
          duration: const Duration(milliseconds: 180),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gün ayracı: "Bugün", "Dün" veya tarih
class _DayChip extends StatelessWidget {
  final DateTime day;
  const _DayChip({required this.day});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    const months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
    final label = diff == 0
        ? 'Bugün'
        : diff == 1
            ? 'Dün'
            : '${day.day} ${months[day.month - 1]}${day.year != now.year ? ' ${day.year}' : ''}';
    final theme = Theme.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(label, style: theme.textTheme.labelMedium),
      ),
    );
  }
}

/// Yapılacaklar listesi mesajı
class _ChecklistView extends StatelessWidget {
  final _Block block;
  final VoidCallback onChanged;
  final VoidCallback onEmpty;
  const _ChecklistView({required this.block, required this.onChanged, required this.onEmpty});

  void _addAfter(int i) {
    final item = _Item(newId(), '', false);
    block.items!.insert(i + 1, item);
    onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) => item.focus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    final items = block.items!;
    final theme = Theme.of(context);
    final done = items.where((i) => i.done).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 2),
          child: Text('Yapılacaklar  $done/${items.length}',
              style: theme.textTheme.labelMedium?.copyWith(color: theme.hintColor)),
        ),
        for (var i = 0; i < items.length; i++)
          Row(
            key: ValueKey(items[i].id),
            children: [
              Checkbox(
                value: items[i].done,
                onChanged: (v) {
                  items[i].done = v ?? false;
                  onChanged();
                },
              ),
              Expanded(
                child: TextField(
                  controller: items[i].ctrl,
                  focusNode: items[i].focus,
                  onChanged: (_) => onChanged(),
                  onSubmitted: (_) => _addAfter(i),
                  onEditingComplete: () {}, // varsayılan "sonraki alana geç" davranışını kapat
                  textInputAction: TextInputAction.next,
                  style: items[i].done
                      ? TextStyle(decoration: TextDecoration.lineThrough, color: theme.hintColor)
                      : null,
                  decoration: const InputDecoration(hintText: 'Madde', border: InputBorder.none, isDense: true),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Maddeyi sil',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  items.removeAt(i).dispose();
                  items.isEmpty ? onEmpty() : onChanged();
                },
              ),
            ],
          ),
        TextButton.icon(
          onPressed: () => _addAfter(items.length - 1),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Madde ekle'),
        ),
      ],
    );
  }
}

/// Telefonda notu tam ekran açan sayfa.
class NoteEditorPage extends StatelessWidget {
  final String noteId;
  const NoteEditorPage({super.key, required this.noteId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(toolbarHeight: 48),
      body: SafeArea(
        top: false,
        child: NoteEditor(noteId: noteId, onClosed: () => Navigator.of(context).maybePop()),
      ),
    );
  }
}

/// Bir yazı mesajını geniş, tam ekran düzenleme sayfası.
class _TextEditPage extends StatefulWidget {
  final String initial;
  const _TextEditPage({required this.initial});

  @override
  State<_TextEditPage> createState() => _TextEditPageState();
}

class _TextEditPageState extends State<_TextEditPage> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_c.text);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mesajı düzenle'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(onPressed: _done, icon: const Icon(Icons.check), label: const Text('Kaydet')),
          ),
        ],
      ),
      body: SafeArea(
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): _done},
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: TextField(
              controller: _c,
              autofocus: true,
              expands: true,
              maxLines: null,
              minLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              textAlignVertical: TextAlignVertical.top,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 18, height: 1.5),
              decoration: InputDecoration(
                hintText: 'Yaz...',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

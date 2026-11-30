import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/app_state.dart';
import '../data/home_widgets.dart';
import '../data/models.dart';
import '../data/sync_service.dart';
import '../data/util.dart';
import 'note_editor.dart';
import 'settings_screen.dart';
import '../theme.dart';
import 'trash_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  String? _folderId; // şu an açık klasör (null = en üst)
  String? _selectedNoteId; // geniş ekranda sağda açık not

  StreamSubscription<Uri?>? _widgetSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _widgetSub = HomeWidgets.listen(_onWidgetTap);
  }

  @override
  void dispose() {
    _widgetSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Ana ekran widget'ına dokunuldu: notu aç veya yeni not oluştur.
  void _onWidgetTap(Uri uri) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (uri.host == 'new') {
        _newNote();
      } else if (uri.host == 'folder') {
        final id = uri.queryParameters['id'];
        final f = id == null ? null : context.read<AppState>().folderById(id);
        if (f != null && !f.isDeleted) {
          Navigator.of(context).popUntil((r) => r.isFirst);
          _openFolder(f.id);
        }
      } else if (uri.host == 'note') {
        final id = uri.queryParameters['id'];
        final n = id == null ? null : context.read<AppState>().noteById(id);
        if (n != null && !n.isDeleted) _openNote(n.id);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) context.read<AppState>().syncNow();
  }

  bool _isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

  void _openFolder(String? id) => setState(() => _folderId = id);

  void _openNote(String id) {
    if (_isWide(context)) {
      setState(() => _selectedNoteId = id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoteEditorPage(noteId: id)));
    }
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Klasör adı'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Tamam')),
        ],
      ),
    );
  }

  Future<void> _newFolder() async {
    final name = await _askName('Yeni klasör');
    if (name == null || name.trim().isEmpty || !mounted) return;
    await context.read<AppState>().createFolder(name, _folderId);
  }

  Future<void> _newNote() async {
    final n = await context.read<AppState>().createNote(_folderId);
    if (mounted) _openNote(n.id);
  }

  void _showAddMenu() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.note_add_outlined),
            title: const Text('Yeni not'),
            onTap: () {
              Navigator.pop(ctx);
              _newNote();
            },
          ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('Yeni klasör'),
            onTap: () {
              Navigator.pop(ctx);
              _newFolder();
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final wide = _isWide(context);
    // Açık klasör silindiyse en üste dön
    if (_folderId != null) {
      final f = state.folderById(_folderId);
      if (f == null || f.isDeleted) _folderId = null;
    }
    if (_selectedNoteId != null) {
      final n = state.noteById(_selectedNoteId);
      if (n == null || n.isDeleted) _selectedNoteId = null;
    }
    final current = state.folderById(_folderId);

    final browser = _FolderBrowser(
      folderId: _folderId,
      selectedNoteId: wide ? _selectedNoteId : null,
      onOpenFolder: _openFolder,
      onOpenNote: _openNote,
      onRenameFolder: (f) async {
        final name = await _askName('Klasörü yeniden adlandır', initial: f.name);
        if (name != null && name.trim().isNotEmpty) await state.renameFolder(f, name);
      },
    );

    return PopScope(
      canPop: _folderId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _openFolder(current?.parent);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: current == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Üst klasör',
                  onPressed: () => _openFolder(current.parent),
                ),
          title: Text(current?.name ?? appTitle),
          actions: [
            const _SyncButton(),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'trash') {
                  Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const TrashScreen()));
                } else if (v == 'settings') {
                  Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: 'trash',
                    child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Çöp kutusu'))),
                PopupMenuItem(
                    value: 'settings',
                    child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Ayarlar'))),
              ],
            ),
          ],
        ),
        // Geniş ekranda sol alta (liste tarafına) koy ki notun mesaj kutusunu kapatmasın
        floatingActionButtonLocation:
            wide ? FloatingActionButtonLocation.startFloat : FloatingActionButtonLocation.endFloat,
        floatingActionButton: FloatingActionButton(
          tooltip: 'Ekle',
          onPressed: _showAddMenu,
          child: const Icon(Icons.add),
        ),
        body: wide
            ? Row(
                children: [
                  SizedBox(width: 380, child: browser),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: _selectedNoteId == null
                        ? Center(
                            child: Text('Bir not seç veya yeni not oluştur',
                                style: TextStyle(color: Theme.of(context).hintColor)))
                        : NoteEditor(
                            key: ValueKey(_selectedNoteId),
                            noteId: _selectedNoteId!,
                            onClosed: () => setState(() => _selectedNoteId = null),
                          ),
                  ),
                ],
              )
            : browser,
      ),
    );
  }
}

/// Bir klasörün içeriği: önce alt klasörler, sonra notlar.
class _FolderBrowser extends StatelessWidget {
  final String? folderId;
  final String? selectedNoteId;
  final ValueChanged<String?> onOpenFolder;
  final ValueChanged<String> onOpenNote;
  final ValueChanged<Folder> onRenameFolder;

  const _FolderBrowser({
    required this.folderId,
    required this.selectedNoteId,
    required this.onOpenFolder,
    required this.onOpenNote,
    required this.onRenameFolder,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final subfolders = state.childFolders(folderId);
    final notes = state.notesIn(folderId);
    final path = state.pathOf(folderId);

    return RefreshIndicator(
      onRefresh: state.syncNow,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          // Konum çubuğu: Notlarım › İş › Projeler
          if (path.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(children: [
                TextButton(onPressed: () => onOpenFolder(null), child: const Text(appTitle)),
                for (final f in path) ...[
                  const Icon(Icons.chevron_right, size: 18),
                  TextButton(onPressed: () => onOpenFolder(f.id), child: Text(f.name)),
                ],
              ]),
            ),
          if (subfolders.isNotEmpty) _SectionTitle('Klasörler', subfolders.length),
          for (final f in subfolders)
            _FolderCard(
              folder: f,
              onOpen: () => onOpenFolder(f.id),
              onRename: () => onRenameFolder(f),
            ),
          if (notes.isNotEmpty) _SectionTitle('Notlar', notes.length),
          for (final n in notes)
            _NoteCard(
              note: n,
              selected: n.id == selectedNoteId,
              onOpen: () => onOpenNote(n.id),
            ),
          if (subfolders.isEmpty && notes.isEmpty)
            Padding(
              padding: const EdgeInsets.all(48),
              child: Column(children: [
                Icon(Icons.inbox_outlined, size: 48, color: theme.hintColor),
                const SizedBox(height: 8),
                Text('Burada henüz bir şey yok.\n+ ile klasör veya not ekle.',
                    textAlign: TextAlign.center, style: TextStyle(color: theme.hintColor)),
              ]),
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final int count;
  const _SectionTitle(this.text, this.count);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(
        '${text.toUpperCase()}  ·  $count',
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Solunda renk şeridi olan kart (klasör ve not kartlarının ortak iskeleti).
class _StripCard extends StatelessWidget {
  final Color? strip;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const _StripCard({required this.strip, required this.onTap, required this.child, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: selected ? scheme.primaryContainer.withValues(alpha: 0.5) : null,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 5, color: strip ?? Colors.transparent),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final Folder folder;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  const _FolderCard({required this.folder, required this.onOpen, required this.onRename});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final color = labelColor(folder.color);
    final accent = color ?? theme.colorScheme.primary;
    final notes = state.noteCount(folder.id);
    final subs = state.childFolders(folder.id).length;
    return _StripCard(
      strip: color,
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.folder_rounded, color: accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(folder.name,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(
                  [
                    '$notes not',
                    if (subs > 0) '$subs klasör',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Seçenekler',
            onSelected: (v) async {
              if (v == 'color') {
                final c = await pickLabelColor(context, folder.color);
                if (c != null) await state.setFolderColor(folder, c);
              }
              if (v == 'rename') onRename();
              if (v == 'delete') await state.trashFolder(folder);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'color', child: ListTile(leading: Icon(Icons.palette_outlined), title: Text('Renk'))),
              PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Yeniden adlandır'))),
              PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Çöp kutusuna taşı'))),
            ],
          ),
          const Icon(Icons.chevron_right),
          const SizedBox(width: 4),
        ]),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  final Note note;
  final bool selected;
  final VoidCallback onOpen;
  const _NoteCard({required this.note, required this.selected, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final blocks = NoteContent.blocks(note.content);
    final types = blocks.map((b) => b['type']).toSet();
    final preview = blocks
        .where((b) => b['type'] == 'text')
        .map((b) => (b['text'] as String? ?? '').trim())
        .where((s) => s.isNotEmpty)
        .join('  ');
    final title = note.title.trim().isNotEmpty
        ? note.title
        : (preview.isNotEmpty ? preview.split('\n').first : 'Başlıksız not');

    const typeIcons = {
      'checklist': Icons.checklist,
      'image': Icons.image_outlined,
      'file': Icons.attach_file,
      'location': Icons.place_outlined,
      'contact': Icons.person_outline,
    };

    return _StripCard(
      strip: labelColor(note.color),
      selected: selected,
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  if (note.pinned) ...[
                    Icon(Icons.push_pin, size: 15, color: theme.colorScheme.primary),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(title,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                ]),
                if (preview.isNotEmpty && note.title.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                ],
                const SizedBox(height: 6),
                Row(children: [
                  Text(formatDate(note.modified), style: theme.textTheme.labelSmall?.copyWith(color: muted)),
                  for (final t in typeIcons.keys)
                    if (types.contains(t)) ...[
                      const SizedBox(width: 8),
                      Icon(typeIcons[t], size: 14, color: muted),
                    ],
                  if (note.dirty) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Sunucuya gönderilmeyi bekliyor',
                      child: Icon(Icons.cloud_upload_outlined, size: 14, color: muted),
                    ),
                  ],
                ]),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Seçenekler',
            onSelected: (v) async {
              if (v == 'pin') await state.togglePin(note);
              if (v == 'color') {
                final c = await pickLabelColor(context, note.color);
                if (c != null) await state.setNoteColor(note, c);
              }
              if (v == 'delete') await state.trashNote(note);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'pin',
                  child: ListTile(
                      leading: Icon(note.pinned ? Icons.push_pin : Icons.push_pin_outlined),
                      title: Text(note.pinned ? 'Sabitlemeyi kaldır' : 'Sabitle'))),
              const PopupMenuItem(
                  value: 'color', child: ListTile(leading: Icon(Icons.palette_outlined), title: Text('Renk'))),
              const PopupMenuItem(
                  value: 'delete',
                  child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Çöp kutusuna taşı'))),
            ],
          ),
        ]),
      ),
    );
  }
}

/// Senkronizasyon durumunu gösteren buton (dokununca hemen eşitler).
class _SyncButton extends StatelessWidget {
  const _SyncButton();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final (IconData icon, String tip) = switch (state.syncState) {
      SyncState.syncing => (Icons.sync, 'Eşitleniyor...'),
      SyncState.ok => (Icons.wifi_tethering, 'Eşitlendi (${state.onlinePeers} cihaz)'),
      SyncState.offline => (Icons.wifi_off, state.syncError ?? 'Ağda başka cihaz yok — notlar bu cihazda saklanıyor'),
      SyncState.error => (Icons.error_outline, 'Hata: ${state.syncError ?? ''}'),
      SyncState.idle => (Icons.cloud_outlined, 'Eşitle'),
    };
    return IconButton(
      tooltip: tip,
      icon: state.syncState == SyncState.syncing
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon,
              color: state.syncState == SyncState.error ? Theme.of(context).colorScheme.error : null),
      onPressed: () {
        state.syncNow();
        if (state.syncState == SyncState.error || state.syncState == SyncState.offline) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tip)));
        }
      },
    );
  }
}

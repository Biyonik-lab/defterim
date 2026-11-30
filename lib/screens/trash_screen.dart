import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/util.dart';

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  Future<bool> _confirm(BuildContext context, String text) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kalıcı olarak sil?'),
        content: Text('$text\nBu işlem geri alınamaz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final folders = state.trashedFolders;
    final notes = state.trashedNotes;
    final empty = folders.isEmpty && notes.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Çöp kutusu'),
        actions: [
          if (!empty)
            TextButton.icon(
              icon: const Icon(Icons.delete_forever),
              label: const Text('Boşalt'),
              onPressed: () async {
                if (await _confirm(context, 'Çöp kutusundaki her şey silinecek.')) {
                  await state.emptyTrash();
                }
              },
            ),
        ],
      ),
      body: empty
          ? const Center(child: Text('Çöp kutusu boş'))
          : ListView(
              children: [
                for (final f in folders)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(f.name),
                    subtitle: const Text('Klasör (içindekilerle birlikte)'),
                    trailing: _Actions(
                      onRestore: () => state.restoreFolder(f),
                      onDelete: () async {
                        if (await _confirm(context, '"${f.name}" ve içindekiler silinecek.')) {
                          await state.deleteFolderForever(f);
                        }
                      },
                    ),
                  ),
                for (final n in notes)
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(n.title.isEmpty ? 'Başlıksız not' : n.title),
                    subtitle: Text(formatDate(n.modified)),
                    trailing: _Actions(
                      onRestore: () => state.restoreNote(n),
                      onDelete: () async {
                        if (await _confirm(context, 'Bu not silinecek.')) {
                          await state.deleteNoteForever(n);
                        }
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Actions extends StatelessWidget {
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  const _Actions({required this.onRestore, required this.onDelete});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: 'Geri yükle', icon: const Icon(Icons.restore), onPressed: onRestore),
          IconButton(
              tooltip: 'Kalıcı sil', icon: const Icon(Icons.delete_forever), onPressed: onDelete),
        ],
      );
}

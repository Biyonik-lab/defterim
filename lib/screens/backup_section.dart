import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/app_state.dart';
import '../data/backup.dart';
import '../data/util.dart';

/// Ayarlar ekranındaki "Yedekleme" bölümü (iki uygulama sürümünde de aynı).
class BackupSection extends StatefulWidget {
  const BackupSection({super.key});

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  bool _busy = false;
  String _dir = '';
  List<File> _autos = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final d = await Backup.autoDir(appTitle);
      final list = await Backup.autoBackups(appTitle);
      if (mounted) {
        setState(() {
          _dir = d.path;
          _autos = list;
        });
      }
    } catch (_) {}
  }

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _snack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  Future<void> _export(AppState state) => _run(() async {
        final bytes = await state.buildBackup();
        final uri = await FilePicker.saveFile(
          dialogTitle: 'Yedeği kaydet',
          fileName: Backup.fileNameNow(appTitle),
          bytes: bytes,
          mimeType: 'application/zip',
        );
        if (uri != null && mounted) _snack('Yedek kaydedildi (${formatSize(bytes.length)})');
      });

  Future<void> _restoreBytes(AppState state, List<int> bytes, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Yedekten geri yüklensin mi?'),
        content: Text(
          '"$name" içindeki notlar mevcut notlarınla birleştirilecek.\n\n'
          '• Hiçbir not silinmez.\n'
          '• Aynı not iki tarafta da varsa daha yeni olan kalır.\n'
          '• Silinmiş notlar yedekte varsa geri gelir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Geri yükle')),
        ],
      ),
    );
    if (ok != true) return;
    final r = await state.restoreBackup(Uint8List.fromList(bytes));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Geri yükleme tamamlandı'),
        content: Text(r.total == 0
            ? 'Yedekteki her şey zaten güncel; değişiklik yapılmadı.'
            : '${r.notes} not, ${r.folders} klasör ve ${r.attachments} ek geri yüklendi.'
                '${r.skipped > 0 ? '\n${r.skipped} kayıt zaten güncel olduğu için atlandı.' : ''}'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tamam'))],
      ),
    );
  }

  Future<void> _import(AppState state) => _run(() async {
        final files = await FilePicker.pickFiles(
          dialogTitle: 'Yedek dosyasını seç',
          type: FileType.custom,
          allowedExtensions: const ['zip'],
        );
        if (files.isEmpty || files.first.path == null) return;
        final f = files.first;
        await _restoreBytes(state, await File(f.path!).readAsBytes(), f.name);
      });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    String autoName(File f) {
      final n = f.uri.pathSegments.last.replaceAll('otomatik_', '').replaceAll('.zip', '');
      final parts = n.split('-');
      return parts.length == 3 ? '${parts[2]}.${parts[1]}.${parts[0]}' : n;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        ListTile(
          leading: const Icon(Icons.save_alt),
          title: const Text('Yedek al'),
          subtitle: const Text('Tüm notlar, klasörler, fotoğraf ve dosyalar tek bir .zip dosyasına'),
          onTap: _busy ? null : () => _export(state),
        ),
        ListTile(
          leading: const Icon(Icons.restore_page_outlined),
          title: const Text('Yedekten geri yükle'),
          subtitle: const Text('Bir .zip yedeğini seç; mevcut notlarla birleştirilir'),
          onTap: _busy ? null : () => _import(state),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.schedule),
          title: const Text('Otomatik günlük yedek'),
          subtitle: Text('Her gün bir yedek, son 7 gün saklanır'
              '${_dir.isEmpty ? '' : '\n$_dir'}'),
          isThreeLine: _dir.isNotEmpty,
          value: state.autoBackupEnabled,
          onChanged: (v) async {
            await state.setAutoBackup(v);
            await Future<void>.delayed(const Duration(milliseconds: 500));
            _refresh();
          },
        ),
        if (_autos.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.history),
            title: Text('Otomatik yedekler (${_autos.length})'),
            children: [
              for (final f in _autos)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 72, right: 8),
                  title: Text(autoName(f)),
                  subtitle: Text(formatSize(f.lengthSync())),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async => _restoreBytes(state, await f.readAsBytes(), autoName(f))),
                    child: const Text('Geri yükle'),
                  ),
                ),
              if (!Platform.isAndroid && _dir.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 64, bottom: 8),
                    child: TextButton.icon(
                      onPressed: () => launchUrl(Uri.directory(_dir)),
                      icon: const Icon(Icons.folder_open, size: 18),
                      label: const Text('Klasörü aç'),
                    ),
                  ),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            Platform.isAndroid
                ? 'Otomatik yedekler telefonun içinde durur ve uygulama kaldırılırsa silinir. '
                    'Ara sıra "Yedek al" ile Drive\'a veya bilgisayara bir kopya kaydet.'
                : 'Önemli: Yedekleri ara sıra başka bir yere (USB bellek, bulut) de kopyala.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

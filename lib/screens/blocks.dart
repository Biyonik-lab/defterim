import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_state.dart';
import '../data/util.dart';

/// Not içindeki yazı dışı blokların görünümleri.

/// Ortak kart. `onDelete` verilirse sağ üstte silme butonu çıkar;
/// verilmezse (mesaj balonu içinde) sade, köşeleri yuvarlatılmış bir alan olur.
class BlockCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onDelete;
  final EdgeInsets padding;
  const BlockCard({super.key, required this.child, this.onDelete, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    if (onDelete == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Padding(padding: padding, child: child),
      );
    }
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Padding(padding: padding, child: child),
          Positioned(
            top: 2,
            right: 2,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Kaldır',
              icon: const Icon(Icons.close, size: 18),
              style: IconButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
              ),
              onPressed: onDelete,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> openLocalFile(BuildContext context, String path) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final r = await OpenFilex.open(path);
    if (r.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Dosya açılamadı: ${r.message}')));
    }
  } else {
    await launchUrl(Uri.file(path));
  }
}

/// Fotoğraf bloğu
class ImageBlockView extends StatefulWidget {
  final String attachmentId;
  final VoidCallback? onDelete;
  const ImageBlockView({super.key, required this.attachmentId, this.onDelete});

  @override
  State<ImageBlockView> createState() => _ImageBlockViewState();
}

class _ImageBlockViewState extends State<ImageBlockView> {
  late Future<String?> _file;

  @override
  void initState() {
    super.initState();
    _file = context.read<AppState>().ensureLocalFile(widget.attachmentId);
  }

  @override
  Widget build(BuildContext context) {
    return BlockCard(
      onDelete: widget.onDelete,
      child: FutureBuilder<String?>(
        future: _file,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(
                height: 160, child: Center(child: CircularProgressIndicator()));
          }
          final path = snap.data;
          if (path == null) {
            return SizedBox(
              height: 120,
              child: Center(
                child: Text(snap.hasError ? 'Fotoğraf indirilemedi' : 'Fotoğraf bulunamadı'),
              ),
            );
          }
          return GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => _ImageViewer(path: path),
            )),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: Image.file(File(path), fit: BoxFit.cover, width: double.infinity),
            ),
          );
        },
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  final String path;
  const _ImageViewer({required this.path});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'Başka uygulamada aç',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => openLocalFile(context, path),
            ),
          ],
        ),
        body: InteractiveViewer(
          maxScale: 6,
          child: Center(child: Image.file(File(path))),
        ),
      );
}

/// Dosya bloğu
class FileBlockView extends StatefulWidget {
  final String attachmentId;
  final VoidCallback? onDelete;
  const FileBlockView({super.key, required this.attachmentId, this.onDelete});

  @override
  State<FileBlockView> createState() => _FileBlockViewState();
}

class _FileBlockViewState extends State<FileBlockView> {
  bool _busy = false;

  IconData _icon(String mime) {
    if (mime.startsWith('image/')) return Icons.image_outlined;
    if (mime.startsWith('audio/')) return Icons.audiotrack_outlined;
    if (mime.startsWith('video/')) return Icons.movie_outlined;
    if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
    if (mime.contains('sheet') || mime.contains('excel')) return Icons.table_chart_outlined;
    if (mime.contains('word') || mime.startsWith('text/')) return Icons.article_outlined;
    if (mime.contains('zip')) return Icons.folder_zip_outlined;
    return Icons.insert_drive_file_outlined;
  }

  Future<void> _open() async {
    final state = context.read<AppState>();
    setState(() => _busy = true);
    try {
      final path = await state.ensureLocalFile(widget.attachmentId);
      if (path == null) throw Exception('Dosya bulunamadı');
      if (mounted) await openLocalFile(context, path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>().attachments[widget.attachmentId];
    return BlockCard(
      onDelete: widget.onDelete,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 48, 4),
        leading: _busy
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(_icon(a?.mime ?? ''), size: 32),
        title: Text(a?.originalName ?? 'Dosya', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text([
          if (a != null) formatSize(a.size),
          if (a != null && a.remoteFile == null) 'yükleniyor...',
        ].join(' · ')),
        onTap: _busy ? null : _open,
      ),
    );
  }
}

/// Konum bloğu: küçük harita + adres. Dokununca harita uygulamasında açar.
class LocationBlockView extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback? onDelete;
  const LocationBlockView({super.key, required this.data, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final lat = (data['lat'] as num?)?.toDouble() ?? 0;
    final lng = (data['lng'] as num?)?.toDouble() ?? 0;
    final point = LatLng(lat, lng);
    final label = (data['label'] as String?) ?? '';
    final address = (data['address'] as String?) ?? '';
    void openMaps() => launchUrl(
          Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
          mode: LaunchMode.externalApplication,
        );

    return BlockCard(
      onDelete: onDelete,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 160,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: point,
                initialZoom: 15,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                onTap: (_, _) => openMaps(),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.notsunucu.notlarim',
                ),
                MarkerLayer(markers: [
                  Marker(
                    point: point,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: const Icon(Icons.location_pin, size: 40, color: Colors.red),
                  ),
                ]),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(label.isEmpty ? 'Konum' : label),
            subtitle: Text(address.isEmpty
                ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
                : address),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: openMaps,
          ),
        ],
      ),
    );
  }
}

/// Kişi bloğu: ara / mesaj / e-posta butonları.
class ContactBlockView extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback? onDelete;
  const ContactBlockView({super.key, required this.data, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final name = (data['name'] as String?) ?? '';
    final phones = (data['phones'] as List? ?? const []).map((e) => '$e').toList();
    final emails = (data['emails'] as List? ?? const []).map((e) => '$e').toList();
    return BlockCard(
      onDelete: onDelete,
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 0, 48, 0),
            leading: CircleAvatar(child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase())),
            title: Text(name.isEmpty ? 'Kişi' : name),
          ),
          for (final ph in phones)
            ListTile(
              dense: true,
              leading: const Icon(Icons.phone_outlined),
              title: Text(ph),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Ara',
                  icon: const Icon(Icons.call),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: ph)),
                ),
                IconButton(
                  tooltip: 'Mesaj',
                  icon: const Icon(Icons.sms_outlined),
                  onPressed: () => launchUrl(Uri(scheme: 'sms', path: ph)),
                ),
              ]),
            ),
          for (final em in emails)
            ListTile(
              dense: true,
              leading: const Icon(Icons.mail_outline),
              title: Text(em),
              onTap: () => launchUrl(Uri(scheme: 'mailto', path: em)),
            ),
        ],
      ),
    );
  }
}

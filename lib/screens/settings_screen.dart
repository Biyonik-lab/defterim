import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/permissions.dart';
import '../data/sync_service.dart';
import 'about_tab.dart';
import 'backup_section.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  final Map<Permission, PermissionStatus> _status = {};
  bool _showCode = false;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    if (!permissionsSupported) return;
    for (final p in appPermissions) {
      _status[p.permission] = await p.permission.status;
    }
    if (mounted) setState(() {});
  }

  Future<String?> _ask(String title, {String initial = '', String hint = '', TextInputType? type}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: type,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Tamam')),
        ],
      ),
    );
  }

  Future<void> _addByIp(AppState state) async {
    final ip = await _ask('IP adresiyle cihaz ekle',
        hint: 'örn. 192.168.1.34', type: const TextInputType.numberWithOptions(decimal: true));
    if (ip == null || ip.trim().isEmpty || !mounted) return;
    final err = await state.addPeerByAddress(ip);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Cihaz eklendi')));
    if (err == null) state.syncNow();
  }

  Future<void> _leave(AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ağdan ayrılınsın mı?'),
        content: const Text(
            'Bu cihaz artık diğer cihazlarla eşitlenmez. Notlar bu cihazda kalır; aynı ağ kodunu '
            'tekrar girersen geri gelir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ayrıl')),
        ],
      ),
    );
    if (ok == true) {
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      await state.logout();
    }
  }

  String _ago(DateTime? t) {
    if (t == null) return 'henüz eşitlenmedi';
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'az önce';
    if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
    if (d.inHours < 24) return '${d.inHours} sa önce';
    return '${d.inDays} gün önce';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final peers = state.peers;

    Widget header(String t) => settingsHeader(context, t);

    final (String syncText, IconData syncIcon, Color? syncColor) = switch (state.syncState) {
      SyncState.syncing => ('Eşitleniyor...', Icons.sync, null),
      SyncState.ok => ('Eşitlendi', Icons.check_circle_outline, Colors.green),
      SyncState.offline => (state.syncError ?? 'Ağda başka cihaz yok', Icons.wifi_off, Colors.orange),
      SyncState.error => ('Hata: ${state.syncError ?? ''}', Icons.error_outline, theme.colorScheme.error),
      SyncState.idle => ('Bekliyor', Icons.hourglass_empty, null),
    };

    // ---- Ağ sekmesi: bu cihaz, ağ kodu, diğer cihazlar
    final networkTab = ListView(children: [
      header('Bu cihaz'),
      ListTile(
        leading: const Icon(Icons.devices_outlined),
        title: Text(state.deviceName.isEmpty ? AppState.defaultDeviceName() : state.deviceName),
        subtitle: const Text('Cihaz adı — dokunarak değiştir'),
        trailing: const Icon(Icons.edit_outlined, size: 18),
        onTap: () async {
          final n = await _ask('Cihaz adı', initial: state.deviceName);
          if (n != null) await state.renameDevice(n);
        },
      ),
      ListTile(
        leading: const Icon(Icons.lan_outlined),
        title: Text(state.localIps.isEmpty ? 'Wi-Fi bağlantısı yok' : state.localIps.join(', ')),
        subtitle: Text('Bu cihazın ağ adresi (port ${state.syncPortInUse})'),
      ),
      header('Ağ kodu'),
      ListTile(
        leading: const Icon(Icons.key_outlined),
        title: Text(
          _showCode ? state.groupCode : '••••-••••-••••',
          style: const TextStyle(fontFamily: 'monospace', fontSize: 17, letterSpacing: 1.5),
        ),
        subtitle: const Text('Diğer cihazlarda "Ağa katıl" deyip bu kodu gir'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: _showCode ? 'Gizle' : 'Göster',
            icon: Icon(_showCode ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _showCode = !_showCode),
          ),
          IconButton(
            tooltip: 'Kopyala',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: state.groupCode));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ağ kodu kopyalandı')));
            },
          ),
        ]),
      ),
      header('Cihazlar'),
      ListTile(
        leading: Icon(syncIcon, color: syncColor),
        title: Text(syncText),
        subtitle: Text('Son eşitleme: ${_ago(state.lastSync)}'),
      ),
      if (peers.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Henüz başka cihaz bulunamadı. Diğer cihazda uygulamayı açıp aynı ağ kodunu gir; '
            'iki cihaz da aynı Wi-Fi\'de olmalı.',
          ),
        ),
      for (final p in peers)
        ListTile(
          leading: Icon(Icons.circle, size: 12, color: p.online ? Colors.green : theme.disabledColor),
          title: Text(p.name.isEmpty ? 'Cihaz' : p.name),
          subtitle: Text([
            p.host,
            p.online ? 'bağlı' : 'görünmüyor',
            'eşitleme: ${_ago(p.lastSync)}',
            if (p.error != null) p.error!,
          ].join(' · ')),
          trailing: IconButton(
            tooltip: 'Listeden kaldır',
            icon: const Icon(Icons.close),
            onPressed: () => state.forgetPeer(p.id),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: _scanning
                ? null
                : () async {
                    setState(() => _scanning = true);
                    await state.syncNow();
                    if (mounted) setState(() => _scanning = false);
                  },
            icon: _scanning
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            label: Text(_scanning ? 'Aranıyor...' : 'Ara ve eşitle'),
          ),
          OutlinedButton.icon(
            onPressed: () => _addByIp(state),
            icon: const Icon(Icons.add_link),
            label: const Text('IP ile ekle'),
          ),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Text(
          'Uygulama açıkken cihazlar birkaç saniyede bir otomatik eşitlenir. Bilgisayarda ilk '
          'açılışta Windows güvenlik duvarı izin isterse "Özel ağlar" için izin ver.',
        ),
      ),
    ]);

    // ---- Uygulama sekmesi: görünüm, izinler, ağdan ayrıl
    final appTab = ListView(children: [
      header('Görünüm'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_outlined), label: Text('Açık')),
            ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_outlined), label: Text('Koyu')),
            ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_outlined), label: Text('Sistem')),
          ],
          selected: {state.themeName},
          onSelectionChanged: (s) => state.setTheme(s.first),
        ),
      ),
      if (permissionsSupported) ...[
        header('İzinler'),
        for (final p in appPermissions)
          ListTile(
            leading: Icon(p.icon),
            title: Text(p.title),
            subtitle: Text(p.reason),
            trailing: _PermissionButton(
              status: _status[p.permission],
              onRequest: () async {
                final st = _status[p.permission];
                if (st != null && st.isPermanentlyDenied) {
                  await openAppSettings();
                } else {
                  await p.permission.request();
                }
                await _refreshPermissions();
              },
            ),
          ),
      ],
      header('Ağ'),
      ListTile(
        leading: Icon(Icons.logout, color: theme.colorScheme.error),
        title: Text('Ağdan ayrıl', style: TextStyle(color: theme.colorScheme.error)),
        subtitle: const Text('Notlar bu cihazda kalır'),
        onTap: () => _leave(state),
      ),
    ]);

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ayarlar'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(icon: Icon(Icons.wifi_tethering), text: 'Ağ'),
              Tab(icon: Icon(Icons.backup_outlined), text: 'Yedekleme'),
              Tab(icon: Icon(Icons.tune), text: 'Uygulama'),
              Tab(icon: Icon(Icons.info_outline), text: 'Hakkında'),
            ],
          ),
        ),
        body: TabBarView(children: [
          networkTab,
          ListView(children: [header('Yedekleme'), const BackupSection()]),
          appTab,
          const AboutTab(),
        ]),
      ),
    );
  }
}

class _PermissionButton extends StatelessWidget {
  final PermissionStatus? status;
  final VoidCallback onRequest;
  const _PermissionButton({required this.status, required this.onRequest});

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s == null) return const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2));
    if (s.isGranted || s.isLimited) {
      return const Chip(avatar: Icon(Icons.check, size: 16, color: Colors.green), label: Text('Verildi'));
    }
    return FilledButton.tonal(
      onPressed: onRequest,
      child: Text(s.isPermanentlyDenied ? 'Ayarları aç' : 'İzin ver'),
    );
  }
}

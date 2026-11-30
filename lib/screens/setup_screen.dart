import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/app_state.dart';
import '../data/crypto_box.dart';

/// İlk açılış: cihaz adı ve ağ kodu. Sunucu, hesap veya şifre yok.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _name = TextEditingController(text: AppState.defaultDeviceName());
  final _code = TextEditingController();
  bool _newNetwork = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Kod bir kez üretilip saklanır; ekran yeniden oluşsa bile değişmez
    _code.text = context.read<AppState>().draftCode();
  }

  void _newCode() {
    final c = generateGroupCode();
    context.read<AppState>().saveDraftCode(c);
    setState(() => _code.text = c);
  }

  Future<void> _start() async {
    final code = _code.text.trim();
    if (code.replaceAll('-', '').length < 8) {
      setState(() => _error = 'Ağ kodu en az 8 karakter olmalı.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().setup(_name.text, code);
    } catch (e) {
      setState(() => _error = 'Başlatılamadı: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.wifi_tethering, size: 60, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text(appTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  'Sunucu gerekmez. Aynı Wi-Fi ağındaki cihazların notları birbirleriyle '
                  'şifreli olarak eşitlenir — evde ya da işyerinde.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Bu cihazın adı',
                    helperText: 'Diğer cihazlarda bu adla görünür',
                    prefixIcon: Icon(Icons.devices_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, icon: Icon(Icons.add), label: Text('Yeni ağ kur')),
                    ButtonSegment(value: false, icon: Icon(Icons.login), label: Text('Ağa katıl')),
                  ],
                  selected: {_newNetwork},
                  onSelectionChanged: (s) => setState(() {
                    _newNetwork = s.first;
                    _code.text = _newNetwork ? context.read<AppState>().draftCode() : '';
                    _error = null;
                  }),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  readOnly: _newNetwork,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 18, letterSpacing: 1.5),
                  decoration: InputDecoration(
                    labelText: 'Ağ kodu',
                    helperMaxLines: 3,
                    helperText: _newNetwork
                        ? 'Bu kodu not al. Diğer cihazlarda "Ağa katıl" deyip aynı kodu gir.'
                        : 'İlk cihazda oluşturulan kodu gir (örn. K7QM-29XP-H4TC).',
                    prefixIcon: const Icon(Icons.key_outlined),
                    border: const OutlineInputBorder(),
                    suffixIcon: _newNetwork
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: 'Kopyala',
                              icon: const Icon(Icons.copy),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: _code.text));
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(const SnackBar(content: Text('Ağ kodu kopyalandı')));
                              },
                            ),
                            IconButton(
                              tooltip: 'Yeni kod üret',
                              icon: const Icon(Icons.refresh),
                              onPressed: _newCode,
                            ),
                          ])
                        : null,
                  ),
                  onSubmitted: (_) => _busy ? null : _start(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _busy ? null : _start,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_newNetwork ? 'Ağı kur ve başla' : 'Ağa katıl'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

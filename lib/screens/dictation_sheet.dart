import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Konuşmayı yazıya çeviren alt pencere. "Ekle"ye basınca metni döndürür.
class DictationSheet extends StatefulWidget {
  const DictationSheet({super.key});

  static Future<String?> show(BuildContext context) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const DictationSheet(),
      );

  @override
  State<DictationSheet> createState() => _DictationSheetState();
}

class _DictationSheetState extends State<DictationSheet> {
  final _stt = SpeechToText();
  String _committed = ''; // önceki dinleme turlarından gelen metin
  String _current = ''; // şu anki tur
  String? _error;
  bool _ready = false;

  String get _text => [_committed, _current].where((s) => s.isNotEmpty).join(' ');

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final ok = await _stt.initialize(
        onError: (e) {
          if (!mounted) return;
          // "no match" sessizlikte normaldir, hata gösterme
          if (e.errorMsg != 'error_no_match' && e.errorMsg != 'error_speech_timeout') {
            setState(() => _error = 'Ses tanıma hatası: ${e.errorMsg}');
          }
        },
        onStatus: (s) {
          if (mounted) setState(() {});
        },
      );
      if (!ok) {
        setState(() => _error = 'Bu cihazda ses tanıma kullanılamıyor veya mikrofon izni verilmedi.');
        return;
      }
      setState(() => _ready = true);
      await _start();
    } catch (e) {
      setState(() => _error = 'Ses tanıma başlatılamadı: $e');
    }
  }

  Future<void> _start() async {
    if (_current.isNotEmpty) {
      _committed = _text;
      _current = '';
    }
    final locales = await _stt.locales();
    final tr = locales.where((l) => l.localeId.toLowerCase().startsWith('tr')).firstOrNull;
    await _stt.listen(
      onResult: (r) => setState(() => _current = r.recognizedWords),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenMode: ListenMode.dictation,
        localeId: tr?.localeId,
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 5),
      ),
    );
    setState(() {});
  }

  @override
  void dispose() {
    _stt.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final listening = _stt.isListening;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sesle yaz', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Center(
              child: IconButton.filled(
                iconSize: 40,
                padding: const EdgeInsets.all(20),
                tooltip: listening ? 'Durdur' : 'Konuş',
                onPressed: !_ready ? null : (listening ? _stt.stop : _start),
                icon: Icon(listening ? Icons.mic : Icons.mic_none),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? (listening ? 'Dinliyorum...' : (_ready ? 'Devam etmek için mikrofona dokun' : 'Hazırlanıyor...')),
              textAlign: TextAlign.center,
              style: TextStyle(color: _error != null ? theme.colorScheme.error : theme.hintColor),
            ),
            const SizedBox(height: 16),
            Container(
              constraints: const BoxConstraints(minHeight: 80),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(_text.isEmpty ? '...' : _text, style: theme.textTheme.bodyLarge),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _text.isEmpty
                      ? null
                      : () {
                          _stt.stop();
                          Navigator.pop(context, _text);
                        },
                  child: const Text('Nota ekle'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

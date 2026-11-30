import 'package:flutter/material.dart';

/// Uygulamanın görünümü: sade, açık renkli, yumuşak köşeli kartlar.
const _seed = Color(0xFF4C6EF5);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final light = brightness == Brightness.light;
  final bg = light ? const Color(0xFFF6F7FB) : const Color(0xFF15171C);
  final card = light ? Colors.white : const Color(0xFF1F2229);
  final border = light ? const Color(0xFFE6E8F0) : const Color(0xFF2C3039);

  return ThemeData(
    colorScheme: scheme.copyWith(surface: bg, surfaceContainerLowest: bg),
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border),
      ),
    ),
    dividerTheme: DividerThemeData(color: border, space: 1),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: const CircleBorder(),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    dialogTheme: DialogThemeData(backgroundColor: card),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      fillColor: light ? const Color(0xFFEFF1F7) : const Color(0xFF262A32),
    ),
  );
}

/// Klasör ve notlar için şerit renkleri (sunucuda isimleriyle saklanır).
const labelColors = <String, Color>{
  'kirmizi': Color(0xFFEF4444),
  'turuncu': Color(0xFFF97316),
  'sari': Color(0xFFEAB308),
  'yesil': Color(0xFF22C55E),
  'turkuaz': Color(0xFF14B8A6),
  'mavi': Color(0xFF3B82F6),
  'mor': Color(0xFF8B5CF6),
  'pembe': Color(0xFFEC4899),
};

const labelColorNames = <String, String>{
  'kirmizi': 'Kırmızı',
  'turuncu': 'Turuncu',
  'sari': 'Sarı',
  'yesil': 'Yeşil',
  'turkuaz': 'Turkuaz',
  'mavi': 'Mavi',
  'mor': 'Mor',
  'pembe': 'Pembe',
};

Color? labelColor(String name) => labelColors[name];

/// Renk seçme penceresi. Seçilen rengin adını ('' = renksiz) döndürür.
Future<String?> pickLabelColor(BuildContext context, String current) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Şerit rengi', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 16),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                _ColorDot(
                  color: null,
                  selected: current.isEmpty,
                  tooltip: 'Renksiz',
                  onTap: () => Navigator.pop(ctx, ''),
                ),
                for (final e in labelColors.entries)
                  _ColorDot(
                    color: e.value,
                    selected: current == e.key,
                    tooltip: labelColorNames[e.key]!,
                    onTap: () => Navigator.pop(ctx, e.key),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _ColorDot extends StatelessWidget {
  final Color? color;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;
  const _ColorDot({required this.color, required this.selected, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color ?? scheme.surfaceContainerHighest,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: color == null
              ? Icon(Icons.format_color_reset, size: 20, color: scheme.onSurfaceVariant)
              : (selected ? const Icon(Icons.check, color: Colors.white, size: 20) : null),
        ),
      ),
    );
  }
}

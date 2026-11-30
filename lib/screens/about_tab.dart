import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

const makerEmail = 'biyoniktech@gmail.com';

/// Ayarlar → Hakkında sekmesi: logo, sürüm, yapımcı.
class AboutTab extends StatelessWidget {
  const AboutTab({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      children: [
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Image.asset('assets/logo.png', width: 112, height: 112),
          ),
        ),
        const SizedBox(height: 16),
        Text(appTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snap) {
            final info = snap.data;
            return Text(
              info == null ? '' : 'Sürüm ${info.version} (derleme ${info.buildNumber})',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            );
          },
        ),
        const SizedBox(height: 12),
        Text(appDescription,
            textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
        const SizedBox(height: 28),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Yapımcı'),
              subtitle: const Text(makerEmail),
              trailing: const Icon(Icons.mail_outline),
              onTap: () => launchUrl(Uri(
                scheme: 'mailto',
                path: makerEmail,
                query: 'subject=${Uri.encodeComponent('$appTitle hakkında')}',
              )),
            ),
            if (appWebsite.isNotEmpty) ...[
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.public),
                title: const Text('Web sayfası ve indirmeler'),
                subtitle: Text(appWebsite.replaceFirst('https://', '')),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => launchUrl(Uri.parse(appWebsite), mode: LaunchMode.externalApplication),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 24),
        Text('© ${DateTime.now().year} $appTitle',
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
      ],
    );
  }
}

/// Sekme içeriği için ortak başlık
Widget settingsHeader(BuildContext context, String t) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(t, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
  );
}

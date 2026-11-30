import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Uygulamanın kullandığı izinler ve Türkçe açıklamaları.
class AppPermission {
  final Permission permission;
  final String title;
  final String reason;
  final IconData icon;
  const AppPermission(this.permission, this.title, this.reason, this.icon);
}

const appPermissions = [
  AppPermission(Permission.microphone, 'Mikrofon', 'Sesle yazma için', Icons.mic_none),
  AppPermission(Permission.camera, 'Kamera', 'Fotoğraf çekip nota eklemek için', Icons.photo_camera_outlined),
  AppPermission(Permission.locationWhenInUse, 'Konum', 'Nota bulunduğun yeri eklemek için', Icons.place_outlined),
  AppPermission(Permission.contacts, 'Kişiler', 'Rehberden kişi eklemek için', Icons.contacts_outlined),
];

/// İzinler sadece telefonda sorulur; Windows'ta her zaman "var" kabul edilir.
bool get permissionsSupported => Platform.isAndroid || Platform.isIOS;

/// İzin yoksa ister. Kalıcı olarak reddedildiyse Ayarlar'a yönlendiren bir uyarı gösterir.
Future<bool> ensurePermission(BuildContext context, Permission permission, String what) async {
  if (!permissionsSupported) return true;
  var status = await permission.status;
  if (status.isGranted || status.isLimited) return true;
  if (!status.isPermanentlyDenied) {
    status = await permission.request();
    if (status.isGranted || status.isLimited) return true;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$what için izin gerekli.'),
      action: status.isPermanentlyDenied
          ? SnackBarAction(label: 'Ayarlar', onPressed: openAppSettings)
          : null,
    ));
  }
  return false;
}

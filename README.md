<p align="center">
  <img src="docs/logo.png" width="120" alt="Defterim logosu">
</p>

<h1 align="center">Defterim</h1>

<p align="center">
  Sunucu gerektirmeyen not uygulaması. Aynı Wi-Fi ağındaki cihazlar notları birbirleriyle
  <b>şifreli</b> olarak eşitler — evde ya da işyerinde.
</p>

<p align="center">
  <a href="https://github.com/Biyonik-lab/defterim/releases/latest"><b>⬇ Son sürümü indir</b></a> ·
  <a href="https://biyonik-lab.github.io/defterim/">Web sayfası</a>
</p>

---

## İndir

| Platform | Dosya |
|---|---|
| Windows 10/11 (64 bit) | [Defterim-Kurulum.exe](https://github.com/Biyonik-lab/defterim/releases/latest/download/Defterim-Kurulum.exe) |
| Android 7.0 ve üzeri | [Defterim.apk](https://github.com/Biyonik-lab/defterim/releases/latest/download/Defterim.apk) |

> **Windows:** Kurulum dosyası dijital olarak imzalı olmadığı için "Bilinmeyen yayıncı" uyarısı
> çıkabilir: **Ek bilgi → Yine de çalıştır**. Yönetici izni gerekmez.
>
> **Android:** APK'yı açınca "bilinmeyen kaynaklardan yükleme" izni istenirse, dosyayı açtığın
> uygulamaya izin ver.

## Özellikler

- **Sunucu yok, hesap yok** — aynı Wi-Fi'deki cihazlar birbirini bulup notları doğrudan eşitler
- **Şifreli** — cihazlar arası tüm trafik ağ kodundan türetilen anahtarla AES-256-GCM ile şifrelenir
- **Klasörler** — iç içe klasörler, renk şeritleri, sabitleme, çöp kutusu
- **Mesajlaşma tarzı notlar** — yazdığın veya eklediğin her şey nota bir balon olarak düşer
- **Zengin içerik** — yapılacaklar listesi, kameradan fotoğraf, dosya, sesle yazma, konum, rehberden kişi
- **Ana ekran widget'ları (Android)** — son notlar listesi, seçtiğin bir notun veya klasörün içeriği ve tek dokunuşla yeni not
- **Yedekleme** — tek dokunuşla .zip yedeği, otomatik günlük yedek (son 7 gün)
- **Açık / koyu tema**, Türkçe arayüz

## Nasıl kullanılır

1. İlk cihazda uygulamayı aç → **Yeni ağ kur** → cihaza bir ad ver → çıkan **ağ kodunu** not al
   (örn. `K7QM-29XP-H4TC`).
2. Diğer cihazlarda → **Ağa katıl** → aynı ağ kodunu gir.
3. Cihazlar aynı Wi-Fi'deyken ve uygulama açıkken notlar birkaç saniyede bir eşitlenir.

Aynı ağ kodunu bilen herkes aynı notları görür. Kodu kimseyle paylaşmazsan notlar sadece
senin cihazlarında kalır; bir ekiple paylaşırsan ortak defter gibi kullanılır.

## Nasıl çalışır

| | |
|---|---|
| **Cihaz bulma** | Her cihaz UDP 47801'den "buradayım" yayını yapar ve ağı tarar. Bulunamazsa *Ayarlar → Ağ → IP ile ekle*. |
| **Eşitleme** | Her cihaz TCP 47800'de küçük bir sunucu çalıştırır. Cihazlar kayıt listelerini karşılaştırıp yalnızca eksik/yeni olanları değiş tokuş eder. Aynı not iki yerde değiştiyse en son değiştirilen kazanır. |
| **Silme** | Kalıcı silinen kayıtlar "silindi" işaretiyle saklanır ve diğer cihazlardan da silinir. |
| **Dosyalar** | Fotoğraf ve dosyalar gerektiğinde diğer cihazdan şifreli olarak çekilir. |
| **Güvenlik** | Anahtar ağ kodundan PBKDF2 ile türetilir; farklı kod kullanan cihazlar birbirini görmez. |

## Bilinmesi gerekenler

- Eşitleme **uygulama açıkken** yapılır. Kapalıyken yazılanlar açılınca gönderilir.
- Windows'ta ilk açılışta güvenlik duvarı izin isterse **Özel ağlar** için izin ver.
- Bazı misafir/kurumsal Wi-Fi ağları cihazların birbirini görmesini engeller (AP isolation);
  bu ağlarda eşitleme çalışmaz.
- Notlar yalnızca cihazlarda durur — **Ayarlar → Yedekleme** ile düzenli yedek al.

## Kaynaktan derleme

[Flutter](https://flutter.dev) 3.50+ gerekir.

```bash
flutter pub get
flutter build windows --release     # Windows
flutter build apk --release         # Android
```

Windows kurulum dosyası için [Inno Setup 6](https://jrsoftware.org/isinfo.php):

```bash
ISCC /DAppVersion=1.0.1 kurulum/Defterim.iss
```

## Lisans

[MIT](LICENSE) — kodu serbestçe kullanabilir, değiştirebilir ve dağıtabilirsin; telif ve lisans
notunu koruman yeterli.

## İletişim

Yapımcı: **biyoniktech@gmail.com**

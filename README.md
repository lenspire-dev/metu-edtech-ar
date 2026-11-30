# Kayıp Yavru Balık: AR Kod Blokları Labirenti

ODTÜ Eğitim Teknolojileri Hackathonu projesi.

Çocuklar ahşap kod bloklarını (Yukarı / Aşağı / Sağ / Sol) ellerindeki tahtaya dizer. Meta Quest karma gerçeklik gözlüğü blokları kendi kamerasıyla okur. Yerdeki 1 metrelik gerçek matın üstünde yavru balık, çocuğun yazdığı programı adım adım yüzer: batık gemiden anahtarı alır, kapıyı açar ve ailesini bulmaya çalışır.

Amaç, ekran bağımlılığını fırsata çevirmek: çocuk ekranı tüketmek yerine ona ne olacağını kendisi söyler, oynarken algoritmik düşünmeyi öğrenir.

## Özellikler

- **Gözlük içinde çalışır:** İnternet ve bilgisayar gerekmez. Kontrol el takibiyle yapılır; kumanda kullanılmaz.
- **Matı otomatik bulma:** BAŞLA'dan sonra mata bakmak yeterli, kamera matı bulup yerleştirir. Elle yerleştirme de var: SEÇ ile köşeden köşeye seçme, TAŞI ile çimdikle taşıma.
- **Blok okuma:** Tahta, gözün önündeki sarı çerçeveye tutulur. Etrafı tahta olan mavi bloklar okunur; eğik zincir düzeltilir, iki şerit varsa satır satır okunur. Kural: bloğun üzerindeki yazı geçerlidir, yan çevrilmiş bir blok yine yazdığı komuttur.
- **QR ile bölüm ekleme:** Gözlüğün içinde çalışan bir QR okuyucu var (sürüm 1-10, hata düzeltmeli; ortadaki logo QR'ın bir kısmını kapatsa da okunur). Harita 3×3, 5×5 ya da 7×7 olabilir; mat 1 m kalır, kareler ve modeller ona göre ölçeklenir.
- **Oyun:** Hatalı adım komut kutusunda kırmızı yanar. En kısa çözüme göre 1-3 yıldız verilir ve en iyi sonuç saklanır. Ses efektleri ve animasyonlar var.
- **Arayüz:** İlkokul çocuklarına göre sade metinler, pixel font, yazının içinde buton ikonları.
- **Sesli okuma:** Replikler için altyapı hazır, kayıtlar `assets/voice/` klasörüne konacak. Replik listesi: [SESLI_OKUMA.md](SESLI_OKUMA.md).

## QR bölüm biçimi

```
KAYIPBALIK|AD|KİMLİK|satır|satır|...
```

Örnek (7×7):

```
KAYIPBALIK|OKYANUS-7X7|29E3|>...#..|###.#..|....*..|..*....|..##...|.....##|......F
```

| Sembol | Anlamı |
|---|---|
| `.` | boş |
| `#` | kaya |
| `*` | girdap |
| `F` | aile (hedef) |
| `B` | batık gemi (anahtar) |
| `K` | kapı |
| `> < ^ v` | başlangıç ve balığın yönü |

Aynı KİMLİK ve haritaya sahip bölüm ikinci kez eklenmez.

Hazır bölüm (5×5): elimizdeki 2 Aşağı, 3 Yukarı, 4 Sağ ve 6 Sol blokla çözülür. Tek çözüm 12 bloktur: Sağ ×4, Yukarı ×3, Sol ×4, Aşağı ×1.

## Gereksinimler

- Godot 4.7 (Android için Gradle derlemesi)
- [Godot OpenXR Vendors](https://github.com/GodotVR/godot_openxr_vendors) eklentisi (`addons/` içinde)
- Android SDK (build-tools 36), JDK 21
- Meta Quest 3 / 3S (el takibi, passthrough ve kamera izni)

## Derleme

1. Projeyi Godot 4.7 ile aç.
2. **Proje > Android Derleme Şablonunu Kur** menüsüyle şablonu kur. Bu adım `android/build/libs` klasörünü üretir.
3. Kendi imza anahtarını ortam değişkenleriyle ver ve dışa aktar:

   ```bash
   export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/yol/anahtar.keystore
   export GODOT_ANDROID_KEYSTORE_RELEASE_USER=takma_ad
   export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=...
   godot --headless --path . --export-release "Meta Quest" build/kayip_balik.apk
   ```

Not: DEBUG düğmesi, kamera karelerini aynı Wi-Fi'deki geliştirme bilgisayarına gönderir (`xr_main.gd` içindeki `DEBUG_UPLOAD_URL`). Bunun için `android/build/src/main/AndroidManifest.xml` dosyasında `usesCleartextTraffic="true"` satırı bulunuyor.

Masaüstü demosu (gözlüksüz, klavyeyle) için `demo_main.tscn` sahnesini çalıştırabilirsin.

## Testler

```bash
godot --headless --path . -s tests/test_interpreter.gd
godot --headless --path . -s tests/test_block_reader.gd
godot --headless --path . -s tests/test_board_reading.gd
godot --headless --path . -s tests/test_qr.gd
godot --path . -s tests/test_placement.gd
godot --path . -s tests/test_view_reader.gd
godot --path . -s tests/test_levels.gd
godot --path . -s tests/test_mat_detector.gd
godot --path . -s tests/test_real_frames.gd
godot --path . -s tests/test_reset_midmove.gd
```

`--headless` olmayan testler 3D sahne çizer, bu yüzden bir ekran gerektirir.

## Dosyalar

| Dosya | İçerik |
|---|---|
| `xr_main.gd` | Gözlük sahnesi: yerleştirme, butonlar, okuma, bölümler, yıldızlar |
| `game.gd`, `interpreter.gd`, `level.gd`, `board.gd` | Oyun akışı, komut yorumlayıcı, harita, voxel deniz teması |
| `mat_detector.gd` | Kameradan matı bulma ve kamera modelini kendiliğinden kalibre etme |
| `block_reader.gd`, `view_reader.gd` | Blok okuma |
| `qr_decoder.gd`, `level_code.gd` | QR okuyucu ve bölüm biçimi |
| `quest_camera.gd` | Quest kamera erişimi |
| `icon_text.gd`, `poke_button.gd`, `sfx.gd` | Arayüz: ikonlu yazı, dokunmatik buton, ses |
| `tools/` | İkon, deniz dokusu, şablon, font ve ses üreticileri |

## Kaynaklar ve lisanslar

- **Font:** [Pixelify Sans](https://github.com/eifetx/Pixelify-Sans), SIL Open Font License 1.1 ([lisans](assets/fonts/PixelifySans_OFL.txt)).
- **Ses efektleri:** `tools/make_sfx.py` ile sentezlendi.
- **Görseller:** İkonlar, deniz dokusu ve voxel modeller `tools/` içindeki betiklerle üretildi.
- **Eklenti:** Godot OpenXR Vendors kendi lisansıyla `addons/` içinde.

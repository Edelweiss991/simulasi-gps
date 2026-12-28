# Simulasi GPS

Aplikasi simulasi lokasi (mock location) untuk pengujian, dibuat menyerupai
tampilan pada screenshot: peta, Location Info (Save/Update/Delete/Play),
Favorite, History Location, dan Main Setup.

## Fitur
- Pilih titik di peta → Location Info (Save / Update / Delete / Play).
- Favorite & History Location tersimpan permanen (SharedPreferences).
- **Ekspor GPX**: tombol "Ekspor GPX" di daftar Favorite/History mengirim
  file GPX 1.1 (waypoints + nama + waktu) lewat pembagi file Android.
- **Bersihkan History** langsung dari daftar History.
- Cari alamat/tempat (Nominatim/OpenStreetMap).
- Mode Rute: tandai beberapa titik, simulasi bergerak mengikuti rute dengan
  **kecepatan & bearing otomatis** per segmen (terlihat natural di aplikasi
  navigasi/ojol).
- Main Setup: Fused Location, Floating Window, Marker Nearby, Manual Setup
  (akurasi/ketinggian/kecepatan/arah), Goyangan Alami (jitter), jenis peta
  (Standar/Satelit/Hybrid/Gelap/Terrain/Google).
- Shortcut aplikasi ojol (GoPartner, Grab Driver, ShopeeFood).
- Mode gelap otomatis mengikuti sistem.
- HP rooted + services.jar dipatch: mock location jalan tanpa perlu pilih
  "Aplikasi lokasi palsu" di Opsi Pengembang.

## Cara build
1. Buka folder ini di Android Studio / VS Code.
2. Jalankan `flutter pub get`.
3. Build: `flutter build apk --release`
   APK ada di `build/app/outputs/flutter-apk/app-release.apk`.

## Cara pakai
1. Aktifkan Opsi Pengembang di HP.
2. Di Opsi Pengembang > "Pilih aplikasi lokasi palsu" > pilih **Simulasi GPS**.
3. Buka aplikasi, ketuk titik di peta, tekan **PLAY**.
4. Tombol power di panel bawah untuk berhenti.

Catatan: ini mock location standar Android (test provider). Aplikasi lain
dapat mendeteksi bahwa lokasi berasal dari mock location.

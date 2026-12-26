# Simulasi GPS

Aplikasi simulasi lokasi (mock location) untuk pengujian, dibuat menyerupai
tampilan pada screenshot: peta, Location Info (Save/Update/Delete/Play),
Favorite, History Location, dan Main Setup.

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

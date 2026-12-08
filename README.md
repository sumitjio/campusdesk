# CampusDesk

CampusDesk is an independent Flutter workspace for AKGEC students. It brings together live attendance, internal marks, B.Tech study resources, and AKTU circulars.

## Run locally

Use Flutter 3.47 with Dart 3.13 or a compatible newer version. For Android, install Android SDK 36 and use JDK 17 or 21. For iOS, use macOS and a compatible Xcode installation.

```sh
flutter pub get
flutter run
flutter test
```

Select **Explore demo workspace** to try the app without an account. The demo includes example attendance, a searchable sample circular list, and a two-page PDF for testing preview and sharing. Use your own AKGEC ERP account to view your real attendance and student profile. Complete any verification requested by the ERP in the app. First-time authenticator setup takes place on the official ERP. The device's secure storage retains remembered sessions after verification.

## Android phone APK

Build one release APK for 32-bit and 64-bit ARM phones.

```sh
flutter build apk --release --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/release-symbols
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. Keep the release symbols to decode Dart stack traces. Sign updates with the same key as the APK already installed on the device.

## Google Play build

Set `CAMPUSDESK_UPLOAD_KEYSTORE`, `CAMPUSDESK_UPLOAD_STORE_PASSWORD`, `CAMPUSDESK_UPLOAD_KEY_ALIAS`, and `CAMPUSDESK_UPLOAD_KEY_PASSWORD` in your local shell to use a private PKCS#12 upload key. Run `flutter build appbundle --release --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/play-symbols`. Keep the keystore, passwords, and symbols private.

The [privacy policy](PRIVACY.md) is also bundled in the app and available before ERP sign-in.

## Features

- AKGEC ERP sign-in, profile, session restore and sign-out.
- Attendance totals, subject figures, daily and extra class records, the 75% threshold and an interactive predictor.
- In-app exam totals and subject marks for the signed-in student, with an exam selector and pull-to-refresh.
- B.Tech course, semester and branch selection, official AKTU syllabus links, a first-year paper index, and public notes, papers, and Quantum collection links.
- Public AKTU circulars with search, refresh, PDF preview, sharing, and offline access to cached circulars and PDFs.
- Weekly timetable with a next-class forecast and shareable invites that classmates can preview and import.
- Attendance changes between successful ERP refreshes, with updated subject percentages and the classes needed to reach 75%.
- Topic-wise practice and solved tracking for Engineering Mathematics I (BAS103), with links to the original 2023–24 and 2024–25 papers and a daily plan based on the exam date and available study time.
- Circular deadlines with on-device reminders and direct links back to the original notices. Android can delay alerts for battery management.
- Optional Android background alerts for new AKTU circulars whose titles identify a B.Tech semester and, where applicable, a supported branch. Tap the alert to open the official PDF.

## Data sources and assets

- Attendance and marks come from the signed-in student's AKGEC ERP account.
- Study and first-year paper indexes link to public collections maintained by [Ryzenstudy](https://ryzenstudy.com/btech). The linked papers and notes open at the source.
- The university lists its syllabi by academic session and publishes circulars on its own portal. [AKTU syllabus portal](https://aktu.ac.in/syllabus.html)
- The bundled Roboto fonts include their license in [the font assets](assets/fonts/roboto_license.txt).

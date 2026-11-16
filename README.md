# Universal Print — Flutter Android App (MVP v1.0.0)

A local-first mobile print app built with **Flutter/Dart**. This ZIP contains the editable **source code**, Android configuration, a small IPP client, tests, and Windows build scripts. It is not a compiled APK.

## What works in this implementation

- Modern home/printer/history/settings UI with light and dark modes.
- Choose PDF, JPG, PNG, TXT, CSV and DOCX files from the Android file picker.
- Preview a PDF of the selected content; use Android system printing and share actions.
- Use Android's print dialog (printer and print settings depend on installed Android print services).
- Save/edit/remove IPP printers by IP, host, TCP port, and IPP endpoint path.
- Discover IPP/IPPS printers advertising `_ipp._tcp.local` or `_ipps._tcp.local` over mDNS.
- Test printer connectivity with IPP Get-Printer-Attributes, showing supported formats.
- **Direct PDF over IPP** for printers that explicitly report `application/pdf` support.
- Store up to 100 local print events, printer favorites, default IPP printer, dark mode.
- No cloud/backend/account or analytics.

### Important limits (read before using)

1. **Windows USB-shared printers (e.g., HP LaserJet Pro M12a plugged into a Windows PC): direct SMB/RPC print-spooler printing is NOT implemented.** Android print services may work with compatible printer models or intermediary software, but a true universal Windows-share solution requires a Windows print bridge, supported print server, or another protocol. Android cannot magically print to every Windows printer share without one.
2. IPP printers are not all PDF-native. Direct jobs are *refused* if the device does not advertise `application/pdf`, instead of sending unusable bytes. In such cases, try the Android print service.
3. DOCX is converted to **plain text** by extracting paragraphs. Text formatting, tables/images, fonts, and page layout are not preserved. TXT/CSV are also basic text conversions. For accurate Word, Excel, Bengali text, or advanced layouts, export to PDF before selecting the file.
4. IPP discovery depends on mDNS and network configuration, and the default `/ipp/print` path may need editing for specific models.
5. Print history records *acceptance/submission*, NOT proof that paper actually came out.
6. Local network unencrypted IPP (`http://`) is enabled to support ordinary printers. Prefer trusted local Wi-Fi or IPPS with a trusted certificate. Avoid forwarding the printer port to the public internet.
7. Android printer support is device-specific; physical testing is required. This source was not compiled or tested on an Android device in the creation environment.

## Requirements

- Flutter stable SDK installed and available as `flutter` on PATH (recommend Flutter 3.35+ / Dart 3.9+, or newer compatible stable).
- Android Studio with Android SDK, platform tools and build tools.
- Java/JDK 17 for Gradle.
- Android phone with Android 7.0 (API 24) or newer, USB debugging enabled for running from Flutter.

## Windows: getting started

1. Extract the ZIP to a folder such as `C:\Projects\UniversalPrint_Flutter`.
2. Open PowerShell or CMD in that folder.
3. Run:

```powershell
flutter doctor
flutter create --platforms=android --project-name universal_print .
flutter pub get
flutter analyze
flutter test
flutter run
```

The `flutter create` step fills in any missing Flutter-generated wrapper files (e.g. the Gradle wrapper JAR). It must not be run with `--overwrite`, because this project already contains customized Android files and native Kotlin multicast code.

### Build the Android APK

```powershell
flutter build apk --release
```

APK location: `build\app\outputs\flutter-apk\app-release.apk`.

Or run `scripts\BUILD_APK_WINDOWS.bat` from the project folder after installing Flutter and Android SDK. The current Gradle config signs release builds with a debug key **for development/testing only**. Configure a real keystore before distributing the app through an app store.

## How to print

1. **Home → Choose document**. Use PDF for best fidelity.
2. **Preview** to inspect the output.
3. **Print now → Android print service** for printer selection via Android, or **Print now → saved IPP printer** for direct PDF/IPP jobs.
4. To add a direct IPP printer, go to **Printers → Add by IP** and enter the IP or hostname, port (usually 631) and IPP path (frequently `/ipp/print`, though model-specific).
5. Tap **Test connection**. Direct PDF works only if `application/pdf` is listed as supported by the printer.
6. You can also use **Discover** to find printers broadcasting mDNS on the same network.

## Project structure

```text
lib/
  main.dart                         Main application and screens
  models/printer_device.dart        Saved IPP printer model
  models/print_record.dart          Print history model
  services/app_storage.dart         Local preference persistence
  services/app_controller.dart      State and storage updates
  services/document_service.dart    File picker and basic PDF conversion
  services/ipp_service.dart         IPP/1.1 codec, probe, PDF Print-Job
  services/discovery_service.dart   mDNS printer discovery
  widgets/feature_card.dart         Reusable UI component
android/app/src/main/...           Android manifest, Gradle and Kotlin Wi-Fi lock
scripts/                          Windows APK build helper
test/                             IPP and model unit tests
```

## Troubleshooting

- **No printers found:** Try IP address; ensure printer and phone are on the same trusted LAN/VLAN. Check AP isolation, mDNS (UDP 5353) and routing.
- **IPP test fails:** Confirm printer IP, port, path, and HTTP/IPPS setting. Some printers use paths like `/ipp/printer` or `/printers/NAME`.
- **Printer online but direct printing unavailable:** Printer likely does not accept PDF through IPP. Use the Android print service.
- **Windows USB-shared printer isn't visible:** This is expected; an ordinary Windows shared USB printer is not automatically an IPP printer. Enable compatible service/print server or plan a bridge integration.
- **Non-English Word text looks wrong:** Export to PDF with fonts embedded before printing.
- **Android print dialog shows no printer:** Install and enable the appropriate Android print service (e.g., manufacturer or universal printer service), and make sure the printer is accessible.
- **Gradle/wrapper problems:** Run `flutter create --platforms=android --project-name universal_print .` once. Check `flutter doctor` and JDK 17.

## Next development phases

- Optional **Windows print bridge** (small Windows service + authenticated, encrypted print endpoint) to support USB-shared printers reliably.
- Real printer settings/capability negotiation (duplex, page ranges, paper trays, media, copies) for direct IPP.
- More robust document-to-PDF conversion for Office docs and Bangla shaping/fonts.
- Network-resolved IPP TXT resource paths, more discovery methods, hardware test coverage.

## Current state

**MVP source implementation.** Source files are included. Building an APK requires Flutter/Android toolchain downloads and real-device testing; these were unavailable in the creation environment. See README and tests. This should be treated as a starting codebase, not a verified release.

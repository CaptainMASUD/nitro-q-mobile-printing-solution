# Secure Connector Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver encrypted, paired, discoverable Android-to-Windows printing with staged diagnostics and restricted Windows setup.

**Architecture:** Add fingerprint-pinned HTTPS and per-device pairing to the existing connector protocol. Replace connector subnet probing with a bounded multicast announcement, add Android transport awareness, and expose structured diagnostics while preserving IPP and existing printer models.

**Tech Stack:** Flutter/Dart, Android Kotlin platform channels, PowerShell 5.1, Windows HTTP.sys, Windows Defender Firewall, Flutter secure storage.

**Spec:** `docs/superpowers/specs/2026-11-08-secure-connector-design.md`

## Global Constraints

- Do not disable TLS certificate verification or Windows Defender Firewall.
- Do not change the Windows network profile automatically.
- Do not probe unrestricted address ranges.
- Keep credentials out of URLs, ordinary preferences, discovery packets, and logs.
- Preserve IPP and Windows-driver print paths.

## Review Focus

- Certificate mismatch must block all connector requests.
- Revoked or invalid device tokens must return HTTP 401 without printer details.
- Public-profile firewall rules must remain limited to configured ports and trusted remote ranges.
- Wi-Fi changes must invalidate stale discovery results and produce a new scan.
- A successful API response must mean actual Windows spooler acceptance, not physical completion.

---

### Task 1: Secure host models, storage, and pinned transport

**Files:**
- Modify: `lib/models/print_host.dart`
- Modify: `lib/models/printer_device.dart`
- Modify: `lib/services/app_storage.dart`
- Modify: `lib/services/windows_connector_service.dart`
- Test: `test/print_host_test.dart`
- Test: `test/windows_connector_service_test.dart`

- [ ] Write failing tests for secret-free serialization, HTTPS URI construction, valid pin acceptance, mismatched pin rejection, 401 handling, and successful submission.
- [ ] Run focused tests and confirm expected failures.
- [ ] Implement secure transport metadata and credential storage.
- [ ] Run focused tests and full suite.

### Task 2: Android network compatibility and transport awareness

**Files:**
- Modify: `android/app/src/main/AndroidManifest.xml`
- Create: `android/app/src/main/res/xml/network_security_config.xml`
- Modify: `android/app/src/main/kotlin/com/universalprint/app/MainActivity.kt`
- Create: `lib/services/network_status_service.dart`
- Test: `test/network_status_service_test.dart`

- [ ] Write failing Dart tests for Wi-Fi, VPN, disconnected, and transport-switch states.
- [ ] Implement the platform channel and guarded connector routing.
- [ ] Verify target-SDK-36 permission behavior and cleartext policy.

### Task 3: HTTPS connector, pairing, and authenticated endpoints

**Files:**
- Modify: `windows_connector/start_connector.ps1`
- Modify: `windows_connector/start_connector.bat`
- Test: `windows_connector/test_connector_security.ps1`

- [ ] Add executable PowerShell tests for token generation, pairing expiry, token revocation, request authentication, and safe printer selection.
- [ ] Implement HTTPS-only normal operation, one-time pairing, per-device tokens, rotation/revocation, authenticated health, and redacted logs.
- [ ] Run parser and PowerShell tests.

### Task 4: Restricted Windows setup and uninstall

**Files:**
- Modify: `windows_connector/setup_permissions.ps1`
- Modify: `windows_connector/setup_permissions.bat`
- Create: `windows_connector/remove_permissions.ps1`
- Create: `windows_connector/remove_permissions.bat`
- Test: `windows_connector/test_permissions.ps1`

- [ ] Add tests for profile detection, narrow URLs/rules, duplicate replacement, and removal command generation.
- [ ] Generate/bind the connector certificate, reserve the HTTPS URL for the designated account, and create scoped TCP/discovery rules only after elevation.
- [ ] Implement clean removal and report the active profile without changing it.

### Task 5: Multicast discovery and diagnostics UI

**Files:**
- Modify: `windows_connector/start_connector.ps1`
- Modify: `lib/services/windows_connector_service.dart`
- Create: `lib/services/connector_diagnostics_service.dart`
- Modify: `lib/screens/print_hosts_screen.dart`
- Test: `test/connector_discovery_test.dart`
- Test: `test/connector_diagnostics_test.dart`

- [ ] Add failing tests for bounded discovery, deduplication, multi-host results, and each diagnostic stage.
- [ ] Replace subnet probing with multicast discovery and add pairing/manual fallback UI.
- [ ] Add staged diagnostic presentation and automatic rescan after a network change.

### Task 6: Documentation and full verification

**Files:**
- Modify: `windows_connector/README.md`

- [ ] Document trusted-network setup, pairing, certificate fingerprints, revocation, removal, diagnostics, and limitations.
- [ ] Run `flutter pub get`, `flutter analyze`, `flutter test`, debug build, release build, PowerShell parser/tests, and connected-device checks.
- [ ] Do not report physical print success unless paper output is observed.

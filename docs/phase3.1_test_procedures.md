# Phase 3.1 — Windows Host, Agent, Security & Installer Test Procedures

## 1. Overview & Verification Strategy
This document establishes the end-to-end verification and quality assurance protocol for the **Universal Print v2.0** desktop management ecosystem, comprising:
- **`UniversalPrint.Agent`**: Background Windows Service running in Session 0 on .NET 10 LTS. Exposes local loopback administrative endpoints (`/admin/*`) and authenticated LAN endpoints (`/printers`, `/print`, `/status`, `/pair`).
- **`UniversalPrint.Host`**: Modern WPF desktop management dashboard running in the interactive user session.
- **`UniversalPrintSetup.exe`**: Inno Setup 6 enterprise installer bundling all binaries, service registration, firewall exception rules, and startup entries.
- **`Universal Print Flutter App`**: Android mobile client supporting LAN mDNS/UDP discovery, deep-link QR pairing, and secure printing.

---

## 2. 10-Point Verification Procedures

### Test 1: Clean Installer Execution
- **Objective:** Verify that `UniversalPrintSetup.exe` executes cleanly with administrator privileges without missing DLLs or execution errors.
- **Steps:**
  1. Transfer `UniversalPrintSetup.exe` to a target Windows 10/11 x64 machine.
  2. Double-click or execute `UniversalPrintSetup.exe /VERYSILENT` or interactive wizard.
  3. Verify installation directory structure at `%ProgramFiles%\UniversalPrint`:
     - `\host\UniversalPrintHost.exe`
     - `\agent\UniversalPrintAgent.exe`
     - `\bin\SumatraPDF.exe`
- **Expected Outcome:** Setup completes without errors; files are extracted and permissions set.

### Test 2: First-Time Launch & Administrative Token Creation
- **Objective:** Verify that the service initializes its secure DPAPI vault and administrative credentials.
- **Steps:**
  1. Check `%ProgramData%\UniversalPrintAgent\`.
  2. Verify existence of `admin.token` and `agent.pfx` / certificate thumbprint.
  3. Verify that `admin.token` has restrictive NTFS permissions (SYSTEM + Local Administrators only).
- **Expected Outcome:** Vault initialized with zero plaintext exposure of device secrets.

### Test 3: Background Windows Service Startup
- **Objective:** Ensure `UniversalPrintAgent` service installs, starts, and stays running automatically.
- **Steps:**
  1. Run `sc.exe query UniversalPrintAgent`.
  2. Check status is `4 RUNNING`.
  3. Verify port bindings with `netstat -ano | findstr 9123` and `findstr 9124`.
- **Expected Outcome:** Kestrel HTTPS server listens on port 9123; UDP discovery broadcaster listens on port 9124.

### Test 4: WPF Desktop Host Startup & System Tray Operation
- **Objective:** Verify that `UniversalPrintHost.exe` connects to the local service via authenticated IPC.
- **Steps:**
  1. Launch `UniversalPrintHost.exe`.
  2. Confirm Dashboard status banner displays green `Running` with latency < 50ms.
  3. Click the window close button (`X`).
  4. Confirm window minimizes to the Windows System Tray rather than killing the application.
  5. Double-click system tray icon to restore the window.
- **Expected Outcome:** UI communicates with background agent; tray minimize/restore works without interrupting print service.

### Test 5: USB & Network Printer Detection
- **Objective:** Verify installed print queues are enumerated correctly under both user session and service account.
- **Steps:**
  1. Navigate to "Printers" tab in WPF Host.
  2. Verify all local Windows print queues (including HP LaserJet Pro M12a, Microsoft Print to PDF) are listed.
  3. Check printer attributes: Share Name, Driver Name, Port, IsDefault, Status.
- **Expected Outcome:** Accurately reflects Windows Spooler queues without phantom devices.

### Test 6: Android LAN Discovery & QR Deep-Link Pairing
- **Objective:** Verify that the Flutter Android app discovers the host, parses pairing QR/links, and establishes TLS trust.
- **Steps:**
  1. In WPF Host, open "Device Pairing" tab to view the active PIN and QR code.
  2. In Flutter app, open "Windows Print Hosts" and tap the QR/Link icon.
  3. Enter or paste `universalprint://pair?code=...&host=...&port=9123&cert=...`.
  4. Tap "Pair Now".
- **Expected Outcome:** Flutter app obtains token, securely pins the server certificate, and loads printer list.

### Test 7: PDF Printing to HP LaserJet Pro M12a
- **Objective:** Validate end-to-end print submission from mobile client through .NET Agent to physical printer.
- **Steps:**
  1. From Flutter app or Host Dashboard "Print Test Page", submit a multi-page test PDF.
  2. Monitor Windows Spooler API (`GetPrintJobsAsync`) and Agent console.
  3. Verify SumatraPDF executes headlessly with `-print-to "<PrinterName>"` without hanging Session 0.
  4. Physically inspect printer output tray.
- **Expected Outcome:** Physical paper output verified. Job status transitions from `Queued` -> `Printing` -> `Printed`.

### Test 8: User Sign-Out & Agent Continuation
- **Objective:** Prove that printing continues to function when no user is logged into the Windows interactive desktop.
- **Steps:**
  1. Sign out of the Windows interactive desktop session (Win+L -> Sign out).
  2. Send a print job from the Android mobile device over LAN to port 9123.
  3. Log back in. Check physical printer output and `%ProgramData%\UniversalPrintAgent\history.json`.
- **Expected Outcome:** Job prints successfully without requiring interactive GUI session.

### Test 9: Service Restart & Auto-Recovery
- **Objective:** Verify that killing or restarting the service recovers saved pairings and history cleanly.
- **Steps:**
  1. Execute `net stop UniversalPrintAgent` followed by `net start UniversalPrintAgent`.
  2. Verify Android app can still connect and print without re-pairing.
- **Expected Outcome:** Paired devices in DPAPI vault persist across service restarts.

### Test 10: Complete Uninstallation
- **Objective:** Verify clean uninstallation of services, registry entries, and firewall rules.
- **Steps:**
  1. In Windows Settings -> Installed Apps, uninstall "Universal Print".
  2. Verify `UniversalPrintAgent` service is deleted (`sc query UniversalPrintAgent` returns 1060).
  3. Verify firewall rules (`Universal Print Agent HTTPS`, `Universal Print Discovery UDP`) are removed.
- **Expected Outcome:** No orphaned services or open firewall rules remaining.

---

## 3. Physical Hardware Testing Notes
> [!IMPORTANT]
> Physical paper feed and toner deposition on the **HP LaserJet Pro M12a** require connected hardware via USB cable. Automated CI/CD and software unit tests verify spooler queue acceptance, job id creation, and return codes, but cannot confirm toner transfer without an operator physically inspecting the paper output.

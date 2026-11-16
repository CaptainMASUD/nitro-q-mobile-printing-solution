# Universal Print v2.0 - Secure Windows Print Host & Connector

The **Universal Print Windows Connector** is a secure, authenticated companion service for Microsoft Windows that enables direct printing from the **Universal Print** mobile application to Windows-connected USB and shared network printers, with specialized support for host-based (GDI) models such as the **HP LaserJet Pro M12a**.

---

## Key Features & Security Architecture

1. **8-Digit Ephemeral Device Pairing (No Pre-shared Secrets)**:
   - When the connector starts, it generates a fresh, cryptographically random **8-digit one-time pairing code** (valid for 10 minutes).
   - Mobile devices pair by submitting the code over a pinned HTTPS connection (`POST /pair`).
   - Upon successful verification, the Windows host generates a dedicated, 256-bit unique device token (`UPD-<hex>`) stored locally in `connector_config.json`.
   - The pairing code is consumed immediately upon successful device authorization.
   - Each Windows host generates its own credentials dynamically; **no reusable or default authentication secrets are ever shipped**.

2. **Automated Zero-Config UDP Discovery (`/discover`)**:
   - The connector announces its availability on UDP port `9124` to authorized local subnets.
   - Announcements include the server hostname, TCP service port, TLS status, and SHA-256 certificate fingerprint for certificate pinning.
   - Mobile clients discover available Windows hosts without scanning arbitrary subnets.

3. **Pinned HTTPS & TLS Transport**:
   - By default, the connector establishes an HTTPS listener backed by a self-signed machine certificate registered in Windows HTTP.sys.
   - The mobile application pins the SHA-256 certificate fingerprint, preventing Man-in-the-Middle (MitM) attacks on untrusted Wi-Fi networks.

4. **Account-Specific URL Reservations (No `Everyone` ACLs)**:
   - `setup_permissions.bat` registers HTTP.sys URL reservations strictly for designated Windows user accounts (`%USERDOMAIN%\%USERNAME%` and active console session user).
   - Insecure wildcard or `Everyone` reservations are strictly prevented.

5. **Restricted Windows Defender Firewall Rules**:
   - Inbound TCP port `9123` and UDP discovery port `9124` are restricted to authorized local and trusted network ranges (`LocalSubnet`, `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10` for Tailscale/VPN).
   - Public WAN access is blocked by default.

6. **Honest Spooler Verification (No Fabricated Job IDs)**:
   - Tracks the Windows Print Spooler (`Win32_PrintJob`) before and after document submission.
   - If accepted by the spooler, returns `verified = true` with the genuine Windows spooler `jobId`.
   - If rendering succeeds but the spooler drops or does not report an active job ID, returns an honest `submitted_unverified` status with `verified = false` and `jobId = null` rather than fabricating artificial IDs or claiming false confirmation.

7. **Bundled & Authenticated SumatraPDF Engine**:
   - Includes official portable `bin\SumatraPDF.exe` with a cryptographically verified Authenticode signature by author Krzysztof Kowalczyk.
   - Enables fast, headless, vector-accurate GDI rasterization directly through Windows printer drivers without opening application windows or depending on third-party PDF viewers.

8. **Strict Payload Sanitization & Safe Lifecycle**:
   - Enforces a 50 MB file size limit and checks the `%PDF-` magic header.
   - Guarantees immediate cleanup of temporary files in `try ... finally` blocks with explicit garbage collection and file lock release.

---

## Quick Start & Pairing Guide

### Step 1: System Permissions Setup (One-Time, Administrator)
1. Navigate to:
   `windows_connector\`
2. Right-click **`setup_permissions.bat`** and select **Run as Administrator**.
3. Confirm the UAC prompt.
   * Configures HTTP.sys URL ACLs for port `9123` and creates scoped Windows Firewall rules for TCP `9123` and UDP `9124`.
   * *Required only once per Windows computer.*

### Step 2: Start the Connector (Standard User)
1. Double-click **`start_connector.bat`** (no administrative privileges required).
2. The console displays the host status, TLS fingerprint, and the **One-Time Pairing Code**:
   ```text
   ==========================================================
      UNIVERSAL PRINT v2.0 - SECURE WINDOWS PRINT HOST
   ==========================================================
   Host Name:       DESKTOP-PC
   Listening Port:  9123 (HTTPS)
   Discovery Port:  9124/UDP
   Certificate:     SHA256: 7A3F...B91E

   ----------------------------------------------------------
    ONE-TIME PAIRING CODE (VALID FOR 10 MINUTES):
    48291053
   ----------------------------------------------------------

   Reachable Network Addresses:
     -> https://192.168.0.209:9123  (Wi-Fi)

   Connector active and waiting for print jobs...
   ```
3. Keep this terminal window open while printing.

### Step 3: Pair from the Mobile App
1. Open the **Universal Print** app on your Android device (connected to the same Wi-Fi or VPN network).
2. Go to **Printers** > tap the **Hosts** icon (top right).
3. The app will automatically discover the Windows host via UDP discovery. (You can also tap **Scan Subnet** or **+** to add the IP manually).
4. Tap the discovered host > select **Pair with Code** (or tap **Pair**).
5. Enter the **8-digit code** shown in the Windows terminal (e.g. `48291053`).
6. The app automatically completes mutual TLS certificate verification, acquires its unique device token, and pairs securely!
7. Tap **Browse Queues** on the paired host to view and add your printers (including **HP LaserJet Pro M12a**).
8. Tap **Test page** &rarr; prints directly to your printer!

---

## Management & CLI Options

### Generate a New Pairing Code
If the 10-minute pairing window expires before pairing a device:
```cmd
start_connector.bat -RegeneratePairingCode
```

### Revoke Authorized Devices
To revoke a specific device:
```cmd
start_connector.bat -RevokeDeviceId "android_client_id"
```
To revoke all paired mobile devices immediately:
```cmd
start_connector.bat -RevokeAllDevices
```

### Custom Port Configuration
To listen on a non-standard port (e.g. `9130`):
```cmd
setup_permissions.bat 9130
start_connector.bat -Port 9130
```

### Reverting Permissions
To remove all Windows Firewall rules and URL ACL reservations created by this service:
```cmd
remove_permissions.bat
```

---

## API Reference

| Method | Endpoint | Description | Auth Required |
|---|---|---|---|
| `GET` | `/health` | Service status, OS version, TLS and renderer availability | Yes (Bearer Device Token) |
| `POST` | `/pair` | Exchange 8-digit one-time code for a unique device token | Pairing Code in JSON body |
| `GET` | `/printers` | Enumerate installed Windows printer queues | Yes (Bearer Device Token) |
| `GET` | `/status?printer=<name>` | Query online status and spooler queue count for a printer | Yes (Bearer Device Token) |
| `POST` | `/print?printer=<name>&jobName=<title>` | Submit PDF document for driver rendering and spooling | Yes (Bearer Device Token) |
| `UDP` | `Port 9124` | Multicast discovery announcement (TLS fingerprint, port, host) | Local subnet broadcast |

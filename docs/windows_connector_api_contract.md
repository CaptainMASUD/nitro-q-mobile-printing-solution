# Universal Windows Print Connector API Contract (v2.0)

## 1. Overview & Transport Protocol

The Universal Windows Print Connector exposes a high-performance, secure local interface enabling mobile and desktop clients to discover Windows hosts, pair securely with mutual authentication, query Windows Print Spooler queues, submit print jobs, and inspect printer statuses.

- **Default Port:** `9123`
- **Transport Security:** HTTPS (TLS 1.2 / TLS 1.3). Self-signed certificate generated per host with pinned SHA-256 fingerprint verification.
- **Discovery Port:** `9124` UDP Broadcast.
- **Base URL:** `https://<host-ip>:9123`

---

## 2. Authentication & Security Model

### 2.1 TLS Certificate Verification & Fingerprint Pinning
1. On initial startup, the connector creates or loads a dedicated X.509 certificate with `CN = UniversalPrintConnector`.
2. The connector computes the certificate's SHA-256 fingerprint formatted as uppercase hex with colon separators (e.g. `E3:B0:C4:42:...`).
3. The connector broadcasts this fingerprint in the UDP beacon.
4. Clients verify that the server's TLS certificate matches the known SHA-256 fingerprint on every HTTPS connection (`badCertificateCallback` / pinned certificate check). Never disable certificate validation.

### 2.2 Device Pairing Protocol
The connector operates in a zero-trust model. Devices must pair before accessing printer management or print spooling APIs:
1. When started interactively, the connector displays a cryptographically random **8-digit numeric pairing code** (e.g., `84920153`).
2. The client sends a `POST /pair` request including the header `X-Pairing-Code: <8-digit-code>` along with its `X-Device-Id` and `X-Device-Name`.
3. If the pairing code matches, the connector generates a high-entropy bearer token prefixed with `UPD-` (e.g., `UPD-7a8f9c1b2d...`), stores the device record in `connector_config.json`, and returns the token.
4. The pairing code is single-use or rotates periodically. Failed pairing attempts are rate-limited (max 5 failed attempts per 5 minutes per IP).

### 2.3 Bearer Token Authorization
For all protected endpoints (`/health`, `/printers`, `/status`, `/print`), clients must provide the issued token via one of two headers:
- `Authorization: Bearer UPD-<token>` (Standard)
- `X-Print-Auth-Token: UPD-<token>` (Alternative)

If the token is invalid or missing, the server responds with `401 Unauthorized`.

---

## 3. LAN Discovery Protocol (UDP Port 9124)

The connector runs a background broadcaster transmitting a UDP datagram to `255.255.255.255:9124` every 3 seconds.

### 3.1 Datagram Payload Format
```text
UPD-V2|<machineName>|<operatingSystem>|<port>|<certificateSha256>
```

### 3.2 Field Breakdown
| Field | Type | Description | Example |
| :--- | :--- | :--- | :--- |
| `Prefix` | String | Protocol identifier | `UPD-V2` |
| `machineName` | String | Windows computer hostname | `DESKTOP-PRINT-01` |
| `operatingSystem`| String | OS name and build | `Windows 11 Pro` |
| `port` | Integer | Active HTTPS listener port | `9123` |
| `certificateSha256` | String | Hex SHA-256 TLS cert fingerprint | `A1:B2:C3:D4:...` |

---

## 4. REST Endpoints Specification

### 4.1 GET /discover
Probes connector availability and retrieves public identity without requiring authorization.

- **Method:** `GET`
- **Path:** `/discover`
- **Headers:** None
- **Response Status:** `200 OK`
- **Response Content-Type:** `application/json`

#### Response Body:
```json
{
  "service": "Universal Print Connector",
  "version": "2.0.0",
  "machineName": "DESKTOP-PRINT-01",
  "os": "Microsoft Windows 11 Pro",
  "paired": false,
  "requiresPairing": true,
  "tls": true,
  "certificateSha256": "E3:B0:C4:42:98:FC:1C:14:9A:FB:F4:C8:99:6F:B9:24:27:AE:41:E4:64:9B:93:4C:A4:95:99:1B:78:52:B8:55"
}
```

---

### 4.2 POST /pair
Pairs a new client device using the one-time 8-digit pairing code.

- **Method:** `POST`
- **Path:** `/pair`
- **Required Headers:**
  - `X-Pairing-Code`: `84920153` (8 numeric digits)
  - `X-Device-Id`: `up-android-d8f9a2` (Unique client UUID or device ID)
  - `X-Device-Name`: `Samsung Galaxy S23 (Masud)`
- **Request Body:** Empty or optional JSON metadata `{}`
- **Response Status Codes:**
  - `200 OK`: Device paired successfully.
  - `400 Bad Request`: Missing headers or malformed pairing code.
  - `401 Unauthorized`: Invalid pairing code or rate limit exceeded.

#### Success Response Body (200 OK):
```json
{
  "success": true,
  "paired": true,
  "authToken": "UPD-9a4f61b0c7e283d5f1a92c4b8e7d0123",
  "deviceId": "up-android-d8f9a2",
  "message": "Device successfully paired with DESKTOP-PRINT-01."
}
```

#### Error Response Body (401 Unauthorized):
```json
{
  "success": false,
  "paired": false,
  "error": "Invalid pairing code. Remaining attempts: 3."
}
```

---

### 4.3 GET /health
Checks host health, spooler service state, and validates the caller's auth token.

- **Method:** `GET`
- **Path:** `/health`
- **Required Headers:**
  - `Authorization: Bearer UPD-...`
- **Response Status Codes:**
  - `200 OK`: Authenticated and healthy.
  - `401 Unauthorized`: Missing or invalid bearer token.
  - `503 Service Unavailable`: Windows Print Spooler service (`Spooler`) is stopped.

#### Success Response Body (200 OK):
```json
{
  "status": "healthy",
  "version": "2.0.0",
  "authenticated": true,
  "machineName": "DESKTOP-PRINT-01",
  "spoolerService": "Running",
  "activeJobs": 0,
  "printerCount": 3,
  "timestamp": "2026-11-16T04:15:30Z"
}
```

---

### 4.4 GET /printers
Enumerates all locally installed and network Windows printer queues accessible to the spooler.

- **Method:** `GET`
- **Path:** `/printers`
- **Required Headers:**
  - `Authorization: Bearer UPD-...`
- **Response Status Codes:**
  - `200 OK`: Printers enumerated.
  - `401 Unauthorized`: Invalid auth token.

#### Success Response Body (200 OK):
```json
{
  "printers": [
    {
      "name": "HP LaserJet Pro M12a",
      "shareName": "HP_LaserJet_Pro_M12a",
      "driverName": "HP LaserJet Pro M12a",
      "portName": "USB001",
      "isDefault": true,
      "isShared": true,
      "status": "Normal"
    },
    {
      "name": "Microsoft Print to PDF",
      "shareName": "",
      "driverName": "Microsoft Print To PDF",
      "portName": "PORTPROMPT:",
      "isDefault": false,
      "isShared": false,
      "status": "Normal"
    }
  ]
}
```

---

### 4.5 GET /status
Queries live queue status and active job counts for a specific printer.

- **Method:** `GET`
- **Path:** `/status`
- **Query Parameters:**
  - `printer`: Target printer queue name (e.g. `HP LaserJet Pro M12a` or `HP_LaserJet_Pro_M12a`).
- **Required Headers:**
  - `Authorization: Bearer UPD-...`
- **Response Status Codes:**
  - `200 OK`: Status retrieved.
  - `400 Bad Request`: Missing `printer` query parameter.
  - `401 Unauthorized`: Invalid auth token.
  - `404 Not Found`: Printer does not exist on host.

#### Success Response Body (200 OK):
```json
{
  "printer": "HP LaserJet Pro M12a",
  "isOnline": true,
  "printerStatus": "Ready",
  "activeJobs": 0,
  "isDefault": true
}
```

---

### 4.6 POST /print
Submits a raw vector PDF document for driver rendering and spooling to a target printer.

- **Method:** `POST`
- **Path:** `/print`
- **Query Parameters:**
  - `printer` (Required): Exact queue name or share name.
  - `jobName` (Optional): Display name for the print spooler job. Defaults to `Mobile Document`.
- **Required Headers:**
  - `Authorization: Bearer UPD-...`
  - `Content-Type: application/pdf`
- **Request Body:** Raw binary PDF bytes (must begin with `%PDF-`, maximum 35 MB).
- **Execution Flow:**
  1. Header and token validation.
  2. PDF magic bytes verification (`%PDF-`).
  3. Destination printer queue verification.
  4. Snapshot of current active spooler Job IDs (`Win32_PrintJob`).
  5. Rendering process execution (`SumatraPDF.exe -print-to "<Printer>" -silent "<TempFile>"`).
  6. Detection of new spooler Job ID within timeout window (up to 6 seconds).
  7. Return verified spooler job ID or honest unverified status.
- **Response Status Codes:**
  - `200 OK`: Print job submitted and processed.
  - `400 Bad Request`: Not a PDF, empty payload, or missing printer parameter.
  - `401 Unauthorized`: Invalid auth token.
  - `404 Not Found`: Target printer not found.
  - `500 Internal Server Error`: Spooler or driver failure.

#### Success Response (Confirmed Spooler Job ID):
```json
{
  "success": true,
  "verified": true,
  "jobId": 14,
  "printer": "HP LaserJet Pro M12a",
  "method": "SumatraPDF",
  "fileSizeKb": 128,
  "message": "Job #14 accepted by Windows Print Spooler for HP LaserJet Pro M12a."
}
```

#### Success Response (Unverified Spooler State):
```json
{
  "success": true,
  "verified": false,
  "status": "submitted_unverified",
  "jobId": null,
  "printer": "HP LaserJet Pro M12a",
  "method": "SumatraPDF",
  "fileSizeKb": 128,
  "message": "Print job submitted via SumatraPDF for HP LaserJet Pro M12a, but Windows spooler confirmation was unverified."
}
```

#### Error Response (400 Bad Request):
```json
{
  "success": false,
  "error": "Invalid document: Payload is not a valid PDF (%PDF- header missing)."
}
```

---

## 5. Security & Network Hardening Requirements

1. **Firewall Scope:** Port `9123` TCP (HTTPS) and Port `9124` UDP (Discovery) are opened strictly for `LocalSubnet` by default (`setup_permissions.ps1`).
2. **Path Sanitization:** Job names and printer names are strictly sanitized against shell injection and directory traversal (`..`, `\`, `/`, `;`, `&`, `|`, `` ` ``).
3. **No Fabricated Data:** The connector and mobile app must never fabricate artificial spooler job IDs (such as random `SMB-XXXX` or static `Job #1`).
4. **Temporary File Sanitization:** All transient spool files in `%TEMP%\UniversalPrint\` are cryptographically randomized with GUIDs and securely deleted upon completion in a `finally` block.

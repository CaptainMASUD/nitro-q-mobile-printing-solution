# C# .NET 10 LTS Windows Agent Architecture Specification

## 1. Executive Summary & Objective

This document defines the production architecture for the **Universal Print & Share Windows Agent**, implemented in **C# targeting .NET 10 LTS** (`net10.0-windows`).

The .NET 10 Windows Agent succeeds the legacy PowerShell connector script (`start_connector.ps1`). It runs as a managed Windows Service (`UniversalPrintAgent`), providing:
1. **Drop-in Compatibility:** 100% API parity with the Universal Windows Print Connector v2.0 contract (`/discover`, `/pair`, `/health`, `/printers`, `/status`, `/print`, UDP 9124 beacon).
2. **Native Spooler Integration:** Direct P/Invoke into `winspool.drv` with real-time spooler notifications, eliminating external executable dependencies (e.g. SumatraPDF).
3. **Agent-Mediated SMB/File Sharing:** High-performance, authenticated file and directory management over secure HTTPS, enforcing Windows NTFS ACLs via user impersonation.
4. **Enterprise Security:** Windows DPAPI token encryption, ASP.NET Core rate limiting, and automated TLS certificate lifecycle management.

---

## 2. Technology Stack & Framework

| Component | Specification |
| :--- | :--- |
| **Target Framework** | **.NET 10 LTS** (`net10.0-windows`) |
| **C# Version** | C# 14 |
| **Hosting Model** | `Microsoft.Extensions.Hosting.WindowsServices` |
| **Web Server** | ASP.NET Core Kestrel (Minimal APIs) |
| **Print Spooler API** | Native `winspool.drv` Win32 P/Invoke & `System.Printing` |
| **Spooler Events** | `FindFirstPrinterChangeNotification` / `FindNextPrinterChangeNotification` |
| **PDF Rendering** | `Windows.Data.Pdf` (WinRT) / Google PDFium native C# bindings |
| **File / Share API** | `netapi32.dll` (`NetShareEnum`) + `System.IO` + NTFS ACL Impersonation |
| **Credential Storage** | Windows DPAPI (`System.Security.Cryptography.ProtectedData`) |
| **Service Account** | `NT AUTHORITY\LocalService` or `NT SERVICE\UniversalPrintAgent` |

---

## 3. High-Level System Architecture

```mermaid
graph TD
    subgraph Client["Flutter Mobile & Desktop Apps"]
        MobileUI["Universal Print Flutter UI"]
        UDPClient["UDP Discovery Listener (Port 9124)"]
        HTTPClient["HTTPS Client (Port 9123, Pinned Fingerprint)"]
    end

    subgraph Service[".NET 10 LTS Windows Service (UniversalPrintAgent)"]
        UDPBroadcaster["UDP Broadcaster (Port 9124)"]
        Kestrel["ASP.NET Core Kestrel HTTPS Server (Port 9123)"]
        
        subgraph Endpoints["Minimal API Endpoints"]
            DiscoveryAPI["/discover"]
            PairingAPI["/pair"]
            HealthAPI["/health"]
            PrintersAPI["/printers, /status"]
            PrintAPI["/print"]
            FileAPI["/shares, /files/* (Agent-Mediated SMB)"]
        end

        subgraph CoreSubsystems["Core Subsystems"]
            SecurityEngine["DPAPI Token Vault & TLS Manager"]
            SpoolerEngine["WinSpool Driver & Event Monitor"]
            RasterEngine["PDF Rasterization Engine (WinRT / PDFium)"]
            FileShareEngine["NetShare & NTFS Impersonation Manager"]
        end
    end

    subgraph WindowsOS["Windows Operating System & Subsystems"]
        WinSpool["Windows Print Spooler Service (spoolsv.exe)"]
        PrintDriver["Printer Drivers (HP, Canon, Brother, Epson)"]
        HardwarePrinter["Physical Printer (USB / Network)"]
        NTFS["NTFS Storage & Windows SMB Shares"]
    end

    UDPBroadcaster -.->|Beacon Broadcast| UDPClient
    HTTPClient -->|HTTPS Requests| Kestrel
    Kestrel --> Endpoints
    Endpoints --> CoreSubsystems
    SecurityEngine --> SecurityEngine
    SpoolerEngine -->|Win32 P/Invoke| WinSpool
    RasterEngine -->|GDI / XPS Device Context| PrintDriver
    PrintDriver --> HardwarePrinter
    FileShareEngine -->|NetShareEnum & Impersonation| NTFS
```

---

## 4. API Endpoints & Compatibility

### 4.1 Existing Contract Parity (Zero Client Changes)
The .NET 10 agent implements all existing endpoints defined in `docs/windows_connector_api_contract.md`:
- `GET /discover`
- `POST /pair`
- `GET /health`
- `GET /printers`
- `GET /status?printer={name}`
- `POST /print?printer={name}&jobName={name}`

### 4.2 New Agent-Mediated SMB / File Sharing Endpoints

To eliminate fragile raw SMB2 packet parsing and complex NTLM handshakes on mobile devices, the .NET 10 Agent exposes direct, secure file-sharing endpoints:

#### 1. `GET /shares`
Enumerates Windows shared folders accessible on the host.
- **Headers:** `Authorization: Bearer UPD-...`
- **Response:**
  ```json
  {
    "shares": [
      {
        "name": "Documents",
        "path": "C:\\Shared\\Documents",
        "comment": "Office Documents",
        "type": "DiskDrive"
      }
    ]
  }
  ```

#### 2. `GET /files/browse?share={shareName}&path={relativePath}`
Lists contents of a shared folder.
- **Headers:** `Authorization: Bearer UPD-...`
- **Optional Windows Impersonation Headers:** `X-Windows-User`, `X-Windows-Password`
- **Response:**
  ```json
  {
    "share": "Documents",
    "path": "Reports/2026",
    "items": [
      {
        "name": "Q1_Financials.pdf",
        "isDirectory": false,
        "sizeBytes": 2457600,
        "lastModified": "2026-11-15T14:22:00Z",
        "extension": "pdf"
      },
      {
        "name": "Archived",
        "isDirectory": true,
        "sizeBytes": 0,
        "lastModified": "2026-11-10T09:12:00Z",
        "extension": ""
      }
    ]
  }
  ```

#### 3. `GET /files/download?share={shareName}&path={relativePath}`
Streams a file download with support for HTTP `Range` requests and chunked streaming.

#### 4. `POST /files/upload?share={shareName}&path={relativePath}`
Multipart or chunked file upload to a target share directory with transactional write-and-rename.

---

## 5. Native Windows Print Spooler Integration

### 5.1 Win32 `winspool.drv` P/Invoke Declarations
Instead of launching external processes, the agent interacts with `spoolsv.exe` directly:

```csharp
internal static class NativeMethods
{
    [DllImport("winspool.drv", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern bool OpenPrinter(string pPrinterName, out IntPtr phPrinter, IntPtr pDefault);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool ClosePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern int StartDocPrinter(IntPtr hPrinter, int Level, [In] ref DOC_INFO_1 pDocInfo);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool EndDocPrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool StartPagePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool EndPagePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBuf, int cbBuf, out int pcWritten);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern IntPtr FindFirstPrinterChangeNotification(
        IntPtr hPrinter, int fdwFilter, int fdwOptions, IntPtr pPrinterNotifyOptions);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool FindNextPrinterChangeNotification(
        IntPtr hChange, out int pdwChange, IntPtr pvReserved, IntPtr ppPrinterNotifyInfo);
}
```

### 5.2 Deterministic Spooler Event Monitoring
1. When a print job is submitted via `POST /print`, the agent registers a change notification handle via `FindFirstPrinterChangeNotification` using filter flags `PRINTER_CHANGE_ADD_JOB | PRINTER_CHANGE_SET_JOB`.
2. The agent renders pages into the printer's device context via `StartDocPrinter` / `StartPagePrinter` / `EndPagePrinter` / `EndDocPrinter`.
3. `StartDocPrinter` returns the assigned **Win32 Job ID** directly, eliminating all guessing or polling!
4. The event monitor observes the job until it transitions into spooling or printing, guaranteeing an authentic `verified: true` status.

---

## 6. Security, Cryptography & Storage Architecture

### 6.1 DPAPI Token Vault
All paired device records and authentication tokens are stored in:
`%ProgramData%\UniversalPrintAgent\vault.bin`

Tokens are encrypted using Windows DPAPI:
```csharp
public static byte[] ProtectData(byte[] clearBytes)
{
    // Machine-wide protection allows the Windows Service to decrypt data across restarts
    return ProtectedData.Protect(clearBytes, optionalEntropy: null, DataProtectionScope.LocalMachine);
}
```

### 6.2 TLS Lifecycle & Automated Certificate Generation
1. At service startup, the agent checks the Windows Certificate Store (`Cert:\LocalMachine\My\`).
2. If no valid `CN=UniversalPrintAgent` certificate is present (or if expired), it creates a self-signed X.509v3 certificate using `CertificateRequest` with RSA 3072-bit or ECDSA P-256.
3. Kestrel is bound to this certificate on `0.0.0.0:9123`.
4. The SHA-256 fingerprint is calculated and cached for discovery broadcasting.

### 6.3 Rate Limiting & DoS Protection
The agent configures ASP.NET Core rate limiting:
- `/pair`: Max 5 requests per 5-minute sliding window per IP.
- `/print`: Max 10 submissions per minute per device.
- Global concurrency limiter: Max 20 concurrent HTTP requests.

---

## 7. Solution & Project Organization

```text
UniversalPrint.Agent/
├── UniversalPrint.Agent.sln
├── src/
│   ├── UniversalPrint.Agent.Service/           # Windows Service Host & Kestrel API
│   │   ├── Program.cs                         # Host builder, WindowsService configuration
│   │   ├── Endpoints/                         # Minimal API route definitions
│   │   │   ├── DiscoveryEndpoints.cs
│   │   │   ├── PairingEndpoints.cs
│   │   │   ├── PrinterEndpoints.cs
│   │   │   └── FileShareEndpoints.cs
│   │   └── Middlewares/                       # Token authentication & rate limiting
│   ├── UniversalPrint.Agent.Spooler/           # WinSpool P/Invoke & Spooler Monitoring
│   │   ├── NativeSpooler.cs
│   │   ├── SpoolerEventWatcher.cs
│   │   └── Rendering/                         # PDF to GDI/XPS rasterization
│   │       ├── WinRtPdfRenderer.cs
│   │       └── PdfiumRenderer.cs
│   ├── UniversalPrint.Agent.Storage/           # NetShare & File Access
│   │   ├── NetShareProvider.cs                # NetShareEnum interop
│   │   ├── NtfsFileService.cs
│   │   └── WindowsImpersonator.cs
│   ├── UniversalPrint.Agent.Security/          # DPAPI, TLS, RateLimiting
│   │   ├── DpapiVault.cs
│   │   └── CertificateAuthority.cs
│   └── UniversalPrint.Agent.Discovery/         # UDP Beacon Broadcaster
│       └── UdpBeaconService.cs                # BackgroundService on port 9124
└── installer/
    └── UniversalPrintAgent.wxs                 # WiX Toolset / MSI setup script
```

---

## 8. Deployment & Migration Roadmap

1. **Phase 1 (Complete):** Document existing contract, fix mobile client fabricated responses, and specify .NET 10 Agent architecture.
2. **Phase 2:** Build and test the `UniversalPrint.Agent` C# .NET 10 solution locally, achieving parity on `/discover`, `/pair`, `/health`, `/printers`, and `/print`.
3. **Phase 3:** Integrate native `winspool.drv` rendering and deterministic Job ID event tracking.
4. **Phase 4:** Enable `/shares` and `/files/*` endpoints for agent-mediated SMB file management.
5. **Phase 5:** Package into a self-installing Windows Service MSI / setup executable with automatic firewall provisioning.

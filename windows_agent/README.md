# Universal Print Windows Agent (.NET 10 LTS)

Production-oriented Windows Service and local HTTPS API for Universal Print mobile and desktop applications.

---

## 1. Architecture & Capabilities

- **Runtime Target:** C# / .NET 10 LTS (`net10.0-windows`).
- **Web Framework:** ASP.NET Core with Kestrel minimal APIs.
- **Service Hosting:** `Microsoft.Extensions.Hosting.WindowsServices` (`UniversalPrintAgent`).
- **Spooler Integration:** Win32 `winspool.drv` P/Invoke (`EnumPrinters`, `EnumJobs`, `GetDefaultPrinter`) + SumatraPDF driver-mediated rendering.
- **Security:** 
  - Local HTTPS with self-signed X.509 certificate and pinned SHA-256 fingerprint matching the UDP beacon.
  - Windows DPAPI (`DataProtectionScope.LocalMachine`) for token vault encryption at rest.
  - Rate limiting on device pairing attempts (max 5 failed attempts per 5 minutes per IP).
  - Explicit NTFS ACL protection for sensitive certificate and vault files.
- **Discovery:** Background UDP broadcaster transmitting beacon packets to port `9124` every 3 seconds.

---

## 2. API Contract Compliance

The .NET 10 Agent provides 100% drop-in API compatibility with the Universal Windows Print Connector v2.0:
- `GET /discover`: Public service discovery, TLS certificate SHA-256 fingerprint, and host details.
- `POST /pair`: Secure pairing via one-time 8-digit numeric pairing code. Issues `UPD-...` bearer token.
- `GET /health`: Spooler service status, active job counts, and token authentication validation.
- `GET /printers`: Enumeration of installed and network Windows printer queues (including HP LaserJet Pro M12a).
- `GET /status?printer={name}`: Live queue status, online state, and active spooler jobs.
- `POST /print?printer={name}&jobName={name}`: Validates `%PDF-` document payload and spools via Windows printer driver.

---

## 3. Directory Layout

```text
windows_agent/
├── UniversalPrint.Agent.slnx         # Solution file
├── bin/
│   └── SumatraPDF.exe                # Bundled driver-rendering executable
├── src/
│   └── UniversalPrint.Agent/
│       ├── Configuration/            # AgentOptions & path resolvers
│       ├── Models/                   # Request & response DTOs
│       ├── Security/                 # DPAPI vault, rate limiting, TLS cert generator
│       ├── Discovery/                # UDP 9124 broadcaster background service
│       ├── Spooler/                  # WinSpool interop & SumatraPDF execution
│       ├── Native/                   # winspool.drv P/Invoke definitions
│       └── Program.cs                # Kestrel builder & minimal API routes
├── tests/
│   └── UniversalPrint.Agent.Tests/   # xUnit unit tests (DPAPI, certs, spooler validation)
└── scripts/
    ├── start_agent.bat / .ps1        # Interactive console launcher
    ├── install_service.bat / .ps1    # Automated Windows Service installer
    ├── uninstall_service.bat / .ps1  # Windows Service removal tool
    └── test_agent_live.ps1           # End-to-end integration test runner
```

---

## 4. Running the Agent

### Interactive Console Mode (Development & Testing)
```powershell
.\windows_agent\scripts\start_agent.ps1 -Port 9123
```
- Displays an interactive banner with the active 8-digit pairing code and certificate fingerprint.
- Logs requests in real time.

### Windows Service Mode (Production Background Operation)
Right-click `windows_agent\scripts\install_service.bat` and select **Run as administrator**, or run:
```powershell
powershell -ExecutionPolicy Bypass -File .\windows_agent\scripts\install_service.ps1
```
- Publishes the binary to `%ProgramFiles%\UniversalPrintAgent\`.
- Registers the service `UniversalPrintAgent` with automatic startup and recovery restarts.
- Configures Windows Defender Firewall rules for port 9123 (TCP) and 9124 (UDP) restricted to `LocalSubnet`.

To remove the service:
```powershell
powershell -ExecutionPolicy Bypass -File .\windows_agent\scripts\uninstall_service.ps1
```

---

## 5. Automated Testing

### Unit Tests (xUnit)
```powershell
.\scripts\run_dotnet.ps1 test windows_agent\UniversalPrint.Agent.slnx
```

### Live HTTP Integration Tests
```powershell
powershell -ExecutionPolicy Bypass -File .\windows_agent\scripts\test_agent_live.ps1
```
Tests all 8 endpoints against a live HTTPS Kestrel instance on an isolated port without interfering with port 9123.

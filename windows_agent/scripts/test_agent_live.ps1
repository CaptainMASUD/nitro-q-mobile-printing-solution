param(
    [int]$TestPort = 9126,
    [int]$TestDiscoveryPort = 9127
)

$ErrorActionPreference = "Stop"

# Configure TLS 1.2 and bypass certificate validation for self-signed agent cert
if (-not ([System.Management.Automation.PSTypeName]'TrustAllCertsPolicy').Type) {
    Add-Type @"
    using System.Net;
    using System.Net.Security;
    using System.Security.Cryptography.X509Certificates;
    public class TrustAllCertsPolicy {
        public static void Enable() {
            ServicePointManager.ServerCertificateValidationCallback = delegate { return true; };
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        }
    }
"@
}
[TrustAllCertsPolicy]::Enable()

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentDir = Split-Path -Parent $scriptDir
$dllPath = Join-Path $agentDir "src\UniversalPrint.Agent\bin\Debug\net10.0-windows\UniversalPrintAgent.dll"
$dotnet = "C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "dotnet" }

Write-Host "Building agent project first..." -ForegroundColor Yellow
$proj = Join-Path $agentDir "src\UniversalPrint.Agent\UniversalPrint.Agent.csproj"
& $dotnet build "$proj" -c Debug | Out-Null

$testDataDir = Join-Path $env:TEMP "UPAgent_LiveTest_$([Guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $testDataDir -Force | Out-Null

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " RUNNING .NET 10 WINDOWS AGENT LIVE INTEGRATION TESTS" -ForegroundColor Cyan
Write-Host " Test Port: $TestPort (HTTPS), Test Discovery: $TestDiscoveryPort" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

$process = $null

try {
    # 1. Start Agent Process
    Write-Host "[1/8] Starting Agent process on port $TestPort..." -ForegroundColor Yellow
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $dotnet
    $psi.Arguments = "`"$dllPath`" --port $TestPort --discovery-port $TestDiscoveryPort --data-dir `"$testDataDir`""
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $process = [System.Diagnostics.Process]::Start($psi)

    # Poll /discover until ready
    $baseUrl = "https://127.0.0.1:$TestPort"
    $ready = $false
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 400
        if ($process.HasExited) {
            $err = $process.StandardError.ReadToEnd()
            $out = $process.StandardOutput.ReadToEnd()
            throw "Agent process exited prematurely with code $($process.ExitCode). Stderr: $err. Stdout: $out"
        }
        
        try {
            $resp = Invoke-WebRequest -Uri "$baseUrl/discover" -Method Get -TimeoutSec 1 -UseBasicParsing -ErrorAction Stop
            if ($resp.StatusCode -eq 200) {
                $ready = $true
                break
            }
        } catch {}
    }

    if (-not $ready) {
        $err = $process.StandardError.ReadToEnd()
        $out = $process.StandardOutput.ReadToEnd()
        throw "Agent failed to start within 16 seconds. Stderr: $err. Stdout: $out"
    }
    Write-Host "  -> Agent is running and listening on $baseUrl." -ForegroundColor Green

    # Retrieve pairing code from pairing.code file
    $codeFile = Join-Path $testDataDir "pairing.code"
    if (-not (Test-Path $codeFile)) {
        throw "pairing.code file was not generated in $testDataDir"
    }
    $pairingCode = (Get-Content $codeFile).Trim()
    Write-Host "  -> Captured active pairing code: $pairingCode" -ForegroundColor Cyan

    # 2. Test GET /discover
    Write-Host "[2/8] Testing GET /discover..." -ForegroundColor Yellow
    $discoverResp = Invoke-RestMethod -Uri "$baseUrl/discover" -Method Get -UseBasicParsing
    if ($discoverResp.service -ne "Universal Print Connector") { throw "Invalid service name: $($discoverResp.service)" }
    if ($discoverResp.version -ne "2.0.0") { throw "Invalid version: $($discoverResp.version)" }
    if ($discoverResp.tls -ne $true) { throw "TLS flag must be true." }
    if (-not $discoverResp.certificateSha256 -or $discoverResp.certificateSha256.Length -ne 95) {
        throw "Invalid SHA-256 fingerprint: $($discoverResp.certificateSha256)"
    }
    Write-Host "  -> PASSED: Service is '$($discoverResp.service)' v$($discoverResp.version), Cert: $($discoverResp.certificateSha256.Substring(0, 20))..." -ForegroundColor Green

    # 3. Test POST /pair with invalid code (HTTP 401 verification)
    Write-Host "[3/8] Testing POST /pair with invalid code (rejection check)..." -ForegroundColor Yellow
    try {
        Invoke-RestMethod -Uri "$baseUrl/pair" -Method Post -Headers @{
            "X-Pairing-Code" = "00000000"; "X-Device-Id" = "test-client-01"; "X-Device-Name" = "Test Device"
        } -UseBasicParsing
        throw "Pairing should have failed with invalid code!"
    } catch {
        $ex = $_.Exception
        $statusCode = if ($ex.Response) { [int]$ex.Response.StatusCode } else { 0 }
        if ($statusCode -ne 401) {
            throw "Expected HTTP 401, got $statusCode ($ex)"
        }
    }
    Write-Host "  -> PASSED: Invalid pairing code rejected with HTTP 401." -ForegroundColor Green

    # 4. Test POST /pair with valid code
    Write-Host "[4/8] Testing POST /pair with valid code ($pairingCode)..." -ForegroundColor Yellow
    $pairResult = Invoke-RestMethod -Uri "$baseUrl/pair" -Method Post -Headers @{
        "X-Pairing-Code" = $pairingCode
        "X-Device-Id" = "live-test-device-01"
        "X-Device-Name" = "Integration Test Client"
    } -UseBasicParsing

    if ($pairResult.success -ne $true -or -not $pairResult.authToken -or -not $pairResult.authToken.StartsWith("UPD-")) {
        throw "Pairing failed: $($pairResult | ConvertTo-Json)"
    }
    $token = $pairResult.authToken
    Write-Host "  -> PASSED: Paired successfully! Auth Token: $($token.Substring(0, 15))..." -ForegroundColor Green

    # 5. Test GET /health (Unauthenticated & Authenticated)
    Write-Host "[5/8] Testing GET /health..." -ForegroundColor Yellow
    try {
        Invoke-RestMethod -Uri "$baseUrl/health" -Method Get -UseBasicParsing
        throw "Unauthenticated health check should have failed with HTTP 401"
    } catch {
        $ex = $_.Exception
        $statusCode = if ($ex.Response) { [int]$ex.Response.StatusCode } else { 0 }
        if ($statusCode -ne 401) {
            throw "Expected HTTP 401 for unauthenticated request, got $statusCode"
        }
    }

    $health = Invoke-RestMethod -Uri "$baseUrl/health" -Method Get -Headers @{
        "Authorization" = "Bearer $token"
    } -UseBasicParsing

    if ($health.status -ne "healthy" -and $health.status -ne "degraded") {
        throw "Unexpected health status: $($health.status)"
    }
    if ($health.authenticated -ne $true) { throw "Authenticated flag must be true" }
    Write-Host "  -> PASSED: Health is '$($health.status)', Spooler: $($health.spoolerService), Printers: $($health.printerCount)" -ForegroundColor Green

    # 6. Test GET /printers
    Write-Host "[6/8] Testing GET /printers..." -ForegroundColor Yellow
    $printersResp = Invoke-RestMethod -Uri "$baseUrl/printers" -Method Get -Headers @{
        "Authorization" = "Bearer $token"
    } -UseBasicParsing

    if ($null -eq $printersResp.printers) {
        throw "Printers response missing 'printers' array."
    }
    Write-Host "  -> PASSED: Retrieved $($printersResp.printers.Count) Windows printer queue(s)." -ForegroundColor Green
    foreach ($p in $printersResp.printers) {
        Write-Host "     - $($p.name) (Driver: $($p.driverName), Port: $($p.portName), Default: $($p.isDefault))" -ForegroundColor Gray
    }

    # 7. Test GET /status
    Write-Host "[7/8] Testing GET /status..." -ForegroundColor Yellow
    if ($printersResp.printers.Count -gt 0) {
        $firstPrinter = $printersResp.printers[0].name
        $statusResp = Invoke-RestMethod -Uri "$baseUrl/status?printer=$([Uri]::EscapeDataString($firstPrinter))" -Method Get -Headers @{
            "Authorization" = "Bearer $token"
        } -UseBasicParsing

        if ($statusResp.printer -ne $firstPrinter) {
            throw "Printer name mismatch in status: $($statusResp.printer) vs $firstPrinter"
        }
        Write-Host "  -> PASSED: Status for '$firstPrinter': $($statusResp.printerStatus), Online: $($statusResp.isOnline)" -ForegroundColor Green
    } else {
        Write-Host "  -> SKIPPED (No local printers installed on this machine)" -ForegroundColor Yellow
    }

    # 8. Test POST /print with non-PDF bytes (validation check)
    Write-Host "[8/10] Testing POST /print (rejection of non-PDF bytes)..." -ForegroundColor Yellow
    $dummyTarget = if ($printersResp.printers.Count -gt 0) { $printersResp.printers[0].name } else { "TestPrinter" }
    $badBytes = [System.Text.Encoding]::UTF8.GetBytes("NOT_A_VALID_PDF_STREAM")

    try {
        $wr = [System.Net.HttpWebRequest]::Create("$baseUrl/print?printer=$([Uri]::EscapeDataString($dummyTarget))")
        $wr.Method = "POST"
        $wr.ContentType = "application/pdf"
        $wr.Headers.Add("Authorization", "Bearer $token")
        $wr.ContentLength = $badBytes.Length
        $stream = $wr.GetRequestStream()
        $stream.Write($badBytes, 0, $badBytes.Length)
        $stream.Close()
        $resp = $wr.GetResponse()
        throw "Print should have been rejected for non-PDF payload!"
    } catch [System.Net.WebException] {
        $statusCode = [int]$_.Exception.Response.StatusCode
        if ($statusCode -ne 400) {
            throw "Expected HTTP 400 Bad Request, got $statusCode"
        }
    }
    Write-Host "  -> PASSED: Non-PDF payload correctly rejected with HTTP 400 Bad Request." -ForegroundColor Green

    # 9. Test GET /admin/status and /admin/devices with X-Admin-Token
    Write-Host "[9/10] Testing GET /admin/status & /admin/devices with local Admin Secret Token..." -ForegroundColor Yellow
    $adminTokenFile = Join-Path $testDataDir "admin.token"
    if (-not (Test-Path $adminTokenFile)) {
        throw "admin.token was not written to data directory!"
    }
    $adminToken = (Get-Content $adminTokenFile -Raw).Trim()

    $adminStatus = Invoke-RestMethod -Uri "$baseUrl/admin/status" -Method Get -Headers @{
        "X-Admin-Token" = $adminToken
    } -UseBasicParsing

    if ($adminStatus.service -ne "Universal Print Windows Agent") {
        throw "Unexpected admin status service name: $($adminStatus.service)"
    }
    Write-Host "  -> PASSED: Admin authenticated. Service: $($adminStatus.service), Pairing Code: $($adminStatus.pairingCode)" -ForegroundColor Green

    $adminDevices = Invoke-RestMethod -Uri "$baseUrl/admin/devices" -Method Get -Headers @{
        "X-Admin-Token" = $adminToken
    } -UseBasicParsing

    if ($null -eq $adminDevices -or $adminDevices.Count -lt 1) {
        throw "Expected at least 1 paired device in admin list, got $($adminDevices.Count)"
    }
    Write-Host "  -> PASSED: Admin devices endpoint returned $($adminDevices.Count) paired device(s)." -ForegroundColor Green

    # 10. Test /admin rejection without X-Admin-Token
    Write-Host "[10/11] Testing /admin rejection without admin token..." -ForegroundColor Yellow
    try {
        $unauthAdmin = Invoke-RestMethod -Uri "$baseUrl/admin/status" -Method Get -UseBasicParsing
        throw "Expected HTTP 401 Unauthorized for unauthenticated admin access!"
    } catch [System.Net.WebException] {
        $statusCode = [int]$_.Exception.Response.StatusCode
        if ($statusCode -ne 401) {
            throw "Expected HTTP 401 Unauthorized, got $statusCode"
        }
    }
    Write-Host "  -> PASSED: Unauthenticated admin request correctly rejected with HTTP 401 Unauthorized." -ForegroundColor Green

    # 11. Test Secure Windows Named Pipe IPC (UniversalPrint.Ipc)
    Write-Host "[11/11] Testing Local Windows Named Pipe IPC (\\.\pipe\UniversalPrint.Ipc)..." -ForegroundColor Yellow
    $pipe = New-Object System.IO.Pipes.NamedPipeClientStream(".", "UniversalPrint.Ipc", [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
    $pipe.Connect(5000)
    $writer = New-Object System.IO.StreamWriter($pipe, [System.Text.Encoding]::UTF8)
    $writer.AutoFlush = $true
    $reader = New-Object System.IO.StreamReader($pipe, [System.Text.Encoding]::UTF8)

    # Test IPC status query
    $ipcStatusReq = @{ id = "test-ipc-status"; action = "status" } | ConvertTo-Json -Compress
    $writer.WriteLine($ipcStatusReq)
    $ipcStatusRespRaw = $reader.ReadLine()
    $ipcStatusResp = $ipcStatusRespRaw | ConvertFrom-Json

    if (-not $ipcStatusResp.success) {
        throw "Named Pipe status query failed: $($ipcStatusResp.error) - $($ipcStatusResp.message)"
    }
    $statusData = $ipcStatusResp.dataJson | ConvertFrom-Json
    if ($statusData.service -ne "Universal Print Windows Agent") {
        throw "Unexpected Named Pipe service name: $($statusData.service)"
    }
    Write-Host "  -> PASSED: Named Pipe IPC status returned: $($statusData.service), pairing code: $($statusData.pairingCode)" -ForegroundColor Green

    # Test IPC rotate pairing code query (Role-based access check)
    $ipcRotateReq = @{ id = "test-ipc-rotate"; action = "rotate_pairing_code" } | ConvertTo-Json -Compress
    $writer.WriteLine($ipcRotateReq)
    $ipcRotateRespRaw = $reader.ReadLine()
    $ipcRotateResp = $ipcRotateRespRaw | ConvertFrom-Json

    $isCurrentAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isCurrentAdmin) {
        if (-not $ipcRotateResp.success) {
            throw "Named Pipe rotate PIN failed for administrator: $($ipcRotateResp.error)"
        }
        $rotateData = $ipcRotateResp.dataJson | ConvertFrom-Json
        Write-Host "  -> PASSED: Named Pipe IPC elevated action rotated code to: $($rotateData.newCode)" -ForegroundColor Green
    } else {
        if ($ipcRotateResp.error -ne "AccessDenied") {
            throw "Expected AccessDenied for non-elevated user, got: $($ipcRotateResp.error)"
        }
        Write-Host "  -> PASSED: Named Pipe IPC correctly enforced least-privilege: standard user blocked with AccessDenied." -ForegroundColor Green
    }

    $pipe.Dispose()

    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host " ALL LIVE INTEGRATION TESTS PASSED SUCCESSFULLY! (11/11)" -ForegroundColor Green
    Write-Host "==========================================================" -ForegroundColor Cyan
}
finally {
    if ($process -and -not $process.HasExited) {
        Write-Host "Stopping test agent process..." -ForegroundColor Gray
        $process.Kill()
        $process.WaitForExit(3000)
    }

    if (Test-Path $testDataDir) {
        Remove-Item -Path $testDataDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

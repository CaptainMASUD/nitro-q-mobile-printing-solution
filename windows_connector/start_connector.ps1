<#
.SYNOPSIS
    Universal Print v2.0 - Secure Windows Print Connector
.DESCRIPTION
    A multi-host, authenticated companion service for Windows that bridges
    the Universal Print Android app with Windows-connected USB & network printers
    (especially host-based/GDI printers like the HP LaserJet Pro M12a).
    Compatible with Windows PowerShell 5.1 and modern PowerShell 7+.
#>

param(
    [int]$Port = 0,
    [int]$DiscoveryPort = 0,
    [string]$ListenAddress = "",
    [string]$AuthToken = "",
    [string]$ConfigPath = "",
    [switch]$RegenerateToken,
    [switch]$RegeneratePairingCode,
    [string]$RevokeDeviceId = "",
    [switch]$RevokeAllDevices,
    [switch]$AllowInsecureHttp,
    [switch]$AllowPublicWan
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot "connector_security.ps1")

# --- PowerShell 5.1 Compatible JSON Parser ---
function Convert-JsonToHashtable {
    param([string]$JsonText)
    $hash = @{}
    if ([string]::IsNullOrWhiteSpace($JsonText)) { return $hash }
    try {
        $obj = $JsonText | ConvertFrom-Json
        if ($obj) {
            foreach ($prop in $obj.PSObject.Properties) {
                $hash[$prop.Name] = $prop.Value
            }
        }
    } catch {
        Write-Warning "Could not parse JSON: $_"
    }
    return $hash
}

# Determine configuration file path
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $PSScriptRoot "connector_config.json"
}

# Load existing configuration
$config = @{}
if (Test-Path $ConfigPath) {
    try {
        $raw = Get-Content $ConfigPath -Raw -Encoding UTF8
        $config = Convert-JsonToHashtable -JsonText $raw
    } catch {
        Write-Warning "Could not read $ConfigPath, using defaults."
    }
}

# Resolve Port (Default: 9123)
if ($Port -le 0) {
    if ($config.ContainsKey("port") -and $config["port"] -gt 0) {
        $Port = [int]$config["port"]
    } else {
        $Port = 9123
    }
}

if ($DiscoveryPort -le 0) {
    if ($config.ContainsKey("discoveryPort") -and $config["discoveryPort"] -gt 0) {
        $DiscoveryPort = [int]$config["discoveryPort"]
    } else {
        $DiscoveryPort = 9124
    }
}

# Resolve Listen Address
if ([string]::IsNullOrWhiteSpace($ListenAddress)) {
    if ($config.ContainsKey("listenAddress") -and -not [string]::IsNullOrWhiteSpace($config["listenAddress"])) {
        $ListenAddress = [string]$config["listenAddress"]
    } else {
        $ListenAddress = "+"
    }
}

# Load per-device credentials. A legacy host token is retained only so an
# administrator can migrate old installations; normal requests authenticate
# against the paired device list.
$devices = @()
if ($config.ContainsKey("devices") -and $null -ne $config["devices"]) {
    $devices = @($config["devices"])
}

if ($RevokeAllDevices) {
    foreach ($device in $devices) { $device.revoked = $true }
    Write-Host "[OK] All paired devices were revoked." -ForegroundColor Yellow
} elseif (-not [string]::IsNullOrWhiteSpace($RevokeDeviceId)) {
    foreach ($device in $devices) {
        if ($device.id -eq $RevokeDeviceId) { $device.revoked = $true }
    }
    Write-Host "[OK] Device '$RevokeDeviceId' was revoked if it existed." -ForegroundColor Yellow
}

$pairingCode = if ($config.ContainsKey("pairingCode")) { [string]$config["pairingCode"] } else { "" }
$pairingExpires = if ($config.ContainsKey("pairingExpires")) { [DateTime]::Parse([string]$config["pairingExpires"]).ToUniversalTime() } else { [DateTime]::MinValue }
if ($RegeneratePairingCode -or [string]::IsNullOrWhiteSpace($pairingCode) -or $pairingExpires -le [DateTime]::UtcNow) {
    $pairingCode = New-PairingCode
    $pairingExpires = [DateTime]::UtcNow.AddMinutes(10)
}

# Save updated configuration
$config["port"] = $Port
$config["discoveryPort"] = $DiscoveryPort
$config["listenAddress"] = $ListenAddress
$config.Remove("authToken")
$config["serverName"] = if ($config.ContainsKey("serverName")) { $config["serverName"] } else { $env:COMPUTERNAME }
$config["devices"] = $devices
$config["pairingCode"] = $pairingCode
$config["pairingExpires"] = $pairingExpires.ToString("o")
$config["useTls"] = -not $AllowInsecureHttp

# Auto-detect TLS certificate fingerprint if not already in config
if (-not $AllowInsecureHttp -and (-not $config.ContainsKey("certificateFingerprint") -or [string]::IsNullOrWhiteSpace($config["certificateFingerprint"]))) {
    $foundCert = Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -eq "Universal Print Connector TLS" -and $_.NotAfter -gt (Get-Date) } |
        Sort-Object NotAfter -Descending | Select-Object -First 1
    if ($foundCert) {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $config["certificateFingerprint"] = (($sha.ComputeHash($foundCert.RawData) | ForEach-Object { $_.ToString('X2') }) -join '')
            $config["certificateThumbprint"] = $foundCert.Thumbprint
        } finally {
            $sha.Dispose()
        }
    }
}

function Save-ConnectorConfig {
    try {
        $config["devices"] = $devices
        $config | ConvertTo-Json -Depth 6 | Set-Content $ConfigPath -Encoding UTF8
    
    # Secure connector_config.json ACL permissions (Owner + SYSTEM + Administrators only)
    try {
        $acl = New-Object System.Security.AccessControl.FileSecurity
        $acl.SetAccessRuleProtection($true, $false)
        $adminRule = New-Object System.Security.AccessControl.FileSystemAccessRule("BUILTIN\Administrators", "FullControl", "Allow")
        $systemRule = New-Object System.Security.AccessControl.FileSystemAccessRule("NT AUTHORITY\SYSTEM", "FullControl", "Allow")
        $userRule = New-Object System.Security.AccessControl.FileSystemAccessRule("$env:USERDOMAIN\$env:USERNAME", "FullControl", "Allow")
        $acl.AddAccessRule($userRule)
        $acl.AddAccessRule($adminRule)
        $acl.AddAccessRule($systemRule)
        Set-Acl -Path $ConfigPath -AclObject $acl -ErrorAction SilentlyContinue
    } catch {}
    } catch {
        Write-Warning "Could not persist configuration: $_"
    }
}

Save-ConnectorConfig

# Function to get all local IPv4 addresses (LAN, Wi-Fi, VPN adapters)
function Get-HostIPAddresses {
    Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } |
        Select-Object -Property IPAddress, InterfaceAlias
}

# Function to test if an IP address belongs to trusted / private networks
function Test-IsPrivateOrVpnIP {
    param([string]$IP)
    if ($IP -eq "127.0.0.1" -or $IP -eq "::1") { return $true }
    if ($IP -like "10.*") { return $true }
    if ($IP -like "192.168.*") { return $true }
    if ($IP -like "172.1[6-9].*" -or $IP -like "172.2[0-9].*" -or $IP -like "172.3[0-1].*") { return $true }
    if ($IP -like "100.[6-9][0-9].*" -or $IP -like "100.[1-9][0-9][0-9].*") { return $true } # CGNAT / Tailscale / VPN
    return $false
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   UNIVERSAL PRINT v2.0 - SECURE WINDOWS PRINT HOST" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Host Name:       $($config['serverName'])" -ForegroundColor White
Write-Host "Listening Port:  $Port" -ForegroundColor White
Write-Host "Discovery Port:  $DiscoveryPort/UDP" -ForegroundColor White
Write-Host "Config File:     $ConfigPath" -ForegroundColor DarkGray
Write-Host ""
Write-Host "----------------------------------------------------------" -ForegroundColor DarkCyan
Write-Host " ONE-TIME PAIRING CODE (expires $($pairingExpires.ToLocalTime())):" -ForegroundColor Yellow
Write-Host " $pairingCode" -ForegroundColor Green
if ($config.ContainsKey("certificateFingerprint")) {
    Write-Host " Certificate SHA-256: $($config['certificateFingerprint'])" -ForegroundColor Cyan
}
Write-Host "----------------------------------------------------------" -ForegroundColor DarkCyan
Write-Host ""

$scheme = if ($AllowInsecureHttp) { "http" } else { "https" }
$adapters = Get-HostIPAddresses
Write-Host "Reachable Network Addresses:" -ForegroundColor White
if ($adapters) {
    foreach ($adapter in $adapters) {
        Write-Host "  -> ${scheme}://$($adapter.IPAddress):$Port  ($($adapter.InterfaceAlias))" -ForegroundColor Cyan
    }
} else {
    Write-Host "  -> ${scheme}://localhost:$Port" -ForegroundColor Cyan
}
Write-Host ""

# Create HTTP listener
$listener = New-Object System.Net.HttpListener
$prefix = "${scheme}://$ListenAddress`:$Port/"

$started = $false
try {
    $listener.Prefixes.Add($prefix)
    $listener.Start()
    $started = $true
} catch {
    Write-Host "[!] Note: Standard URL prefix '$prefix' requires one-time URL reservation." -ForegroundColor Yellow

    # Attempt automatic elevation for setup_permissions if needed
    $setupScript = Join-Path $PSScriptRoot "setup_permissions.ps1"
    if (Test-Path $setupScript) {
        Write-Host "    Attempting to configure URL permissions via Administrator prompt..." -ForegroundColor Cyan
        try {
            Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$setupScript`" -Port $Port -User `"$env:USERDOMAIN\$env:USERNAME`""
            $listener.Prefixes.Clear()
            $listener.Prefixes.Add($prefix)
            $listener.Start()
            $started = $true
            Write-Host "[OK] URL reservation configured successfully!" -ForegroundColor Green
        } catch {
            Write-Host "    Elevation prompt declined or skipped." -ForegroundColor DarkGray
        }
    }

    if (-not $started) {
        try {
            $listener.Prefixes.Clear()
            $listener.Prefixes.Add("${scheme}://localhost:$Port/")
            $listener.Start()
            $started = $true
            Write-Host "`n[!] Running on localhost only. For network access from your phone:" -ForegroundColor Red
            Write-Host "    Right-click 'setup_permissions.bat' and select 'Run as Administrator' once!" -ForegroundColor Yellow
        } catch {
            Write-Host "[ERROR] Could not start HTTP listener: $_" -ForegroundColor Red
            Write-Host "Run setup_permissions.bat once as Administrator to grant listening rights." -ForegroundColor Yellow
            exit 1
        }
    }
}

Write-Host "Connector active and waiting for print jobs..." -ForegroundColor Green
Write-Host "Press Ctrl+C to terminate.`n" -ForegroundColor DarkGray

# A background process answers a single well-known multicast query with only
# non-sensitive connector metadata. It never enumerates or probes LAN hosts.
$discoveryPayload = @{
    service = "UniversalPrintConnector"
    version = "2.1.0"
    hostname = $env:COMPUTERNAME
    port = $Port
    secure = -not $AllowInsecureHttp
    certificateSha256 = if ($config.ContainsKey("certificateFingerprint")) { $config["certificateFingerprint"] } else { "" }
} | ConvertTo-Json -Compress
$discoveryJob = Start-Job -ArgumentList $DiscoveryPort, $discoveryPayload -ScriptBlock {
    param($ListenPort, $Payload)
    $group = [System.Net.IPAddress]::Parse("239.255.91.23")
    $udp = New-Object System.Net.Sockets.UdpClient($ListenPort)
    try {
        $udp.JoinMulticastGroup($group)
        while ($true) {
            $remote = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
            $request = $udp.Receive([ref]$remote)
            if ([System.Text.Encoding]::UTF8.GetString($request) -eq "UP_DISCOVER_V1") {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($Payload)
                $udp.Send($bytes, $bytes.Length, $remote) | Out-Null
            }
        }
    } finally {
        $udp.Close()
    }
}

function Send-JsonResponse {
    param(
        $Response,
        [int]$StatusCode = 200,
        $Data
    )
    $json = $Data | ConvertTo-Json -Depth 5 -Compress
    $buffer = [System.Text.Encoding]::UTF8.GetBytes($json)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = "application/json; charset=utf-8"
    $Response.ContentLength64 = $buffer.Length
    $Response.Headers.Add("Access-Control-Allow-Origin", "*")
    $Response.Headers.Add("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
    $Response.Headers.Add("Access-Control-Allow-Headers", "Content-Type, Accept, X-Print-Auth-Token, Authorization")
    $Response.OutputStream.Write($buffer, 0, $buffer.Length)
    $Response.OutputStream.Close()
}

# Strictly enforce authentication in HTTP headers ONLY (Never URL query parameters)
function Test-RequestAuthentication {
    param($Request)

    $tokenFromHeader = $Request.Headers["X-Print-Auth-Token"]
    $authHeader = $Request.Headers["Authorization"]
    $candidate = if (-not [string]::IsNullOrWhiteSpace($tokenFromHeader)) { $tokenFromHeader.Trim() } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($authHeader) -and $authHeader.StartsWith("Bearer ", [System.StringComparison]::OrdinalIgnoreCase)) {
        $candidate = $authHeader.Substring(7).Trim()
    }
    return $null -ne (Get-AuthorizedDevice -Devices $devices -Token $candidate)
}

# Function to render and print PDF file, returning verification details
function Invoke-PdfPrintToPrinter {
    param(
        [string]$FilePath,
        [string]$PrinterName
    )

    $result = @{
        Success = $false
        ErrorMessage = ""
        Method = ""
    }

    # Keep the complete renderer fallback chain below the mobile app's
    # response timeout. A stalled desktop application must never block the
    # connector's single HTTP request loop indefinitely.
    $renderDeadline = [DateTime]::UtcNow.AddSeconds(50)

    function Get-StageTimeout {
        param([int]$PreferredMilliseconds)
        $remaining = [int][Math]::Floor(($renderDeadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ($remaining -le 0) { return 0 }
        return [Math]::Min($PreferredMilliseconds, $remaining)
    }

    function Stop-StalledProcess {
        param($Process)
        if ($Process -and -not $Process.HasExited) {
            try { $Process.Kill() } catch {}
            try { $Process.WaitForExit(2000) | Out-Null } catch {}
        }
    }

    # 1. SumatraPDF if present in bin/ (Fast, vector-accurate, headless)
    $sumatraPath = Join-Path $PSScriptRoot "bin\SumatraPDF.exe"
    if (Test-Path $sumatraPath) {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $sumatraPath
            $psi.Arguments = "-print-to `"$PrinterName`" -silent `"$FilePath`""
            $psi.CreateNoWindow = $true
            $psi.UseShellExecute = $false
            $proc = [System.Diagnostics.Process]::Start($psi)
            $stageTimeout = Get-StageTimeout -PreferredMilliseconds 20000
            $completed = $stageTimeout -gt 0 -and $proc.WaitForExit($stageTimeout)
            if ($completed -and $proc.ExitCode -eq 0) {
                $result.Success = $true
                $result.Method = "SumatraPDF"
                return $result
            } elseif (-not $completed) {
                Stop-StalledProcess -Process $proc
                $result.ErrorMessage = "SumatraPDF printing timed out."
            } else {
                $result.ErrorMessage = "SumatraPDF exited with code $($proc.ExitCode)."
            }
        } catch {
            $result.ErrorMessage = "SumatraPDF execution error: $_"
        }
    }

    # 2. PDFtoPrinter utility if present in bin/
    $pdfToPrinterPath = Join-Path $PSScriptRoot "bin\PDFtoPrinter.exe"
    if (Test-Path $pdfToPrinterPath) {
        try {
            $proc = Start-Process -FilePath $pdfToPrinterPath -ArgumentList "`"$FilePath`"", "`"$PrinterName`"" -NoNewWindow -PassThru
            $stageTimeout = Get-StageTimeout -PreferredMilliseconds 15000
            $completed = $stageTimeout -gt 0 -and $proc.WaitForExit($stageTimeout)
            if ($completed -and $proc.ExitCode -eq 0) {
                $result.Success = $true
                $result.Method = "PDFtoPrinter"
                return $result
            } elseif (-not $completed) {
                Stop-StalledProcess -Process $proc
                $result.ErrorMessage = "PDFtoPrinter printing timed out."
            } else {
                $result.ErrorMessage = "PDFtoPrinter exited with code $($proc.ExitCode)."
            }
        } catch {
            $result.ErrorMessage = "PDFtoPrinter execution error: $_"
        }
    }

    # 3. Microsoft Edge Headless (Built into Windows 10 & 11)
    $edgeCandidates = @(
        "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
    )
    $tempProfile = Join-Path ([System.IO.Path]::GetTempPath()) "EdgePrintProfile_$([Guid]::NewGuid().ToString('N'))"
    foreach ($edgePath in $edgeCandidates) {
        if (Test-Path $edgePath) {
            try {
                $args = "--headless=new --user-data-dir=`"$tempProfile`" --disable-gpu --no-pdf-header-footer --print-to-printer=`"$PrinterName`" `"$FilePath`""
                $p = Start-Process -FilePath $edgePath -ArgumentList $args -NoNewWindow -PassThru
                $stageTimeout = Get-StageTimeout -PreferredMilliseconds 10000
                $completed = $stageTimeout -gt 0 -and $p.WaitForExit($stageTimeout)
                if ($completed) {
                    if ($p.ExitCode -eq 0) {
                        $result.Success = $true
                        $result.Method = "EdgeHeadless"
                        return $result
                    } else {
                        $result.ErrorMessage = "Microsoft Edge headless exited with code $($p.ExitCode)."
                    }
                } else {
                    Stop-StalledProcess -Process $p
                    $result.ErrorMessage = "Microsoft Edge headless timed out."
                }
            } catch {
                $result.ErrorMessage = "Microsoft Edge headless exception: $_"
            } finally {
                if (Test-Path $tempProfile) {
                    Remove-Item $tempProfile -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    # 4. Standard Windows Shell PrintTo verb
    try {
        $p = Start-Process -FilePath $FilePath -Verb PrintTo -ArgumentList "`"$PrinterName`"" -PassThru -WindowStyle Hidden
        $stageTimeout = Get-StageTimeout -PreferredMilliseconds 5000
        $completed = $stageTimeout -gt 0 -and $p.WaitForExit($stageTimeout)
        if ($completed) {
            if ($p.ExitCode -eq 0 -or $p.ExitCode -eq $null) {
                $result.Success = $true
                $result.Method = "WindowsShellPrintTo"
                return $result
            } else {
                $result.ErrorMessage = "Windows shell PrintTo exited with code $($p.ExitCode)."
            }
        } else {
            Stop-StalledProcess -Process $p
            $result.ErrorMessage = "Windows shell PrintTo timed out."
        }
    } catch {
        $result.ErrorMessage = "Windows shell PrintTo verb failed: $_"
    }

    return $result
}

# Main request processing loop
try {
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        $request = $context.Request
        $response = $context.Response
        $url = $request.Url.LocalPath
        $method = $request.HttpMethod
        $remoteIp = $request.RemoteEndPoint.Address.ToString()

        if ($method -eq "OPTIONS") {
            $response.StatusCode = 200
            $response.Headers.Add("Access-Control-Allow-Origin", "*")
            $response.Headers.Add("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            $response.Headers.Add("Access-Control-Allow-Headers", "Content-Type, Accept, X-Print-Auth-Token, Authorization")
            $response.OutputStream.Close()
            continue
        }

        # Network Exposure Restriction: reject public WAN traffic unless explicitly allowed
        if (-not $AllowPublicWan -and -not (Test-IsPrivateOrVpnIP -IP $remoteIp)) {
            Write-Host "[$([DateTime]::Now.ToString('HH:mm:ss'))] BLOCKED unauthorized WAN request from $remoteIp" -ForegroundColor Red
            Send-JsonResponse -Response $response -StatusCode 403 -Data @{
                error = "Access denied: Public WAN access is restricted for security."
            }
            continue
        }

        Write-Host "[$([DateTime]::Now.ToString('HH:mm:ss'))] $method $url from $remoteIp" -ForegroundColor DarkGray

        # Public discovery metadata contains no printer or credential details.
        if ($method -eq "GET" -and $url -eq "/discover") {
            Send-JsonResponse -Response $response -Data @{
                service = "UniversalPrintConnector"
                version = "2.1.0"
                hostname = $env:COMPUTERNAME
                serverName = $config["serverName"]
                port = $Port
                secure = -not $AllowInsecureHttp
                certificateSha256 = if ($config.ContainsKey("certificateFingerprint")) { $config["certificateFingerprint"] } else { "" }
                pairingRequired = $true
            }
        }
        # One-time pairing is accepted only through a TLS-protected request.
        elseif ($method -eq "POST" -and $url -eq "/pair") {
            if ($AllowInsecureHttp) {
                Send-JsonResponse -Response $response -StatusCode 426 -Data @{ error = "Pairing requires HTTPS." }
                continue
            }
            $submittedCode = $request.Headers["X-Pairing-Code"]
            $deviceId = $request.Headers["X-Device-Id"]
            $deviceName = $request.Headers["X-Device-Name"]
            if (-not (Test-ValidDeviceId -DeviceId $deviceId)) {
                Send-JsonResponse -Response $response -StatusCode 400 -Data @{ error = "Invalid device identifier." }
                continue
            }
            if ([DateTime]::UtcNow -gt $pairingExpires -or $submittedCode -ne $pairingCode) {
                Send-JsonResponse -Response $response -StatusCode 401 -Data @{ error = "Pairing code is invalid or expired." }
                continue
            }
            if ([string]::IsNullOrWhiteSpace($deviceName)) { $deviceName = $deviceId }
            if ($deviceName.Length -gt 80) { $deviceName = $deviceName.Substring(0, 80) }
            $deviceToken = New-DeviceToken
            $devices = @($devices | Where-Object { $_.id -ne $deviceId })
            $devices += [pscustomobject]@{
                id = $deviceId
                name = $deviceName
                token = $deviceToken
                created = [DateTime]::UtcNow.ToString("o")
                lastSeen = [DateTime]::UtcNow.ToString("o")
                revoked = $false
            }
            $pairingCode = ""
            $pairingExpires = [DateTime]::MinValue
            $config["pairingCode"] = ""
            $config["pairingExpires"] = $pairingExpires.ToString("o")
            Save-ConnectorConfig
            Write-Host "  -> [PAIRED] Device '$deviceId' from $remoteIp" -ForegroundColor Green
            Send-JsonResponse -Response $response -Data @{
                success = $true
                deviceId = $deviceId
                token = $deviceToken
                tokenType = "Bearer"
            }
        }
        # Endpoint 1: GET /health (authenticated connector status)
        elseif ($method -eq "GET" -and $url -eq "/health") {
            if (-not (Test-RequestAuthentication -Request $request)) {
                Send-JsonResponse -Response $response -StatusCode 401 -Data @{ error = "Authentication required." }
                continue
            }
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            Send-JsonResponse -Response $response -Data @{
                status = "ok"
                service = "UniversalPrintConnector"
                version = "2.1.0"
                hostname = $env:COMPUTERNAME
                serverName = $config["serverName"]
                port = $Port
                os = if ($os) { $os.Caption } else { "Microsoft Windows" }
                authRequired = $true
                authenticated = $true
                rendererAvailable = (Test-Path (Join-Path $PSScriptRoot "bin\SumatraPDF.exe")) -or
                    (Test-Path (Join-Path $PSScriptRoot "bin\PDFtoPrinter.exe")) -or
                    (Test-Path "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe") -or
                    (Test-Path "C:\Program Files\Microsoft\Edge\Application\msedge.exe")
            }
        }
        # Endpoint 2: GET /printers (Authenticated printer discovery)
        elseif ($method -eq "GET" -and $url -eq "/printers") {
            if (-not (Test-RequestAuthentication -Request $request)) {
                Write-Host "  -> 401 Unauthorized for /printers" -ForegroundColor Yellow
                Send-JsonResponse -Response $response -StatusCode 401 -Data @{
                    error = "Authentication required. Provide valid X-Print-Auth-Token or Authorization Bearer header."
                }
                continue
            }

            $printers = Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue | ForEach-Object {
                $statusStr = "Ready"
                if ($_.WorkOffline) { $statusStr = "Offline" }
                elseif ($_.PrinterStatus -eq 1) { $statusStr = "Paused" }
                elseif ($_.PrinterStatus -eq 2) { $statusStr = "Error" }
                elseif ($_.PrinterStatus -eq 4) { $statusStr = "Printing" }
                elseif ($_.PrinterStatus -eq 5) { $statusStr = "Warmup" }

                @{
                    name = $_.Name
                    shareName = if ($_.ShareName) { $_.ShareName } else { $_.Name }
                    isDefault = [bool]$_.Default
                    status = $statusStr
                    driverName = $_.DriverName
                    portName = $_.PortName
                    isShared = [bool]$_.Shared
                }
            }
            Send-JsonResponse -Response $response -Data $printers
        }
        # Endpoint 3: GET /status (Authenticated single printer queue status)
        elseif ($method -eq "GET" -and $url -eq "/status") {
            if (-not (Test-RequestAuthentication -Request $request)) {
                Send-JsonResponse -Response $response -StatusCode 401 -Data @{
                    error = "Authentication required. Provide valid X-Print-Auth-Token header."
                }
                continue
            }

            $target = $request.QueryString["printer"]
            $p = Find-ExactPrinter -Printers @(Get-CimInstance Win32_Printer) -Target $target

            if ($p) {
                $statusText = if ($p.WorkOffline) { "Offline" } elseif ($p.PrinterState -eq 128) { "Printing" } else { "Ready" }
                Send-JsonResponse -Response $response -Data @{
                    name = $p.Name
                    shareName = $p.ShareName
                    status = $statusText
                    workOffline = [bool]$p.WorkOffline
                    queuedJobs = $p.JobCountSinceLastReset
                    driverName = $p.DriverName
                }
            } else {
                Send-JsonResponse -Response $response -StatusCode 404 -Data @{
                    error = "Printer '$target' not found in Windows spooler."
                }
            }
        }
        # Endpoint 4: POST /print (Authenticated PDF submission with real spooler verification)
        elseif ($method -eq "POST" -and $url -eq "/print") {
            if (-not (Test-RequestAuthentication -Request $request)) {
                Write-Host "  -> 401 Unauthorized for /print" -ForegroundColor Red
                Send-JsonResponse -Response $response -StatusCode 401 -Data @{
                    error = "Unauthorized: Valid X-Print-Auth-Token header required."
                }
                continue
            }

            # Enforce max upload size limit: 50MB (52,428,800 bytes)
            $maxBytes = 52428800
            if ($request.ContentLength64 -le 0 -or $request.ContentLength64 -gt $maxBytes) {
                Write-Host "  -> 413 Payload Too Large ($($request.ContentLength64) bytes)" -ForegroundColor Red
                Send-JsonResponse -Response $response -StatusCode 413 -Data @{
                    error = "Payload Too Large: Document exceeds maximum allowable size of 50 MB."
                }
                continue
            }

            $targetPrinter = $request.QueryString["printer"]
            $jobName = $request.QueryString["jobName"]
            if ([string]::IsNullOrWhiteSpace($jobName)) { $jobName = "UniversalPrint_Job" }
            $jobName = ($jobName -replace '[\x00-\x1F\x7F]', '').Trim()
            if ($jobName.Length -gt 128) { $jobName = $jobName.Substring(0, 128) }

            # Find target printer queue
            $printerObj = $null
            if (-not [string]::IsNullOrWhiteSpace($targetPrinter)) {
                $printerObj = Find-ExactPrinter -Printers @(Get-CimInstance Win32_Printer) -Target $targetPrinter
            } else {
                $printerObj = Get-CimInstance Win32_Printer | Where-Object { $_.Default -eq $true } | Select-Object -First 1
            }

            if (-not $printerObj) {
                Send-JsonResponse -Response $response -StatusCode 404 -Data @{
                    error = "Printer '$targetPrinter' was not found in the Windows print spooler."
                }
                continue
            }

            # Check if printer is offline
            if ($printerObj.WorkOffline) {
                Send-JsonResponse -Response $response -StatusCode 503 -Data @{
                    error = "Printer '$($printerObj.Name)' is currently marked as Offline in Windows."
                }
                continue
            }

            # Safe temporary file creation
            $tempPdf = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "UniversalPrint_$([Guid]::NewGuid().ToString('N')).pdf")
            $fileValid = $false

            try {
                # Stream uploaded bytes to file
                $fileStream = [System.IO.File]::Create($tempPdf)
                $request.InputStream.CopyTo($fileStream)
                $fileStream.Close()

                $fileInfo = Get-Item $tempPdf
                if ($fileInfo.Length -eq 0) {
                    Send-JsonResponse -Response $response -StatusCode 400 -Data @{
                        error = "Empty document payload received."
                    }
                    continue
                }

                # Validate PDF magic header: %PDF- (0x25, 0x50, 0x44, 0x46, 0x2D)
                $headerBytes = New-Object byte[] 5
                $readStream = [System.IO.File]::OpenRead($tempPdf)
                $readStream.Read($headerBytes, 0, 5) | Out-Null
                $readStream.Close()

                $magic = [System.Text.Encoding]::ASCII.GetString($headerBytes)
                if ($magic -ne "%PDF-") {
                    Write-Host "  -> 400 Invalid PDF magic: '$magic'" -ForegroundColor Red
                    Send-JsonResponse -Response $response -StatusCode 400 -Data @{
                        error = "Invalid file format: Payload is not a valid PDF document (missing %PDF- header)."
                    }
                    continue
                }

                $fileValid = $true
                $fileSizeKb = [math]::Round(($fileInfo.Length / 1KB), 1)
                Write-Host "  -> [PRINT] Verified PDF: '$jobName' ($fileSizeKb KB) for '$($printerObj.Name)'" -ForegroundColor Cyan

                # Capture spooler snapshot before rendering
                $beforeJobIds = @(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -like "*$($printerObj.Name)*" } |
                    ForEach-Object { [int]$_.JobId })

                # Execute rendering process
                $renderResult = Invoke-PdfPrintToPrinter -FilePath $tempPdf -PrinterName $printerObj.Name

                if (-not $renderResult.Success) {
                    Write-Host "  -> [FAILED] Rendering failed: $($renderResult.ErrorMessage)" -ForegroundColor Red
                    Send-JsonResponse -Response $response -StatusCode 500 -Data @{
                        success = $false
                        error = "Rendering failure: $($renderResult.ErrorMessage)"
                    }
                    continue
                }

                # Verify actual spooler acceptance by polling for newly queued print job
                $detectedJobId = $null
                for ($poll = 0; $poll -lt 15; $poll++) {
                    $activeJobs = @(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -like "*$($printerObj.Name)*" })
                    $newJob = $activeJobs | Where-Object { $beforeJobIds -notcontains [int]$_.JobId } | Select-Object -First 1
                    if ($newJob) {
                        $detectedJobId = [int]$newJob.JobId
                        break
                    }
                    Start-Sleep -Milliseconds 200
                }

                # Return honest status: confirmed spooler job ID if captured, or unverified submitted state
                if ($null -ne $detectedJobId) {
                    Write-Host "  -> [SUCCESS] Spooled to '$($printerObj.Name)' (Job #$detectedJobId via $($renderResult.Method))." -ForegroundColor Green
                    Send-JsonResponse -Response $response -Data @{
                        success = $true
                        verified = $true
                        status = "spooled"
                        jobId = $detectedJobId
                        printer = $printerObj.Name
                        method = $renderResult.Method
                        message = "Job #$detectedJobId accepted by Windows Print Spooler for $($printerObj.Name)."
                    }
                } else {
                    Write-Host "  -> [UNVERIFIED] Render process executed via $($renderResult.Method) for '$($printerObj.Name)', but no active spooler job ID was confirmed." -ForegroundColor Yellow
                    Send-JsonResponse -Response $response -Data @{
                        success = $true
                        verified = $false
                        status = "submitted_unverified"
                        jobId = $null
                        printer = $printerObj.Name
                        method = $renderResult.Method
                        message = "Print job submitted via $($renderResult.Method) for $($printerObj.Name), but Windows spooler confirmation was unverified."
                    }
                }
            }
            finally {
                # Safe temporary file cleanup
                if (Test-Path $tempPdf) {
                    [System.GC]::Collect()
                    [System.GC]::WaitForPendingFinalizers()
                    try {
                        Remove-Item $tempPdf -Force -ErrorAction SilentlyContinue
                    } catch {}
                }
            }
        }
        else {
            Send-JsonResponse -Response $response -StatusCode 404 -Data @{ error = "Not Found" }
        }
    }
} finally {
    if ($discoveryJob) {
        Stop-Job $discoveryJob -ErrorAction SilentlyContinue
        Remove-Job $discoveryJob -Force -ErrorAction SilentlyContinue
    }
    $listener.Stop()
    Write-Host "`nWindows Print Connector stopped." -ForegroundColor Yellow
}

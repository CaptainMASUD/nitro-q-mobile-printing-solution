<#
.SYNOPSIS
    Configures restricted HTTPS and discovery permissions for Universal Print.
.DESCRIPTION
    Requires one administrator approval. It never changes the Windows network
    category or disables Windows Defender Firewall. Public-profile access must
    be explicitly approved with -AllowPublicProfile and remains limited to the
    supplied trusted remote ranges.
#>

param(
    [int]$Port = 9123,
    [int]$DiscoveryPort = 9124,
    [string]$User = "$env:USERDOMAIN\$env:USERNAME",
    [string]$ListenAddress = "+",
    [string[]]$TrustedNetworks = @("LocalSubnet"),
    [switch]$AllowPublicProfile
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "permissions_helpers.ps1")

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "Administrator approval is required to bind HTTPS and create scoped firewall rules." -ForegroundColor Yellow
    $arguments = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"",
        "-Port", $Port, "-DiscoveryPort", $DiscoveryPort,
        "-User", "`"$User`"", "-ListenAddress", "`"$ListenAddress`""
    )
    if ($AllowPublicProfile) { $arguments += "-AllowPublicProfile" }
    Start-Process powershell -Verb RunAs -Wait -ArgumentList ($arguments -join ' ')
    exit $LASTEXITCODE
}

$activeProfiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue |
    Where-Object { $_.IPv4Connectivity -ne 'Disconnected' -or $_.IPv6Connectivity -ne 'Disconnected' } |
    ForEach-Object { [string]$_.NetworkCategory } |
    Select-Object -Unique)
$decision = Get-ConnectorFirewallDecision -ActiveProfiles $activeProfiles -AllowPublicProfile:$AllowPublicProfile

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " UNIVERSAL PRINT - RESTRICTED HTTPS SETUP" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "Designated account: $User"
Write-Host "Active profiles:    $($activeProfiles -join ', ')"
Write-Host "HTTPS port:         $Port"
Write-Host "Discovery UDP port: $DiscoveryPort"
Write-Host "Trusted clients:    $($TrustedNetworks -join ', ')"

if ($decision.RequiresPublicApproval) {
    Write-Host ""
    Write-Host "The active network is Public. No Public-profile firewall rule was created." -ForegroundColor Yellow
    Write-Host "If this is a trusted office Wi-Fi, rerun explicitly with -AllowPublicProfile." -ForegroundColor Yellow
    Write-Host "The script will not change the Windows network profile automatically." -ForegroundColor Yellow
    exit 3
}

$url = "https://$ListenAddress`:$Port/"
$appId = "{7E95E4EE-3C9C-4B8F-A429-88A445D3974A}"
$friendlyName = "Universal Print Connector TLS"

$certificate = Get-ChildItem Cert:\LocalMachine\My |
    Where-Object { $_.FriendlyName -eq $friendlyName -and $_.NotAfter -gt (Get-Date).AddDays(30) } |
    Sort-Object NotAfter -Descending |
    Select-Object -First 1
if (-not $certificate) {
    $certificate = New-SelfSignedCertificate `
        -Subject "CN=$env:COMPUTERNAME" `
        -DnsName @($env:COMPUTERNAME, "localhost") `
        -CertStoreLocation "Cert:\LocalMachine\My" `
        -FriendlyName $friendlyName `
        -HashAlgorithm SHA256 `
        -KeyAlgorithm RSA `
        -KeyLength 2048 `
        -KeyExportPolicy NonExportable `
        -NotAfter (Get-Date).AddYears(5)
}

$sha = [System.Security.Cryptography.SHA256]::Create()
try {
    $fingerprint = (($sha.ComputeHash($certificate.RawData) | ForEach-Object { $_.ToString('X2') }) -join '')
} finally {
    $sha.Dispose()
}

netsh http delete urlacl url="http://$ListenAddress`:$Port/" 2>&1 | Out-Null
netsh http delete urlacl url=$url 2>&1 | Out-Null
$urlResult = netsh http add urlacl url=$url user="$User" listen=yes 2>&1
if ($LASTEXITCODE -ne 0) { throw "Could not reserve $url for $User`: $urlResult" }

netsh http delete sslcert ipport="0.0.0.0:$Port" 2>&1 | Out-Null
$sslResult = netsh http add sslcert ipport="0.0.0.0:$Port" certhash=$($certificate.Thumbprint) appid=$appId certstorename=MY 2>&1
if ($LASTEXITCODE -ne 0) { throw "Could not bind TLS certificate: $sslResult" }

$names = Get-ConnectorRuleNames -Port $Port -DiscoveryPort $DiscoveryPort
@($names.Tcp, $names.Udp, "Universal Print Connector (Port $Port)") | ForEach-Object {
    Remove-NetFirewallRule -DisplayName $_ -ErrorAction SilentlyContinue
}

New-NetFirewallRule `
    -DisplayName $names.Tcp `
    -Description "Authenticated Universal Print HTTPS requests from approved LAN/VPN clients" `
    -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port `
    -Profile $decision.Profiles -RemoteAddress $TrustedNetworks `
    -EdgeTraversalPolicy Block | Out-Null

New-NetFirewallRule `
    -DisplayName $names.Udp `
    -Description "Universal Print multicast discovery metadata from approved LAN/VPN clients" `
    -Direction Inbound -Action Allow -Protocol UDP -LocalPort $DiscoveryPort `
    -Profile $decision.Profiles -RemoteAddress $TrustedNetworks `
    -EdgeTraversalPolicy Block | Out-Null

$configPath = Join-Path $PSScriptRoot "connector_config.json"
$config = @{}
if (Test-Path $configPath) {
    try {
        $existing = Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($property in $existing.PSObject.Properties) { $config[$property.Name] = $property.Value }
    } catch {}
}
$config["port"] = $Port
$config["discoveryPort"] = $DiscoveryPort
$config["listenAddress"] = $ListenAddress
$config["useTls"] = $true
$config["certificateThumbprint"] = $certificate.Thumbprint
$config["certificateFingerprint"] = $fingerprint
$config | ConvertTo-Json -Depth 6 | Set-Content $configPath -Encoding UTF8

Write-Host ""
Write-Host "HTTPS setup complete without changing the Windows network profile." -ForegroundColor Green
Write-Host "Certificate SHA-256 fingerprint:" -ForegroundColor Yellow
Write-Host $fingerprint -ForegroundColor Green
Write-Host "Firewall profiles: $($decision.Profiles -join ', ')" -ForegroundColor Green
Write-Host "Run start_connector.bat as the designated standard user." -ForegroundColor Cyan


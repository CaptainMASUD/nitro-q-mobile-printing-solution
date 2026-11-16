param(
    [int]$Port = 9123,
    [int]$DiscoveryPort = 9124,
    [string]$ListenAddress = "+",
    [switch]$RemoveCertificate
)

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $args = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Port $Port -DiscoveryPort $DiscoveryPort -ListenAddress `"$ListenAddress`""
    if ($RemoveCertificate) { $args += " -RemoveCertificate" }
    Start-Process powershell -Verb RunAs -Wait -ArgumentList $args
    exit $LASTEXITCODE
}

. (Join-Path $PSScriptRoot "permissions_helpers.ps1")
$names = Get-ConnectorRuleNames -Port $Port -DiscoveryPort $DiscoveryPort
@($names.Tcp, $names.Udp, "Universal Print Connector (Port $Port)") | ForEach-Object {
    Remove-NetFirewallRule -DisplayName $_ -ErrorAction SilentlyContinue
}
netsh http delete urlacl url="https://$ListenAddress`:$Port/" 2>&1 | Out-Null
netsh http delete urlacl url="http://$ListenAddress`:$Port/" 2>&1 | Out-Null
netsh http delete sslcert ipport="0.0.0.0:$Port" 2>&1 | Out-Null

if ($RemoveCertificate) {
    Get-ChildItem Cert:\LocalMachine\My |
        Where-Object { $_.FriendlyName -eq "Universal Print Connector TLS" } |
        Remove-Item -Force
}

Write-Host "Universal Print URL reservations, TLS binding, and firewall rules were removed." -ForegroundColor Green


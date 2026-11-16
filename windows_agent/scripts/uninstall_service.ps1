# Requires Administrator Privileges
$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "Elevating to Administrator to uninstall Windows Service..." -ForegroundColor Yellow
    Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit $LASTEXITCODE
}

Write-Host "Stopping UniversalPrintAgent service..." -ForegroundColor Yellow
Stop-Service -Name "UniversalPrintAgent" -Force -ErrorAction SilentlyContinue

Write-Host "Deleting Windows Service 'UniversalPrintAgent'..." -ForegroundColor Yellow
& sc.exe delete UniversalPrintAgent

Write-Host "Removing Firewall rules..." -ForegroundColor Yellow
netsh advfirewall firewall delete rule name="Universal Print Agent (HTTPS 9123)" | Out-Null
netsh advfirewall firewall delete rule name="Universal Print Agent (UDP Discovery 9124)" | Out-Null

Write-Host "UniversalPrintAgent service uninstalled successfully." -ForegroundColor Green

# Standalone Offline / Direct Installer for Universal Print
# Requires Administrator privileges

param(
    [string]$InstallPath = "$env:ProgramFiles\UniversalPrint"
)

$ErrorActionPreference = "Stop"

# Ensure elevation
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Warning "Administrator rights required. Relaunching with elevation..."
    Start-Process powershell.exe -ArgumentList ("-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -InstallPath `"$InstallPath`"") -Verb RunAs
    exit
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$stagingDir = Join-Path $scriptDir "staging"
$agentBin = Join-Path $scriptDir "..\bin\SumatraPDF.exe"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " UNIVERSAL PRINT - SYSTEM INSTALLER" -ForegroundColor Cyan
Write-Host " Destination: $InstallPath" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# Check if staging exists, otherwise build it
if (-not (Test-Path (Join-Path $stagingDir "agent\UniversalPrintAgent.dll"))) {
    Write-Host "Staging files not found. Building bundle first..." -ForegroundColor Yellow
    & "$scriptDir\build_bundle.ps1"
}

# 1. Stop existing service if running
Write-Host "`n[1/5] Checking existing service..." -ForegroundColor Yellow
$svc = Get-Service -Name "UniversalPrintAgent" -ErrorAction SilentlyContinue
if ($svc) {
    if ($svc.Status -eq 'Running') {
        Write-Host "Stopping UniversalPrintAgent service..."
        Stop-Service UniversalPrintAgent -Force
    }
    sc.exe delete UniversalPrintAgent | Out-Null
    Start-Sleep -Seconds 1
}

# 2. Copy binaries to Program Files
Write-Host "`n[2/5] Copying application files..." -ForegroundColor Yellow
New-Item -ItemType Directory -Path "$InstallPath\host" -Force | Out-Null
New-Item -ItemType Directory -Path "$InstallPath\agent" -Force | Out-Null
New-Item -ItemType Directory -Path "$InstallPath\bin" -Force | Out-Null

Copy-Item -Path "$stagingDir\host\*" -Destination "$InstallPath\host" -Recurse -Force
Copy-Item -Path "$stagingDir\agent\*" -Destination "$InstallPath\agent" -Recurse -Force
if (Test-Path $agentBin) {
    Copy-Item -Path $agentBin -Destination "$InstallPath\bin" -Force
}

# 3. Create Windows Service
Write-Host "`n[3/5] Registering Windows Service 'UniversalPrintAgent'..." -ForegroundColor Yellow
$serviceExe = "$InstallPath\agent\UniversalPrintAgent.exe"
if (-not (Test-Path $serviceExe)) {
    $serviceExe = "dotnet `"$InstallPath\agent\UniversalPrintAgent.dll`""
}

sc.exe create UniversalPrintAgent binPath= "`"$serviceExe`"" start= auto DisplayName= "Universal Print Windows Agent"
sc.exe description UniversalPrintAgent "Provides secure HTTPS local printing, discovery, and device pairing for Universal Print mobile clients."
sc.exe failure UniversalPrintAgent reset= 86400 actions= restart/5000/restart/10000/restart/30000

# 4. Configure Windows Firewall
Write-Host "`n[4/5] Configuring Windows Defender Firewall..." -ForegroundColor Yellow
netsh.exe advfirewall firewall delete rule name="Universal Print Agent HTTPS" | Out-Null
netsh.exe advfirewall firewall delete rule name="Universal Print Discovery UDP" | Out-Null

netsh.exe advfirewall firewall add rule name="Universal Print Agent HTTPS" dir=in action=allow protocol=TCP localport=9123 remoteip=localsubnet profile=any | Out-Null
netsh.exe advfirewall firewall add rule name="Universal Print Discovery UDP" dir=in action=allow protocol=UDP localport=9124 remoteip=localsubnet profile=any | Out-Null

# 5. Create Desktop Shortcut
Write-Host "`n[5/5] Creating Desktop & Start Menu Shortcuts..." -ForegroundColor Yellow
$wsh = New-Object -ComObject WScript.Shell
$desktop = [Environment]::GetFolderPath("CommonDesktopDirectory")
$startMenu = [Environment]::GetFolderPath("CommonPrograms")

$hostExe = "$InstallPath\host\UniversalPrintHost.exe"
if (Test-Path $hostExe) {
    $shortcut = $wsh.CreateShortcut("$desktop\Universal Print.lnk")
    $shortcut.TargetPath = $hostExe
    $shortcut.Description = "Universal Print Management Host"
    $shortcut.Save()

    $menuShortcut = $wsh.CreateShortcut("$startMenu\Universal Print.lnk")
    $menuShortcut.TargetPath = $hostExe
    $menuShortcut.Description = "Universal Print Management Host"
    $menuShortcut.Save()
}

# Start service
Write-Host "`nStarting UniversalPrintAgent service..." -ForegroundColor Green
Start-Service UniversalPrintAgent

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " INSTALLATION COMPLETED SUCCESSFULLY!" -ForegroundColor Cyan
Write-Host " Service: Running (Automatic)" -ForegroundColor Green
Write-Host " Desktop Host: $InstallPath\host\UniversalPrintHost.exe" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan

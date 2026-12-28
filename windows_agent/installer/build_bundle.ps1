param(
    [string]$Configuration = "Release",
    [switch]$SkipFlutterBuild,
    [string]$SignPfxPath = $env:NITROQ_SIGN_PFX_PATH,
    [string]$SignPfxPassword = $env:NITROQ_SIGN_PFX_PASSWORD,
    [string]$SignCertThumbprint = $env:NITROQ_SIGN_CERT_THUMBPRINT,
    [string]$TimestampUrl = $(if ($env:NITROQ_TIMESTAMP_URL) { $env:NITROQ_TIMESTAMP_URL } else { "http://timestamp.digicert.com" })
)

$ErrorActionPreference = "Stop"

function Find-SignTool {
    $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $kitsRoot = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
    if (Test-Path $kitsRoot) {
        $found = Get-ChildItem -Path $kitsRoot -Filter "signtool.exe" -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match "\\x64\\signtool\.exe$" } |
            Sort-Object FullName -Descending |
            Select-Object -First 1
        if ($found) { return $found.FullName }
    }
    return $null
}

function Invoke-CodeSignFile {
    param(
        [string]$SignToolPath,
        [string]$TargetPath
    )
    if (-not (Test-Path $TargetPath)) {
        throw "Cannot sign missing artifact: $TargetPath"
    }
    if (-not [string]::IsNullOrWhiteSpace($SignPfxPath)) {
        if (-not (Test-Path $SignPfxPath)) {
            throw "Signing PFX certificate not found: $SignPfxPath"
        }
        if ([string]::IsNullOrWhiteSpace($SignPfxPassword)) {
            & $SignToolPath sign /fd SHA256 /f $SignPfxPath /tr $TimestampUrl /td SHA256 $TargetPath
        } else {
            & $SignToolPath sign /fd SHA256 /f $SignPfxPath /p $SignPfxPassword /tr $TimestampUrl /td SHA256 $TargetPath
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($SignCertThumbprint)) {
        & $SignToolPath sign /fd SHA256 /sha1 $SignCertThumbprint /tr $TimestampUrl /td SHA256 $TargetPath
    }
    if ($LASTEXITCODE -ne 0) {
        throw "signtool.exe failed for $TargetPath (exit code $LASTEXITCODE)."
    }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentDir = Split-Path -Parent $scriptDir
$repoRoot = Split-Path -Parent $agentDir
$stagingDir = Join-Path $scriptDir "staging"
$outputDir = Join-Path $scriptDir "output"
$hostWebUiDir = Join-Path $agentDir "src\UniversalPrint.Host\webui"

$dotnet = "C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "dotnet" }

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " NITROQ - BUNDLE & INSTALLER BUILDER" -ForegroundColor Cyan
Write-Host " Configuration: $Configuration" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Build Offline Flutter Web UI for WebView2 Host
if (-not $SkipFlutterBuild) {
    Write-Host "`n[1/4] Building NitroQ Flutter Desktop UI (Offline Bundle)..." -ForegroundColor Yellow
    Push-Location $repoRoot
    try {
        & flutter build web -t lib\main_desktop.dart --release --no-web-resources-cdn
        if ($LASTEXITCODE -ne 0) { throw "Flutter web desktop UI build failed." }
    } finally {
        Pop-Location
    }
} else {
    Write-Host "`n[1/4] Reusing existing Flutter Desktop UI build in build\web..." -ForegroundColor Yellow
}

$flutterWebBuild = Join-Path $repoRoot "build\web"
if (-not (Test-Path (Join-Path $flutterWebBuild "index.html"))) {
    throw "Flutter build\web\index.html not found."
}

New-Item -ItemType Directory -Path $hostWebUiDir -Force | Out-Null
& robocopy $flutterWebBuild $hostWebUiDir /MIR /NFL /NDL /NJH /NJS /NC /NS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Robocopy failed syncing build\web -> $hostWebUiDir (exit code $LASTEXITCODE)." }
$global:LASTEXITCODE = 0

# 2. Clean Staging
if (Test-Path $stagingDir) {
    Remove-Item $stagingDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
}
New-Item -ItemType Directory -Path (Join-Path $stagingDir "host") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $stagingDir "agent") -Force | Out-Null
New-Item -ItemType Directory -Path $outputDir -Force | Out-Null

# 3. Publish Desktop Host (C# + WebView2 + Flutter UI - Self-Contained Win-x64)
Write-Host "`n[2/4] Publishing UniversalPrint.Host (C# + Flutter UI, self-contained win-x64)..." -ForegroundColor Yellow
$hostProj = Join-Path $agentDir "src\UniversalPrint.Host\UniversalPrint.Host.csproj"
& $dotnet publish $hostProj -c $Configuration -r win-x64 --self-contained true -o (Join-Path $stagingDir "host")
if ($LASTEXITCODE -ne 0) { throw "Host publish failed." }

# Ensure offline webui is staged cleanly alongside UniversalPrintHost.exe
$stagedWebUi = Join-Path $stagingDir "host\webui"
if (-not (Test-Path (Join-Path $stagedWebUi "index.html"))) {
    New-Item -ItemType Directory -Path $stagedWebUi -Force | Out-Null
    Copy-Item "$flutterWebBuild\*" $stagedWebUi -Recurse -Force
}

# 4. Publish Windows Agent (Service - Self-Contained Win-x64)
Write-Host "`n[3/4] Publishing UniversalPrint.Agent (Service, self-contained win-x64)..." -ForegroundColor Yellow
$agentProj = Join-Path $agentDir "src\UniversalPrint.Agent\UniversalPrint.Agent.csproj"
& $dotnet publish $agentProj -c $Configuration -r win-x64 --self-contained true -o (Join-Path $stagingDir "agent")
if ($LASTEXITCODE -ne 0) { throw "Agent publish failed." }

# 4b. Optional Authenticode code signing for staged executables
$hasSigningConfig = (-not [string]::IsNullOrWhiteSpace($SignPfxPath)) -or (-not [string]::IsNullOrWhiteSpace($SignCertThumbprint))
$signToolExe = $null
if ($hasSigningConfig) {
    $signToolExe = Find-SignTool
    if (-not $signToolExe) {
        throw "Code signing requested via PFX/Thumbprint, but signtool.exe was not found in Windows SDK or PATH."
    }
    Write-Host "`n[3b/4] Signing Host & Agent executables with $signToolExe..." -ForegroundColor Yellow
    Invoke-CodeSignFile -SignToolPath $signToolExe -TargetPath (Join-Path $stagingDir "host\UniversalPrintHost.exe")
    Invoke-CodeSignFile -SignToolPath $signToolExe -TargetPath (Join-Path $stagingDir "agent\UniversalPrintAgent.exe")
} else {
    Write-Host "`n[3b/4] No Windows Authenticode signing certificate configured (set NITROQ_SIGN_PFX_PATH or NITROQ_SIGN_CERT_THUMBPRINT for signed release binaries)." -ForegroundColor DarkYellow
}

# 5. Check for Inno Setup Compiler (ISCC.exe)
Write-Host "`n[4/4] Checking for Inno Setup compiler (ISCC.exe)..." -ForegroundColor Yellow
$iscc = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
    "ISCC.exe"
) | Where-Object { Test-Path $_ -ErrorAction SilentlyContinue } | Select-Object -First 1

if ($iscc) {
    Write-Host "Found Inno Setup at: $iscc" -ForegroundColor Green
    $issFile = Join-Path $scriptDir "UniversalPrintSetup.iss"
    $pubspecPath = Join-Path $repoRoot "pubspec.yaml"
    $appVersion = "2.0.0"
    if (Test-Path $pubspecPath) {
        $verLine = Select-String -LiteralPath $pubspecPath -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
        if ($verLine) { $appVersion = $verLine.Matches[0].Groups[1].Value }
    }
    $verArg = "/DMyAppVersion=$appVersion"
    if ($hasSigningConfig -and $signToolExe) {
        if (-not [string]::IsNullOrWhiteSpace($SignPfxPath)) {
            $signCmd = if ([string]::IsNullOrWhiteSpace($SignPfxPassword)) {
                "`"$signToolExe`" sign /fd SHA256 /f `"$SignPfxPath`" /tr $TimestampUrl /td SHA256 `$f"
            } else {
                "`"$signToolExe`" sign /fd SHA256 /f `"$SignPfxPath`" /p `"$SignPfxPassword`" /tr $TimestampUrl /td SHA256 `$f"
            }
        } else {
            $signCmd = "`"$signToolExe`" sign /fd SHA256 /sha1 `"$SignCertThumbprint`" /tr $TimestampUrl /td SHA256 `$f"
        }
        $signArg = "/S" + '"' + "nitroq=$signCmd" + '"'
        & $iscc $verArg "/DNITROQ_SIGNTOOL=1" $signArg $issFile
    } else {
        & $iscc $verArg $issFile
    }
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup compilation failed." }
    Write-Host "Successfully generated NitroQSetup.exe in: $outputDir" -ForegroundColor Green
} else {
    Write-Host "Inno Setup compiler not found in standard paths." -ForegroundColor Yellow
    Write-Host "Staged files ready for distribution or portable execution in: $stagingDir" -ForegroundColor Gray
}

Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host " BUILD & STAGING COMPLETED SUCCESSFULLY!" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

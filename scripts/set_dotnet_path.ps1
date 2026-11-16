$dotnetDir = Join-Path $env:LOCALAPPDATA 'Microsoft\dotnet'
$userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
if ($userPath -notlike "*$dotnetDir*") {
    [Environment]::SetEnvironmentVariable('PATH', "$dotnetDir;$userPath", 'User')
    Write-Host "Added $dotnetDir to User PATH."
} else {
    Write-Host "$dotnetDir already in User PATH."
}

param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$DotnetArgs
)
$dotnet = 'C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe'
& $dotnet @DotnetArgs
exit $LASTEXITCODE

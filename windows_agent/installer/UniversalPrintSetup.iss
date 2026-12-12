; Inno Setup Script for Universal Print Windows Host & Service
; Generates UniversalPrintSetup.exe

#define MyAppName "Universal Print"
#define MyAppVersion "2.0.0"
#define MyAppPublisher "Universal Print Systems"
#define MyAppURL "https://github.com/universalprint"
#define MyAppExeName "UniversalPrintHost.exe"
#define MyServiceExeName "UniversalPrintAgent.exe"

[Setup]
AppId={{D37F2C0B-883F-4B81-9B3E-B504781483D1}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\UniversalPrint
DisableProgramGroupPage=yes
LicenseFile=
OutputDir=output
OutputBaseFilename=UniversalPrintSetup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startwithwindows"; Description: "Start Universal Print Host automatically at user login"; GroupDescription: "Startup Options:"

[Files]
; WPF Desktop Host Application Files
Source: "staging\host\*"; DestDir: "{app}\host"; Flags: ignoreversion recursesubdirs createallsubdirs
; Background Agent Service Files
Source: "staging\agent\*"; DestDir: "{app}\agent"; Flags: ignoreversion recursesubdirs createallsubdirs
; Shared Native Dependencies
Source: "..\bin\SumatraPDF.exe"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\SumatraPDF.exe"; DestDir: "{app}\agent\bin"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName} Management Host"; Filename: "{app}\host\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName} Host"; Filename: "{app}\host\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "UniversalPrintHost"; ValueData: """{app}\host\{#MyAppExeName}"" --minimized"; Tasks: startwithwindows

[Run]
; 1. Register or update Windows Service
Filename: "sc.exe"; Parameters: "create UniversalPrintAgent binPath= ""{app}\agent\{#MyServiceExeName}"" start= auto DisplayName= ""Universal Print Windows Agent"""; Flags: runhidden
Filename: "sc.exe"; Parameters: "config UniversalPrintAgent binPath= ""{app}\agent\{#MyServiceExeName}"" start= auto DisplayName= ""Universal Print Windows Agent"""; Flags: runhidden
Filename: "sc.exe"; Parameters: "description UniversalPrintAgent ""Provides secure HTTPS local printing, discovery, and device pairing for Universal Print clients."""; Flags: runhidden
Filename: "sc.exe"; Parameters: "failure UniversalPrintAgent reset= 86400 actions= restart/60000/restart/60000/none/0"; Flags: runhidden

; 2. Add Firewall Rules (LocalSubnet across all profiles including Public Wi-Fi)
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Agent HTTPS"""; Flags: runhidden
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Discovery UDP"""; Flags: runhidden
Filename: "netsh.exe"; Parameters: "advfirewall firewall add rule name=""Universal Print Agent HTTPS"" dir=in action=allow protocol=TCP localport=9123 remoteip=localsubnet profile=any"; Flags: runhidden
Filename: "netsh.exe"; Parameters: "advfirewall firewall add rule name=""Universal Print Discovery UDP"" dir=in action=allow protocol=UDP localport=9124 remoteip=localsubnet profile=any"; Flags: runhidden

; 3. Start Windows Service
Filename: "net.exe"; Parameters: "start UniversalPrintAgent"; Flags: runhidden

; 4. Launch Desktop Host on completion
Filename: "{app}\host\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; Stop and delete service
Filename: "net.exe"; Parameters: "stop UniversalPrintAgent"; Flags: runhidden
Filename: "sc.exe"; Parameters: "delete UniversalPrintAgent"; Flags: runhidden

; Remove firewall rules
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Agent HTTPS"""; Flags: runhidden
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Discovery UDP"""; Flags: runhidden

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  // Stop existing service and host before copying binaries
  Exec('net.exe', 'stop UniversalPrintAgent', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec('taskkill.exe', '/F /IM UniversalPrintHost.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;

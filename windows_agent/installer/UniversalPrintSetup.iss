; Inno Setup Script for NitroQ Windows Host & Service
; Generates NitroQSetup.exe

#define MyAppName "NitroQ"
#ifndef MyAppVersion
  #define MyAppVersion "2.0.0"
#endif
#define MyAppPublisher "NitroQ"
#define MyAppURL "https://github.com/CaptainMASUD/nitro-q-mobile-printing-solution"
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
OutputBaseFilename=NitroQSetup
SetupIconFile=NitroQ.ico
UninstallDisplayIcon={app}\host\{#MyAppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
#ifdef NITROQ_SIGNTOOL
SignTool=nitroq
SignedUninstaller=yes
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startwithwindows"; Description: "Start NitroQ Host automatically at user login"; GroupDescription: "Startup Options:"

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
; 1. Register or update Windows Service with least-privilege token rights
Filename: "sc.exe"; Parameters: "create UniversalPrintAgent binPath= ""{app}\agent\{#MyServiceExeName}"" start= auto DisplayName= ""Universal Print Windows Agent"""; Flags: runhidden
Filename: "sc.exe"; Parameters: "config UniversalPrintAgent binPath= ""{app}\agent\{#MyServiceExeName}"" start= auto DisplayName= ""Universal Print Windows Agent"""; Flags: runhidden
Filename: "sc.exe"; Parameters: "description UniversalPrintAgent ""Provides secure HTTPS local printing, discovery, and device pairing for Universal Print clients."""; Flags: runhidden
Filename: "sc.exe"; Parameters: "privs UniversalPrintAgent SeChangeNotifyPrivilege/SeImpersonatePrivilege/SeAssignPrimaryTokenPrivilege/SeIncreaseQuotaPrivilege"; Flags: runhidden
Filename: "sc.exe"; Parameters: "failure UniversalPrintAgent reset= 86400 actions= restart/60000/restart/60000/none/0"; Flags: runhidden

; 1b. Harden service data directory permissions (SYSTEM + Administrators only)
Filename: "cmd.exe"; Parameters: "/c if not exist ""{commonappdata}\UniversalPrintAgent"" mkdir ""{commonappdata}\UniversalPrintAgent"" & icacls ""{commonappdata}\UniversalPrintAgent"" /inheritance:r /grant:r ""*S-1-5-18:(OI)(CI)F"" /grant:r ""*S-1-5-32-544:(OI)(CI)F"""; Flags: runhidden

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
Filename: "net.exe"; Parameters: "stop UniversalPrintAgent"; Flags: runhidden; RunOnceId: "StopAgent"
Filename: "sc.exe"; Parameters: "delete UniversalPrintAgent"; Flags: runhidden; RunOnceId: "DeleteAgent"

; Remove firewall rules
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Agent HTTPS"""; Flags: runhidden; RunOnceId: "DelFirewallHttps"
Filename: "netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Universal Print Discovery UDP"""; Flags: runhidden; RunOnceId: "DelFirewallUdp"

[Code]
var
  IsExistingInstall: Boolean;
  InstalledAppVersion: String;

function GetInstalledVersion(var VersionOut: String): Boolean;
var
  UninstallKey: String;
  Val: String;
begin
  UninstallKey := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{D37F2C0B-883F-4B81-9B3E-B504781483D1}_is1';
  Result := False;
  VersionOut := '';

  if RegKeyExists(HKLM, UninstallKey) then
  begin
    Result := True;
    if RegQueryStringValue(HKLM, UninstallKey, 'DisplayVersion', Val) then
      VersionOut := Val;
  end
  else if RegKeyExists(HKCU, UninstallKey) then
  begin
    Result := True;
    if RegQueryStringValue(HKCU, UninstallKey, 'DisplayVersion', Val) then
      VersionOut := Val;
  end
  else if FileExists(ExpandConstant('{autopf}\UniversalPrint\host\{#MyAppExeName}')) then
  begin
    Result := True;
  end;
end;

function InitializeSetup(): Boolean;
var
  PromptMsg: String;
  Answer: Integer;
begin
  Result := True;
  IsExistingInstall := GetInstalledVersion(InstalledAppVersion);

  if IsExistingInstall and (not WizardSilent) then
  begin
    if InstalledAppVersion = '' then
      InstalledAppVersion := 'an earlier build';

    if CompareStr(InstalledAppVersion, '{#MyAppVersion}') = 0 then
      PromptMsg := 'NitroQ v' + InstalledAppVersion + ' is already installed on this PC.' + #13#10#13#10 +
        'Do you want to update / reinstall NitroQ v{#MyAppVersion}?' + #13#10 +
        'Your paired mobile devices, printers, and security settings will be preserved.'
    else
      PromptMsg := 'NitroQ (version ' + InstalledAppVersion + ') is already installed on this PC.' + #13#10#13#10 +
        'Do you want to upgrade to NitroQ v{#MyAppVersion}?' + #13#10 +
        'The running background service will be updated automatically while preserving your paired devices, printers, and security settings.';

    Answer := SuppressibleMsgBox(PromptMsg, mbConfirmation, MB_YESNO, IDYES);
    if Answer <> IDYES then
    begin
      Result := False;
      Exit;
    end;
  end;
end;

procedure InitializeWizard();
begin
  if IsExistingInstall then
  begin
    WizardForm.WelcomeLabel1.Caption := 'Update {#MyAppName} to v{#MyAppVersion}';
    WizardForm.WelcomeLabel2.Caption :=
      'Setup detected an existing installation of {#MyAppName} (' + InstalledAppVersion + ') on this PC.' + #13#10#13#10 +
      'Continuing will stop the background agent, update the application binaries to v{#MyAppVersion}, and restart the service automatically.' + #13#10#13#10 +
      'All paired devices, saved printers, and security policies will remain intact.';
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  // Stop existing service and host before copying binaries
  Exec('net.exe', 'stop UniversalPrintAgent', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec('taskkill.exe', '/F /IM UniversalPrintHost.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;

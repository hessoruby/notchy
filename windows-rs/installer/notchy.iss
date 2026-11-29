; Notchy installer (Inno Setup 6). Per-user: no admin rights, installs to
; %LOCALAPPDATA%\Programs\Notchy, so the path never changes between updates.
;
; Build:  iscc /DAppVersion=0.2.0 /DExeDir=..\target\release installer\notchy.iss
; The CI workflow passes ExeDir pointing at the release build.

#ifndef AppVersion
  #define AppVersion "0.2.0"
#endif
#ifndef ExeDir
  #define ExeDir "..\target\release"
#endif

[Setup]
AppId={{6F3C2E1A-9B7D-4C55-8E2F-4A1D0C9B7E31}
AppName=Notchy
AppVersion={#AppVersion}
AppPublisher=hessoruby
AppPublisherURL=https://github.com/hessoruby/notchy
AppSupportURL=https://github.com/hessoruby/notchy/issues
DefaultDirName={autopf}\Notchy
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=Notchy-Setup-{#AppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
UninstallDisplayName=Notchy
UninstallDisplayIcon={app}\Notchy.exe
LicenseFile=..\..\LICENSE
; Notchy is closed by PrepareToInstall below before files are replaced.
CloseApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "autostart"; Description: "Start Notchy with Windows"; Flags: checkedonce
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Files]
Source: "{#ExeDir}\notchy.exe"; DestDir: "{app}"; DestName: "Notchy.exe"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\Notchy"; Filename: "{app}\Notchy.exe"
Name: "{userdesktop}\Notchy"; Filename: "{app}\Notchy.exe"; Tasks: desktopicon

[Run]
; Writes the setting and the Run entry (with this install's path), then exits.
Filename: "{app}\Notchy.exe"; Parameters: "--set-autostart on"; Tasks: autostart; Flags: runhidden waituntilterminated
Filename: "{app}\Notchy.exe"; Parameters: "--set-autostart off"; Tasks: not autostart; Flags: runhidden waituntilterminated
Filename: "{app}\Notchy.exe"; Description: "Start Notchy now"; Flags: postinstall nowait skipifsilent

[UninstallRun]
; Quit first (gives the reserved strip at the top of the screen back), then drop autostart.
Filename: "{app}\Notchy.exe"; Parameters: "--quit"; Flags: runhidden waituntilterminated; RunOnceId: "QuitNotchy"
Filename: "{app}\Notchy.exe"; Parameters: "--set-autostart off"; Flags: runhidden waituntilterminated; RunOnceId: "NoAutostart"

[Code]
// Ask a running Notchy (an older version during an update) to quit before replacing it.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\Notchy.exe');
  if FileExists(Exe) then
  begin
    Exec(Exe, '--quit', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    Sleep(800);
  end;
  Result := '';
end;

; EZGG Multi-Stream Chat installer (Inno Setup 6). Run scripts/build.ps1 first, then:
;   iscc /DAppVersion=1.0.0 /DEdition=full /DIconFile=<EZ-Broadcast>\branding\ezgg-live.ico installer\ezgg-multi-stream-chat.iss
;   iscc /DAppVersion=1.0.0 /DEdition=lite /DIconFile=... installer\ezgg-multi-stream-chat.iss
;
; Installs into %ProgramData%\obs-studio\plugins, where OBS Studio 30+ finds
; plugins wherever OBS itself is installed. Full and Lite share one AppId, so
; installing one replaces the other (settings in %APPDATA% are kept).

#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
#ifndef Edition
  #define Edition "full"
#endif
#ifndef MinVCRuntime
  #define MinVCRuntime "14.40.0"
#endif
#if Edition == "lite"
  #define AppName "EZGG Multi-Stream Chat Lite"
  #define SetupName "EZGG-Multi-Stream-Chat-Lite-Setup"
  #define AlertsText ""
#else
  #define AppName "EZGG Multi-Stream Chat"
  #define SetupName "EZGG-Multi-Stream-Chat-Setup"
  #define AlertsText ", and alerts that pop up on stream"
#endif

[Setup]
AppId={{6F1B7C3E-2D4A-4E8B-9C51-7A3E0D2B8F64}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=EZGGco
AppPublisherURL=https://github.com/TheMishez/EZGG-Multi-Stream-Chat-Plugin
AppSupportURL=https://github.com/TheMishez/EZGG-Multi-Stream-Chat-Plugin/issues
AppUpdatesURL=https://github.com/TheMishez/EZGG-Multi-Stream-Chat-Plugin/releases
DefaultDirName={commonappdata}\obs-studio\plugins\ezgg-multi-stream-chat
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename={#SetupName}-{#AppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
#ifdef IconFile
SetupIconFile={#IconFile}
#endif
UninstallDisplayName={#AppName}
; OBS has its DLLs open while running: ask to close it (Restart Manager)
CloseApplications=yes
RestartApplications=no

[Messages]
WelcomeLabel2=This adds EZ Chat and EZ Events to OBS Studio (version 30 or newer): Twitch, Kick, YouTube, Rumble, Razo and TikTok chat in one dock, follows, subs, gifts, donations and raids in another{#AlertsText}.%n%nClose OBS before you continue.
FinishedLabel=Done. Open OBS: you'll find EZ Chat and EZ Events under the Docks menu.%n%nTo show chat on stream, open EZ Chat's settings (the gear) and copy the overlay URL into a Browser source.

[InstallDelete]
; Switching Full <-> Lite: drop the other edition's leftovers
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\build\stage\{#Edition}\ezgg-multi-stream-chat\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Code]
const
  VCRedistURL = 'https://aka.ms/vs/17/release/vc_redist.x64.exe';

// "14.44.35112" -> 14, 44, 35112
procedure SplitVersion(S: String; var A, B, C: Integer);
var P: Integer;
begin
  P := Pos('.', S); A := StrToIntDef(Copy(S, 1, P - 1), 0); Delete(S, 1, P);
  P := Pos('.', S); B := StrToIntDef(Copy(S, 1, P - 1), 0); Delete(S, 1, P);
  C := StrToIntDef(S, 0);
end;

// The plugin needs the Microsoft Visual C++ runtime it was built with, or newer.
function VCRuntimeOK: Boolean;
var
  Key: String;
  Installed, Major, Minor, Bld: Cardinal;
  NA, NB, NC: Integer;
begin
  Result := False;
  Key := 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64';
  if not (RegQueryDWordValue(HKLM64, Key, 'Installed', Installed) and (Installed = 1) and
          RegQueryDWordValue(HKLM64, Key, 'Major', Major) and
          RegQueryDWordValue(HKLM64, Key, 'Minor', Minor) and
          RegQueryDWordValue(HKLM64, Key, 'Bld', Bld)) then
    Exit;
  SplitVersion('{#MinVCRuntime}', NA, NB, NC);
  if Major <> NA then Result := Major > NA
  else if Minor <> NB then Result := Minor > NB
  else Result := Bld >= NC;
end;

// Installs Microsoft's current Visual C++ runtime first when this PC's is too old.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Exe: String;
  Code: Integer;
begin
  Result := '';
  if VCRuntimeOK then Exit;
  WizardForm.PreparingLabel.Caption := 'Installing the Microsoft Visual C++ runtime...';
  try
    DownloadTemporaryFile(VCRedistURL, 'vc_redist.x64.exe', '', nil);
    Exe := ExpandConstant('{tmp}\vc_redist.x64.exe');
    if not Exec(Exe, '/install /quiet /norestart', '', SW_HIDE, ewWaitUntilTerminated, Code) or
       ((Code <> 0) and (Code <> 1638) and (Code <> 3010)) then
      Result := 'Couldn''t install the Microsoft Visual C++ runtime (error ' + IntToStr(Code) + ').';
    if Code = 3010 then NeedsRestart := True;
  except
    Result := 'Couldn''t download the Microsoft Visual C++ runtime.';
  end;
  if Result <> '' then
    Result := Result + #13#10#13#10 + 'Install it from ' + VCRedistURL + ' and run this setup again.';
end;

; Inno Setup script for the Windows installer.
;
;   iscc /DAppVersion=0.1.0 /DSourceDir=<release dir> /DOutputDir=<dir> packaging\windows\reqly.iss
;
; SourceDir is the Flutter release folder (build\windows\x64\runner\Release)
; with the Visual C++ runtime DLLs copied in by the release workflow.
; Installs per user by default (no administrator prompt); the user can pick
; all users on the first page.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\apps\reqly_app\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif

[Setup]
AppId={{6F1E2B8C-4D7A-4E21-9A3B-2C5D8E7F1A90}
AppName=Reqly
AppVersion={#AppVersion}
AppVerName=Reqly {#AppVersion}
AppPublisher=Reqly
DefaultDirName={autopf}\Reqly
DefaultGroupName=Reqly
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=Reqly-{#AppVersion}-windows-x64-setup
SetupIconFile=..\..\apps\reqly_app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\reqly.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Reqly"; Filename: "{app}\reqly.exe"
Name: "{autodesktop}\Reqly"; Filename: "{app}\reqly.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\reqly.exe"; Description: "{cm:LaunchProgram,Reqly}"; Flags: nowait postinstall skipifsilent

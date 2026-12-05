; Instalator SYNX dla Windows (Inno Setup 6)
; Budowany automatycznie w GitHub Actions:  iscc /DAppVersion=1.0.0 installer\windows\synx.iss
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{8F2B6C1E-5A3D-4E7B-9C21-5A4D8E2026AA}
AppName=SYNX
AppVersion={#AppVersion}
AppVerName=SYNX {#AppVersion}
AppPublisher=SYNX
DefaultDirName={autopf}\SYNX
DefaultGroupName=SYNX
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=SYNX-Setup-{#AppVersion}
SetupIconFile=..\..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\synx.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes

[Languages]
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\SYNX"; Filename: "{app}\synx.exe"
Name: "{autodesktop}\SYNX"; Filename: "{app}\synx.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\synx.exe"; Description: "{cm:LaunchProgram,SYNX}"; Flags: nowait postinstall skipifsilent

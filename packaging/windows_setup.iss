; Windows installer for clinic_app — compiled on the GitHub windows runner
; with Inno Setup 6 (preinstalled there). ASCII-only on purpose so the
; compiler never depends on file-encoding settings.
#define MyAppName "Doctor Clinic"
#define MyAppExeName "clinic_app.exe"

[Setup]
AppId={{3F1D2C54-8A6B-4E29-9C41-7B58A0D6E123}
AppName={#MyAppName}
AppVersion=1.0.0
AppPublisher=Medical Clinic
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; Per-user install: no admin rights needed on clinic PCs.
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=clinic_app-windows-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
; The setup EXE and the wizard show the clinic icon; the uninstall entry
; uses the icon embedded in the app EXE itself.
SetupIconFile=..\assets\app_icon\app_icon.ico
WizardSmallImageFile=..\assets\app_icon\app_icon_wizard_256.png
UninstallDisplayIcon={app}\{#MyAppExeName}

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch Doctor Clinic"; Flags: nowait postinstall skipifsilent

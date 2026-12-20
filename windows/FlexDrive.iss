#define AppName "FlexDrive"
#define AppVersion "0.1.0"
#define AppExeName "FlexDrive.exe"

[Setup]
AppId={{F8B559E4-ED23-44F3-8CAB-B76CDB6FCF5B}
AppName={#AppName}
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\FlexDrive
DefaultGroupName=FlexDrive
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist\windows-installer
OutputBaseFilename=FlexDrive-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\{#AppExeName}

[Files]
Source: "..\dist\windows\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FlexDrive"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\FlexDrive"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch FlexDrive"; Flags: nowait postinstall skipifsilent

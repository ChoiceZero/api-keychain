; Inno Setup script for the Windows installer. Built by
; .github/workflows/installers.yml:
;   iscc /DAppVersion=0.0.1 /DSourceDir=<bundle> /DOutputDir=<dist> installer.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\installers"
#endif

[Setup]
AppId={{6F1C2B9E-4D3A-4E8B-9C7F-2A5D8E1B3C40}
AppName=API Keychain
AppVersion={#AppVersion}
AppPublisher=API Keychain
DefaultDirName={autopf}\API Keychain
DisableProgramGroupPage=yes
; Installs for the current user without a UAC prompt; the dialog offers an
; all-users install instead.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=api-keychain-{#AppVersion}-windows-x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\api_keychain.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\API Keychain"; Filename: "{app}\api_keychain.exe"
Name: "{autodesktop}\API Keychain"; Filename: "{app}\api_keychain.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\api_keychain.exe"; Description: "{cm:LaunchProgram,API Keychain}"; Flags: nowait postinstall skipifsilent

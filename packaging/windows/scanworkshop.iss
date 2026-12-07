#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build"
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif

[Setup]
AppId={{7D2C40E2-7A5F-4F12-88E4-8E5E746E6F5B}}
AppName=ScanWorkshop
AppVersion={#AppVersion}
AppVerName=ScanWorkshop {#AppVersion}
AppPublisher=ScanWorkshop
DefaultDirName={localappdata}\Programs\ScanWorkshop
DefaultGroupName=ScanWorkshop
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=ScanWorkshop-{#AppVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
UninstallDisplayIcon={app}\scanworkshop.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\ScanWorkshop"; Filename: "{app}\scanworkshop.exe"

[Run]
Filename: "{app}\scanworkshop.exe"; Description: "Launch ScanWorkshop"; Flags: nowait postinstall skipifsilent

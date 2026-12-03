[Setup]
AppId={{905E5AC7-50D4-4FB9-BE95-BA0F16319EED}
AppName=PandaKit
AppVersion=0.8.57
AppPublisher=Zou Xiao
AppPublisherURL=https://github.com/zouxiao7777/PandaKit
DefaultDirName={localappdata}\Programs\PandaKit
DefaultGroupName=PandaKit
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..\dist\windows
OutputBaseFilename=PandaKit-0.8.57-Windows-x64-Setup
SetupIconFile=..\build\windows\PandaKit.ico
UninstallDisplayIcon={app}\PandaKit.exe
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
[Files]
Source: "..\dist\PandaKit\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\PandaKit"; Filename: "{app}\PandaKit.exe"
[Run]
Filename: "{app}\PandaKit.exe"; Description: "PandaKit"; Flags: postinstall nowait skipifsilent

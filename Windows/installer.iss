[Setup]
AppId={{905E5AC7-50D4-4FB9-BE95-BA0F16319EED}
AppName=PandaKit
AppVersion=0.8.62
AppPublisher=Zou Xiao
AppPublisherURL=https://github.com/zouxiao7777/PandaKit
DefaultDirName={localappdata}\Programs\PandaKit
DefaultGroupName=PandaKit
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..\dist\windows
OutputBaseFilename=PandaKit-0.8.62-Windows-x64-Setup
SetupIconFile=..\build\windows\PandaKit.ico
UninstallDisplayIcon={app}\PandaKit.exe
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
UsePreviousTasks=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
#if FileExists(AddBackslash(CompilerPath) + "Languages\ChineseSimplified.isl")
Name: "chinesesimp"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
#endif

[Tasks]
Name: "blender"; Description: "Download and install Blender 5.0.1 / 下载并安装 Blender 5.0.1"; Check: NeedsBlender

[Files]
Source: "..\build\windows\blender-probe.exe"; Flags: dontcopy
Source: "..\dist\PandaKit\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\PandaKit"; Filename: "{app}\PandaKit.exe"

[Run]
Filename: "{app}\PandaKit.exe"; Description: "PandaKit"; Flags: postinstall nowait skipifsilent

[Code]
var
  ProbeRan, Missing, SilentDependencyFailed: Boolean;

function NeedsBlender: Boolean;
var
  ExitCode: Integer;
begin
  if not ProbeRan then begin
    ExtractTemporaryFile('blender-probe.exe');
    Missing := True;
    if Exec(ExpandConstant('{tmp}\blender-probe.exe'), '', '', SW_HIDE, ewWaitUntilTerminated, ExitCode) then
      Missing := ExitCode <> 0;
    ProbeRan := True;
    if Missing then Log('Blender: dependency missing') else Log('Blender: existing dependency found');
  end;
  Result := Missing;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ExitCode, WindowMode: Integer;
  Params, PreviousStatus: String;
  Started: Boolean;
begin
  if CurStep <> ssPostInstall then Exit;
  if not NeedsBlender or not WizardIsTaskSelected('blender') then Exit;
  PreviousStatus := WizardForm.StatusLabel.Caption;
  WizardForm.StatusLabel.Caption := 'Installing Blender / 正在安装 Blender…';
  if WizardSilent then begin
    Params := '--ensure-blender';
    WindowMode := SW_HIDE;
  end else begin
    Params := '--setup-blender';
    WindowMode := SW_SHOWNORMAL;
  end;
  try
    Log('Blender: starting selected installation');
    Started := Exec(ExpandConstant('{app}\PandaKit.exe'), Params, '', WindowMode, ewWaitUntilTerminated, ExitCode);
    if not Started or (ExitCode <> 0) then begin
      Log('Blender: installation incomplete; PandaKit is installed');
      SilentDependencyFailed := WizardSilent;
      if not Started and not WizardSilent then
        MsgBox('Open the Blender check in PandaKit to retry. / 请在 PandaKit 首页的 Blender 依赖检查中重试。', mbError, MB_OK);
    end;
  finally
    WizardForm.StatusLabel.Caption := PreviousStatus;
  end;
end;

function GetCustomSetupExitCode: Integer;
begin
  if SilentDependencyFailed then Result := 1 else Result := 0;
end;

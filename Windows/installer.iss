[Setup]
AppId={{905E5AC7-50D4-4FB9-BE95-BA0F16319EED}
AppName=PandaKit
AppVersion=0.8.103
AppPublisher=Zou Xiao
AppPublisherURL=https://github.com/zouxiao7777/PandaKit
DefaultDirName={localappdata}\Programs\PandaKit
DefaultGroupName=PandaKit
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..\dist\windows
OutputBaseFilename=PandaKit-0.8.103-Windows-x64-Setup
SetupIconFile=..\build\windows\PandaKit.ico
UninstallDisplayIcon={app}\PandaKit.exe
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=no
UsePreviousTasks=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
#if FileExists(AddBackslash(CompilerPath) + "Languages\ChineseSimplified.isl")
Name: "chinesesimp"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
#endif

[Tasks]
Name: "builtin"; Description: "Built-in (included, works offline) / 内置引擎（随包提供，可离线使用）"; GroupDescription: "3D rendering engine / 3D渲染引擎"; Flags: exclusive
Name: "blender"; Description: "Blender (install if missing) / Blender（缺少时安装）"; GroupDescription: "3D rendering engine / 3D渲染引擎"; Flags: exclusive unchecked

[Files]
Source: "..\build\windows\blender-probe.exe"; Flags: dontcopy
Source: "..\dist\PandaKit\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\PandaKit"; Filename: "{app}\PandaKit.exe"

[Run]
Filename: "{app}\PandaKit.exe"; Description: "PandaKit"; Flags: postinstall nowait skipifsilent

[Code]
var
  ProbeRan, Missing, SilentDependencyFailed, EngineChoiceInitialized: Boolean;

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

procedure CurPageChanged(CurPageID: Integer);
var
  Saved, Argument: String;
  Index: Integer;
begin
  { Inno populates TasksList when it enters the tasks page. Restore the choice
    once so navigating back preserves any edits made in this installer. }
  if (CurPageID <> wpSelectTasks) or EngineChoiceInitialized then Exit;
  EngineChoiceInitialized := True;
  for Index := 1 to ParamCount do begin
    Argument := Uppercase(ParamStr(Index));
    if (Pos('/TASKS=', Argument) = 1) or (Pos('/MERGETASKS=', Argument) = 1) then Exit;
  end;
  if RegQueryStringValue(HKCU, 'Software\PandaKit\PandaKit Windows', 'engine', Saved) then begin
    if Saved = 'blender' then WizardSelectTasks('blender');
  end else if RegKeyExists(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{905E5AC7-50D4-4FB9-BE95-BA0F16319EED}_is1') then
    if not NeedsBlender then WizardSelectTasks('blender');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Locator, Services, Processes: Variant;
  AppPath: String;
begin
  Result := '';
  if not FileExists(ExpandConstant('{app}\PandaKit.exe')) then Exit;
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Services := Locator.ConnectServer('.', 'root\CIMV2');
    AppPath := ExpandConstant('{app}\PandaKit.exe');
    StringChangeEx(AppPath, '\', '\\', True);
    Processes := Services.ExecQuery('SELECT Name FROM Win32_Process WHERE Name="PandaKit.exe" AND ExecutablePath="' + AppPath + '"');
    if Processes.Count > 0 then
      Result := 'Save your work and quit PandaKit before updating. / 请先保存工作并退出 PandaKit，再重试更新。';
  except
    Result := 'Cannot check whether PandaKit is running. / 无法确认 PandaKit 是否正在运行。';
  end;
end;

procedure SaveEngine(Value: String);
begin
  RegWriteStringValue(HKCU, 'Software\PandaKit\PandaKit Windows', 'engine', Value);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ExitCode, WindowMode: Integer;
  Params, PreviousStatus: String;
  Started: Boolean;
begin
  if CurStep <> ssPostInstall then Exit;
  if not WizardIsTaskSelected('blender') then begin
    SaveEngine('builtin');
    Exit;
  end;
  if not NeedsBlender then begin
    SaveEngine('blender');
    Exit;
  end;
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
      SaveEngine('builtin');
      Log('Blender: installation incomplete; PandaKit uses the built-in engine');
      SilentDependencyFailed := WizardSilent;
      if not Started and not WizardSilent then
        MsgBox('Retry under 3D rendering engine in PandaKit. / 请在 PandaKit 首页的「3D渲染引擎」中重试。', mbError, MB_OK);
    end else SaveEngine('blender');
  finally
    WizardForm.StatusLabel.Caption := PreviousStatus;
  end;
end;

function GetCustomSetupExitCode: Integer;
begin
  if SilentDependencyFailed then Result := 1 else Result := 0;
end;

unit TTS.Service.Manager;
{ ============================================================================
  TTS.Service.Manager - locate, start and stop the Python zTTS-VoxCPM2 service.

      Mgr := TTTSServiceManager.Create(TTSDefaultServiceConfig(''));
      try
        if not Mgr.EnsureRunning(Msg) then ShowError(Msg);
      finally
        Mgr.Free;
      end;

  The manager resolves tts_lf_service.py from the demo directory, its parents,
  TTS_LF_ROOT, or the repository root; launches it hidden with
  TShellRunner; streams stdout/stderr into LogFile; and polls tts.info until
  the App answers. StopService asks tts.shutdown and waits for exit.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Json, Z.UnicodeMixedLib, Z.ListEngine,
  Z.ShellRunner, lingofuse_import, lingofuse_helper,
  TTS.Types, TTS.Json, TTS.Protocol, TTS.Client;

type
  TTTSServiceConfig = record
    PythonExe: string;
    ScriptPath: string;
    ConfigPath: string;
    Endpoint: string;
    LogFile: string;
    StartupTimeoutMs: Integer;
    SearchNote: string;
    function CommandLine: string;
  end;

function TTSExeDir: string;
function TTSDefaultServiceConfig(const BaseDir: string = '';
  const Endpoint: string = TTS_DEFAULT_ENDPOINT;
  const LogFile: string = ''): TTTSServiceConfig;

type
  TTTSServiceManager = class(TCore_Object)
  private
    FCfg: TTTSServiceConfig;
    FRunner: TShellRunner;
    FProbe: TTTSClient;
    FStartedByUs: Boolean;
    FLaunchCount: Integer;
    FLastMessage: TPascalString;
    FServiceExitCode: Cardinal;
    FSawExit: Boolean;
    FLogLock: TCritical;
    FTrace: TListPascalString;
    procedure DoRunnerLine(Sender: TShellRunner; const Line: TPascalString; const IsError: Boolean);
    procedure DoRunnerExit(Sender: TShellRunner; const ExitCode: Cardinal);
    procedure AppendServiceLog(const Line: TPascalString);
    function ProbeAlive(WaitMs: Integer): Boolean;
    function RunnerAlive: Boolean;
  public
    constructor Create(const Cfg: TTTSServiceConfig);
    destructor Destroy; override;
    function IsAlive: Boolean;
    function Attach(out Msg: TPascalString): Boolean;
    function EnsureRunning(out Msg: TPascalString): Boolean;
    function EnsureService(out Msg: TPascalString): Boolean;
    function StartProcess: Boolean;
    function StopService(TimeoutMs: Integer = 15000): Boolean;
    function ShutdownService(TimeoutMs: Integer = 15000): Boolean;
    procedure Trace(const S: string);
    property Config_: TTTSServiceConfig read FCfg;
    property StartedByUs: Boolean read FStartedByUs;
    property ProcessRunning: Boolean read RunnerAlive;
    property ServiceExitCode: Cardinal read FServiceExitCode;
    property LastMessage: TPascalString read FLastMessage;
    property LaunchCount: Integer read FLaunchCount;
    property TraceLines: TListPascalString read FTrace;
  end;

implementation

{$IFDEF MSWINDOWS}
uses
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};
{$ENDIF}

function NowMs64: UInt64;
begin
{$IFDEF MSWINDOWS}
  Result := GetTickCount64;
{$ELSE}
  Result := UInt64(Trunc(Now * 86400000));
{$ENDIF}
end;

function StripSlash(const P: string): string;
begin
  Result := P;
  while (Length(Result) > 1) and (Result[Length(Result)] in ['\', '/']) do
    Delete(Result, Length(Result), 1);
end;

function TTSExeDir: string;
begin
  Result := StripSlash(ExtractFileDir(ParamStr(0)));
end;

function FileExistsSimple(const P: string): Boolean;
begin
  Result := (P <> '') and FileExists(P);
end;

function EnvVarValue(const Name: string): string;
begin
  // SysUtils.GetEnvironmentVariable is Unicode-aware on Delphi and returns the
  // active-codepage string on FPC; simpler and more reliable than manual
  // WideChar buffer juggling across both compilers.
  Result := SysUtils.GetEnvironmentVariable(Name);
end;

function PathJoin(const A, B: string): string;
begin
  if A = '' then
    Exit(B);
  Result := StripSlash(A) + PathDelim + B;
end;

function FindScript(const BaseDir: string; out Note: string): string;
var
  d, cand: string;
  i: Integer;
  tried: string;
begin
  tried := '';
  // 1) explicit TTS_LF_ROOT always wins (lets a U-disk/repo checkout override local copies)
  d := EnvVarValue('TTS_LF_ROOT');
  if d <> '' then
    begin
      cand := PathJoin(d, 'tts_lf_service.py');
      tried := tried + cand + '; ';
      if FileExistsSimple(cand) then
        begin
          Note := 'script found via TTS_LF_ROOT: ' + cand;
          Exit(cand);
        end;
    end;
  // 2) the given base dir and up to 4 parents
  d := BaseDir;
  for i := 0 to 4 do
    begin
      cand := PathJoin(d, 'tts_lf_service.py');
      tried := tried + cand + '; ';
      if FileExistsSimple(cand) then
        begin
          Note := 'script found: ' + cand;
          Exit(cand);
        end;
      if d = '' then
        Break;
      cand := ExtractFileDir(d);
      if cand = d then
        Break;
      d := cand;
    end;
  Note := 'tts_lf_service.py not found; tried: ' + tried;
  Result := '';
end;
function FindPythonInPath: string;
var
  pathEnv, dir, cand: string;
  p: Integer;
begin
  pathEnv := EnvVarValue('PATH');
  while pathEnv <> '' do
    begin
      p := Pos(';', pathEnv);
      if p > 0 then
        begin
          dir := Copy(pathEnv, 1, p - 1);
          Delete(pathEnv, 1, p);
        end
      else
        begin
          dir := pathEnv;
          pathEnv := '';
        end;
      dir := StringReplace(dir, '"', '', [rfReplaceAll]);
      if dir <> '' then
        begin
          cand := PathJoin(dir, 'python.exe');
          if FileExistsSimple(cand) then
            begin
              Result := cand;
              Exit;
            end;
        end;
    end;
  Result := '';
end;

function FindPython(const RootDir: string; out Note: string): string;
var
  cand: string;
  tried: string;
  d: string;
  candidates: array of string;
  i: Integer;
begin
  tried := '';
  d := EnvVarValue('TTS_LF_PYTHON');
  if d <> '' then
    begin
      tried := tried + d + '; ';
      if FileExistsSimple(d) then
        begin
          Note := 'python from TTS_LF_PYTHON: ' + d;
          Exit(d);
        end;
    end;
  SetLength(candidates, 3);
  candidates[0] := PathJoin(RootDir, 'venv\Scripts\python.exe');
  candidates[1] := PathJoin(RootDir, '.venv\Scripts\python.exe');
  candidates[2] := FindPythonInPath;
  for i := 0 to High(candidates) do
    begin
      cand := candidates[i];
      if cand = '' then
        Continue;
      tried := tried + cand + '; ';
      if FileExistsSimple(cand) then
        begin
          Note := 'python found: ' + cand;
          Exit(cand);
        end;
    end;
  Note := 'python.exe not found; tried: ' + tried;
  Result := '';
end;

function TTSDefaultServiceConfig(const BaseDir, Endpoint, LogFile: string): TTTSServiceConfig;
var
  base, root, note: string;
begin
  FillChar(Result, SizeOf(Result), 0);
  if BaseDir <> '' then
    base := BaseDir
  else
    base := TTSExeDir;
  Result.ScriptPath := FindScript(base, note);
  Result.SearchNote := note;
  if Result.ScriptPath <> '' then
    root := ExtractFileDir(Result.ScriptPath)
  else
    root := base;
  Result.PythonExe := FindPython(root, note);
  Result.SearchNote := Result.SearchNote + ' | ' + note;
  if Result.ScriptPath <> '' then
    begin
      if FileExists(PathJoin(root, 'config\service.json')) then
        Result.ConfigPath := PathJoin(root, 'config\service.json');
    end;
  Result.Endpoint := Endpoint;
  if LogFile <> '' then
    Result.LogFile := LogFile
  else
    Result.LogFile := PathJoin(base, 'tts_service.log');
  Result.StartupTimeoutMs := 60000;
end;

function TTTSServiceConfig.CommandLine: string;
var
  cmd: string;
begin
  cmd := '"' + PythonExe + '" -X utf8 "' + ScriptPath + '"';
  if ConfigPath <> '' then
    cmd := cmd + ' --config "' + ConfigPath + '"';
  if Endpoint <> '' then
    cmd := cmd + ' --endpoint ' + Endpoint;
  Result := cmd;
end;

constructor TTTSServiceManager.Create(const Cfg: TTTSServiceConfig);
begin
  inherited Create;
  FCfg := Cfg;
  FLogLock := TCritical.Create;
  FTrace := TListPascalString.Create;
  FStartedByUs := False;
  FLaunchCount := 0;
  FServiceExitCode := 0;
  FSawExit := False;
  FProbe := TTTSClient.Create(FCfg.Endpoint, TTS_SERVICE_APP_NAME);
end;

destructor TTTSServiceManager.Destroy;
begin
  if FStartedByUs then
    StopService(10000);
  if FProbe <> nil then
    DisposeObject(FProbe);
  DisposeObject(FTrace);
  DisposeObject(FLogLock);
  inherited Destroy;
end;

procedure TTTSServiceManager.Trace(const S: string);
begin
  FLastMessage := TPascalString(S);
  if FTrace <> nil then
    FTrace.Add(TPascalString(S));
end;

procedure TTTSServiceManager.AppendServiceLog(const Line: TPascalString);
var
  fh: TextFile;
  p: string;
begin
  p := FCfg.LogFile;
  if p = '' then
    Exit;
  FLogLock.Acquire;
  try
    try
      AssignFile(fh, p);
      if FileExists(p) then
        Append(fh)
      else
        Rewrite(fh);
      WriteLn(fh, Line.Text);
      CloseFile(fh);
    except
    end;
  finally
    FLogLock.Release;
  end;
end;

procedure TTTSServiceManager.DoRunnerLine(Sender: TShellRunner;
  const Line: TPascalString; const IsError: Boolean);
begin
  if IsError then
    AppendServiceLog('[stderr] ' + Line)
  else
    AppendServiceLog('[stdout] ' + Line);
end;

procedure TTTSServiceManager.DoRunnerExit(Sender: TShellRunner; const ExitCode: Cardinal);
begin
  FSawExit := True;
  FServiceExitCode := ExitCode;
  AppendServiceLog('[exit] code=' + IntToStr(ExitCode));
end;

function TTTSServiceManager.RunnerAlive: Boolean;
begin
  Result := (FRunner <> nil) and FRunner.Running;
end;

function TTTSServiceManager.ProbeAlive(WaitMs: Integer): Boolean;
begin
  Result := False;
  if FProbe = nil then
    Exit;
  try
    Result := FProbe.ServicePresent(WaitMs);
  except
    Result := False;
  end;
end;

function TTTSServiceManager.IsAlive: Boolean;
begin
  Result := ProbeAlive(600);
end;

function TTTSServiceManager.Attach(out Msg: TPascalString): Boolean;
begin
  Result := ProbeAlive(800);
  if Result then
    Msg := 'attached to running TTS service at ' + FCfg.Endpoint
  else
    Msg := 'no TTS service answering at ' + FCfg.Endpoint;
  FLastMessage := Msg;
end;

function TTTSServiceManager.EnsureService(out Msg: TPascalString): Boolean;
begin
  Result := EnsureRunning(Msg);
end;

function TTTSServiceManager.StartProcess: Boolean;
var
  cmd, workDir: string;
begin
  Result := False;
  if FCfg.PythonExe = '' then
    begin
      Trace('cannot start: ' + FCfg.SearchNote);
      Exit;
    end;
  if FCfg.ScriptPath = '' then
    begin
      Trace('cannot start: ' + FCfg.SearchNote);
      Exit;
    end;
  cmd := FCfg.CommandLine;
  workDir := ExtractFileDir(FCfg.ScriptPath);
  if FRunner <> nil then
    DisposeObject(FRunner);
  FRunner := nil;
  FSawExit := False;
  FServiceExitCode := 0;
  try
    FRunner := TShellRunner.Create(cmd, workDir);
    FRunner.HideWindow := True;
    FRunner.AutoShowStdOut := False;
    FRunner.AutoShowStdErr := False;
    FRunner.OnStdOutLine := DoRunnerLine;
    FRunner.OnStdErrLine := DoRunnerLine;
    FRunner.OnExit := DoRunnerExit;
    if not FRunner.Start then
      begin
        Trace('cannot start: ' + cmd + ' [' + FRunner.LastError + ']');
        Exit(False);
      end;
  except
    on E: Exception do
      begin
        Trace('cannot start: ' + cmd + ' [' + E.Message + ']');
        Exit(False);
      end;
  end;
  Inc(FLaunchCount);
  FStartedByUs := True;
  Trace('launched: ' + cmd);
  Result := True;
end;

function TTTSServiceManager.EnsureRunning(out Msg: TPascalString): Boolean;
var
  t0: UInt64;
  info: TTTSServiceInfo;
begin
  if ProbeAlive(500) then
    begin
      Msg := 'TTS service already running at ' + FCfg.Endpoint;
      FLastMessage := Msg;
      Exit(True);
    end;
  if not StartProcess then
    begin
      Msg := FLastMessage;
      Exit(False);
    end;
  t0 := NowMs64;
  repeat
    if FSawExit and (not RunnerAlive) then
      begin
        Msg := 'service exited early (code ' + IntToStr(FServiceExitCode) + '); log: ' + FCfg.LogFile;
        FLastMessage := Msg;
        Exit(False);
      end;
    if ProbeAlive(400) then
      begin
        info := FProbe.Info(TTS_TIMEOUT_INFO_MS);
        if info.Ok then
          begin
            Msg := 'TTS service ready: ' + info.Summary;
            FLastMessage := Msg;
            Exit(True);
          end;
      end;
    Sleep(100);
  until (NowMs64 - t0) >= UInt64(FCfg.StartupTimeoutMs);
  Msg := 'service start timed out after ' + IntToStr(FCfg.StartupTimeoutMs) + ' ms; log: ' + FCfg.LogFile;
  FLastMessage := Msg;
  Result := False;
end;

function TTTSServiceManager.StopService(TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
  asked: Boolean;
begin
  if not FStartedByUs then
    begin
      FLastMessage := 'service was not started by this manager; left running';
      Result := True;
      Exit;
    end;
  asked := False;
  if (FProbe <> nil) and TTSMeshPrepared then
    begin
      try
        asked := FProbe.Shutdown;
      except
        asked := False;
      end;
      Trace('shutdown asked=' + BoolToStr(asked, True));
    end;
  t0 := NowMs64;
  repeat
    if not RunnerAlive then
      begin
        FStartedByUs := False;
        Trace('service stopped');
        Exit(True);
      end;
    if FRunner <> nil then
      FRunner.WaitForExit(100)
    else
      Sleep(100);
  until (NowMs64 - t0) >= UInt64(TimeoutMs);
  if FRunner <> nil then
    try
      FRunner.Terminate;
      FRunner.WaitForExit(500);
    except
    end;
  if not RunnerAlive then
    begin
      FStartedByUs := False;
      Trace('service stopped (terminated after timeout)');
      Exit(True);
    end;
  FLastMessage := 'service still running after ' + IntToStr(TimeoutMs) + ' ms';
  Result := False;
end;

function TTTSServiceManager.ShutdownService(TimeoutMs: Integer): Boolean;
begin
  Result := StopService(TimeoutMs);
end;

end.

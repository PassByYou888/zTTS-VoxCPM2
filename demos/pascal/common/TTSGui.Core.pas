unit TTSGui.Core;
{ ============================================================================
  TTSGui.Core - shared runtime helpers for the standalone zTTS LCL demo suite.

  * service discovery/startup through TTTSServiceManager
  * one-shot and batch synthesis worker threads (no UI calls from worker)
  * JSON/log evidence writers and side-file helpers
  * screenshots use the shared TTSDemo.Kit PrintWindow path (no cursor)
  ============================================================================ }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}


interface

uses
  SysUtils, Classes, Types, Forms, Controls, Graphics, Dialogs,
  Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager, TTSDemo.Kit;

const
  CTTSFallbackPython = '';

type
  TTTSOneShotThread = class(TThread)
  public
    Endpoint: string;
    Engine: string;
    Voice: string;
    Speed: Double;
    Text: TPascalString;
    OutPath: string;
    Result: TTTSSynthResult;
    Msg: string;
    Done: Boolean;
    procedure Execute; override;
  end;

  TTTSBatchThread = class(TThread)
  public
    Endpoint: string;
    Engine: string;
    Voice: string;
    Speed: Double;
    Lines: TStringList;
    OutPrefix: string;
    CurrentIndex: Integer;
    Completed: Integer;
    Failed: Integer;
    LastResult: TTTSSynthResult;
    LastPath: string;
    Msg: string;
    Done: Boolean;
    Stopped: Boolean;
    ContinueOnError: Boolean;
    constructor CreateBatch(const AEndpoint, AEngine, AVoice: string;
      ASpeed: Double; ALines: TStrings; const AOutPrefix: string);
    destructor Destroy; override;
    procedure Execute; override;
  end;

  TTTSCheckItem = record
    Name: string;
    Detail: string;
    Ok: Boolean;
  end;
  TTTSCheckArray = array of TTTSCheckItem;

function GuiExeDir: string;
function ClipText(const S: string; MaxLen: Integer): string;
function JsonEsc(const S: string): string;
function BoolJson(V: Boolean): string;
function TTSEnsureService(const AExeDir, AEndpoint: string;
  out AMgr: TTTSServiceManager; out AMsg: string): Boolean;
procedure TTSClientBye(C: TTTSClient; const AReason: string; ATimeoutMs: uint64);
function TTSServiceHealth(C: TTTSClient): TTTSServiceInfo;
function ServiceInfoText(const AInfo: TTTSServiceInfo): string;
function ServiceInfoJsonSummary(const AInfo: TTTSServiceInfo): string;
function SynthResultJson(const R: TTTSSynthResult): string;
function SaveGuiResult(const AFile, ADemo, AEngineId, AEngineTitle: string;
  AServiceOk: Boolean; const AServiceMsg, AVoice, AText, AAudioPath: string;
  AExtraJson, ALog, AShot: string; AR: TTTSSynthResult; APassed, ATotal: Integer): Boolean;
function WriteRunLog(const AFile, AText: string): Boolean;

implementation

function GuiExeDir: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function ClipText(const S: string; MaxLen: Integer): string;
begin
  if Length(S) <= MaxLen then
    Result := S
  else
    Result := Copy(S, 1, MaxLen) + '...';
end;

function JsonEsc(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
    begin
      c := S[i];
      case c of
        '"': Result := Result + '\"';
        '\': Result := Result + '\\';
        #8: Result := Result + '\b';
        #9: Result := Result + '\t';
        #10: Result := Result + '\n';
        #12: Result := Result + '\f';
        #13: Result := Result + '\r';
      else
        begin
          if Ord(c) < 32 then
            Result := Result + '\u' + IntToHex(Ord(c), 4)
          else
            Result := Result + c;
        end;
      end;
    end;
end;

function BoolJson(V: Boolean): string;
begin
  if V then Result := 'true' else Result := 'false';
end;

function TTSEnsureService(const AExeDir, AEndpoint: string;
  out AMgr: TTTSServiceManager; out AMsg: string): Boolean;
var
  cfg: TTTSServiceConfig;
  pm: TPascalString;
  py: string;
begin
  Result := False;
  AMsg := '';
  AMgr := nil;
  try
    cfg := TTSDefaultServiceConfig(AExeDir, AEndpoint, '');
    if cfg.PythonExe = '' then
      begin
        py := GetEnvironmentVariable('TTS_LF_PYTHON');
        if (py <> '') and FileExists(py) then
          cfg.PythonExe := py
        else if (CTTSFallbackPython <> '') and FileExists(CTTSFallbackPython) then
          cfg.PythonExe := CTTSFallbackPython;
      end;
    AMgr := TTTSServiceManager.Create(cfg);
  except
    on e: Exception do
      begin
        AMgr := nil;
        AMsg := 'manager init failed: ' + e.Message;
        Exit(False);
      end;
  end;
  pm := '';
  try
{$IFDEF TTS_OLD_API}
    if not AMgr.EnsureRunning(pm) then
{$ELSE}
    if not AMgr.EnsureService(pm) then
{$ENDIF}
      begin
        AMsg := string(pm.Text);
        if AMsg = '' then AMsg := 'service did not start';
        Exit(False);
      end;
    AMsg := string(pm.Text);
    Result := True;
  except
    on e: Exception do
      begin
        AMsg := 'ensure service exception: ' + e.Message;
        Result := False;
      end;
  end;
end;

procedure TTSClientBye(C: TTTSClient; const AReason: string; ATimeoutMs: uint64);
begin
  if C = nil then Exit;
  try
{$IFDEF TTS_OLD_API}
    C.Disconnect;
{$ELSE}
    C.Bye(AReason, ATimeoutMs);
{$ENDIF}
  except
  end;
end;

function TTSServiceHealth(C: TTTSClient): TTTSServiceInfo;
begin
  Result.Ok := False;
  if C = nil then Exit;
  try
{$IFDEF TTS_OLD_API}
    Result := C.Info(TTS_TIMEOUT_FAST_MS);
{$ELSE}
    Result := C.Health(TTS_TIMEOUT_FAST_MS);
{$ENDIF}
  except
    Result.Ok := False;
  end;
end;

function ServiceInfoText(const AInfo: TTTSServiceInfo): string;
begin
  if not AInfo.Ok then
    begin
      Result := 'INFO FAILED: ' + string(AInfo.ErrorCode.Text) + ': ' +
        string(AInfo.ErrorMessage.Text);
      Exit;
    end;
  Result :=
    'service   : ' + string(AInfo.Service.Text) + #13#10 +
    'version   : ' + string(AInfo.Version.Text) + #13#10 +
    'protocol  : ' + IntToStr(AInfo.Protocol) + #13#10 +
    'app       : ' + string(AInfo.App.Text) + #13#10 +
    'endpoint  : ' + string(AInfo.Endpoint.Text) + #13#10 +
    'default   : ' + string(AInfo.DefaultEngine.Text) + #13#10 +
    'engines   : ' + IntToStr(AInfo.EnginesTotal) +
      '  ready=' + IntToStr(AInfo.ReadyCount) + #13#10 +
    'synth     : ' + IntToStr(AInfo.SynthCount) +
      '  fail=' + IntToStr(AInfo.FailCount) + #13#10 +
    'uptime    : ' + FormatFloat('0.0', AInfo.UptimeS) + ' s' + #13#10 +
    'out_dir   : ' + string(AInfo.OutDir.Text) + #13#10 +
    'summary   : ' + string(AInfo.Summary.Text);
end;

function ServiceInfoJsonSummary(const AInfo: TTTSServiceInfo): string;
begin
  Result := '{"ok":' + BoolJson(AInfo.Ok) +
    ',"service":"' + JsonEsc(string(AInfo.Service.Text)) + '"' +
    ',"version":"' + JsonEsc(string(AInfo.Version.Text)) + '"' +
    ',"default_engine":"' + JsonEsc(string(AInfo.DefaultEngine.Text)) + '"' +
    ',"engines_total":' + IntToStr(AInfo.EnginesTotal) +
    ',"ready_count":' + IntToStr(AInfo.ReadyCount) +
    ',"synth_count":' + IntToStr(AInfo.SynthCount) +
    ',"synth_fail":' + IntToStr(AInfo.FailCount) + '}';
end;

function SynthResultJson(const R: TTTSSynthResult): string;
begin
  Result := '{"ok":' + BoolJson(R.Ok) +
    ',"audio_path":"' + JsonEsc(string(R.AudioPath.Text)) + '"' +
    ',"engine":"' + JsonEsc(string(R.Engine.Text)) + '"' +
    ',"voice":"' + JsonEsc(string(R.Voice.Text)) + '"' +
    ',"sample_rate":' + IntToStr(R.SampleRate) +
    ',"text_chars":' + IntToStr(R.TextChars) +
    ',"file_bytes":' + IntToStr(R.FileBytes) +
    ',"duration_s":' + FormatFloat('0.000', R.DurationS) +
    ',"synth_s":' + FormatFloat('0.000', R.SynthS) +
    ',"rtf":' + FormatFloat('0.000', R.Rtf) +
    ',"wall_ms":' + FormatFloat('0.0', R.WallMs) +
    ',"speed":' + FormatFloat('0.00', R.Speed) +
    ',"error_code":"' + JsonEsc(string(R.ErrorCode.Text)) + '"' +
    ',"error_message":"' + JsonEsc(string(R.ErrorMessage.Text)) + '"}';
end;

function SaveGuiResult(const AFile, ADemo, AEngineId, AEngineTitle: string;
  AServiceOk: Boolean; const AServiceMsg, AVoice, AText, AAudioPath: string;
  AExtraJson, ALog, AShot: string; AR: TTTSSynthResult; APassed, ATotal: Integer): Boolean;
var
  j: string;
begin
  if AExtraJson = '' then AExtraJson := '{}';
  j := '{' + #13#10 +
    '  "demo": "' + JsonEsc(ADemo) + '",' + #13#10 +
    '  "engine_id": "' + JsonEsc(AEngineId) + '",' + #13#10 +
    '  "engine_title": "' + JsonEsc(AEngineTitle) + '",' + #13#10 +
    '  "service_ok": ' + BoolJson(AServiceOk) + ',' + #13#10 +
    '  "service": "' + JsonEsc(AServiceMsg) + '",' + #13#10 +
    '  "voice": "' + JsonEsc(AVoice) + '",' + #13#10 +
    '  "text": "' + JsonEsc(AText) + '",' + #13#10 +
    '  "result": ' + SynthResultJson(AR) + ',' + #13#10 +
    '  "passed": ' + IntToStr(APassed) + ',' + #13#10 +
    '  "total": ' + IntToStr(ATotal) + ',' + #13#10 +
    '  "all_pass": ' + BoolJson((ATotal > 0) and (APassed >= ATotal)) + ',' + #13#10 +
    '  "extra": ' + AExtraJson + ',' + #13#10 +
    '  "screenshot": "' + JsonEsc(AShot) + '",' + #13#10 +
    '  "log": "' + JsonEsc(ALog) + '"' + #13#10 +
    '}' + #13#10;
  Result := WriteFileTextUtf8(AFile, j);
end;

function WriteRunLog(const AFile, AText: string): Boolean;
begin
  Result := WriteFileTextUtf8(AFile, AText);
end;

{ TTTSOneShotThread }

procedure TTTSOneShotThread.Execute;
var
  C: TTTSClient;
begin
  Done := False;
  Msg := '';
  FillChar(Result, SizeOf(Result), 0);
  C := TTTSClient.Create(Endpoint, TTS_SERVICE_APP_NAME);
  try
    try
      if not C.Connect then
        begin
          Msg := 'connect failed: ' + string(C.LastError.Text);
          Exit;
        end;
      try
        Result := C.Synthesize(Text, Engine, Voice, Speed, OutPath);
        if not Result.Ok then
          Msg := string(Result.ErrorCode.Text) + ': ' + string(Result.ErrorMessage.Text);
        TTSClientBye(C, 'gui demo', TTS_TIMEOUT_FAST_MS);
      finally
        C.Disconnect;
      end;
    except
      on e: Exception do
        Msg := 'exception: ' + e.Message;
    end;
  finally
    C.Free;
    Done := True;
  end;
end;

{ TTTSBatchThread }

constructor TTTSBatchThread.CreateBatch(const AEndpoint, AEngine, AVoice: string;
  ASpeed: Double; ALines: TStrings; const AOutPrefix: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  Endpoint := AEndpoint;
  Engine := AEngine;
  Voice := AVoice;
  Speed := ASpeed;
  OutPrefix := AOutPrefix;
  Lines := TStringList.Create;
  Lines.Assign(ALines);
  CurrentIndex := 0;
  Completed := 0;
  Failed := 0;
  Msg := '';
  Done := False;
  Stopped := False;
  ContinueOnError := True;
  FillChar(LastResult, SizeOf(LastResult), 0);
  LastPath := '';
end;

destructor TTTSBatchThread.Destroy;
begin
  Lines.Free;
  inherited Destroy;
end;

procedure TTTSBatchThread.Execute;
var
  C: TTTSClient;
  i: Integer;
  line, outp: string;
  r: TTTSSynthResult;
begin
  Done := False;
  Msg := '';
  C := TTTSClient.Create(Endpoint, TTS_SERVICE_APP_NAME);
  try
    try
      if not C.Connect then
        begin
          Msg := 'connect failed: ' + string(C.LastError.Text);
          Exit;
        end;
      try
        for i := 0 to Lines.Count - 1 do
          begin
            if Terminated then
              begin
                Stopped := True;
                Break;
              end;
            line := Trim(Lines[i]);
            CurrentIndex := i + 1;
            if line = '' then Continue;
            outp := OutPrefix + Format('%.2d', [i + 1]) + '.wav';
            r := C.Synthesize(TPascalString(line), Engine, Voice, Speed, outp);
            LastResult := r;
            LastPath := string(r.AudioPath.Text);
            if r.Ok then
              Inc(Completed)
            else
              begin
                Inc(Failed);
                if Msg = '' then
                  Msg := 'line ' + IntToStr(i + 1) + ': ' +
                    string(r.ErrorCode.Text) + ': ' + string(r.ErrorMessage.Text);
                if not ContinueOnError then
                  Break;
              end;
          end;
        try
          TTSClientBye(C, 'gui batch demo', TTS_TIMEOUT_FAST_MS);
        except
        end;
      finally
        C.Disconnect;
      end;
    except
      on e: Exception do
        Msg := 'exception: ' + e.Message;
    end;
  finally
    C.Free;
    Done := True;
  end;
end;

end.
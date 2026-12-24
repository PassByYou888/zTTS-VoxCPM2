unit TTS.Client;
{ ============================================================================
  TTS.Client - the Pascal side of the zTTS-VoxCPM2 text-to-speech service.

      Client := TTTSClient.Create(TTS_DEFAULT_ENDPOINT, TTS_SERVICE_APP_NAME);
      try
        if Client.Connect then
          R := Client.Synthesize('Hello, world', 'kokoro');
      finally
        Client.Free;
      end;

  The transport is the same proven pattern as CTranslate2.Client / Laya.Client:
  LF.TDataHandle + WriteStringBytes(JSON) + CallApp + ReadStringBytes, a
  process-wide ref-counted mesh, and a serialising critical section.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Classes, SyncObjs,
  {$IFDEF MSWINDOWS}
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF},
  {$ENDIF}
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Json, Z.UnicodeMixedLib, Z.ListEngine,
  lingofuse_import, lingofuse_helper,
  TTS.Types, TTS.Json, TTS.Protocol;

type
  TTTSClient = class(TCore_Object)
  private
    FEndpoint: string;
    FServiceApp: string;
    FLock: TCritical;
    FConnected: Boolean;
    FPreparedAttempt: Boolean;
    FQuiet: Boolean;
    FWarm: Boolean;
    FSeq: Integer;
    FLastError: TPascalString;
    FLastRaw: TPascalString;
    FCallCount: Integer;
    FTimeoutCount: Integer;
    function NextSeq: Integer;
    function CallBytes(const Api: string; const ReqBytes: TBytes; TimeoutMs: uint64): TPascalString;
  public
    constructor Create(const Endpoint: string = TTS_DEFAULT_ENDPOINT;
      const ServiceApp: string = TTS_SERVICE_APP_NAME);
    destructor Destroy; override;

    function Connect(SettleMs: Integer = 0): Boolean;
    procedure Sync;
    procedure Disconnect;
    function WaitForApi(const ApiName: string; TimeoutMs: Integer = 15000): Boolean;
    function ServicePresent(TimeoutMs: Integer = 800): Boolean;
    function Ping(TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): Boolean;
    function Health(TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): TTTSServiceInfo;

    function CallRaw(const Api: string; Request: TZ_JsonObject;
      TimeoutMs: uint64 = TTS_TIMEOUT_SYNTH_MS): TPascalString;
    function CallRawText(const Api: string; const RequestJson: TPascalString;
      TimeoutMs: uint64 = TTS_TIMEOUT_SYNTH_MS): TPascalString;

    function Info(TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): TTTSServiceInfo;
    function ListEngines(TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): TTTSEngineList;
    function ListVoices(const Engine: string = 'kokoro';
      TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): TTTSVoiceList;
    function Synthesize(const Text: TPascalString; const Engine: string = 'kokoro';
      const Voice: string = ''; Speed: Double = 1.0; const OutPath: string = '';
      TimeoutMs: uint64 = TTS_TIMEOUT_SYNTH_MS): TTTSSynthResult;
    function Bye(const Reason: string = ''; TimeoutMs: uint64 = TTS_TIMEOUT_INFO_MS): Boolean;
    function ShutdownService(const Reason: string = ''; TimeoutMs: uint64 = 5000): Boolean;
    function Shutdown: Boolean;

    property Connected: Boolean read FConnected;
    property Endpoint: string read FEndpoint;
    property ServiceApp: string read FServiceApp;
    property LastError: TPascalString read FLastError;
    property LastRaw: TPascalString read FLastRaw;
    property CallCount: Integer read FCallCount;
    property TimeoutCount: Integer read FTimeoutCount;
  end;

var
  { Process-wide mesh state (shared by every TTTSClient in this process). }
  TTSMeshPrepared: Boolean = False;
  TTSMeshRefCount: Integer = 0;

implementation

const
  TTS_CONNECT_WAIT_MS = 5000;
  TTS_WARM_RETRIES = 24;
  TTS_WARM_RETRY_DELAY_MS = 250;

function NowMs64: UInt64;
begin
{$IFDEF MSWINDOWS}
  Result := GetTickCount64;
{$ELSE}
  Result := UInt64(Trunc(Now * 86400000));
{$ENDIF}
end;

constructor TTTSClient.Create(const Endpoint, ServiceApp: string);
begin
  inherited Create;
  FEndpoint := Endpoint;
  FServiceApp := ServiceApp;
  FLock := TCritical.Create;
  FConnected := False;
  FPreparedAttempt := False;
  FQuiet := True;
  FWarm := True;
  FSeq := 0;
  FCallCount := 0;
  FTimeoutCount := 0;
end;

destructor TTTSClient.Destroy;
begin
  if FConnected or FPreparedAttempt then
    Disconnect;
  DisposeObject(FLock);
  inherited Destroy;
end;

function TTTSClient.NextSeq: Integer;
begin
  Inc(FSeq);
  Result := FSeq;
end;

function TTTSClient.Connect(SettleMs: Integer): Boolean;
var
  t0: UInt64;
begin
  FLock.Acquire;
  try
    if FConnected then
      Exit(True);
    if TTSMeshPrepared then
      begin
        Inc(TTSMeshRefCount);
        FConnected := True;
        FWarm := False;
        Exit(True);
      end;

    LF.Set_Opt_Quiet(FQuiet);
    LF.Set_Opt_Wait_Connection_ReadyOk(False);
    LF.Set_Opt_Wait_Connection_Timeout(TTS_CONNECT_WAIT_MS);
    LF.ResetPrepare;
    FPreparedAttempt := True;
    if LF.PrepareClient(FEndpoint, nil) < 0 then
      begin
        FLastError := 'LF_PrepareClient rejected the address: ' + FEndpoint;
        FPreparedAttempt := False;
        Exit(False);
      end;
    if not LF.PrepareDone then
      begin
        FLastError := 'LF_PrepareDone failed (service not running?): ' + FEndpoint;
        try
          LF.ExitMainThread;
        except
        end;
        try
          LF.Shutdown;
        except
        end;
        FPreparedAttempt := False;
        Exit(False);
      end;
    TTSMeshPrepared := True;
    TTSMeshRefCount := 1;
    if SettleMs > 0 then
      begin
        t0 := NowMs64;
        while (NowMs64 - t0) < UInt64(SettleMs) do
          begin
            LF.Sync;
            Sleep(20);
          end;
      end;
    FConnected := True;
    FWarm := True;
    FLastError := '';
    Result := True;
  finally
    FLock.Release;
  end;
end;

procedure TTTSClient.Sync;
begin
  if FConnected then
    LF.Sync;
end;

procedure TTTSClient.Disconnect;
begin
  FLock.Acquire;
  try
    if FConnected or FPreparedAttempt then
      begin
        if TTSMeshRefCount > 1 then
          Dec(TTSMeshRefCount)
        else
          begin
            try
              LF.ExitMainThread;
              LF.Shutdown;
            except
            end;
            TTSMeshPrepared := False;
            TTSMeshRefCount := 0;
          end;
        FConnected := False;
        FPreparedAttempt := False;
        FWarm := True;
      end;
  finally
    FLock.Release;
  end;
end;

function TTTSClient.WaitForApi(const ApiName: string; TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  Result := False;
  if not Connect then
    Exit;
  t0 := NowMs64;
  repeat
    LF.Sync;
    if LF.CheckApi(FServiceApp, ApiName) then
      Exit(True);
    Sleep(50);
  until (NowMs64 - t0) >= UInt64(TimeoutMs);
end;

function TTTSClient.ServicePresent(TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  Result := False;
  if not Connect then
    Exit;
  t0 := NowMs64;
  repeat
    LF.Sync;
    if LF.CheckApi(FServiceApp, TTS_API_INFO) then
      Exit(True);
    Sleep(40);
  until (NowMs64 - t0) >= UInt64(TimeoutMs);
end;

function TTTSClient.Ping(TimeoutMs: uint64): Boolean;
var
  r: TTTSServiceInfo;
begin
  r := Info(TimeoutMs);
  Result := r.Ok;
end;

function TTTSClient.CallBytes(const Api: string; const ReqBytes: TBytes;
  TimeoutMs: uint64): TPascalString;
var
  hnd, res: LF.TDataHandle;
  resBytes: TBytes;
  attempt, attempts: Integer;
  isLeaving, gotIt: Boolean;
begin
  Result := '';
  if not Connect then
    Exit;

  isLeaving := SameText(Api, TTS_API_SHUTDOWN);
  FLock.Acquire;
  try
    Inc(FCallCount);
    if FWarm and (not isLeaving) then
      attempts := TTS_WARM_RETRIES
    else
      attempts := 1;
    gotIt := False;
    for attempt := 1 to attempts do
      begin
        if FWarm then
          LF.Sync;
        hnd := LF.TDataHandle.Create(Api);
        try
          hnd.WriteStringBytes(ReqBytes);
          res := LF.CallApp(FServiceApp, hnd, TimeoutMs);
          try
            if (res <> nil) and (res.Handle <> nil) then
              begin
                resBytes := res.ReadStringBytes();
                if Length(resBytes) > 0 then
                  begin
                    Result.Bytes := resBytes;
                    FLastRaw := Result;
                    FLastError := '';
                    gotIt := True;
                  end;
              end;
          finally
            if res <> nil then
              res.Free;
          end;
        finally
          hnd.Free;
        end;
        if gotIt then
          begin
            FWarm := False;
            Break;
          end;
        if attempt < attempts then
          Sleep(TTS_WARM_RETRY_DELAY_MS);
      end;
    if not gotIt then
      begin
        Inc(FTimeoutCount);
        FLastError := 'call timed out or service vanished: ' + Api;
      end;
  finally
    FLock.Release;
  end;
end;

function TTTSClient.CallRawText(const Api: string; const RequestJson: TPascalString;
  TimeoutMs: uint64): TPascalString;
begin
  Result := CallBytes(Api, RequestJson.Bytes, TimeoutMs);
end;

function TTTSClient.CallRaw(const Api: string; Request: TZ_JsonObject;
  TimeoutMs: uint64): TPascalString;
begin
  Result := CallBytes(Api, TTSJsonBytes(Request), TimeoutMs);
end;

function TTTSClient.Info(TimeoutMs: uint64): TTTSServiceInfo;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSNewObject;
  try
    raw := CallRaw(TTS_API_INFO, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSParseInfo(root, raw);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.Health(TimeoutMs: uint64): TTTSServiceInfo;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSNewObject;
  try
    raw := CallRaw(TTS_API_HEALTH, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSParseInfo(root, raw);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.ListEngines(TimeoutMs: uint64): TTTSEngineList;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSNewObject;
  try
    raw := CallRaw(TTS_API_LIST_ENGINES, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSParseEngineList(root, raw);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.ListVoices(const Engine: string; TimeoutMs: uint64): TTTSVoiceList;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSBuildListVoicesRequest(Engine, NextSeq);
  try
    raw := CallRaw(TTS_API_LIST_VOICES, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSParseVoiceList(root, raw);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.Synthesize(const Text: TPascalString; const Engine: string;
  const Voice: string; Speed: Double; const OutPath: string;
  TimeoutMs: uint64): TTTSSynthResult;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
  t0: UInt64;
  wall: Double;
begin
  t0 := NowMs64;
  req := TTSBuildSynthRequest(Text, Engine, Voice, Speed, OutPath, NextSeq);
  try
    raw := CallRaw(TTS_API_SYNTHESIZE, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  wall := Double(NowMs64 - t0);
  root := TTSParseText(raw);
  try
    Result := TTSParseSynth(root, wall, raw);
    if (not Result.Ok) and (Result.ErrorCode = '') then
      TTTSErrorFromRaw(raw, Result.ErrorCode, Result.ErrorMessage);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.Bye(const Reason: string; TimeoutMs: uint64): Boolean;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSNewObject;
  try
    if Reason <> '' then
      TTSSetS(req, 'reason', Reason);
    raw := CallRaw('tts.bye', req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSEnvelopeOk(root);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.ShutdownService(const Reason: string; TimeoutMs: uint64): Boolean;
var
  req: TZ_JsonObject;
  raw: TPascalString;
  root: TZ_JsonObject;
begin
  req := TTSNewObject;
  try
    if Reason <> '' then
      TTSSetS(req, 'reason', Reason);
    raw := CallRaw(TTS_API_SHUTDOWN, req, TimeoutMs);
  finally
    DisposeObject(req);
  end;
  root := TTSParseText(raw);
  try
    Result := TTSEnvelopeOk(root);
  finally
    if root <> nil then
      DisposeObject(root);
  end;
end;

function TTTSClient.Shutdown: Boolean;
begin
  Result := ShutdownService('');
end;

end.

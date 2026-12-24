unit TTS.Types;
{ ============================================================================
  TTS.Types - value types shared by every unit of the TTS Pascal interface.

  Records are plain values; nothing here knows about LingoFuse, JSON or a GUI,
  so the unit compiles unchanged under Delphi and FPC/Lazarus.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UPascalStrings;

const
  { Default LingoFuse address published by tts_lf_service.py. }
  TTS_DEFAULT_ENDPOINT = 'ipc:tts';
  TTS_SERVICE_APP_NAME = 'TTS';
  TTS_PROTOCOL_VERSION = 1;
  TTS_SERVICE_VERSION  = '0.1.0';

  { API names (the App "TTS" registers exactly these). }
  TTS_API_INFO          = 'tts.info';
  TTS_API_HEALTH        = 'tts.health';
  TTS_API_LIST_ENGINES  = 'tts.list_engines';
  TTS_API_LIST_VOICES   = 'tts.list_voices';
  TTS_API_SYNTHESIZE    = 'tts.synthesize';
  TTS_API_PING          = 'tts.ping';
  TTS_API_BYE           = 'tts.bye';
  TTS_API_SHUTDOWN      = 'tts.shutdown';

  { Suggested client-side timeouts. }
  TTS_TIMEOUT_FAST_MS   = 15000;
  TTS_TIMEOUT_INFO_MS   = 15000;
  TTS_TIMEOUT_SYNTH_MS  = 300000;
  TTS_TIMEOUT_STARTUP_MS = 90000;

type
  TTTSStringArray = array of TPascalString;

  { One entry of tts.list_engines. }
  TTTSEngineInfo = record
    Id: TPascalString;
    Title: TPascalString;
    Upstream: TPascalString;
    License: TPascalString;
    Device: TPascalString;
    Status: TPascalString;        // ready / stopped / disabled / python_missing / model_incomplete
    DefaultVoice: TPascalString;
    Notes: TPascalString;
    Languages: TTTSStringArray;
    Enabled: Boolean;
    PythonOk: Boolean;
    ModelOk: Boolean;
    Running: Boolean;
    VoiceCount: Integer;
    function Summary: TPascalString;
  end;

  TTTSEngineList = record
    Ok: Boolean;
    DefaultEngine: TPascalString;
    Engines: array of TTTSEngineInfo;
    ErrorCode: TPascalString;
    ErrorMessage: TPascalString;
    RawJSON: TPascalString;
    function Count: Integer;
    function IndexOf(const EngineId: string): Integer;
    function StatusOf(const EngineId: string): TPascalString;
  end;

  { tts.info / tts.health summary. }
  TTTSServiceInfo = record
    Ok: Boolean;
    Service: TPascalString;
    Version: TPascalString;
    Protocol: Integer;
    App: TPascalString;
    DefaultEngine: TPascalString;
    OutDir: TPascalString;
    Endpoint: TPascalString;
    EnginesTotal: Integer;
    SynthCount: Integer;
    FailCount: Integer;
    UptimeS: Double;
    EngineIds: TTTSStringArray;
    EngineStatuses: TTTSStringArray;
    EngineTitles: TTTSStringArray;
    ErrorCode: TPascalString;
    ErrorMessage: TPascalString;
    RawJSON: TPascalString;
    function ReadyCount: Integer;
    function Summary: TPascalString;
  end;

  TTTSVoiceInfo = record
    Id: TPascalString;
    Name: TPascalString;
  end;

  TTTSVoiceList = record
    Ok: Boolean;
    Engine: TPascalString;
    DefaultVoice: TPascalString;
    Count: Integer;
    Voices: array of TTTSVoiceInfo;
    ErrorCode: TPascalString;
    ErrorMessage: TPascalString;
    RawJSON: TPascalString;
  end;

  { One tts.synthesize call. Ok=False carries ErrorCode/ErrorMessage. }
  TTTSSynthResult = record
    Ok: Boolean;
    AudioPath: TPascalString;
    Engine: TPascalString;
    Voice: TPascalString;
    SampleRate: Integer;
    TextChars: Integer;
    FileBytes: Int64;
    SpeakerId: Integer;
    DurationS: Double;
    SynthS: Double;
    Rtf: Double;
    WallMs: Double;
    Speed: Double;
    ErrorCode: TPascalString;
    ErrorMessage: TPascalString;
    RawJSON: TPascalString;
    function Summary: TPascalString;
  end;

implementation

function TTTSEngineInfo.Summary: TPascalString;
begin
  Result := Id + '  [' + Status + ']';
  if Title <> '' then
    Result := Result + '  ' + Title;
  if DefaultVoice <> '' then
    Result := Result + '  voice=' + DefaultVoice;
end;

function TTTSEngineList.Count: Integer;
begin
  Result := Length(Engines);
end;

function TTTSEngineList.IndexOf(const EngineId: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(Engines) do
    if SameText(string(Engines[i].Id), EngineId) then
      Exit(i);
end;

function TTTSEngineList.StatusOf(const EngineId: string): TPascalString;
var
  i: Integer;
begin
  i := IndexOf(EngineId);
  if i >= 0 then
    Result := Engines[i].Status
  else
    Result := 'unknown';
end;

function TTTSServiceInfo.ReadyCount: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(EngineStatuses) do
    if EngineStatuses[i] = 'ready' then
      Inc(Result);
end;

function TTTSServiceInfo.Summary: TPascalString;
var
  i: Integer;
begin
  if not Ok then
    begin
      Result := 'INFO FAILED: ' + ErrorCode + ': ' + ErrorMessage;
      Exit;
    end;
  Result := 'zTTS-VoxCPM2 ' + Version + '  app=' + App + '  default=' + DefaultEngine +
    '  engines=' + IntToStr(EnginesTotal) + '  ready=' + IntToStr(ReadyCount) +
    '  synth=' + IntToStr(SynthCount) + '  fail=' + IntToStr(FailCount);
  if Length(EngineIds) > 0 then
    begin
      Result := Result + '  [';
      for i := 0 to High(EngineIds) do
        begin
          if i > 0 then Result := Result + ', ';
          Result := Result + EngineIds[i] + ':' + EngineStatuses[i];
        end;
      Result := Result + ']';
    end;
end;

function TTTSSynthResult.Summary: TPascalString;
begin
  if not Ok then
    begin
      Result := 'FAILED: ' + ErrorCode + ': ' + ErrorMessage;
      Exit;
    end;
  Result := '[' + Engine + ' voice=' + Voice + '] ' + AudioPath +
    '  ' + FormatFloat('0.00', DurationS) + 's @' + IntToStr(SampleRate) + 'Hz' +
    '  synth=' + FormatFloat('0.00', SynthS) + 's rtf=' + FormatFloat('0.00', Rtf) +
    '  file=' + IntToStr(FileBytes) + 'B';
end;

end.
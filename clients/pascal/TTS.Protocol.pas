unit TTS.Protocol;
{ ============================================================================
  TTS.Protocol - request builders and response parsers for the zTTS-VoxCPM2 v1 JSON
  envelope (tts_lf_service.py, App "TTS", protocol v1).

  Envelope (JSON objects, shown here without braces):
      success  ok=true, v=1, api, data, meta
      failure  ok=false, v=1, api, error.code, error.message, meta
  Parsers never raise: a malformed payload fills Ok=False with an error text.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Json, Z.UnicodeMixedLib, Z.ListEngine,
  TTS.Types, TTS.Json;

function TTSWrapRequest(const Params: TZ_JsonObject; Seq: Integer = 0): TZ_JsonObject;
function TTSBuildSynthRequest(const Text: TPascalString; const Engine: string = 'kokoro';
  const Voice: string = ''; Speed: Double = 1.0; const OutPath: string = '';
  Seq: Integer = 0): TZ_JsonObject;
function TTSBuildListVoicesRequest(const Engine: string; Seq: Integer = 0): TZ_JsonObject;

function TTSEnvelopeOk(root: TZ_JsonObject): Boolean;
procedure TTSReadError(root: TZ_JsonObject; out Code, Msg: TPascalString);
procedure TTTSErrorFromRaw(const Raw: TPascalString; out Code, Msg: TPascalString);

function TTSParseInfo(root: TZ_JsonObject; const Raw: TPascalString): TTTSServiceInfo;
function TTSParseEngineList(root: TZ_JsonObject; const Raw: TPascalString): TTTSEngineList;
function TTSParseVoiceList(root: TZ_JsonObject; const Raw: TPascalString): TTTSVoiceList;
function TTSParseSynth(root: TZ_JsonObject; WallMs: Double; const Raw: TPascalString): TTTSSynthResult;

implementation

{ ---------------------------------------------------------------- builders }

function TTSWrapRequest(const Params: TZ_JsonObject; Seq: Integer): TZ_JsonObject;
var
  inner: TZ_JsonString;
  dataObj: TZ_JsonObject;
begin
  Result := TZ_JsonObject.Create;
  Result.I['v'] := TTS_PROTOCOL_VERSION;
  Result.I['seq'] := Seq;
  if Params = nil then
    Exit;
  inner := Params.ToJSONString(False);
  dataObj := Result.O['data'];
  dataObj.ParseText(inner, True);
end;

function TTSBuildSynthRequest(const Text: TPascalString; const Engine: string;
  const Voice: string; Speed: Double; const OutPath: string; Seq: Integer): TZ_JsonObject;
var
  params: TZ_JsonObject;
begin
  params := TZ_JsonObject.Create;
  try
    TTSSetS(params, 'text', Text);
    TTSSetS(params, 'engine', Engine);
    if Voice <> '' then
      TTSSetS(params, 'voice', Voice);
    TTSSetF(params, 'speed', Speed);
    if OutPath <> '' then
      TTSSetS(params, 'out', OutPath);
    Result := TTSWrapRequest(params, Seq);
  finally
    DisposeObject(params);
  end;
end;

function TTSBuildListVoicesRequest(const Engine: string; Seq: Integer): TZ_JsonObject;
var
  params: TZ_JsonObject;
begin
  params := TZ_JsonObject.Create;
  try
    if Engine <> '' then
      TTSSetS(params, 'engine', Engine);
    Result := TTSWrapRequest(params, Seq);
  finally
    DisposeObject(params);
  end;
end;

{ ---------------------------------------------------------------- envelope }

function TTSEnvelopeOk(root: TZ_JsonObject): Boolean;
begin
  Result := (root <> nil) and TTSGetB(root, 'ok', False);
end;

procedure TTSReadError(root: TZ_JsonObject; out Code, Msg: TPascalString);
var
  err: TZ_JsonObject;
begin
  Code := '';
  Msg := '';
  if root = nil then
    Exit;
  err := TTSObj(root, 'error');
  if err <> nil then
    begin
      Code := TTSGetS(err, 'code');
      Msg := TTSGetS(err, 'message');
    end
  else
    Msg := TTSGetS(root, 'message');
end;

procedure TTTSErrorFromRaw(const Raw: TPascalString; out Code, Msg: TPascalString);
begin
  Code := '';
  Msg := '';
  if Raw = '' then
    begin
      Code := 'NO_RESPONSE';
      Msg := 'service returned an empty response';
      Exit;
    end;
  Msg := Raw;
end;

{ ---------------------------------------------------------------- parsers }

function TTSParseInfo(root: TZ_JsonObject; const Raw: TPascalString): TTTSServiceInfo;
var
  data, engObj: TZ_JsonObject;
  arr: TZ_JsonArray;
  i, n: Integer;
  child: TZ_JsonObject;
  id: TPascalString;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.RawJSON := Raw;
  if root = nil then
    begin
      Result.ErrorCode := 'BAD_RESPONSE';
      Result.ErrorMessage := 'response is not valid JSON';
      Exit;
    end;
  Result.Ok := TTSEnvelopeOk(root);
  if not Result.Ok then
    begin
      TTSReadError(root, Result.ErrorCode, Result.ErrorMessage);
      Exit;
    end;
  data := TTSObj(root, 'data');
  if data = nil then
    Exit;
  Result.Service := TTSGetS(data, 'service');
  Result.Version := TTSGetS(data, 'version');
  Result.Protocol := TTSGetI(data, 'protocol', 0);
  Result.App := TTSGetS(data, 'app');
  Result.DefaultEngine := TTSGetS(data, 'default_engine');
  Result.OutDir := TTSGetS(data, 'out_dir');
  Result.Endpoint := TTSGetS(data, 'endpoint');
  Result.EnginesTotal := TTSGetI(data, 'engines_total', 0);
  Result.SynthCount := TTSGetI(data, 'synth_count', 0);
  Result.FailCount := TTSGetI(data, 'fail_count', 0);
  Result.UptimeS := TTSGetF(data, 'uptime_s', 0);

  engObj := TTSObj(data, 'engines');
  if engObj <> nil then
    begin
      n := engObj.Count;
      SetLength(Result.EngineIds, n);
      SetLength(Result.EngineStatuses, n);
      SetLength(Result.EngineTitles, n);
      for i := 0 to n - 1 do
        begin
          id := TPascalString(engObj.Names[i]);
          Result.EngineIds[i] := id;
          child := nil;
          try
            child := engObj.O[string(engObj.Names[i])];
          except
            child := nil;
          end;
          if child <> nil then
            begin
              Result.EngineStatuses[i] := TTSGetS(child, 'status');
              Result.EngineTitles[i] := TTSGetS(child, 'title');
            end;
        end;
    end
  else
    begin
      arr := TTSArr(data, 'engines_ready');
      if arr <> nil then
        begin
          SetLength(Result.EngineIds, arr.Count);
          SetLength(Result.EngineStatuses, arr.Count);
          SetLength(Result.EngineTitles, arr.Count);
          for i := 0 to arr.Count - 1 do
            begin
              Result.EngineIds[i] := TPascalString(arr.S[i]);
              Result.EngineStatuses[i] := 'ready';
              Result.EngineTitles[i] := '';
            end;
        end;
    end;
end;

function TTSParseEngineList(root: TZ_JsonObject; const Raw: TPascalString): TTTSEngineList;
var
  data: TZ_JsonObject;
  arr: TZ_JsonArray;
  i: Integer;
  item: TZ_JsonObject;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.RawJSON := Raw;
  if root = nil then
    begin
      Result.ErrorCode := 'BAD_RESPONSE';
      Result.ErrorMessage := 'response is not valid JSON';
      Exit;
    end;
  Result.Ok := TTSEnvelopeOk(root);
  if not Result.Ok then
    begin
      TTSReadError(root, Result.ErrorCode, Result.ErrorMessage);
      Exit;
    end;
  data := TTSObj(root, 'data');
  if data = nil then
    Exit;
  Result.DefaultEngine := TTSGetS(data, 'default');
  arr := TTSArr(data, 'engines');
  if arr = nil then
    Exit;
  SetLength(Result.Engines, arr.Count);
  for i := 0 to arr.Count - 1 do
    begin
      item := nil;
      try
        if arr.O[i] <> nil then
          item := arr.O[i];
      except
        item := nil;
      end;
      if item = nil then
        Continue;
      Result.Engines[i].Id := TTSGetS(item, 'id');
      Result.Engines[i].Title := TTSGetS(item, 'title');
      Result.Engines[i].Upstream := TTSGetS(item, 'upstream');
      Result.Engines[i].License := TTSGetS(item, 'license');
      Result.Engines[i].Device := TTSGetS(item, 'device');
      Result.Engines[i].Status := TTSGetS(item, 'status');
      Result.Engines[i].DefaultVoice := TTSGetS(item, 'default_voice');
      Result.Engines[i].Notes := TTSGetS(item, 'notes');
      Result.Engines[i].Enabled := TTSGetB(item, 'enabled', False);
      Result.Engines[i].PythonOk := TTSGetB(item, 'python_ok', False);
      Result.Engines[i].ModelOk := TTSGetB(item, 'model_ok', False);
      Result.Engines[i].Running := TTSGetB(item, 'running', False);
      Result.Engines[i].VoiceCount := TTSGetI(item, 'voice_count', 0);
      Result.Engines[i].Languages := TTSGetStrArray(item, 'languages');
    end;
end;

function TTSParseVoiceList(root: TZ_JsonObject; const Raw: TPascalString): TTTSVoiceList;
var
  data: TZ_JsonObject;
  arr: TZ_JsonArray;
  i: Integer;
  item: TZ_JsonObject;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.RawJSON := Raw;
  if root = nil then
    begin
      Result.ErrorCode := 'BAD_RESPONSE';
      Result.ErrorMessage := 'response is not valid JSON';
      Exit;
    end;
  Result.Ok := TTSEnvelopeOk(root);
  if not Result.Ok then
    begin
      TTSReadError(root, Result.ErrorCode, Result.ErrorMessage);
      Exit;
    end;
  data := TTSObj(root, 'data');
  if data = nil then
    Exit;
  Result.Engine := TTSGetS(data, 'engine');
  Result.DefaultVoice := TTSGetS(data, 'default');
  Result.Count := TTSGetI(data, 'count', 0);
  arr := TTSArr(data, 'voices');
  if arr <> nil then
    begin
      SetLength(Result.Voices, arr.Count);
      for i := 0 to arr.Count - 1 do
        begin
          item := nil;
          try
            item := arr.O[i];
          except
            item := nil;
          end;
          if item = nil then
            Continue;
          Result.Voices[i].Id := TTSGetS(item, 'id');
          Result.Voices[i].Name := TTSGetS(item, 'name');
        end;
    end;
end;

function TTSParseSynth(root: TZ_JsonObject; WallMs: Double; const Raw: TPascalString): TTTSSynthResult;
var
  data: TZ_JsonObject;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.RawJSON := Raw;
  Result.WallMs := WallMs;
  if root = nil then
    begin
      Result.ErrorCode := 'BAD_RESPONSE';
      Result.ErrorMessage := 'response is not valid JSON';
      Exit;
    end;
  Result.Ok := TTSEnvelopeOk(root);
  if not Result.Ok then
    begin
      TTSReadError(root, Result.ErrorCode, Result.ErrorMessage);
      Exit;
    end;
  data := TTSObj(root, 'data');
  if data = nil then
    Exit;
  Result.AudioPath := TTSGetS(data, 'audio_path');
  Result.Engine := TTSGetS(data, 'engine');
  Result.Voice := TTSGetS(data, 'voice');
  Result.SampleRate := TTSGetI(data, 'sample_rate', 0);
  Result.TextChars := TTSGetI(data, 'text_chars', 0);
  Result.FileBytes := TTSGetI64(data, 'file_bytes', 0);
  Result.SpeakerId := TTSGetI(data, 'speaker_id', 0);
  Result.DurationS := TTSGetF(data, 'duration_s', 0);
  Result.SynthS := TTSGetF(data, 'synth_s', 0);
  Result.Rtf := TTSGetF(data, 'rtf', 0);
  Result.Speed := TTSGetF(data, 'speed', 1.0);
  if TTSGetF(data, 'wall_ms', 0) > 0 then
    Result.WallMs := TTSGetF(data, 'wall_ms', WallMs);
end;

end.
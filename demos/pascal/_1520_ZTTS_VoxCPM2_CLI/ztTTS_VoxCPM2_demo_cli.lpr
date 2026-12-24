program tts_demo_cli;
{ ============================================================================
  _1520_ZTTS_VoxCPM2_CLI - console self-test for the zTTS-VoxCPM2 single-engine service (App "TTS").

  Usage:
    _1520_ZTTS_VoxCPM2_CLI.exe --auto                 run the 10-check single-engine self test (default)
    _1520_ZTTS_VoxCPM2_CLI.exe --synth --engine=voxcpm2 --text="Hello"
    options: --endpoint=ipc:tts  --keep-service (do not stop a service we start)

  Writes Binary\_1520_ZTTS_VoxCPM2_CLI_result.json and Binary\_1520_ZTTS_VoxCPM2_CLI_run.log.
  Exit code 0 when all checks pass.
  ============================================================================ }
{$mode delphi}{$H+}

uses
  SysUtils, Classes,
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Json, Z.UnicodeMixedLib, Z.ListEngine,
  TTS.Types, TTS.Json, TTS.Protocol, TTS.Client, TTS.Service.Manager;

type
  TCheck = record
    Name: TPascalString;
    Detail: TPascalString;
    Ok: Boolean;
  end;

var
  Checks: array of TCheck;
  SynthJson: array of TPascalString;
  PassedCount, TotalCount: Integer;
  RunLog: TPascalString;
  ExeDir: string;

procedure SaveUtf8(const Path: string; const Content: TPascalString);
var
  b: TBytes;
  fs: TFileStream;
begin
  b := Content.Bytes;
  fs := TFileStream.Create(Path, fmCreate);
  try
    if Length(b) > 0 then
      fs.WriteBuffer(b[0], Length(b));
  finally
    fs.Free;
  end;
end;

function U8(const S: TPascalString): RawByteString;
var
  b: TBytes;
begin
  b := S.Bytes;
  Result := '';
  if Length(b) > 0 then
    begin
      SetLength(Result, Length(b));
      Move(b[0], Result[1], Length(b));
    end;
end;

procedure Say(const S: TPascalString);
begin
  WriteLn(U8(S));
end;

procedure LogLine(const S: TPascalString);
begin
  RunLog := RunLog + S + #13#10;
  Say(S);
end;

function JStr(const S: TPascalString): TPascalString;
var
  b: TBytes;
  r: RawByteString;
  i: Integer;
  ch: Byte;
  outBytes: TBytes;
begin
  b := S.Bytes;
  r := '"';
  for i := 0 to High(b) do
    begin
      ch := b[i];
      if ch = 0 then
        Continue;
      if ch = 34 then
        r := r + '\"'
      else if ch = 92 then
        r := r + '\\'
      else if ch < 32 then
        r := r + '\u00' + LowerCase(IntToHex(ch, 2))
      else
        r := r + AnsiChar(ch);
    end;
  r := r + '"';
  Result := '';
  SetLength(outBytes, Length(r));
  if Length(r) > 0 then
    Move(r[1], outBytes[0], Length(r));
  Result.Bytes := outBytes;
end;

procedure AddCheck(const Name: string; Ok: Boolean; const Detail: TPascalString);
var
  n: Integer;
begin
  n := Length(Checks);
  SetLength(Checks, n + 1);
  Checks[n].Name := Name;
  Checks[n].Ok := Ok;
  Checks[n].Detail := Detail;
  Inc(TotalCount);
  if Ok then
    Inc(PassedCount);
  if Ok then
    LogLine('[PASS] ' + TPascalString(Name) + ' - ' + Detail)
  else
    LogLine('[FAIL] ' + TPascalString(Name) + ' - ' + Detail);
end;

function SynthSNip(const r: TTTSSynthResult): TPascalString;
begin
  Result := '{"ok":' + BoolToStr(r.Ok, 'true', 'false') +
    ',"engine":' + JStr(r.Engine) +
    ',"voice":' + JStr(r.Voice) +
    ',"audio_path":' + JStr(r.AudioPath) +
    ',"sample_rate":' + IntToStr(r.SampleRate) +
    ',"duration_s":' + FormatFloat('0.000', r.DurationS) +
    ',"synth_s":' + FormatFloat('0.000', r.SynthS) +
    ',"rtf":' + FormatFloat('0.000', r.Rtf) +
    ',"wall_ms":' + FormatFloat('0.0', r.WallMs) +
    ',"file_bytes":' + IntToStr(r.FileBytes) +
    ',"error_code":' + JStr(r.ErrorCode) +
    ',"error_message":' + JStr(r.ErrorMessage) + '}';
end;

function HasArg(const Prefix: string; out Value: string): Boolean;
var
  i: Integer;
  a: string;
begin
  Result := False;
  Value := '';
  for i := 1 to ParamCount do
    begin
      a := ParamStr(i);
      if Copy(a, 1, Length(Prefix)) = Prefix then
        begin
          Value := Copy(a, Length(Prefix) + 1, MaxInt);
          Exit(True);
        end;
    end;
end;

function HasFlag(const Flag: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 1 to ParamCount do
    if SameText(ParamStr(i), Flag) then
      Exit(True);
end;

procedure AppendSynthJson(const Item: TPascalString);
var
  n: Integer;
begin
  n := Length(SynthJson);
  SetLength(SynthJson, n + 1);
  SynthJson[n] := Item;
end;

function FileLooksLikeWav(const Path: TPascalString): Boolean;
var
  fs: TFileStream;
  hdr: array[0..11] of AnsiChar;
begin
  Result := False;
  if not FileExists(string(Path)) then
    Exit;
  try
    fs := TFileStream.Create(string(Path), fmOpenRead or fmShareDenyNone);
    try
      if fs.Size < 44 then
        Exit;
      fs.ReadBuffer(hdr[0], 12);
      Result := (hdr[0] = 'R') and (hdr[1] = 'I') and (hdr[2] = 'F') and (hdr[3] = 'F') and
        (hdr[8] = 'W') and (hdr[9] = 'A') and (hdr[10] = 'V') and (hdr[11] = 'E');
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function RunAuto(const Endpoint, OutText: string; KeepService: Boolean): Boolean;
var
  cfg: TTTSServiceConfig;
  mgr: TTTSServiceManager;
  client: TTTSClient;
  msg: TPascalString;
  info: TTTSServiceInfo;
  engines: TTTSEngineList;
  voices: TTTSVoiceList;
  r, rbad, rempty: TTTSSynthResult;
  i, readyCount: Integer;
  startedByUs: Boolean;
  outDir: string;
  p1, p2: string;
begin
  Result := False;
  cfg := TTSDefaultServiceConfig(ExeDir, Endpoint, ExeDir + '\tts_service_stdout.log');
  LogLine('demo exe dir: ' + TPascalString(ExeDir));
  LogLine('service config: python=' + TPascalString(cfg.PythonExe) + ' script=' + TPascalString(cfg.ScriptPath));
  LogLine('service search: ' + cfg.SearchNote);

  mgr := TTTSServiceManager.Create(cfg);
  client := TTTSClient.Create(Endpoint, TTS_SERVICE_APP_NAME);
  try
    // 1. service launched / attached
    if mgr.EnsureRunning(msg) then
      begin
        startedByUs := mgr.StartedByUs;
        AddCheck('service_ready', True, msg);
      end
    else
      begin
        startedByUs := False;
        AddCheck('service_ready', False, msg);
        Exit;
      end;

    // 2. connect + wait for the info API
    AddCheck('client_connect', client.Connect and client.WaitForApi(TTS_API_INFO, 15000),
      'endpoint=' + TPascalString(Endpoint));

    // 3. tts.info
    info := client.Info;
    outDir := string(info.OutDir);
    AddCheck('info', info.Ok and (info.EnginesTotal >= 1),
      info.Summary);

    // 4. tts.list_engines
    engines := client.ListEngines;
    AddCheck('list_engines', engines.Ok and (engines.Count >= 1),
      'count=' + TPascalString(IntToStr(engines.Count)) + ' default=' + engines.DefaultEngine +
      ' voxcpm2=' + engines.StatusOf('voxcpm2'));

    // 5. tts.list_voices(voxcpm2)
    voices := client.ListVoices('voxcpm2');
    AddCheck('list_voices_voxcpm2', voices.Ok and (voices.Count >= 1),
      'count=' + TPascalString(IntToStr(voices.Count)) + ' default=' + voices.DefaultVoice);

    // 6. synthesize with voxcpm2
    if outDir = '' then
      outDir := ExeDir;
    p1 := outDir + '\pascal_voxcpm2_demo.wav';
    r := client.Synthesize(TPascalString(OutText), 'voxcpm2', '', 1.0, p1);
    AppendSynthJson(SynthSNip(r));
    AddCheck('synth_voxcpm2', r.Ok and FileLooksLikeWav(r.AudioPath) and (r.FileBytes > 8000) and (r.DurationS > 0.5),
      r.Summary);


    // 7. unknown engine -> UNKNOWN_ENGINE envelope error
    rbad := client.Synthesize(TPascalString('test'), 'no_such_engine', '', 1.0, '');
    AddCheck('error_unknown_engine', (not rbad.Ok) and (rbad.ErrorCode = 'UNKNOWN_ENGINE'),
      'code=' + rbad.ErrorCode + ' msg=' + rbad.ErrorMessage);

    // 8. empty text -> TEXT_EMPTY envelope error
    rempty := client.Synthesize(TPascalString('   '), 'voxcpm2', '', 1.0, '');
    AddCheck('error_empty_text', (not rempty.Ok) and (rempty.ErrorCode = 'TEXT_EMPTY'),
      'code=' + rempty.ErrorCode + ' msg=' + rempty.ErrorMessage);

    // 9. worker loaded after the synth call
    engines := client.ListEngines;
    readyCount := 0;
    for i := 0 to engines.Count - 1 do
      if engines.Engines[i].Status = 'ready' then
        Inc(readyCount);
    AddCheck('workers_ready', engines.StatusOf('voxcpm2') = 'ready',
      'voxcpm2=' + engines.StatusOf('voxcpm2') +
      ' ready_total=' + TPascalString(IntToStr(readyCount)));

    // stop the service we launched (unless --keep-service)
    if startedByUs and (not KeepService) then
      begin
        AddCheck('service_stopped', mgr.StopService(15000), mgr.LastMessage);
      end
    else
      LogLine('service left running (attached or --keep-service)');

    Result := (PassedCount = TotalCount);
  finally
    client.Disconnect;
    client.Free;
    mgr.Free;
  end;
end;

function RunSingleSynth(const Endpoint, Engine, Voice, Text, OutPath: string): Boolean;
var
  client: TTTSClient;
  r: TTTSSynthResult;
begin
  client := TTTSClient.Create(Endpoint, TTS_SERVICE_APP_NAME);
  try
    if not client.WaitForApi(TTS_API_INFO, 3000) then
      begin
        LogLine('service not reachable at ' + TPascalString(Endpoint));
        Exit(False);
      end;
    r := client.Synthesize(TPascalString(Text), Engine, Voice, 1.0, OutPath);
    AppendSynthJson(SynthSNip(r));
    LogLine(r.Summary);
    Result := r.Ok and FileLooksLikeWav(r.AudioPath);
  finally
    client.Disconnect;
    client.Free;
  end;
end;

var
  Endpoint, Engine, Voice, Text, OutPath, v: string;
  AutoMode, SingleMode, KeepService: Boolean;
  ok: Boolean;
  resultJson: TPascalString;
  i: Integer;
  stamp: string;
begin
{$IFDEF MSWINDOWS}
  SetConsoleOutputCP(65001);
{$ENDIF}
  ExeDir := ExtractFileDir(ParamStr(0));
  if not HasArg('--endpoint=', Endpoint) or (Endpoint = '') then
    Endpoint := TTS_DEFAULT_ENDPOINT;
  if not HasArg('--engine=', Engine) then
    Engine := 'voxcpm2';
  if not HasArg('--voice=', Voice) then
    Voice := '';
  if not HasArg('--text=', Text) or (Text = '') then
    Text := 'Hello, this is the Pascal-to-LingoFuse synthesis test for the zTTS-VoxCPM2 single-backend speech service.';
  if not HasArg('--out=', OutPath) then
    OutPath := '';
  SingleMode := HasFlag('--synth');
  KeepService := HasFlag('--keep-service');

  if SingleMode then
    ok := RunSingleSynth(Endpoint, Engine, Voice, Text, OutPath)
  else
    ok := RunAuto(Endpoint, Text, KeepService);

  stamp := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
  resultJson := '{"demo":' + JStr('_1520_ZTTS_VoxCPM2_CLI') +
    ',"time":' + JStr(TPascalString(stamp)) +
    ',"endpoint":' + JStr(TPascalString(Endpoint)) +
    ',"passed":' + TPascalString(IntToStr(PassedCount)) +
    ',"total":' + TPascalString(IntToStr(TotalCount)) +
    ',"ok":' + TPascalString(BoolToStr(ok, 'true', 'false')) +
    ',"checks":[';
  for i := 0 to High(Checks) do
    begin
      if i > 0 then
        resultJson := resultJson + ',';
      resultJson := resultJson + '{"name":' + JStr(Checks[i].Name) +
        ',"ok":' + TPascalString(BoolToStr(Checks[i].Ok, 'true', 'false')) +
        ',"detail":' + JStr(Checks[i].Detail) + '}';
    end;
  resultJson := resultJson + '],"synth":[';
  for i := 0 to High(SynthJson) do
    begin
      if i > 0 then
        resultJson := resultJson + ',';
      resultJson := resultJson + SynthJson[i];
    end;
  resultJson := resultJson + ']}' + #13#10;

  try
    SaveUtf8(ExeDir + '\_1520_ZTTS_VoxCPM2_CLI_result.json', resultJson);
    SaveUtf8(ExeDir + '\_1520_ZTTS_VoxCPM2_CLI_run.log', RunLog);
  except
    on E: Exception do
      Say('cannot write result files: ' + TPascalString(E.Message));
  end;

  Say('');
  if SingleMode then
    Say('RESULT: ' + BoolToStr(ok, 'PASS', 'FAIL'))
  else
    Say(TPascalString(Format('RESULT: %d/%d PASS', [PassedCount, TotalCount])));
  if ok then
    ExitCode := 0
  else
    ExitCode := 1;
end.
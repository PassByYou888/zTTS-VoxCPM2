unit TTS.Facade;
{ ============================================================================
  TTS.Facade - one-call facade for application developers.

  Hides the LingoFuse mesh, service-manager lookup and JSON envelopes behind a
  single object:

      F := TTTSFacade.Create;                       // auto-starts if needed
      try
        if F.EnsureReady(Msg) then
          R := F.Speak('Give ideas a voice', 'kokoro');
      finally
        F.Free;                                     // Bye + optional stop
      end;

  All methods are non-throwing.  Set AutoStop=True when the facade owns the
  service process (e.g. a standalone utility); leave it False when attaching
  to a shared service that should stay alive.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Z.Core, Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager;

type
  TTTSSpeakOptions = record
    Engine: string;
    Voice: string;
    Speed: Double;
    OutPath: string;
  end;

  TTTSFacade = class
  private
    FEndpoint: string;
    FBaseDir: string;
    FLogFile: string;
    FAutoStart: Boolean;
    FAutoStop: Boolean;
    FManager: TTTSServiceManager;
    FClient: TTTSClient;
    FLastError: string;
    FReady: Boolean;
    FDefaultEngine: string;
    FDefaultVoice: string;
  public
    constructor Create(const AEndpoint: string = TTS_DEFAULT_ENDPOINT;
      AAutoStart: Boolean = True; AAutoStop: Boolean = False;
      const ABaseDir: string = ''; const ALogFile: string = '');
    destructor Destroy; override;

    function EnsureReady(out Msg: string): Boolean;
    function Info: TTTSServiceInfo;
    function Engines: TTTSEngineList;
    function Voices(const Engine: string = ''): TTTSVoiceList;
    function Speak(const Text: string; const Engine: string = '';
      const Voice: string = ''; Speed: Double = 1.0;
      const OutPath: string = ''): TTTSSynthResult;
    function SpeakOptions(const Text: string;
      const Opt: TTTSSpeakOptions): TTTSSynthResult;
    procedure Close;

    property LastError: string read FLastError;
    property Ready: Boolean read FReady;
    property Client: TTTSClient read FClient;
    property Manager: TTTSServiceManager read FManager;
  end;

function TTSDefaultSpeakOptions(const Engine: string = 'kokoro'): TTTSSpeakOptions;

implementation

function TTSDefaultSpeakOptions(const Engine: string): TTTSSpeakOptions;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Engine := Engine;
  Result.Voice := '';
  Result.Speed := 1.0;
  Result.OutPath := '';
end;

constructor TTTSFacade.Create(const AEndpoint: string; AAutoStart, AAutoStop: Boolean;
  const ABaseDir, ALogFile: string);
begin
  inherited Create;
  FEndpoint := AEndpoint;
  FAutoStart := AAutoStart;
  FAutoStop := AAutoStop;
  FBaseDir := ABaseDir;
  FLogFile := ALogFile;
  FManager := nil;
  FClient := nil;
  FReady := False;
  FLastError := '';
  FDefaultEngine := 'kokoro';
  FDefaultVoice := '';
end;

destructor TTTSFacade.Destroy;
begin
  Close;
  if FClient <> nil then
    begin
      DisposeObject(FClient);
      FClient := nil;
    end;
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
  inherited Destroy;
end;

function TTTSFacade.EnsureReady(out Msg: string): Boolean;
var
  cfg: TTTSServiceConfig;
  pm: TPascalString;
  info: TTTSServiceInfo;
begin
  Result := False;
  Msg := '';
  if (FClient <> nil) and FClient.Connected and FReady then
    begin
      Msg := 'zTTS-VoxCPM2 ready (already connected)';
      Exit(True);
    end;
  if FManager = nil then
    begin
      cfg := TTSDefaultServiceConfig(FBaseDir, FEndpoint, FLogFile);
      FManager := TTTSServiceManager.Create(cfg);
    end;
  if FAutoStart then
    begin
      if not FManager.EnsureRunning(pm) then
        begin
          FLastError := string(pm.Text);
          if FLastError = '' then
            FLastError := 'cannot start zTTS-VoxCPM2 service';
          Msg := FLastError;
          Exit(False);
        end;
    end
  else
    begin
      if not FManager.Attach(pm) then
        begin
          FLastError := string(pm.Text);
          if FLastError = '' then
            FLastError := 'zTTS-VoxCPM2 service is not running at ' + FEndpoint;
          Msg := FLastError;
          Exit(False);
        end;
    end;
  if FClient = nil then
    FClient := TTTSClient.Create(FEndpoint, TTS_SERVICE_APP_NAME);
  if not FClient.Connect then
    begin
      FLastError := string(FClient.LastError.Text);
      if FLastError = '' then
        FLastError := 'cannot connect to ' + FEndpoint;
      Msg := FLastError;
      Exit(False);
    end;
  if not FClient.WaitForApi(TTS_API_INFO, 15000) then
    begin
      FLastError := 'tts.info did not answer within 15 s';
      Msg := FLastError;
      Exit(False);
    end;
  info := FClient.Info;
  if not info.Ok then
    begin
      FLastError := string(info.ErrorCode.Text) + ': ' + string(info.ErrorMessage.Text);
      Msg := FLastError;
      Exit(False);
    end;
  FDefaultEngine := string(info.DefaultEngine.Text);
  if FDefaultEngine = '' then
    FDefaultEngine := 'kokoro';
  FReady := True;
  FLastError := '';
  Msg := 'zTTS-VoxCPM2 ' + string(info.Version.Text) + ' ready at ' + FEndpoint +
    ' (engines=' + IntToStr(info.EnginesTotal) + ')';
  Result := True;
end;

function TTTSFacade.Info: TTTSServiceInfo;
begin
  FillChar(Result, SizeOf(Result), 0);
  if (FClient = nil) or (not FClient.Connected) then
    begin
      Result.ErrorCode := TPascalString('NOT_CONNECTED');
      Result.ErrorMessage := TPascalString('call EnsureReady first');
      Exit;
    end;
  Result := FClient.Info;
end;

function TTTSFacade.Engines: TTTSEngineList;
begin
  FillChar(Result, SizeOf(Result), 0);
  if (FClient = nil) or (not FClient.Connected) then
    begin
      Result.ErrorCode := TPascalString('NOT_CONNECTED');
      Result.ErrorMessage := TPascalString('call EnsureReady first');
      Exit;
    end;
  Result := FClient.ListEngines;
end;

function TTTSFacade.Voices(const Engine: string): TTTSVoiceList;
var
  eng: string;
begin
  FillChar(Result, SizeOf(Result), 0);
  if (FClient = nil) or (not FClient.Connected) then
    begin
      Result.ErrorCode := TPascalString('NOT_CONNECTED');
      Result.ErrorMessage := TPascalString('call EnsureReady first');
      Exit;
    end;
  eng := Engine;
  if eng = '' then
    eng := FDefaultEngine;
  Result := FClient.ListVoices(eng);
end;

function TTTSFacade.SpeakOptions(const Text: string;
  const Opt: TTTSSpeakOptions): TTTSSynthResult;
begin
  Result := Speak(Text, Opt.Engine, Opt.Voice, Opt.Speed, Opt.OutPath);
end;

function TTTSFacade.Speak(const Text, Engine, Voice: string; Speed: Double;
  const OutPath: string): TTTSSynthResult;
var
  msg, eng: string;
begin
  FillChar(Result, SizeOf(Result), 0);
  if not EnsureReady(msg) then
    begin
      Result.ErrorCode := TPascalString('NOT_READY');
      Result.ErrorMessage := TPascalString(msg);
      Exit;
    end;
  eng := Engine;
  if eng = '' then
    eng := FDefaultEngine;
  Result := FClient.Synthesize(TPascalString(Text), eng, Voice, Speed, OutPath);
end;

procedure TTTSFacade.Close;
begin
  FReady := False;
  if FClient <> nil then
    begin
      if FClient.Connected then
        try
          FClient.Bye('facade close', TTS_TIMEOUT_FAST_MS);
        except
        end;
      FClient.Disconnect;
    end;
  if FAutoStop and (FManager <> nil) and FManager.StartedByUs then
    FManager.StopService(15000);
end;

end.
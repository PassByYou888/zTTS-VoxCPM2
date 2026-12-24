unit ZTTSDiag.Form;
{ ============================================================================
  zTTS-VoxCPM2 Service Diagnostics - LCL 8-check self test.
  All visible controls, layout, fonts and event bindings live in
  Diag.Form.lfm; this unit only implements events, binding and business.
  ============================================================================ }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs,
  Clipbrd,
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager, TTSDemo.Kit, TTSGui.Core;

var
  GDemoExitCode: Integer = 1;

type
  TZTTSDiagForm = class(TForm)
    PnlHeader: TPanel;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblChecksCap: TLabel;
    MemoChecks: TMemo;
    ProgressBusy: TProgressBar;
    BtnRunChecks: TButton;
    BtnPing: TButton;
    BtnCopy: TButton;
    BtnFolder: TButton;
    LblStatus: TLabel;
    PnlRight: TPanel;
    LblServiceCap: TLabel;
    MemoService: TMemo;
    TimerPoll: TTimer;
  private
    FEndpoint: string;
    FManager: TTTSServiceManager;
    FInfo: TTTSServiceInfo;
    FEngines: TTTSEngineList;
    FVoices: TTTSVoiceList;
    FServiceMsg: string;
    FServiceReady: Boolean;
    FChecks: TTTSCheckArray;
    FPassed: Integer;
    FTotal: Integer;
    FLastResult: TTTSSynthResult;
    FLastPath: string;
    FLog: string;
    FInitDone: Boolean;
    FBusy: Boolean;
    FAuto: Boolean;
    FAutoPhase: Integer;
    FAutoTicks: Integer;
    FShotPath: string;
    FExitCode: Integer;
    published
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure TimerPollTimer(Sender: TObject);
    procedure BtnRunChecksClick(Sender: TObject);
    procedure BtnPingClick(Sender: TObject);
    procedure BtnCopyClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    private
    procedure AddCheck(const AName, ADetail: string; AOk: Boolean);
    procedure RenderChecks;
    procedure RunAllChecks(const AOutPath: string);
    procedure PingOnly;
    procedure FinishAuto;
    procedure AddLog(const S: string);
  public
  end;

implementation

{$R *.lfm}

const
  CEngineId = 'voxcpm2';
  CEngineTitle = 'VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS)';
  CRepoName = 'zTTS-VoxCPM2';
  CEngineShort = 'VoxCPM2';

procedure TZTTSDiagForm.FormCreate(Sender: TObject);
begin
  FEndpoint := CmdValue('endpoint', TTS_DEFAULT_ENDPOINT);
  FAuto := HasCmd('auto');
  FShotPath := CmdValue('shot', '');
  FExitCode := 1;
  FInitDone := False;
  FBusy := False;
  FServiceReady := False;
  FLastResult.Ok := False;
  FLog := '';
  FillChar(FInfo, SizeOf(FInfo), 0);
  FillChar(FEngines, SizeOf(FEngines), 0);
  FillChar(FVoices, SizeOf(FVoices), 0);
  MemoService.Clear;
  MemoChecks.Clear;
  LblStatus.Caption := '准备就绪：点击 [运行全部自检]。';
end;

procedure TZTTSDiagForm.FormShow(Sender: TObject);
begin
  if FAuto and (not FInitDone) then
    TimerPoll.Enabled := True;
end;

procedure TZTTSDiagForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  GDemoExitCode := FExitCode;
end;

procedure TZTTSDiagForm.FormDestroy(Sender: TObject);
begin
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSDiagForm.AddLog(const S: string);
begin
  FLog := FLog + FormatDateTime('hh:nn:ss', Now) + '  ' + S + #13#10;
end;

procedure TZTTSDiagForm.AddCheck(const AName, ADetail: string; AOk: Boolean);
begin
  SetLength(FChecks, Length(FChecks) + 1);
  FChecks[High(FChecks)].Name := AName;
  FChecks[High(FChecks)].Detail := ADetail;
  FChecks[High(FChecks)].Ok := AOk;
  AddLog('[check] ' + AName + ' ok=' + BoolWord(AOk) + ' ' + ADetail);
end;

procedure TZTTSDiagForm.RenderChecks;
var
  i: Integer;
  s: string;
begin
  FPassed := 0;
  FTotal := Length(FChecks);
  s := '';
  for i := 0 to High(FChecks) do
    begin
      if FChecks[i].Ok then
        begin
          Inc(FPassed);
          s := s + '[PASS] ' + FChecks[i].Name + #13#10 + '       ' + FChecks[i].Detail + #13#10;
        end
      else
        s := s + '[FAIL] ' + FChecks[i].Name + #13#10 + '       ' + FChecks[i].Detail + #13#10;
    end;
  s := s + #13#10 + Format('Summary: %d/%d PASS', [FPassed, FTotal]);
  MemoChecks.Text := s;
  if (FTotal > 0) and (FPassed >= FTotal) then
    begin
      LblStatus.Caption := Format('全部通过：%d/%d。', [FPassed, FTotal]);
      LblStatus.Font.Color := clGreen;
    end
  else
    begin
      LblStatus.Caption := Format('自检未全部通过：%d/%d。', [FPassed, FTotal]);
      LblStatus.Font.Color := clRed;
    end;
  AddLog(Format('summary %d/%d', [FPassed, FTotal]));
end;

procedure TZTTSDiagForm.RunAllChecks(const AOutPath: string);
var
  serviceOk, connectOk, pingOk, infoOk, engineOk, readyOk, voicesOk, synthOk: Boolean;
  C: TTTSClient;
  idx: Integer;
  voice, synthText, outp: string;
  r: TTTSSynthResult;
begin
  if FBusy then Exit;
  FBusy := True;
  BtnRunChecks.Enabled := False;
  ProgressBusy.Position := 10;
  SetLength(FChecks, 0);
  FLog := '';
  MemoChecks.Clear;
  MemoService.Clear;
  AddLog('running diagnostics for ' + CRepoName + ' engine=' + CEngineId);

  if FManager = nil then
    serviceOk := TTSEnsureService(GuiExeDir, FEndpoint, FManager, FServiceMsg)
  else
    begin
      serviceOk := True;
      FServiceMsg := 'service manager already active';
    end;
  FServiceReady := serviceOk;
  AddCheck('service_ready', FServiceMsg, serviceOk);
  if not serviceOk then
    begin
      if FManager <> nil then
        begin
          DisposeObject(FManager);
          FManager := nil;
        end;
      AddCheck('client_connect', 'skipped: service not ready', False);
      AddCheck('ping', 'skipped: service not ready', False);
      AddCheck('tts_info', 'skipped: service not ready', False);
      AddCheck('engine_present', 'skipped: service not ready', False);
      AddCheck('engine_ready', 'skipped: service not ready', False);
      AddCheck('list_voices', 'skipped: service not ready', False);
      AddCheck('synth_roundtrip', 'skipped: service not ready', False);
      RenderChecks;
      ProgressBusy.Position := 100;
      BtnRunChecks.Enabled := True;
      FBusy := False;
      WriteRunLog(TTSSideFile('_run.log'), FLog);
      Exit;
    end;

  C := TTTSClient.Create(FEndpoint, TTS_SERVICE_APP_NAME);
  try
    connectOk := C.Connect;
    AddCheck('client_connect', 'endpoint=' + FEndpoint, connectOk);
    if not connectOk then
      begin
        AddCheck('ping', 'skipped: not connected', False);
        AddCheck('tts_info', 'skipped: not connected', False);
        AddCheck('engine_present', 'skipped: not connected', False);
        AddCheck('engine_ready', 'skipped: not connected', False);
        AddCheck('list_voices', 'skipped: not connected', False);
        AddCheck('synth_roundtrip', 'skipped: not connected', False);
        RenderChecks;
        ProgressBusy.Position := 100;
        BtnRunChecks.Enabled := True;
        FBusy := False;
        Exit;
      end;
    try
      pingOk := C.Ping(TTS_TIMEOUT_FAST_MS);
      AddCheck('ping', 'tts.ping answered=' + BoolWord(pingOk), pingOk);

      FInfo := C.Info;
      infoOk := FInfo.Ok;
      AddCheck('tts_info', string(FInfo.Summary.Text), infoOk);
      if infoOk then
        MemoService.Text := ServiceInfoText(FInfo);

      FEngines := C.ListEngines;
      idx := FEngines.IndexOf(CEngineId);
      engineOk := FEngines.Ok and (idx >= 0);
      if idx >= 0 then
        AddCheck('engine_present', string(FEngines.Engines[idx].Summary.Text), engineOk)
      else
        AddCheck('engine_present', 'expected engine ' + CEngineId + ' not listed', False);
      FVoices := C.ListVoices(CEngineId, TTS_TIMEOUT_INFO_MS);
      voicesOk := FVoices.Ok and (FVoices.Count > 0);
      AddCheck('list_voices', Format('count=%d default=%s', [FVoices.Count, string(FVoices.DefaultVoice.Text)]), voicesOk);

      voice := '';
      if FVoices.Ok then
        voice := string(FVoices.DefaultVoice.Text);
      synthText := 'Diagnostics check for ' + CRepoName + '.';
      outp := AOutPath;
      if outp = '' then outp := TTSSideFile('_diag_manual.wav');
      r := C.Synthesize(TPascalString(synthText), CEngineId, voice, 1.0, outp);
      FLastResult := r;
      FLastPath := string(r.AudioPath.Text);
      synthOk := r.Ok and (FLastPath <> '') and FileExists(FLastPath);
      if r.Ok then
        AddCheck('synth_roundtrip', string(r.Summary.Text), synthOk)
      else
        AddCheck('synth_roundtrip', string(r.ErrorCode.Text) + ': ' + string(r.ErrorMessage.Text), False);

      { The engine may be lazy-loaded by the first synthesis; re-query after it. }
      FEngines := C.ListEngines;
      idx := FEngines.IndexOf(CEngineId);
      readyOk := FEngines.Ok and (idx >= 0) and (string(FEngines.Engines[idx].Status.Text) = 'ready');
      if idx >= 0 then
        AddCheck('engine_ready', 'status=' + string(FEngines.Engines[idx].Status.Text), readyOk)
      else
        AddCheck('engine_ready', 'engine missing', False);
      try
        TTSClientBye(C, 'diag checks', TTS_TIMEOUT_FAST_MS);
      except
      end;
    finally
      C.Disconnect;
    end;
  except
    on e: Exception do
      AddLog('check exception: ' + e.Message);
  end;
  C.Free;

  RenderChecks;
  ProgressBusy.Position := 100;
  BtnRunChecks.Enabled := True;
  FBusy := False;
  WriteRunLog(TTSSideFile('_run.log'), FLog);
end;

procedure TZTTSDiagForm.PingOnly;
var
  C: TTTSClient;
  ok: Boolean;
  msg: string;
begin
  if FBusy then Exit;
  if FManager = nil then
    begin
      if not TTSEnsureService(GuiExeDir, FEndpoint, FManager, FServiceMsg) then
        begin
          LblStatus.Caption := '服务未就绪：' + FServiceMsg;
          LblStatus.Font.Color := clRed;
          Exit;
        end;
    end;
  C := TTTSClient.Create(FEndpoint, TTS_SERVICE_APP_NAME);
  try
    ok := C.Connect and C.Ping(TTS_TIMEOUT_FAST_MS);
    if ok then
      begin
        msg := 'Pong: ' + FEndpoint + ' 服务在线';
        LblStatus.Caption := msg;
        LblStatus.Font.Color := clGreen;
      end
    else
      begin
        msg := 'Ping 失败：' + FEndpoint;
        LblStatus.Caption := msg;
        LblStatus.Font.Color := clRed;
      end;
    MemoService.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + msg);
    AddLog(msg);
    try
      if C.Connected then TTSClientBye(C, 'ping', TTS_TIMEOUT_FAST_MS);
    except
    end;
    C.Disconnect;
  finally
    C.Free;
  end;
end;

procedure TZTTSDiagForm.FinishAuto;
var
  shot, detail, extra, resFile, logFile: string;
  shotOk: Boolean;
  i: Integer;
begin
  if FAutoPhase = 9 then Exit;
  FAutoPhase := 9;
  TimerPoll.Enabled := False;
  shot := FShotPath;
  if shot = '' then shot := TTSSideFile('_screen.png');
  shotOk := TTSCaptureForm(Self, shot, detail);
  AddLog('screenshot=' + BoolWord(shotOk) + ' ' + shot + ' ' + detail);
  resFile := TTSSideFile('_result.json');
  logFile := TTSSideFile('_run.log');
  extra := '{"checks":[';
  for i := 0 to High(FChecks) do
    begin
      if i > 0 then extra := extra + ',';
      extra := extra + '{"name":"' + JsonEsc(FChecks[i].Name) + '","ok":' +
        BoolJson(FChecks[i].Ok) + ',"detail":"' + JsonEsc(FChecks[i].Detail) + '"}';
    end;
  extra := extra + ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'diagnostics', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    string(FLastResult.Voice.Text), 'Diagnostics check for ' + CRepoName + '.', FLastPath,
    extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FTotal >= 8) and (FPassed >= FTotal) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSDiagForm.TimerPollTimer(Sender: TObject);
begin
  if not FInitDone then
    begin
      FInitDone := True;
      if FAuto then
        begin
          FAutoPhase := 1;
          FAutoTicks := 0;
        end
      else
        begin
          TimerPoll.Enabled := False;
          Exit;
        end;
    end;
  if not FAuto then
    begin
      TimerPoll.Enabled := False;
      Exit;
    end;
  Inc(FAutoTicks);
  case FAutoPhase of
    1:
      if FAutoTicks >= 8 then
        begin
          FAutoTicks := 0;
          FAutoPhase := 2;
          RunAllChecks(TTSSideFile('_diag_auto.wav'));
          FAutoPhase := 3;
          FAutoTicks := 0;
        end;
    2:
      ;
    3:
      if FAutoTicks >= 12 then
        FinishAuto;
  end;
end;

procedure TZTTSDiagForm.BtnRunChecksClick(Sender: TObject);
begin
  RunAllChecks('');
end;

procedure TZTTSDiagForm.BtnPingClick(Sender: TObject);
begin
  PingOnly;
end;

procedure TZTTSDiagForm.BtnCopyClick(Sender: TObject);
begin
  try
    Clipboard.AsText := MemoChecks.Text + #13#10 + MemoService.Text;
    LblStatus.Caption := '诊断摘要已复制到剪贴板。';
    LblStatus.Font.Color := clGreen;
  except
    on e: Exception do
      begin
        LblStatus.Caption := '复制失败：' + e.Message;
        LblStatus.Font.Color := clRed;
      end;
  end;
end;

procedure TZTTSDiagForm.BtnFolderClick(Sender: TObject);
begin
  if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

end.
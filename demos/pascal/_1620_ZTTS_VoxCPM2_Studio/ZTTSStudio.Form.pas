unit ZTTSStudio.Form;
{ ============================================================================
  zTTS-VoxCPM2 Voice Studio - LCL single-engine synthesis workbench.
  All visible controls, layout, fonts and event bindings live in
  Studio.Form.lfm; this unit only implements events, binding and business.
  ============================================================================ }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs,
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager, TTSDemo.Kit, TTSGui.Core;

var
  GDemoExitCode: Integer = 1;

type
  TZTTSStudioForm = class(TForm)
    PnlHeader: TPanel;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblTextCap: TLabel;
    MemoText: TMemo;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    BtnLoadSample: TButton;
    BtnSynthesize: TButton;
    BtnPlay: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblStatus: TLabel;
    LblResultCap: TLabel;
    MemoResult: TMemo;
    PnlRight: TPanel;
    LblLogCap: TLabel;
    MemoLog: TMemo;
    TimerPoll: TTimer;
  private
    FEndpoint: string;
    FManager: TTTSServiceManager;
    FInfo: TTTSServiceInfo;
    FVoices: TTTSVoiceList;
    FVoiceIds: TStringList;
    FWorker: TTTSOneShotThread;
    FServiceReady: Boolean;
    FServiceMsg: string;
    FInitDone: Boolean;
    FBusy: Boolean;
    FAuto: Boolean;
    FAutoPhase: Integer;
    FAutoTicks: Integer;
    FSampleIndex: Integer;
    FLog: string;
    FShotPath: string;
    FExitCode: Integer;
    FLastResult: TTTSSynthResult;
    FLastPath: string;
    FLastText: string;
    FLastVoice: string;
    FPassed: Integer;
    FTotal: Integer;
    published
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure TimerPollTimer(Sender: TObject);
    procedure BtnLoadSampleClick(Sender: TObject);
    procedure BtnSynthesizeClick(Sender: TObject);
    procedure BtnPlayClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    procedure CmbVoiceChange(Sender: TObject);
    private
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    procedure StartSynth(const AOutPath: string);
    procedure PollWorker;
    procedure FinishAuto;
    function CurrentVoiceId: string;
    function CurrentSpeed: Double;
    function CurrentVoiceLabel: string;
    procedure AddLog(const S: string);
    procedure SetStatus(const S: string; AOk: Boolean);
  public
  end;

implementation

{$R *.lfm}

const
  CEngineId = 'voxcpm2';
  CEngineTitle = 'VoxCPM2 (OpenBMB, tokenizer-free end-to-end TTS)';
  CRepoName = 'zTTS-VoxCPM2';
  CEngineShort = 'VoxCPM2';
  CSamples: array[0..2] of string = (
    'Hello from VoxCPM2. This standalone demo speaks through the same LingoFuse protocol.',
    'Turn ideas into voice, and give every word a little warmth.',
    'The quick brown fox jumps over the lazy dog while the studio stays quiet.');

procedure TZTTSStudioForm.FormCreate(Sender: TObject);
begin
  FEndpoint := CmdValue('endpoint', TTS_DEFAULT_ENDPOINT);
  FAuto := HasCmd('auto');
  FShotPath := CmdValue('shot', '');
  FExitCode := 1;
  FInitDone := False;
  FBusy := False;
  FServiceReady := False;
  FSampleIndex := 0;
  FLastResult.Ok := False;
  FVoiceIds := TStringList.Create;
  FLog := '';
  MemoResult.Clear;
  MemoLog.Clear;
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  LblSpeedVal.Caption := '1.00x';
end;

procedure TZTTSStudioForm.FormShow(Sender: TObject);
begin
  if not FInitDone then
    TimerPoll.Enabled := True;
end;

procedure TZTTSStudioForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSStudioForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then
    FreeAndNil(FWorker);
  if FVoiceIds <> nil then
    FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSStudioForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
  MemoLog.Lines.Add(line);
end;

procedure TZTTSStudioForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then
    LblStatus.Font.Color := clGreen
  else
    LblStatus.Font.Color := clRed;
  AddLog(S);
end;

function TZTTSStudioForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSStudioForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

function TZTTSStudioForm.CurrentVoiceLabel: string;
begin
  if CmbVoice.ItemIndex >= 0 then
    Result := CmbVoice.Items[CmbVoice.ItemIndex]
  else
    Result := 'Automatic default voice';
end;

procedure TZTTSStudioForm.FillVoices(C: TTTSClient);
var
  i, defaultIdx: Integer;
  item: string;
begin
  FVoices := C.ListVoices(CEngineId);
  CmbVoice.Items.Clear;
  FVoiceIds.Clear;
  defaultIdx := 0;
  if FVoices.Ok and (FVoices.Count > 0) then
    begin
      for i := 0 to FVoices.Count - 1 do
        begin
          item := string(FVoices.Voices[i].Name.Text) + ' (' + string(FVoices.Voices[i].Id.Text) + ')';
          CmbVoice.Items.Add(item);
          FVoiceIds.Add(string(FVoices.Voices[i].Id.Text));
          if FVoices.Voices[i].Id = FVoices.DefaultVoice then
            defaultIdx := i;
        end;
      CmbVoice.ItemIndex := defaultIdx;
    end
  else
    begin
      CmbVoice.Items.Add('Automatic default voice');
      FVoiceIds.Add('');
      CmbVoice.ItemIndex := 0;
    end;
end;

procedure TZTTSStudioForm.InitService;
var
  C: TTTSClient;
  msg: string;
begin
  LblStatus.Caption := '正在查找或启动 ' + CRepoName + ' 服务...';
  LblStatus.Font.Color := clNavy;
  if not TTSEnsureService(GuiExeDir, FEndpoint, FManager, FServiceMsg) then
    begin
      FServiceReady := False;
      SetStatus('服务未就绪：' + FServiceMsg, False);
      ProgressBusy.Position := 0;
      Exit;
    end;
  C := TTTSClient.Create(FEndpoint, TTS_SERVICE_APP_NAME);
  try
    try
      if not C.Connect then
        begin
          FServiceReady := False;
          SetStatus('连接失败：' + string(C.LastError.Text), False);
          Exit;
        end;
      try
        FInfo := TTSServiceHealth(C);
        if not FInfo.Ok then
          FInfo := C.Info;
        if not FInfo.Ok then
          begin
            FServiceReady := False;
            SetStatus('服务信息读取失败：' + string(FInfo.ErrorMessage.Text), False);
            Exit;
          end;
        FillVoices(C);
        try
          TTSClientBye(C, 'studio init', TTS_TIMEOUT_FAST_MS);
        except
        end;
        FServiceReady := True;
        ProgressBusy.Position := 100;
        SetStatus('服务已就绪：' + FServiceMsg, True);
        AddLog('service ' + string(FInfo.Summary.Text));
        AddLog('voices ' + IntToStr(CmbVoice.Items.Count) + ', selected=' + CurrentVoiceLabel);
      finally
        C.Disconnect;
      end;
    except
      on e: Exception do
        begin
          FServiceReady := False;
          SetStatus('初始化异常：' + e.Message, False);
        end;
    end;
  finally
    C.Free;
  end;
end;

procedure TZTTSStudioForm.StartSynth(const AOutPath: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法合成。', False);
      Exit;
    end;
  if Trim(MemoText.Text) = '' then
    begin
      SetStatus('请输入要合成的文本。', False);
      Exit;
    end;
  FBusy := True;
  BtnSynthesize.Enabled := False;
  BtnLoadSample.Enabled := False;
  ProgressBusy.Position := 15;
  FLastText := Trim(MemoText.Text);
  FLastVoice := CurrentVoiceId;
  FWorker := TTTSOneShotThread.Create(True);
  FWorker.Endpoint := FEndpoint;
  FWorker.Engine := CEngineId;
  FWorker.Voice := FLastVoice;
  FWorker.Speed := CurrentSpeed;
  FWorker.Text := TPascalString(FLastText);
  FWorker.OutPath := AOutPath;
  FWorker.Start;
  SetStatus('正在合成，请稍候...', True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSStudioForm.PollWorker;
var
  w: TTTSOneShotThread;
begin
  if FWorker = nil then Exit;
  if not FWorker.Done then Exit;
  w := FWorker;
  FWorker := nil;
  FLastResult := w.Result;
  FLastPath := string(w.Result.AudioPath.Text);
  if w.Msg <> '' then
    AddLog('worker: ' + w.Msg);
  w.Free;
  FBusy := False;
  BtnSynthesize.Enabled := True;
  BtnLoadSample.Enabled := True;
  ProgressBusy.Position := 100;
  if FLastResult.Ok then
    begin
      FPassed := 1;
      SetStatus('合成完成：' + FormatFloat('0.00', FLastResult.DurationS) + ' s。', True);
      MemoResult.Text :=
        '状态: 成功' + #13#10 +
        '引擎: ' + string(FLastResult.Engine.Text) + #13#10 +
        '音色: ' + string(FLastResult.Voice.Text) + #13#10 +
        '时长: ' + FormatFloat('0.00', FLastResult.DurationS) + ' s' + #13#10 +
        '采样率: ' + IntToStr(FLastResult.SampleRate) + ' Hz' + #13#10 +
        '合成耗时: ' + FormatFloat('0.00', FLastResult.SynthS) + ' s  RTF=' + FormatFloat('0.00', FLastResult.Rtf) + #13#10 +
        '文件: ' + FLastPath + ' (' + IntToStr(FLastResult.FileBytes) + ' B)';
    end
  else
    begin
      FPassed := 0;
      SetStatus('合成失败：' + w.Msg, False);
      MemoResult.Text := '状态: 失败' + #13#10 + w.Msg;
    end;
  FTotal := 1;
  if FAuto then
    begin
      FAutoPhase := 3;
      FAutoTicks := 0;
    end
  else if not FBusy then
    TimerPoll.Enabled := False;
end;

procedure TZTTSStudioForm.FinishAuto;
var
  shot, detail, extra, resFile, logFile, detailText: string;
  shotOk: Boolean;
begin
  if FAutoPhase = 9 then Exit;
  FAutoPhase := 9;
  TimerPoll.Enabled := False;
  shot := FShotPath;
  if shot = '' then
    shot := TTSSideFile('_screen.png');
  shotOk := TTSCaptureForm(Self, shot, detail);
  AddLog('screenshot=' + BoolWord(shotOk) + ' ' + shot + ' ' + detail);
  resFile := TTSSideFile('_result.json');
  logFile := TTSSideFile('_run.log');
  if FLastResult.Ok then
    detailText := Format('duration=%.3f s, rtf=%.3f, file=%d B',
      [FLastResult.DurationS, FLastResult.Rtf, FLastResult.FileBytes])
  else
    detailText := string(FLastResult.ErrorCode.Text) + ': ' + string(FLastResult.ErrorMessage.Text);
  extra := '{"checks":[' +
    '{"name":"service_ready","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(FServiceMsg) + '"},' +
    '{"name":"engine_is_' + CEngineId + '","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(string(FInfo.DefaultEngine.Text)) + '"},' +
    '{"name":"synthesis","ok":' + BoolJson(FLastResult.Ok) + ',"detail":"' + JsonEsc(detailText) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'studio', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FPassed >= FTotal) and (FTotal > 0) then
    FExitCode := 0
  else
    FExitCode := 1;
  Close;
end;

procedure TZTTSStudioForm.TimerPollTimer(Sender: TObject);
begin
  if not FInitDone then
    begin
      FInitDone := True;
      InitService;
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
  if FWorker <> nil then
    begin
      PollWorker;
      if FWorker <> nil then Exit;
    end;
  if not FAuto then
    begin
      if not FBusy then TimerPoll.Enabled := False;
      Exit;
    end;
  Inc(FAutoTicks);
  case FAutoPhase of
    1:
      if FAutoTicks >= 8 then
        begin
          FAutoTicks := 0;
          FAutoPhase := 2;
          if FServiceReady then
            begin
              MemoText.Text := CSamples[0];
              StartSynth(TTSSideFile('_studio_auto.wav'));
            end
          else
            begin
              FTotal := 1;
              FPassed := 0;
              AddLog('auto: service not ready, skip synthesis');
              FAutoPhase := 3;
            end;
        end;
    2:
      ;
    3:
      if FAutoTicks >= 12 then
        FinishAuto;
  end;
end;

procedure TZTTSStudioForm.BtnLoadSampleClick(Sender: TObject);
begin
  FSampleIndex := (FSampleIndex + 1) mod Length(CSamples);
  MemoText.Text := CSamples[FSampleIndex];
end;

procedure TZTTSStudioForm.BtnSynthesizeClick(Sender: TObject);
begin
  StartSynth('');
end;

procedure TZTTSStudioForm.BtnPlayClick(Sender: TObject);
begin
  if FLastPath = '' then
    SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then
    AddLog('playing ' + FLastPath)
  else
    SetStatus('播放失败：' + FLastPath, False);
end;

procedure TZTTSStudioForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then
    OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

procedure TZTTSStudioForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
end;

procedure TZTTSStudioForm.CmbVoiceChange(Sender: TObject);
begin
  if FVoices.Ok and (CmbVoice.ItemIndex >= 0) then
    LblStatus.Caption := '已选择音色：' + CurrentVoiceLabel;
end;

end.
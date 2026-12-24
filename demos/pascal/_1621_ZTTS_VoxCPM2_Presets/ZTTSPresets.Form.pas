unit ZTTSPresets.Form;
{ ============================================================================
  zTTS-VoxCPM2 Preset Voice Generator - LCL.
  All visible controls, layout, fonts and event bindings live in
  Presets.Form.lfm; this unit only implements events, binding and business.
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
  TZTTSPresetsForm = class(TForm)
    PnlHeader: TPanel;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblPresetCap: TLabel;
    LstPresets: TListBox;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    BtnGenerate: TButton;
    BtnPlayLast: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblStatus: TLabel;
    PnlRight: TPanel;
    LblTemplateCap: TLabel;
    MemoText: TMemo;
    LblHistoryCap: TLabel;
    MemoHistory: TMemo;
    LblResultCap: TLabel;
    MemoResult: TMemo;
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
    FHistoryCount: Integer;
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
    procedure LstPresetsClick(Sender: TObject);
    procedure BtnGenerateClick(Sender: TObject);
    procedure BtnPlayLastClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    private
    procedure LoadPreset(Idx: Integer);
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    procedure StartSynth(const AOutPath: string);
    procedure PollWorker;
    procedure FinishAuto;
    function CurrentVoiceId: string;
    function CurrentSpeed: Double;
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
  CPresetNames: array[0..5] of string = (
    '产品发布 / Product Launch',
    '科技快讯 / Tech News',
    '睡前故事 / Bedtime Story',
    '短视频开场 / Short Video Hook',
    '客服问候 / Customer Greeting',
    '教学片段 / Teaching Snippet');
  CPresetTexts: array[0..5] of string = (
    'Introducing our next-generation voice assistant, where every idea speaks up.',
    'Today in tech: our standalone speech service is live over LingoFuse.',
    'Moonlight rested on the sill as the story began with goodnight.',
    'Turn ideas into voice, and give every word a little warmth.',
    'Welcome to our voice service. How may I help you today?',
    'Let us learn one new sentence today, and say it out loud.');

procedure TZTTSPresetsForm.FormCreate(Sender: TObject);
var
  i: Integer;
begin
  FEndpoint := CmdValue('endpoint', TTS_DEFAULT_ENDPOINT);
  FAuto := HasCmd('auto');
  FShotPath := CmdValue('shot', '');
  FExitCode := 1;
  FInitDone := False;
  FBusy := False;
  FServiceReady := False;
  FHistoryCount := 0;
  FLastResult.Ok := False;
  FVoiceIds := TStringList.Create;
  FLog := '';
  MemoResult.Clear;
  MemoHistory.Clear;
  for i := 0 to High(CPresetNames) do
    LstPresets.Items.Add(CPresetNames[i]);
  LstPresets.ItemIndex := 0;
  MemoText.Text := CPresetTexts[0];
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  LblSpeedVal.Caption := '1.00x';
end;

procedure TZTTSPresetsForm.FormShow(Sender: TObject);
begin
  if not FInitDone then
    TimerPoll.Enabled := True;
end;

procedure TZTTSPresetsForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSPresetsForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSPresetsForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
  MemoHistory.Lines.Add(line);
end;

procedure TZTTSPresetsForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := clGreen else LblStatus.Font.Color := clRed;
  AddLog(S);
end;

function TZTTSPresetsForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSPresetsForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

procedure TZTTSPresetsForm.LoadPreset(Idx: Integer);
begin
  if (Idx < 0) or (Idx > High(CPresetTexts)) then Exit;
  LstPresets.ItemIndex := Idx;
  MemoText.Text := CPresetTexts[Idx];
  SetStatus('已载入预设：' + CPresetNames[Idx], True);
end;

procedure TZTTSPresetsForm.FillVoices(C: TTTSClient);
var
  i, defaultIdx: Integer;
begin
  FVoices := C.ListVoices(CEngineId);
  CmbVoice.Items.Clear;
  FVoiceIds.Clear;
  defaultIdx := 0;
  if FVoices.Ok and (FVoices.Count > 0) then
    begin
      for i := 0 to FVoices.Count - 1 do
        begin
          CmbVoice.Items.Add(string(FVoices.Voices[i].Name.Text) + ' (' + string(FVoices.Voices[i].Id.Text) + ')');
          FVoiceIds.Add(string(FVoices.Voices[i].Id.Text));
          if FVoices.Voices[i].Id = FVoices.DefaultVoice then defaultIdx := i;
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

procedure TZTTSPresetsForm.InitService;
var
  C: TTTSClient;
begin
  LblStatus.Caption := '正在查找或启动 ' + CRepoName + ' 服务...';
  LblStatus.Font.Color := clNavy;
  if not TTSEnsureService(GuiExeDir, FEndpoint, FManager, FServiceMsg) then
    begin
      FServiceReady := False;
      SetStatus('服务未就绪：' + FServiceMsg, False);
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
        if not FInfo.Ok then FInfo := C.Info;
        if not FInfo.Ok then
          begin
            FServiceReady := False;
            SetStatus('服务信息读取失败：' + string(FInfo.ErrorMessage.Text), False);
            Exit;
          end;
        FillVoices(C);
        try
          TTSClientBye(C, 'presets init', TTS_TIMEOUT_FAST_MS);
        except
        end;
        FServiceReady := True;
        ProgressBusy.Position := 100;
        SetStatus('服务已就绪，选择预设后点击生成。', True);
        AddLog('service ' + string(FInfo.Summary.Text));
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

procedure TZTTSPresetsForm.StartSynth(const AOutPath: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法生成。', False);
      Exit;
    end;
  if Trim(MemoText.Text) = '' then
    begin
      SetStatus('文案为空，请先选择预设或输入内容。', False);
      Exit;
    end;
  FBusy := True;
  BtnGenerate.Enabled := False;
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
  SetStatus('正在生成配音...', True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSPresetsForm.PollWorker;
var
  w: TTTSOneShotThread;
  line: string;
begin
  if FWorker = nil then Exit;
  if not FWorker.Done then Exit;
  w := FWorker;
  FWorker := nil;
  FLastResult := w.Result;
  FLastPath := string(w.Result.AudioPath.Text);
  if w.Msg <> '' then AddLog('worker: ' + w.Msg);
  w.Free;
  FBusy := False;
  BtnGenerate.Enabled := True;
  ProgressBusy.Position := 100;
  if FLastResult.Ok then
    begin
      FPassed := 1;
      Inc(FHistoryCount);
      line := Format('#%d  %s  voice=%s  %.2f s  rtf=%.2f  file=%s',
        [FHistoryCount, CPresetNames[LstPresets.ItemIndex], string(FLastResult.Voice.Text),
         FLastResult.DurationS, FLastResult.Rtf, FLastPath]);
      AddLog('生成成功：' + line);
      SetStatus('生成完成：' + FormatFloat('0.00', FLastResult.DurationS) + ' s', True);
      MemoResult.Text := string(FLastResult.Summary.Text);
    end
  else
    begin
      FPassed := 0;
      SetStatus('生成失败：' + w.Msg, False);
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

procedure TZTTSPresetsForm.FinishAuto;
var
  shot, detail, extra, resFile, logFile, detailText: string;
  shotOk: Boolean;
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
  if FLastResult.Ok then
    detailText := Format('duration=%.3f s, rtf=%.3f', [FLastResult.DurationS, FLastResult.Rtf])
  else
    detailText := string(FLastResult.ErrorCode.Text) + ': ' + string(FLastResult.ErrorMessage.Text);
  extra := '{"checks":[' +
    '{"name":"service_ready","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(FServiceMsg) + '"},' +
    '{"name":"preset_selected","ok":' + BoolJson(LstPresets.ItemIndex >= 0) + ',"detail":"' + JsonEsc(LstPresets.Items[LstPresets.ItemIndex]) + '"},' +
    '{"name":"preset_generated","ok":' + BoolJson(FLastResult.Ok) + ',"detail":"' + JsonEsc(detailText) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'presets', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FPassed >= FTotal) and (FTotal > 0) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSPresetsForm.TimerPollTimer(Sender: TObject);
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
              LoadPreset(0);
              StartSynth(TTSSideFile('_preset_auto.wav'));
            end
          else
            begin
              FTotal := 1;
              FPassed := 0;
              AddLog('auto: service not ready, skip preset generation');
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

procedure TZTTSPresetsForm.LstPresetsClick(Sender: TObject);
begin
  if LstPresets.ItemIndex >= 0 then
    LoadPreset(LstPresets.ItemIndex);
end;

procedure TZTTSPresetsForm.BtnGenerateClick(Sender: TObject);
begin
  StartSynth('');
end;

procedure TZTTSPresetsForm.BtnPlayLastClick(Sender: TObject);
begin
  if FLastPath = '' then
    SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then
    AddLog('playing ' + FLastPath)
  else
    SetStatus('播放失败：' + FLastPath, False);
end;

procedure TZTTSPresetsForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then
    OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

procedure TZTTSPresetsForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
end;

end.
unit ZTTSStory.Form;
{ ============================================================================
  zTTS-VoxCPM2 Storyboard Sequencer - LCL multi-scene narration timeline.
  All visible controls live in Story.Form.lfm; this unit implements events,
  scene splitting and the sequential LingoFuse batch business flow.
  ============================================================================ }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Graphics,
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager, TTSDemo.Kit, TTSGui.Core, TTSGui.Theme;

var
  GDemoExitCode: Integer = 1;

type
  TZTTSStoryForm = class(TForm)
    PnlHeader: TPanel;
    PaintBoxHeader: TPaintBox;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblScriptCap: TLabel;
    MemoScenes: TMemo;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    BtnSplit: TButton;
    BtnRender: TButton;
    BtnPlayLast: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblStatus: TLabel;
    LblSummary: TLabel;
    PnlRight: TPanel;
    LblTimelineCap: TLabel;
    LstScenes: TListBox;
    LblStoryLogCap: TLabel;
    MemoLog: TMemo;
    TimerPoll: TTimer;
  private
    FEndpoint: string;
    FManager: TTTSServiceManager;
    FInfo: TTTSServiceInfo;
    FVoices: TTTSVoiceList;
    FVoiceIds: TStringList;
    FScenes: TStringList;
    FWorker: TTTSBatchThread;
    FServiceReady: Boolean;
    FServiceMsg: string;
    FInitDone: Boolean;
    FBusy: Boolean;
    FAuto: Boolean;
    FAutoPhase: Integer;
    FAutoTicks: Integer;
    FLastReported: Integer;
    FLastVoice: string;
    FLastText: string;
    FLastResult: TTTSSynthResult;
    FLastPath: string;
    FLog: string;
    FShotPath: string;
    FExitCode: Integer;
    FPassed: Integer;
    FTotal: Integer;
    published
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure TimerPollTimer(Sender: TObject);
    procedure PaintBoxHeaderPaint(Sender: TObject);
    procedure BtnSplitClick(Sender: TObject);
    procedure BtnRenderClick(Sender: TObject);
    procedure BtnPlayLastClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    private
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    procedure ParseScenes;
    procedure StartRender(const AOutPrefix: string);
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
  CEngineTitle = 'VoxCPM2';
  CRepoName = 'zTTS-VoxCPM2';
  CEngineShort = 'VoxCPM2';
  CStoryScenes: array[0..2] of string = (
      'The camera drifted over a sleeping valley as the first light touched the hills.',
      'A lone traveller stopped at the ridge and listened to the wind.',
      'Somewhere beyond the fog, a bell rang twice, and the journey began.');

procedure TZTTSStoryForm.FormCreate(Sender: TObject);
begin
  FEndpoint := CmdValue('endpoint', TTS_DEFAULT_ENDPOINT);
  FAuto := HasCmd('auto');
  FShotPath := CmdValue('shot', '');
  FExitCode := 1;
  FInitDone := False;
  FBusy := False;
  FServiceReady := False;
  FLastReported := 0;
  FPassed := 0;
  FTotal := 0;
  FLastResult.Ok := False;
  FVoiceIds := TStringList.Create;
  FScenes := TStringList.Create;
  FLog := '';
  MemoLog.Clear;
  MemoScenes.Text := CStoryScenes[0] + #13#10#13#10 + CStoryScenes[1] + #13#10#13#10 + CStoryScenes[2];
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  LblSpeedVal.Caption := '1.00x';
  ParseScenes;
end;

procedure TZTTSStoryForm.FormShow(Sender: TObject);
begin
  if not FInitDone then
    TimerPoll.Enabled := True;
end;

procedure TZTTSStoryForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSStoryForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FScenes <> nil then FreeAndNil(FScenes);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSStoryForm.PaintBoxHeaderPaint(Sender: TObject);
begin
  PaintTSHeader(PaintBoxHeader, C32(17, 24, 39), C32(30, 41, 59), C32(212, 175, 55), 3);
end;

procedure TZTTSStoryForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
  MemoLog.Lines.Add(line);
end;

procedure TZTTSStoryForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := C32(22, 163, 74)
  else LblStatus.Font.Color := C32(220, 38, 38);
  AddLog(S);
end;

function TZTTSStoryForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSStoryForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

function TZTTSStoryForm.CurrentVoiceLabel: string;
begin
  if CmbVoice.ItemIndex >= 0 then
    Result := CmbVoice.Items[CmbVoice.ItemIndex]
  else
    Result := 'Automatic default voice';
end;

procedure TZTTSStoryForm.ParseScenes;
var
  i: Integer;
  s, cur: string;
begin
  FScenes.Clear;
  cur := '';
  for i := 0 to MemoScenes.Lines.Count - 1 do
    begin
      s := Trim(MemoScenes.Lines[i]);
      if (s = '') or SameText(s, '[Scene]') or (s = '---') then
        begin
          if cur <> '' then
            begin
              FScenes.Add(cur);
              cur := '';
            end;
        end
      else
        begin
          if cur <> '' then cur := cur + ' ';
          cur := cur + s;
        end;
    end;
  if cur <> '' then FScenes.Add(cur);
  LstScenes.Items.BeginUpdate;
  try
    LstScenes.Items.Clear;
    for i := 0 to FScenes.Count - 1 do
      LstScenes.Items.Add(Format('Scene %.2d  ·  %s', [i + 1, ClipText(FScenes[i], 62)]));
  finally
    LstScenes.Items.EndUpdate;
  end;
  FTotal := FScenes.Count;
  LblSummary.Caption := Format('已拆分 %d 个分镜；每个分镜输出独立 WAV，完成后时间线标记 [OK]。', [FTotal]);
end;

procedure TZTTSStoryForm.FillVoices(C: TTTSClient);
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

procedure TZTTSStoryForm.InitService;
var
  C: TTTSClient;
begin
  LblStatus.Caption := '正在查找或启动 ' + CRepoName + ' 服务...';
  LblStatus.Font.Color := 16381425;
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
        if not FInfo.Ok then FInfo := C.Info;
        if not FInfo.Ok then
          begin
            FServiceReady := False;
            SetStatus('服务信息读取失败：' + string(FInfo.ErrorMessage.Text), False);
            Exit;
          end;
        FillVoices(C);
        try
          TTSClientBye(C, 'story init', TTS_TIMEOUT_FAST_MS);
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

procedure TZTTSStoryForm.StartRender(const AOutPrefix: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法渲染分镜。', False);
      Exit;
    end;
  ParseScenes;
  if FScenes.Count = 0 then
    begin
      SetStatus('没有可渲染的分镜，请先编写脚本。', False);
      Exit;
    end;
  FBusy := True;
  BtnRender.Enabled := False;
  BtnSplit.Enabled := False;
  FPassed := 0;
  FTotal := FScenes.Count;
  FLastReported := 0;
  FLastVoice := CurrentVoiceId;
  FLastText := FScenes[0];
  ProgressBusy.Position := 8;
  FWorker := TTTSBatchThread.CreateBatch(FEndpoint, CEngineId, FLastVoice,
    CurrentSpeed, FScenes, AOutPrefix);
  FWorker.ContinueOnError := True;
  FWorker.Start;
  SetStatus(Format('开始渲染 %d 个分镜...', [FTotal]), True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSStoryForm.PollWorker;
var
  w: TTTSBatchThread;
  i: Integer;
begin
  if FWorker = nil then Exit;
  if (FWorker.CurrentIndex > FLastReported) and (FWorker.CurrentIndex <= FScenes.Count) then
    begin
      FLastReported := FWorker.CurrentIndex;
      LblSummary.Caption := Format('正在渲染 Scene %.2d / %d ...',
        [FWorker.CurrentIndex, FScenes.Count]);
      ProgressBusy.Position := Round(FWorker.CurrentIndex * 100.0 / FScenes.Count);
    end;
  if not FWorker.Done then Exit;
  w := FWorker;
  FWorker := nil;
  FLastResult := w.LastResult;
  FLastPath := w.LastPath;
  FPassed := w.Completed;
  FTotal := FScenes.Count;
  if w.Msg <> '' then AddLog('worker: ' + w.Msg);
  LstScenes.Items.BeginUpdate;
  try
    LstScenes.Items.Clear;
    for i := 0 to FScenes.Count - 1 do
      if i < FPassed then
        LstScenes.Items.Add(Format('Scene %.2d  ·  [OK]  %s', [i + 1, ClipText(FScenes[i], 52)]))
      else
        LstScenes.Items.Add(Format('Scene %.2d  ·  [--]  %s', [i + 1, ClipText(FScenes[i], 52)]));
  finally
    LstScenes.Items.EndUpdate;
  end;
  w.Free;
  FBusy := False;
  BtnRender.Enabled := True;
  BtnSplit.Enabled := True;
  ProgressBusy.Position := 100;
  if (FTotal > 0) and (FPassed >= FTotal) then
    begin
      SetStatus(Format('全部分镜完成：%d/%d。', [FPassed, FTotal]), True);
      LblSummary.Caption := Format('时间线就绪：%d 个分镜全部渲染成功，最后文件 %s。',
        [FPassed, ExtractFileName(FLastPath)]);
    end
  else
    begin
      SetStatus(Format('分镜渲染完成：%d/%d，存在失败。', [FPassed, FTotal]), False);
      LblSummary.Caption := '部分分镜渲染失败，查看右侧日志后可重试。';
    end;
  if FAuto then
    begin
      FAutoPhase := 3;
      FAutoTicks := 0;
    end
  else if not FBusy then
    TimerPoll.Enabled := False;
end;

procedure TZTTSStoryForm.FinishAuto;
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
  AddLog('screenshot=' + BoolWord(shotOk) + ' ' + ExtractFileName(shot) + ' ' + detail);
  resFile := TTSSideFile('_result.json');
  logFile := TTSSideFile('_run.log');
  if FLastResult.Ok then
    detailText := Format('duration=%.3f s, rtf=%.3f, file=%d B',
      [FLastResult.DurationS, FLastResult.Rtf, FLastResult.FileBytes])
  else
    detailText := string(FLastResult.ErrorCode.Text) + ': ' + string(FLastResult.ErrorMessage.Text);
  extra := '{"checks":[' +
    '{"name":"service_ready","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(FServiceMsg) + '"},' +
    '{"name":"scenes_parsed","ok":' + BoolJson(FTotal > 0) + ',"detail":"' + IntToStr(FTotal) + '"},' +
    '{"name":"scenes_rendered","ok":' + BoolJson((FTotal > 0) and (FPassed >= FTotal)) + ',"detail":"' + JsonEsc(detailText) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'story', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FTotal > 0) and (FPassed >= FTotal) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSStoryForm.TimerPollTimer(Sender: TObject);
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
          MemoScenes.Text := CStoryScenes[0] + #13#10#13#10 +
            CStoryScenes[1] + #13#10#13#10 + CStoryScenes[2];
          ParseScenes;
          if FServiceReady then
            StartRender(TTSSideFile('_story_scene') + '_')
          else
            begin
              FTotal := 1;
              FPassed := 0;
              AddLog('auto: service not ready, skip render');
              FAutoPhase := 3;
            end;
        end;
    2:
      ;
    3:
      if FAutoTicks >= 12 then FinishAuto;
  end;
end;

procedure TZTTSStoryForm.BtnSplitClick(Sender: TObject);
begin
  ParseScenes;
  SetStatus(Format('已拆分 %d 个分镜。', [FTotal]), True);
end;

procedure TZTTSStoryForm.BtnRenderClick(Sender: TObject);
begin
  StartRender(TTSSideFile('_story_scene') + '_');
end;

procedure TZTTSStoryForm.BtnPlayLastClick(Sender: TObject);
begin
  if FLastPath = '' then
    SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then
    AddLog('playing ' + ExtractFileName(FLastPath))
  else
    SetStatus('播放失败：' + ExtractFileName(FLastPath), False);
end;

procedure TZTTSStoryForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then
    OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

procedure TZTTSStoryForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
end;

end.
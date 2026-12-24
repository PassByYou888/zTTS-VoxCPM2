unit ZTTSBatch.Form;
{ ============================================================================
  zTTS-VoxCPM2 Batch Reader - LCL.
  All visible controls, layout, fonts and event bindings live in
  Batch.Form.lfm; this unit only implements events, binding and business.
  ============================================================================ }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Math, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs,
  Z.Core, Z.PascalStrings, Z.UPascalStrings,
  TTS.Types, TTS.Client, TTS.Service.Manager, TTSDemo.Kit, TTSGui.Core;

var
  GDemoExitCode: Integer = 1;

type
  TZTTSBatchForm = class(TForm)
    PnlHeader: TPanel;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblScriptCap: TLabel;
    MemoScript: TMemo;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    ChkContinue: TCheckBox;
    BtnStart: TButton;
    BtnStop: TButton;
    BtnPlayLast: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblProgress: TLabel;
    LblStatus: TLabel;
    PnlRight: TPanel;
    LblQueueCap: TLabel;
    LstQueue: TListBox;
    LblBatchLogCap: TLabel;
    MemoBatchLog: TMemo;
    TimerPoll: TTimer;
  private
    FEndpoint: string;
    FManager: TTTSServiceManager;
    FInfo: TTTSServiceInfo;
    FVoices: TTTSVoiceList;
    FVoiceIds: TStringList;
    FWorker: TTTSBatchThread;
    FServiceReady: Boolean;
    FServiceMsg: string;
    FInitDone: Boolean;
    FBusy: Boolean;
    FAuto: Boolean;
    FAutoPhase: Integer;
    FAutoTicks: Integer;
    FTotalLines: Integer;
    FCompleted: Integer;
    FFailed: Integer;
    FLog: string;
    FShotPath: string;
    FExitCode: Integer;
    FLastResult: TTTSSynthResult;
    FLastPath: string;
    FLastVoice: string;
    FPassed: Integer;
    FTotal: Integer;
    published
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure TimerPollTimer(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure BtnPlayLastClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    private
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    function CountScriptLines: Integer;
    procedure RebuildQueue(const StatusText: string);
    procedure StartBatch(const AOutPrefix: string);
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

procedure TZTTSBatchForm.FormCreate(Sender: TObject);
begin
  FEndpoint := CmdValue('endpoint', TTS_DEFAULT_ENDPOINT);
  FAuto := HasCmd('auto');
  FShotPath := CmdValue('shot', '');
  FExitCode := 1;
  FInitDone := False;
  FBusy := False;
  FServiceReady := False;
  FLastResult.Ok := False;
  FVoiceIds := TStringList.Create;
  FLog := '';
  FCompleted := 0;
  FFailed := 0;
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  LblSpeedVal.Caption := '1.00x';
  FTotalLines := CountScriptLines;
  RebuildQueue('待处理');
  LblProgress.Caption := Format('0/%d 条完成', [FTotalLines]);
end;

procedure TZTTSBatchForm.FormShow(Sender: TObject);
begin
  if not FInitDone then TimerPoll.Enabled := True;
end;

procedure TZTTSBatchForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSBatchForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSBatchForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
  MemoBatchLog.Lines.Add(line);
end;

procedure TZTTSBatchForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := clGreen else LblStatus.Font.Color := clRed;
  AddLog(S);
end;

function TZTTSBatchForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSBatchForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

function TZTTSBatchForm.CountScriptLines: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to MemoScript.Lines.Count - 1 do
    if Trim(MemoScript.Lines[i]) <> '' then Inc(Result);
end;

procedure TZTTSBatchForm.RebuildQueue(const StatusText: string);
var
  i, n: Integer;
  s: string;
begin
  LstQueue.Items.BeginUpdate;
  try
    LstQueue.Items.Clear;
    n := 0;
    for i := 0 to MemoScript.Lines.Count - 1 do
      begin
        s := Trim(MemoScript.Lines[i]);
        if s = '' then Continue;
        Inc(n);
        LstQueue.Items.Add(Format('[%s] %02d  %s', [StatusText, i + 1, ClipText(s, 72)]));
      end;
  finally
    LstQueue.Items.EndUpdate;
  end;
end;

procedure TZTTSBatchForm.FillVoices(C: TTTSClient);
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

procedure TZTTSBatchForm.InitService;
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
          TTSClientBye(C, 'batch init', TTS_TIMEOUT_FAST_MS);
        except
        end;
        FServiceReady := True;
        ProgressBusy.Position := 100;
        SetStatus('服务已就绪，点击开始批量合成。', True);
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

procedure TZTTSBatchForm.StartBatch(const AOutPrefix: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法开始批量任务。', False);
      Exit;
    end;
  FTotalLines := CountScriptLines;
  if FTotalLines = 0 then
    begin
      SetStatus('脚本为空，请每行输入一条文本。', False);
      Exit;
    end;
  FCompleted := 0;
  FFailed := 0;
  FLastPath := '';
  FBusy := True;
  BtnStart.Enabled := False;
  BtnStop.Enabled := True;
  ProgressBusy.Position := 0;
  RebuildQueue('等待');
  LblProgress.Caption := Format('0/%d 条完成', [FTotalLines]);
  FLastVoice := CurrentVoiceId;
  FWorker := TTTSBatchThread.CreateBatch(FEndpoint, CEngineId, FLastVoice, CurrentSpeed, MemoScript.Lines, AOutPrefix);
  FWorker.ContinueOnError := ChkContinue.Checked;
  FWorker.Start;
  SetStatus(Format('批量任务已开始，共 %d 条。', [FTotalLines]), True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSBatchForm.PollWorker;
var
  w: TTTSBatchThread;
  i, n, idx: Integer;
  s: string;
begin
  if FWorker = nil then Exit;
  w := FWorker;
  if not w.Done then
    begin
      if w.CurrentIndex > 0 then
        begin
          ProgressBusy.Position := Round(w.CurrentIndex * 100.0 / Max(1, FTotalLines));
          LblProgress.Caption := Format('%d/%d 条处理中', [w.CurrentIndex, FTotalLines]);
        end;
      Exit;
    end;
  FWorker := nil;
  FCompleted := w.Completed;
  FFailed := w.Failed;
  FLastResult := w.LastResult;
  FLastPath := w.LastPath;
  if w.Msg <> '' then AddLog('worker: ' + w.Msg);
  if w.Stopped then AddLog('批量任务被用户停止。');
  w.Free;
  FBusy := False;
  BtnStart.Enabled := True;
  BtnStop.Enabled := False;
  ProgressBusy.Position := 100;
  LblProgress.Caption := Format('%d/%d 条完成，失败 %d', [FCompleted, FTotalLines, FFailed]);
  LstQueue.Items.BeginUpdate;
  try
    LstQueue.Items.Clear;
    n := 0;
    for i := 0 to MemoScript.Lines.Count - 1 do
      begin
        s := Trim(MemoScript.Lines[i]);
        if s = '' then Continue;
        Inc(n);
        if n <= FCompleted then
          idx := 0
        else if (FFailed > 0) and (n = FCompleted + 1) then
          idx := 1
        else
          idx := 2;
        case idx of
          0: LstQueue.Items.Add(Format('[完成] %02d  %s', [i + 1, ClipText(s, 72)]));
          1: LstQueue.Items.Add(Format('[失败] %02d  %s', [i + 1, ClipText(s, 72)]));
          2: LstQueue.Items.Add(Format('[未处理] %02d  %s', [i + 1, ClipText(s, 72)]));
        end;
      end;
  finally
    LstQueue.Items.EndUpdate;
  end;
  if (FFailed = 0) and (FCompleted >= FTotalLines) then
    SetStatus(Format('批量完成：%d/%d 条全部成功。', [FCompleted, FTotalLines]), True)
  else
    SetStatus(Format('批量结束：成功 %d，失败 %d。', [FCompleted, FFailed]), False);
  FTotal := FTotalLines;
  FPassed := FCompleted;
  if FAuto then
    begin
      FAutoPhase := 3;
      FAutoTicks := 0;
    end
  else if not FBusy then
    TimerPoll.Enabled := False;
end;

procedure TZTTSBatchForm.FinishAuto;
var
  shot, detail, extra, resFile, logFile: string;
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
  extra := '{"checks":[' +
    '{"name":"service_ready","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(FServiceMsg) + '"},' +
    '{"name":"batch_lines_completed","ok":' + BoolJson((FFailed = 0) and (FCompleted > 0) and (FCompleted >= FTotalLines)) +
      ',"detail":"' + JsonEsc(Format('completed=%d failed=%d total=%d', [FCompleted, FFailed, FTotalLines])) + '"},' +
    '{"name":"last_file_exists","ok":' + BoolJson((FLastPath <> '') and FileExists(FLastPath)) +
      ',"detail":"' + JsonEsc(FLastPath) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'batch', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, CEngineShort + ' batch script', FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FFailed = 0) and (FTotal > 0) and (FPassed >= FTotal) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSBatchForm.TimerPollTimer(Sender: TObject);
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
            StartBatch(TTSSideFile('_batch_auto_'))
          else
            begin
              FTotal := 1;
              FPassed := 0;
              AddLog('auto: service not ready, skip batch');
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

procedure TZTTSBatchForm.BtnStartClick(Sender: TObject);
begin
  StartBatch(TTSSideFile('_batch_'));
end;

procedure TZTTSBatchForm.BtnStopClick(Sender: TObject);
begin
  if (FWorker <> nil) and FBusy then
    begin
      FWorker.Terminate;
      BtnStop.Enabled := False;
      SetStatus('正在停止，等待当前条目完成...', True);
    end;
end;

procedure TZTTSBatchForm.BtnPlayLastClick(Sender: TObject);
begin
  if FLastPath = '' then
    SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then
    AddLog('playing ' + FLastPath)
  else
    SetStatus('播放失败：' + FLastPath, False);
end;

procedure TZTTSBatchForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then
    OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

procedure TZTTSBatchForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
end;

end.
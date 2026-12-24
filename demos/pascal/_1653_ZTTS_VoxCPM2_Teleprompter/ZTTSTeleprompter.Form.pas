unit ZTTSTeleprompter.Form;
{ ============================================================================
  zTTS-VoxCPM2 Cue Prompter - oversized teleprompter text with live
  character/line/estimated-time readout, then native synthesis over LingoFuse.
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
  TZTTSTeleprompterForm = class(TForm)
    PnlHeader: TPanel;
    PaintBoxHeader: TPaintBox;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblPromptCap: TLabel;
    MemoPrompt: TMemo;
    LblStats: TLabel;
    LblTeleTip: TLabel;
    PnlRight: TPanel;
    LblDeckCap: TLabel;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    BtnCue: TButton;
    BtnPlay: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblStatus: TLabel;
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
    FLastResult: TTTSSynthResult;
    FLastPath: string;
    FLastText: string;
    FLastVoice: string;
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
    procedure MemoPromptChange(Sender: TObject);
    procedure BtnCueClick(Sender: TObject);
    procedure BtnPlayClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    private
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    procedure UpdateStats;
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
  CEngineTitle = 'VoxCPM2';
  CRepoName = 'zTTS-VoxCPM2';
  CEngineShort = 'VoxCPM2';
  CPrompt = 'The screen is dark. A single light moves across the valley. From the first word to the final frame, every sentence must carry the audience deeper into the world. Speak slowly. Let the silence do half the work.';

procedure TZTTSTeleprompterForm.FormCreate(Sender: TObject);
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
  MemoResult.Clear;
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  TrkSpeed.Position := 100;
  LblSpeedVal.Caption := '1.00x';
  MemoPrompt.Text := CPrompt;
  UpdateStats;
end;

procedure TZTTSTeleprompterForm.FormShow(Sender: TObject);
begin
  if not FInitDone then TimerPoll.Enabled := True;
end;

procedure TZTTSTeleprompterForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSTeleprompterForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSTeleprompterForm.PaintBoxHeaderPaint(Sender: TObject);
begin
  PaintTSHeader(PaintBoxHeader, C32(17, 24, 39), C32(30, 41, 59), C32(212, 175, 55), 3);
end;

procedure TZTTSTeleprompterForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
end;

procedure TZTTSTeleprompterForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := C32(22, 163, 74)
  else LblStatus.Font.Color := C32(220, 38, 38);
  AddLog(S);
end;

function TZTTSTeleprompterForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSTeleprompterForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

procedure TZTTSTeleprompterForm.UpdateStats;
var
  n, lines: Integer;
  est: Double;
begin
  n := Length(Trim(MemoPrompt.Text));
  lines := MemoPrompt.Lines.Count;
  if lines < 1 then lines := 1;
  est := (n / 5.0) / CurrentSpeed;
  LblStats.Caption := Format('字数 %d  ·  行数 %d  ·  预计朗读 %.1f s（当前 %.2fx）',
    [n, lines, est, CurrentSpeed]);
end;

procedure TZTTSTeleprompterForm.FillVoices(C: TTTSClient);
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

procedure TZTTSTeleprompterForm.InitService;
var
  C: TTTSClient;
begin
  LblStatus.Caption := '正在查找或启动 ' + CRepoName + ' 服务...';
  LblStatus.Font.Color := 16381425;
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
          TTSClientBye(C, 'teleprompter init', TTS_TIMEOUT_FAST_MS);
        except
        end;
        FServiceReady := True;
        ProgressBusy.Position := 100;
        SetStatus('服务已就绪：' + FServiceMsg, True);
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

procedure TZTTSTeleprompterForm.StartSynth(const AOutPath: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法合成。', False);
      Exit;
    end;
  if Trim(MemoPrompt.Text) = '' then
    begin
      SetStatus('请先输入提词正文。', False);
      Exit;
    end;
  FBusy := True;
  BtnCue.Enabled := False;
  ProgressBusy.Position := 15;
  FLastText := Trim(MemoPrompt.Text);
  FLastVoice := CurrentVoiceId;
  FWorker := TTTSOneShotThread.Create(True);
  FWorker.Endpoint := FEndpoint;
  FWorker.Engine := CEngineId;
  FWorker.Voice := FLastVoice;
  FWorker.Speed := CurrentSpeed;
  FWorker.Text := TPascalString(FLastText);
  FWorker.OutPath := AOutPath;
  FWorker.Start;
  SetStatus('正在按提词器正文合成配音，请稍候...', True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSTeleprompterForm.PollWorker;
var
  w: TTTSOneShotThread;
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
  BtnCue.Enabled := True;
  ProgressBusy.Position := 100;
  if FLastResult.Ok then
    begin
      FPassed := 1;
      SetStatus('提词合成完成：' + FormatFloat('0.00', FLastResult.DurationS) + ' s。', True);
      MemoResult.Text :=
        '状态: 成功' + #13#10 +
        '引擎: ' + string(FLastResult.Engine.Text) + #13#10 +
        '音色: ' + string(FLastResult.Voice.Text) + #13#10 +
        '字数: ' + IntToStr(FLastResult.TextChars) + #13#10 +
        '实测时长: ' + FormatFloat('0.00', FLastResult.DurationS) + ' s' + #13#10 +
        '合成耗时: ' + FormatFloat('0.00', FLastResult.SynthS) + ' s  RTF=' + FormatFloat('0.00', FLastResult.Rtf) + #13#10 +
        '文件: ' + ExtractFileName(FLastPath) + ' (' + IntToStr(FLastResult.FileBytes) + ' B)';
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

procedure TZTTSTeleprompterForm.FinishAuto;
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
    '{"name":"prompt_text","ok":' + BoolJson(Length(Trim(FLastText)) > 20) + ',"detail":"' + IntToStr(Length(Trim(FLastText))) + ' chars"},' +
    '{"name":"synthesis","ok":' + BoolJson(FLastResult.Ok) + ',"detail":"' + JsonEsc(detailText) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'teleprompter', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FPassed >= FTotal) and (FTotal > 0) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSTeleprompterForm.TimerPollTimer(Sender: TObject);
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
          MemoPrompt.Text := CPrompt;
          UpdateStats;
          if FServiceReady then
            StartSynth(TTSSideFile('_prompter_auto.wav'))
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
      if FAutoTicks >= 12 then FinishAuto;
  end;
end;

procedure TZTTSTeleprompterForm.MemoPromptChange(Sender: TObject);
begin
  UpdateStats;
end;

procedure TZTTSTeleprompterForm.BtnCueClick(Sender: TObject);
begin
  StartSynth('');
end;

procedure TZTTSTeleprompterForm.BtnPlayClick(Sender: TObject);
begin
  if FLastPath = '' then SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then AddLog('playing ' + ExtractFileName(FLastPath))
  else SetStatus('播放失败：' + ExtractFileName(FLastPath), False);
end;

procedure TZTTSTeleprompterForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then OpenFolder(string(FInfo.OutDir.Text))
  else OpenFolder(GuiExeDir);
end;

procedure TZTTSTeleprompterForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
  UpdateStats;
end;

end.
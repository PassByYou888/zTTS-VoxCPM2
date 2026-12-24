unit ZTTSVoices.Form;
{ ============================================================================
  zTTS-VoxCPM2 Voice Preview Room - LCL.
  All visible controls, layout, fonts and event bindings live in
  Voices.Form.lfm; this unit only implements events, binding and business.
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
  TZTTSVoicesForm = class(TForm)
    PnlHeader: TPanel;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblVoicesCap: TLabel;
    LstVoices: TListBox;
    LblCount: TLabel;
    BtnRefresh: TButton;
    BtnPreview: TButton;
    BtnPlay: TButton;
    BtnFolder: TButton;
    ProgressBusy: TProgressBar;
    LblStatus: TLabel;
    LblTip: TLabel;
    PnlRight: TPanel;
    LblDetailCap: TLabel;
    MemoDetail: TMemo;
    LblSampleCap: TLabel;
    MemoSample: TMemo;
    LblVoiceLogCap: TLabel;
    MemoVoiceLog: TMemo;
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
    procedure LstVoicesClick(Sender: TObject);
    procedure BtnRefreshClick(Sender: TObject);
    procedure BtnPreviewClick(Sender: TObject);
    procedure BtnPlayClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    private
    procedure FillVoicesFrom(C: TTTSClient);
    procedure UpdateDetail;
    procedure InitService;
    procedure ReloadVoices;
    procedure StartPreview(const AOutPath: string);
    procedure PollWorker;
    procedure FinishAuto;
    function CurrentVoiceId: string;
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

procedure TZTTSVoicesForm.FormCreate(Sender: TObject);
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
  LstVoices.Clear;
  MemoVoiceLog.Clear;
  MemoDetail.Clear;
  LblCount.Caption := '共 0 个音色';
end;

procedure TZTTSVoicesForm.FormShow(Sender: TObject);
begin
  if not FInitDone then TimerPoll.Enabled := True;
end;

procedure TZTTSVoicesForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSVoicesForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSVoicesForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
  MemoVoiceLog.Lines.Add(line);
end;

procedure TZTTSVoicesForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := clGreen else LblStatus.Font.Color := clRed;
  AddLog(S);
end;

function TZTTSVoicesForm.CurrentVoiceId: string;
begin
  Result := '';
  if (LstVoices.ItemIndex >= 0) and (LstVoices.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[LstVoices.ItemIndex];
end;

function TZTTSVoicesForm.CurrentVoiceLabel: string;
begin
  if (LstVoices.ItemIndex >= 0) and (LstVoices.ItemIndex < LstVoices.Items.Count) then
    Result := LstVoices.Items[LstVoices.ItemIndex]
  else
    Result := 'Automatic default voice';
end;

procedure TZTTSVoicesForm.FillVoicesFrom(C: TTTSClient);
var
  i, defaultIdx: Integer;
  item, mark: string;
begin
  FVoices := C.ListVoices(CEngineId);
  LstVoices.Items.BeginUpdate;
  FVoiceIds.Clear;
  try
    LstVoices.Items.Clear;
    defaultIdx := 0;
    if FVoices.Ok and (FVoices.Count > 0) then
      begin
        for i := 0 to FVoices.Count - 1 do
          begin
            mark := '';
            if FVoices.Voices[i].Id = FVoices.DefaultVoice then
              begin
                mark := '  ★ default';
                defaultIdx := i;
              end;
            item := string(FVoices.Voices[i].Name.Text) + ' [' + string(FVoices.Voices[i].Id.Text) + ']' + mark;
            LstVoices.Items.Add(item);
            FVoiceIds.Add(string(FVoices.Voices[i].Id.Text));
          end;
        LstVoices.ItemIndex := defaultIdx;
        LblCount.Caption := Format('共 %d 个音色（默认：%s）', [FVoices.Count, string(FVoices.DefaultVoice.Text)]);
      end
    else
      begin
        LstVoices.Items.Add('Automatic default voice');
        FVoiceIds.Add('');
        LstVoices.ItemIndex := 0;
        LblCount.Caption := '未返回音色清单，使用默认音色';
      end;
  finally
    LstVoices.Items.EndUpdate;
  end;
end;

procedure TZTTSVoicesForm.UpdateDetail;
var
  i: Integer;
  s: string;
begin
  s := ServiceInfoText(FInfo) + #13#10 + #13#10 + 'Voice catalogue' + #13#10;
  if FVoices.Ok and (FVoices.Count > 0) then
    for i := 0 to FVoices.Count - 1 do
      s := s + '  ' + string(FVoices.Voices[i].Id.Text) + '  -  ' + string(FVoices.Voices[i].Name.Text) + #13#10
  else
    s := s + '  (no voice metadata; default voice will be used)' + #13#10;
  MemoDetail.Text := s;
end;

procedure TZTTSVoicesForm.InitService;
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
        FillVoicesFrom(C);
        try
          TTSClientBye(C, 'voices init', TTS_TIMEOUT_FAST_MS);
        except
        end;
        FServiceReady := True;
        ProgressBusy.Position := 100;
        UpdateDetail;
        SetStatus('服务已就绪：' + IntToStr(LstVoices.Items.Count) + ' 个音色可选。', True);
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

procedure TZTTSVoicesForm.ReloadVoices;
var
  C: TTTSClient;
begin
  if FBusy then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法刷新音色。', False);
      Exit;
    end;
  C := TTTSClient.Create(FEndpoint, TTS_SERVICE_APP_NAME);
  try
    try
      if not C.Connect then
        begin
          SetStatus('连接失败：' + string(C.LastError.Text), False);
          Exit;
        end;
      try
        FInfo := C.Info;
        FillVoicesFrom(C);
        try
          TTSClientBye(C, 'voices refresh', TTS_TIMEOUT_FAST_MS);
        except
        end;
        UpdateDetail;
        SetStatus('音色列表已刷新：' + LblCount.Caption, True);
      finally
        C.Disconnect;
      end;
    except
      on e: Exception do
        SetStatus('刷新失败：' + e.Message, False);
    end;
  finally
    C.Free;
  end;
end;

procedure TZTTSVoicesForm.StartPreview(const AOutPath: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法试听。', False);
      Exit;
    end;
  if Trim(MemoSample.Text) = '' then
    begin
      SetStatus('请先填写试听样本文本。', False);
      Exit;
    end;
  if LstVoices.ItemIndex < 0 then
    begin
      SetStatus('请先选择一个音色。', False);
      Exit;
    end;
  FBusy := True;
  BtnPreview.Enabled := False;
  BtnRefresh.Enabled := False;
  ProgressBusy.Position := 15;
  FLastText := Trim(MemoSample.Text);
  FLastVoice := CurrentVoiceId;
  FWorker := TTTSOneShotThread.Create(True);
  FWorker.Endpoint := FEndpoint;
  FWorker.Engine := CEngineId;
  FWorker.Voice := FLastVoice;
  FWorker.Speed := 1.0;
  FWorker.Text := TPascalString(FLastText);
  FWorker.OutPath := AOutPath;
  FWorker.Start;
  SetStatus('正在生成音色试听...', True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSVoicesForm.PollWorker;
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
  BtnPreview.Enabled := True;
  BtnRefresh.Enabled := True;
  ProgressBusy.Position := 100;
  if FLastResult.Ok then
    begin
      FPassed := 1;
      SetStatus('试听生成完成：' + FormatFloat('0.00', FLastResult.DurationS) + ' s', True);
      MemoDetail.Lines.Add('');
      MemoDetail.Lines.Add('Last preview: ' + CurrentVoiceLabel);
      MemoDetail.Lines.Add('  ' + string(FLastResult.Summary.Text));
    end
  else
    begin
      FPassed := 0;
      SetStatus('试听生成失败：' + w.Msg, False);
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

procedure TZTTSVoicesForm.FinishAuto;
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
  FTotal := 1;
  if FLastResult.Ok and FServiceReady and (LstVoices.Items.Count > 0) then
    FPassed := 1
  else
    FPassed := 0;
  extra := '{"checks":[' +
    '{"name":"service_ready","ok":' + BoolJson(FServiceReady) + ',"detail":"' + JsonEsc(FServiceMsg) + '"},' +
    '{"name":"voices_listed","ok":' + BoolJson(LstVoices.Items.Count > 0) + ',"detail":"' + JsonEsc(LblCount.Caption) + '"},' +
    '{"name":"voice_preview","ok":' + BoolJson(FLastResult.Ok) + ',"detail":"' + JsonEsc(string(FLastResult.Summary.Text)) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'voices', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if FPassed >= FTotal then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSVoicesForm.TimerPollTimer(Sender: TObject);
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
          if FServiceReady and (LstVoices.Items.Count > 0) then
            begin
              if LstVoices.ItemIndex < 0 then LstVoices.ItemIndex := 0;
              StartPreview(TTSSideFile('_voices_auto.wav'));
            end
          else
            begin
              FTotal := 1;
              FPassed := 0;
              AddLog('auto: service/voices not ready, skip preview');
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

procedure TZTTSVoicesForm.LstVoicesClick(Sender: TObject);
begin
  if LstVoices.ItemIndex >= 0 then
    SetStatus('已选择音色：' + CurrentVoiceLabel, True);
end;

procedure TZTTSVoicesForm.BtnRefreshClick(Sender: TObject);
begin
  if not FServiceReady then
    begin
      TimerPoll.Enabled := True;
      InitService;
    end
  else
    ReloadVoices;
end;

procedure TZTTSVoicesForm.BtnPreviewClick(Sender: TObject);
begin
  StartPreview('');
end;

procedure TZTTSVoicesForm.BtnPlayClick(Sender: TObject);
begin
  if FLastPath = '' then
    SetStatus('还没有可播放的试听 WAV。', False)
  else if PlayWav(FLastPath) then
    AddLog('playing ' + FLastPath)
  else
    SetStatus('播放失败：' + FLastPath, False);
end;

procedure TZTTSVoicesForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then
    OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then
    OpenFolder(string(FInfo.OutDir.Text))
  else
    OpenFolder(GuiExeDir);
end;

end.
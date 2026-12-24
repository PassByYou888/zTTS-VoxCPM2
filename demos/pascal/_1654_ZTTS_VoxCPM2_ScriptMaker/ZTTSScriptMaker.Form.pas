unit ZTTSScriptMaker.Form;
{ ============================================================================
  zTTS-VoxCPM2 Script Builder - four copy fields compose a narration,
  which can be edited and synthesized over the shared LingoFuse endpoint.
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
  TZTTSScriptMakerForm = class(TForm)
    PnlHeader: TPanel;
    PaintBoxHeader: TPaintBox;
    LblTitle: TLabel;
    LblBadge: TLabel;
    LblPurpose: TLabel;
    PnlMain: TPanel;
    PnlLeft: TPanel;
    LblFieldsCap: TLabel;
    LblTitleFld: TLabel;
    EdTitle: TEdit;
    LblBrandFld: TLabel;
    EdBrand: TEdit;
    LblFeatureFld: TLabel;
    EdFeature: TEdit;
    LblCtaFld: TLabel;
    EdCta: TEdit;
    BtnBuild: TButton;
    LblScriptTip: TLabel;
    PnlRight: TPanel;
    LblPreviewCap: TLabel;
    MemoPreview: TMemo;
    LblVoiceCap: TLabel;
    CmbVoice: TComboBox;
    LblSpeedCap: TLabel;
    LblSpeedVal: TLabel;
    TrkSpeed: TTrackBar;
    BtnSpeak: TButton;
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
    procedure BtnBuildClick(Sender: TObject);
    procedure BtnSpeakClick(Sender: TObject);
    procedure BtnPlayClick(Sender: TObject);
    procedure BtnFolderClick(Sender: TObject);
    procedure TrkSpeedChange(Sender: TObject);
    private
    procedure InitService;
    procedure FillVoices(C: TTTSClient);
    function ComposeScript: string;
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
  CDefTitle = 'The Last Signal';
  CDefBrand = 'Northlight Pictures';
  CDefFeature = 'a lone engineer who hears a voice from the edge of the map';
  CDefCta = 'In cinemas this winter, listen to the world beyond the horizon.';

procedure TZTTSScriptMakerForm.FormCreate(Sender: TObject);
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
  EdTitle.Text := CDefTitle;
  EdBrand.Text := CDefBrand;
  EdFeature.Text := CDefFeature;
  EdCta.Text := CDefCta;
  MemoPreview.Text := ComposeScript;
  CmbVoice.Items.Add('Automatic default voice');
  CmbVoice.ItemIndex := 0;
  LblSpeedVal.Caption := '1.00x';
end;

procedure TZTTSScriptMakerForm.FormShow(Sender: TObject);
begin
  if not FInitDone then TimerPoll.Enabled := True;
end;

procedure TZTTSScriptMakerForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FWorker <> nil then
    begin
      FWorker.Terminate;
      FWorker.WaitFor;
      FreeAndNil(FWorker);
    end;
  GDemoExitCode := FExitCode;
end;

procedure TZTTSScriptMakerForm.FormDestroy(Sender: TObject);
begin
  if FWorker <> nil then FreeAndNil(FWorker);
  if FVoiceIds <> nil then FreeAndNil(FVoiceIds);
  if FManager <> nil then
    begin
      DisposeObject(FManager);
      FManager := nil;
    end;
end;

procedure TZTTSScriptMakerForm.PaintBoxHeaderPaint(Sender: TObject);
begin
  PaintTSHeader(PaintBoxHeader, C32(17, 24, 39), C32(30, 41, 59), C32(212, 175, 55), 3);
end;

procedure TZTTSScriptMakerForm.AddLog(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss', Now) + '  ' + S;
  FLog := FLog + line + #13#10;
end;

procedure TZTTSScriptMakerForm.SetStatus(const S: string; AOk: Boolean);
begin
  LblStatus.Caption := S;
  if AOk then LblStatus.Font.Color := C32(22, 163, 74)
  else LblStatus.Font.Color := C32(220, 38, 38);
  AddLog(S);
end;

function TZTTSScriptMakerForm.CurrentSpeed: Double;
begin
  Result := TrkSpeed.Position / 100.0;
end;

function TZTTSScriptMakerForm.CurrentVoiceId: string;
begin
  Result := '';
  if (CmbVoice.ItemIndex >= 0) and (CmbVoice.ItemIndex < FVoiceIds.Count) then
    Result := FVoiceIds[CmbVoice.ItemIndex];
end;

function TZTTSScriptMakerForm.ComposeScript: string;
begin
  Result := 'Introducing ' + Trim(EdTitle.Text) + '. From ' + Trim(EdBrand.Text) +
    ', ' + Trim(EdFeature.Text) + '. ' + Trim(EdCta.Text);
  if (Length(Result) > 0) and (Result[Length(Result)] <> '.') then Result := Result + '.';
end;

procedure TZTTSScriptMakerForm.FillVoices(C: TTTSClient);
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

procedure TZTTSScriptMakerForm.InitService;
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
          TTSClientBye(C, 'scriptmaker init', TTS_TIMEOUT_FAST_MS);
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

procedure TZTTSScriptMakerForm.StartSynth(const AOutPath: string);
begin
  if FBusy or (FWorker <> nil) then Exit;
  if not FServiceReady then
    begin
      SetStatus('服务尚未就绪，无法合成。', False);
      Exit;
    end;
  if Trim(MemoPreview.Text) = '' then
    MemoPreview.Text := ComposeScript;
  if Trim(MemoPreview.Text) = '' then
    begin
      SetStatus('配音稿为空，请先填写字段或输入预览文本。', False);
      Exit;
    end;
  FBusy := True;
  BtnSpeak.Enabled := False;
  ProgressBusy.Position := 15;
  FLastText := Trim(MemoPreview.Text);
  FLastVoice := CurrentVoiceId;
  FWorker := TTTSOneShotThread.Create(True);
  FWorker.Endpoint := FEndpoint;
  FWorker.Engine := CEngineId;
  FWorker.Voice := FLastVoice;
  FWorker.Speed := CurrentSpeed;
  FWorker.Text := TPascalString(FLastText);
  FWorker.OutPath := AOutPath;
  FWorker.Start;
  SetStatus('正在合成配音稿，请稍候...', True);
  TimerPoll.Enabled := True;
end;

procedure TZTTSScriptMakerForm.PollWorker;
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
  BtnSpeak.Enabled := True;
  ProgressBusy.Position := 100;
  if FLastResult.Ok then
    begin
      FPassed := 1;
      SetStatus('配音稿合成完成：' + FormatFloat('0.00', FLastResult.DurationS) + ' s。', True);
      MemoResult.Text :=
        '状态: 成功' + #13#10 +
        '引擎: ' + string(FLastResult.Engine.Text) + #13#10 +
        '音色: ' + string(FLastResult.Voice.Text) + #13#10 +
        '文案字数: ' + IntToStr(FLastResult.TextChars) + #13#10 +
        '时长: ' + FormatFloat('0.00', FLastResult.DurationS) + ' s' + #13#10 +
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

procedure TZTTSScriptMakerForm.FinishAuto;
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
    '{"name":"script_built","ok":' + BoolJson(Pos(Trim(EdTitle.Text), FLastText) > 0) + ',"detail":"' + JsonEsc(ClipText(FLastText, 100)) + '"},' +
    '{"name":"synthesis","ok":' + BoolJson(FLastResult.Ok) + ',"detail":"' + JsonEsc(detailText) + '"}' +
    ']}';
  WriteRunLog(logFile, FLog);
  SaveGuiResult(resFile, 'scriptmaker', CEngineId, CEngineTitle, FServiceReady, FServiceMsg,
    FLastVoice, FLastText, FLastPath, extra, FLog, shot, FLastResult, FPassed, FTotal);
  if (FPassed >= FTotal) and (FTotal > 0) then FExitCode := 0 else FExitCode := 1;
  Close;
end;

procedure TZTTSScriptMakerForm.TimerPollTimer(Sender: TObject);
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
          EdTitle.Text := CDefTitle;
          EdBrand.Text := CDefBrand;
          EdFeature.Text := CDefFeature;
          EdCta.Text := CDefCta;
          MemoPreview.Text := ComposeScript;
          if FServiceReady then
            StartSynth(TTSSideFile('_scriptmaker_auto.wav'))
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

procedure TZTTSScriptMakerForm.BtnBuildClick(Sender: TObject);
begin
  MemoPreview.Text := ComposeScript;
  SetStatus('已根据四个字段生成配音稿。', True);
end;

procedure TZTTSScriptMakerForm.BtnSpeakClick(Sender: TObject);
begin
  StartSynth('');
end;

procedure TZTTSScriptMakerForm.BtnPlayClick(Sender: TObject);
begin
  if FLastPath = '' then SetStatus('还没有可播放的 WAV。', False)
  else if PlayWav(FLastPath) then AddLog('playing ' + ExtractFileName(FLastPath))
  else SetStatus('播放失败：' + ExtractFileName(FLastPath), False);
end;

procedure TZTTSScriptMakerForm.BtnFolderClick(Sender: TObject);
begin
  if FLastPath <> '' then OpenFolder(ExtractFileDir(FLastPath))
  else if FInfo.Ok and (FInfo.OutDir.Text <> '') then OpenFolder(string(FInfo.OutDir.Text))
  else OpenFolder(GuiExeDir);
end;

procedure TZTTSScriptMakerForm.TrkSpeedChange(Sender: TObject);
begin
  LblSpeedVal.Caption := FormatFloat('0.00', TrkSpeed.Position / 100.0) + 'x';
end;

end.
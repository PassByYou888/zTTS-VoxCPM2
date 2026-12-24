program _1652_ZTTS_VoxCPM2_Story;
{ _1652_ZTTS_VoxCPM2_Story - zTTS-VoxCPM2 Story (Lazarus + FPC + LCL).
  UI is defined in the paired .lfm design file; this program only boots it.
  Command line: --auto  --endpoint=ipc:tts  --shot=<png path> }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  SysUtils, Interfaces, Forms, ZTTSStory.Form;

var
  ZTTSStoryForm: TZTTSStoryForm;
begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'VoxCPM2 Cinema - Feature Timeline';
  Application.CreateForm(TZTTSStoryForm, ZTTSStoryForm);
  Application.Run;
  ExitCode := GDemoExitCode;
end.
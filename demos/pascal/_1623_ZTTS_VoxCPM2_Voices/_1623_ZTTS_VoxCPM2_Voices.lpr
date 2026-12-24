program _1623_ZTTS_VoxCPM2_Voices;
{ _1623_ZTTS_VoxCPM2_Voices - zTTS-VoxCPM2 Voice Preview (Lazarus + FPC + LCL).
  UI is defined in the paired .lfm design file; this program only boots it.
  Command line: --auto  --endpoint=ipc:tts  --shot=<png path> }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  SysUtils, Interfaces, Forms, ZTTSVoices.Form;

var
  ZTTSVoicesForm: TZTTSVoicesForm;
begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'zTTS-VoxCPM2 Voice Preview';
  Application.CreateForm(TZTTSVoicesForm, ZTTSVoicesForm);
  Application.Run;
  ExitCode := GDemoExitCode;
end.
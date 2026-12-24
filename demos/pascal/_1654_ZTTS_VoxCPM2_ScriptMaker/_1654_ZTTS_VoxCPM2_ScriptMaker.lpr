program _1654_ZTTS_VoxCPM2_ScriptMaker;
{ _1654_ZTTS_VoxCPM2_ScriptMaker - zTTS-VoxCPM2 ScriptMaker (Lazarus + FPC + LCL).
  UI is defined in the paired .lfm design file; this program only boots it.
  Command line: --auto  --endpoint=ipc:tts  --shot=<png path> }
{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  SysUtils, Interfaces, Forms, ZTTSScriptMaker.Form;

var
  ZTTSScriptMakerForm: TZTTSScriptMakerForm;
begin
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'VoxCPM2 Cinema - Trailer Writer';
  Application.CreateForm(TZTTSScriptMakerForm, ZTTSScriptMakerForm);
  Application.Run;
  ExitCode := GDemoExitCode;
end.
unit TTSDemo.Kit;

{ Shared LCL helpers for the TTS-LF Pascal demos.

  * side files next to the exe, --name=value switches
  * gradient/rounded-card drawing helpers and text fitting
  * real WAV peak extraction for waveform previews
  * PrintWindow(PW_RENDERFULLCONTENT) window capture to PNG (no cursor)
  * Windows WAV playback through winmm!sndPlaySoundW (async) }

{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Types, Math, Controls, Forms, Graphics, Windows,
  Z.Core, Z.MemoryRaster;

type
  TDoubleArray = array of Double;

function TTSExeDir: string;
function TTSExeBase: string;
function TTSSideFile(const Suffix: string): string;
function CmdValue(const AName, ADefault: string): string;
function CmdInt(const AName: string; const ADefault: Integer): Integer;
function HasCmd(const AName: string): Boolean;
function BoolWord(const V: Boolean): string;

function MakeRect(ALeft, ATop, ARight, ABottom: Integer): TRect;
function MakePoint(AX, AY: Integer): TPoint;
function C32(R, G, B: Byte): TColor;
function BlendColor(A, B: TColor; T: Double): TColor;
procedure FillGradientH(C: TCanvas; const R: TRect; C1, C2: TColor);
procedure FillGradientV(C: TCanvas; const R: TRect; C1, C2: TColor);
procedure FillRoundRect(C: TCanvas; const R: TRect; Radius: Integer;
  Fill, Border: TColor; BorderWidth: Integer = 0);
procedure DrawCard(C: TCanvas; const R: TRect; Radius: Integer;
  Fill, Border: TColor; Shadow: Boolean = True);
procedure DrawTextAt(C: TCanvas; X, Y: Integer; const S: string;
  SizePt: Integer; Color: TColor; Bold: Boolean = False;
  const FontName: string = 'Microsoft YaHei UI');
function TextWidthPx(C: TCanvas; const S: string): Integer;
function Ellipsize(C: TCanvas; const S: string; MaxW: Integer): string;
function RectHas(const R: TRect; X, Y: Integer): Boolean;
function FormatBytes(N: Int64): string;
function FormatClock(Sec: Double): string;
function PlayWav(const AFile: string): Boolean;
procedure StopWav;
function OpenFolder(const APath: string): Boolean;
function WriteFileBytes(const AFile: string; const Bytes: TBytes): Boolean;

function ReadWavPeaks(const APath: string; Bars: Integer;
  out Peaks: TDoubleArray; out WavDuration: Double): Boolean;
function TTSCaptureForm(AForm: TForm; const AFileName: string;
  out ADetail: string): Boolean;
function WriteFileTextUtf8(const AFile, AText: string): Boolean;
procedure AppendLogLine(var ALog: string; const S: string);

implementation

function PrintWindow(hWnd: HWND; hdcBlt: HDC; nFlags: Cardinal): BOOL; stdcall;
  external 'user32.dll' name 'PrintWindow';
function sndPlaySoundW(lpszSound: PWideChar; fuSound: UINT): BOOL; stdcall;
  external 'winmm.dll' name 'sndPlaySoundW';
function ShellExecuteW(hWnd: HWND; lpOperation, lpFile, lpParameters, lpDirectory: PWideChar;
  nShowCmd: Integer): THandle; stdcall; external 'shell32.dll' name 'ShellExecuteW';

const
  C_PW_RENDERFULLCONTENT = 2;
  SND_ASYNC = $0001;
  SND_NODEFAULT = $0002;
  SND_FILENAME = $00020000;

function TTSExeDir: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function TTSExeBase: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
end;

function TTSSideFile(const Suffix: string): string;
begin
  if (Suffix = '') or (Suffix[1] = '_') then
    Result := TTSExeDir + TTSExeBase + Suffix
  else
    Result := TTSExeDir + TTSExeBase + '_' + Suffix;
end;

function CmdValue(const AName, ADefault: string): string;
var
  i: Integer;
  a, prefix, value: string;
begin
  Result := ADefault;
  prefix := '--' + LowerCase(AName) + '=';
  for i := 1 to ParamCount do
    begin
      a := ParamStr(i);
      if LowerCase(a) = '--' + LowerCase(AName) then
        begin
          if (i < ParamCount) and (Copy(ParamStr(i + 1), 1, 2) <> '--') then
            Exit(ParamStr(i + 1));
          Exit('1');
        end;
      if Copy(LowerCase(a), 1, Length(prefix)) = prefix then
        begin
          value := Copy(a, Length(prefix) + 1, MaxInt);
          Exit(value);
        end;
    end;
end;

function CmdInt(const AName: string; const ADefault: Integer): Integer;
begin
  Result := StrToIntDef(CmdValue(AName, IntToStr(ADefault)), ADefault);
end;

function HasCmd(const AName: string): Boolean;
var
  i: Integer;
  a, low: string;
begin
  Result := False;
  low := LowerCase(AName);
  for i := 1 to ParamCount do
    begin
      a := ParamStr(i);
      if (LowerCase(a) = '--' + low) or
         (Copy(LowerCase(a), 1, Length(low) + 3) = '--' + low + '=') then
        Exit(True);
    end;
end;

function BoolWord(const V: Boolean): string;
begin
  if V then Result := 'true' else Result := 'false';
end;

function MakeRect(ALeft, ATop, ARight, ABottom: Integer): TRect;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Right := ARight;
  Result.Bottom := ABottom;
end;

function MakePoint(AX, AY: Integer): TPoint;
begin
  Result.X := AX;
  Result.Y := AY;
end;

function C32(R, G, B: Byte): TColor;
begin
  Result := TColor(R or (G shl 8) or (B shl 16));
end;

function ColorR(C: TColor): Byte; inline;
begin
  Result := Byte(C and $FF);
end;
function ColorG(C: TColor): Byte; inline;
begin
  Result := Byte((C shr 8) and $FF);
end;
function ColorB(C: TColor): Byte; inline;
begin
  Result := Byte((C shr 16) and $FF);
end;

function BlendColor(A, B: TColor; T: Double): TColor;
begin
  if T < 0 then T := 0;
  if T > 1 then T := 1;
  Result := C32(
    Round(ColorR(A) + (ColorR(B) - ColorR(A)) * T),
    Round(ColorG(A) + (ColorG(B) - ColorG(A)) * T),
    Round(ColorB(A) + (ColorB(B) - ColorB(A)) * T));
end;

procedure FillGradientV(C: TCanvas; const R: TRect; C1, C2: TColor);
var
  y, h: Integer;
  t: Double;
begin
  h := R.Bottom - R.Top;
  if h <= 0 then Exit;
  C.Pen.Style := psSolid;
  for y := 0 to h - 1 do
    begin
      t := y / h;
      C.Pen.Color := BlendColor(C1, C2, t);
      C.MoveTo(R.Left, R.Top + y);
      C.LineTo(R.Right, R.Top + y);
    end;
end;

procedure FillGradientH(C: TCanvas; const R: TRect; C1, C2: TColor);
var
  x, w: Integer;
  t: Double;
begin
  w := R.Right - R.Left;
  if w <= 0 then Exit;
  C.Pen.Style := psSolid;
  for x := 0 to w - 1 do
    begin
      t := x / w;
      C.Pen.Color := BlendColor(C1, C2, t);
      C.MoveTo(R.Left + x, R.Top);
      C.LineTo(R.Left + x, R.Bottom);
    end;
end;

procedure FillRoundRect(C: TCanvas; const R: TRect; Radius: Integer;
  Fill, Border: TColor; BorderWidth: Integer);
begin
  C.Brush.Style := bsSolid;
  C.Brush.Color := Fill;
  if BorderWidth > 0 then
    begin
      C.Pen.Style := psSolid;
      C.Pen.Color := Border;
      C.Pen.Width := BorderWidth;
    end
  else
    C.Pen.Style := psClear;
  C.RoundRect(R.Left, R.Top, R.Right, R.Bottom, Radius * 2, Radius * 2);
  C.Pen.Style := psSolid;
  C.Pen.Width := 1;
end;

procedure DrawCard(C: TCanvas; const R: TRect; Radius: Integer;
  Fill, Border: TColor; Shadow: Boolean);
var
  sr: TRect;
begin
  if Shadow then
    begin
      sr := MakeRect(R.Left + 5, R.Top + 7, R.Right + 5, R.Bottom + 7);
      FillRoundRect(C, sr, Radius, C32(4, 8, 18), C32(4, 8, 18), 0);
    end;
  FillRoundRect(C, R, Radius, Fill, Border, 1);
end;

procedure DrawTextAt(C: TCanvas; X, Y: Integer; const S: string;
  SizePt: Integer; Color: TColor; Bold: Boolean; const FontName: string);
begin
  C.Font.Name := FontName;
  C.Font.Size := SizePt;
  if Bold then
    C.Font.Style := [fsBold]
  else
    C.Font.Style := [];
  C.Font.Color := Color;
  C.Brush.Style := bsClear;
  C.TextOut(X, Y, S);
end;

function TextWidthPx(C: TCanvas; const S: string): Integer;
begin
  Result := C.TextWidth(S);
end;

function Ellipsize(C: TCanvas; const S: string; MaxW: Integer): string;
var
  n: Integer;
begin
  Result := S;
  if (MaxW <= 0) or (C.TextWidth(Result) <= MaxW) then
    Exit;
  n := Length(Result);
  while (n > 1) and (C.TextWidth(Copy(Result, 1, n) + '…') > MaxW) do
    Dec(n);
  Result := Copy(Result, 1, n) + '…';
end;

function RectHas(const R: TRect; X, Y: Integer): Boolean;
begin
  Result := (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom);
end;

function FormatBytes(N: Int64): string;
begin
  if N >= 1048576 then
    Result := FormatFloat('0.00', N / 1048576.0) + ' MB'
  else if N >= 1024 then
    Result := FormatFloat('0.0', N / 1024.0) + ' KB'
  else
    Result := IntToStr(N) + ' B';
end;

function FormatClock(Sec: Double): string;
var
  total, m, s: Integer;
  frac: Integer;
begin
  if Sec < 0 then Sec := 0;
  total := Round(Sec * 100);
  frac := total mod 100;
  total := total div 100;
  m := total div 60;
  s := total mod 60;
  Result := Format('%d:%02d.%02d', [m, s, frac]);
end;

function PlayWav(const AFile: string): Boolean;
var
  ws: WideString;
begin
  Result := False;
  if not FileExists(AFile) then Exit;
  ws := WideString(AFile);
  Result := sndPlaySoundW(PWideChar(ws), SND_FILENAME or SND_ASYNC or SND_NODEFAULT);
end;

procedure StopWav;
begin
  sndPlaySoundW(nil, 0);
end;

function OpenFolder(const APath: string): Boolean;
var
  ws: WideString;
  r: THandle;
begin
  Result := False;
  if APath = '' then Exit;
  ws := WideString(APath);
  r := ShellExecuteW(0, 'open', PWideChar(ws), nil, nil, 1);
  Result := NativeInt(r) > 32;
end;

function WriteFileBytes(const AFile: string; const Bytes: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  if Length(Bytes) = 0 then Exit;
  try
    fs := TFileStream.Create(AFile, fmCreate);
    try
      fs.WriteBuffer(Bytes[0], Length(Bytes));
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function ReadWavPeaks(const APath: string; Bars: Integer;
  out Peaks: TDoubleArray; out WavDuration: Double): Boolean;
var
  fs: TFileStream;
  data: TBytes;
  i, p, n, dataPos, dataLen, channels, bits, bytesPerSample, frames: Integer;
  pos, chunkSize, fmtRate: Integer;
  tag, sz: Cardinal;
  v, peak, maxPeak: Double;
  sample: SmallInt;
  b0, b1: Integer;
  bucket: Integer;
  frameStart, frameEnd, idx, k: Integer;
begin
  Result := False;
  SetLength(Peaks, 0);
  WavDuration := 0;
  if not FileExists(APath) then Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(data, fs.Size);
      if Length(data) > 0 then
        fs.ReadBuffer(data[0], Length(data));
    finally
      fs.Free;
    end;
  except
    Exit;
  end;
  if Length(data) < 44 then Exit;
  if not ((data[0] = Ord('R')) and (data[1] = Ord('I')) and
          (data[2] = Ord('F')) and (data[3] = Ord('F'))) then Exit;

  p := 12;
  dataPos := -1;
  dataLen := 0;
  channels := 1;
  bits := 16;
  fmtRate := 24000;
  while p + 8 <= Length(data) do
    begin
      tag := Cardinal(data[p]) or (Cardinal(data[p + 1]) shl 8) or
        (Cardinal(data[p + 2]) shl 16) or (Cardinal(data[p + 3]) shl 24);
      sz := Cardinal(data[p + 4]) or (Cardinal(data[p + 5]) shl 8) or
        (Cardinal(data[p + 6]) shl 16) or (Cardinal(data[p + 7]) shl 24);
      if tag = $20746D66 then // 'fmt '
        begin
          if p + 8 + 16 <= Length(data) then
            begin
              channels := Integer(data[p + 10]) or (Integer(data[p + 11]) shl 8);
              fmtRate := Integer(data[p + 12]) or (Integer(data[p + 13]) shl 8) or
                (Integer(data[p + 14]) shl 16) or (Integer(data[p + 15]) shl 24);
              bits := Integer(data[p + 22]) or (Integer(data[p + 23]) shl 8);
            end;
        end
      else if tag = $61746164 then // 'data'
        begin
          dataPos := p + 8;
          dataLen := Integer(sz);
          if dataPos + dataLen > Length(data) then
            dataLen := Length(data) - dataPos;
          Break;
        end;
      Inc(p, 8 + Integer(sz) + (Integer(sz) and 1));
    end;
  if (dataPos < 0) or (dataLen <= 0) or (Bars <= 0) then Exit;
  bytesPerSample := bits div 8;
  if (bytesPerSample < 1) or (channels < 1) then Exit;
  frames := dataLen div (bytesPerSample * channels);
  if frames <= 0 then Exit;
  if fmtRate > 0 then
    WavDuration := frames / fmtRate;
  SetLength(Peaks, Bars);
  for i := 0 to Bars - 1 do
    Peaks[i] := 0;
  maxPeak := 0.0001;
  for i := 0 to Bars - 1 do
    begin
      frameStart := (Int64(i) * frames) div Bars;
      frameEnd := (Int64(i + 1) * frames) div Bars;
      if frameEnd <= frameStart then frameEnd := frameStart + 1;
      bucket := 0;
      for k := frameStart to frameEnd - 1 do
        begin
          idx := dataPos + k * channels * bytesPerSample;
          if bytesPerSample = 2 then
            begin
              b0 := data[idx];
              b1 := data[idx + 1];
              sample := SmallInt(b0 or (b1 shl 8));
              if sample < 0 then bucket := Abs(Integer(sample)) else bucket := sample;
            end
          else if bytesPerSample = 1 then
            begin
              bucket := Abs(Integer(data[idx]) - 128) * 256;
            end;
          if bucket > 32767 then bucket := 32767;
          if bucket > Round(Peaks[i] * 32767) then
            Peaks[i] := bucket / 32767.0;
        end;
      if Peaks[i] > maxPeak then maxPeak := Peaks[i];
    end;
  for i := 0 to Bars - 1 do
    if maxPeak > 0 then
      begin
        Peaks[i] := Peaks[i] / maxPeak;
        if Peaks[i] > 1.0 then Peaks[i] := 1.0;
      end;
  Result := True;
end;

function TTSCaptureForm(AForm: TForm; const AFileName: string;
  out ADetail: string): Boolean;
var
  wr: TRect;
  w, h, x, y: Integer;
  screenDC, memDC: HDC;
  bmi: TBitmapInfo;
  bits: Pointer;
  hbm: HBITMAP;
  oldObj: HGDIOBJ;
  raster: TMRaster;
  src: PByte;
  dstLine: PRColorArray;
  printed: Boolean;
begin
  Result := False;
  ADetail := '';
  if (AForm = nil) or (not AForm.HandleAllocated) then
    begin
      ADetail := 'form has no window handle';
      Exit;
    end;
  if not GetWindowRect(AForm.Handle, wr) then
    begin
      ADetail := 'GetWindowRect failed';
      Exit;
    end;
  w := wr.Right - wr.Left;
  h := wr.Bottom - wr.Top;
  if (w <= 0) or (h <= 0) then
    begin
      ADetail := 'window has no area';
      Exit;
    end;
  screenDC := GetDC(0);
  if screenDC = 0 then
    begin
      ADetail := 'GetDC(0) failed';
      Exit;
    end;
  memDC := CreateCompatibleDC(screenDC);
  if memDC = 0 then
    begin
      ReleaseDC(0, screenDC);
      ADetail := 'CreateCompatibleDC failed';
      Exit;
    end;
  ZeroMemory(@bmi, SizeOf(bmi));
  bmi.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
  bmi.bmiHeader.biWidth := w;
  bmi.bmiHeader.biHeight := -h;
  bmi.bmiHeader.biPlanes := 1;
  bmi.bmiHeader.biBitCount := 32;
  bmi.bmiHeader.biCompression := BI_RGB;
  bits := nil;
  hbm := CreateDIBSection(screenDC, bmi, DIB_RGB_COLORS, bits, 0, 0);
  if (hbm = 0) or (bits = nil) then
    begin
      DeleteDC(memDC);
      ReleaseDC(0, screenDC);
      ADetail := 'CreateDIBSection failed';
      Exit;
    end;
  raster := nil;
  oldObj := SelectObject(memDC, hbm);
  try
    printed := PrintWindow(AForm.Handle, memDC, C_PW_RENDERFULLCONTENT);
    if not printed then
      BitBlt(memDC, 0, 0, w, h, screenDC, wr.Left, wr.Top, SRCCOPY);
    raster := NewRaster();
    raster.SetSize(w, h, RColor(0, 0, 0));
    for y := 0 to h - 1 do
      begin
        src := PByte(NativeUInt(bits) + NativeUInt(y) * NativeUInt(w * 4));
        dstLine := raster.ScanLine[y];
        for x := 0 to w - 1 do
          dstLine^[x] := RColor(src[x * 4 + 2], src[x * 4 + 1], src[x * 4 + 0], 255);
      end;
    ADetail := Format('%s %dx%d', [BoolToStr(printed, True), w, h]);
    try
      raster.SaveToPNGFile(AFileName);
      Result := True;
    except
      on e: Exception do
        ADetail := ADetail + ' save failed: ' + e.Message;
    end;
  finally
    if raster <> nil then
      DisposeObject(raster);
    SelectObject(memDC, oldObj);
    DeleteObject(hbm);
    DeleteDC(memDC);
    ReleaseDC(0, screenDC);
  end;
end;

function WriteFileTextUtf8(const AFile, AText: string): Boolean;
var
  fs: TFileStream;
  bytes: RawByteString;
begin
  Result := False;
  bytes := RawByteString(AText);
  try
    fs := TFileStream.Create(AFile, fmCreate);
    try
      fs.WriteBuffer(bytes[1], Length(bytes));
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

procedure AppendLogLine(var ALog: string; const S: string);
begin
  ALog := ALog + FormatDateTime('hh:nn:ss', Now) + '  ' + S + #13#10;
end;

end.
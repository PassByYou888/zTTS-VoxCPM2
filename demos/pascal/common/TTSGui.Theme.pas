unit TTSGui.Theme;

{ Shared visual identity helper for the zTTS showcase GUI demos.
  The header backdrop is a standard LCL TPaintBox declared in each .lfm;
  this unit only supplies its OnPaint drawing so every engine can carry a
  distinct gradient and accent composition without runtime control creation.
  Decorative shapes stay deliberately low-contrast and hug the right edge so
  the title, purpose text and engine badge always remain easy to read. }

{$mode objfpc}{$H+}
{$CODEPAGE UTF8}

interface

uses
  Classes, SysUtils, Types, Graphics, ExtCtrls, TTSDemo.Kit;

procedure PaintTSHeader(APaint: TPaintBox; AC1, AC2, AAccent: TColor; AStyle: Integer);

implementation

procedure PaintTSHeader(APaint: TPaintBox; AC1, AC2, AAccent: TColor; AStyle: Integer);
var
  W, H: Integer;
  C: TCanvas;
  Soft, Softer, Tint: TColor;
begin
  if APaint = nil then Exit;
  W := APaint.Width;
  H := APaint.Height;
  if (W <= 0) or (H <= 0) then Exit;
  C := APaint.Canvas;
  FillGradientH(C, Rect(0, 0, W, H), AC1, AC2);
  Soft := BlendColor(AC2, AAccent, 0.16);
  Softer := BlendColor(AC1, AAccent, 0.08);
  Tint := BlendColor(AC2, AAccent, 0.26);
  case Abs(AStyle) mod 4 of
    0:
      begin
        { overlapping storybook bubbles, hugging the right edge }
        FillRoundRect(C, Rect(W - 300, -130, W + 110, 280), 170, Soft, Soft, 0);
        FillRoundRect(C, Rect(W - 440, 76, W - 210, 230), 96, Softer, Softer, 0);
        FillRoundRect(C, Rect(W - 74, 116, W - 20, 170), 27, Tint, Tint, 0);
      end;
    1:
      begin
        { stacked stage ribbons along the right side }
        FillRoundRect(C, Rect(W - 310, -40, W + 40, 58), 24, Softer, Softer, 0);
        FillRoundRect(C, Rect(W - 280, 92, W + 40, 172), 30, Soft, Soft, 0);
        FillRoundRect(C, Rect(W - 360, 148, W - 210, 158), 5, Tint, Tint, 0);
      end;
    2:
      begin
        { concentric halo rings - cloning lab }
        FillRoundRect(C, Rect(W - 250, -120, W + 110, 240), 190, Softer, Softer, 0);
        FillRoundRect(C, Rect(W - 205, -60, W + 60, 205), 150, Soft, Soft, 0);
        FillRoundRect(C, Rect(W - 140, 20, W - 20, 140), 60, Tint, Tint, 0);
      end;
    3:
      begin
        { soft spotlight columns - cinema / stage }
        FillRoundRect(C, Rect(W - 330, -90, W - 240, H + 90), 54, Softer, Softer, 0);
        FillRoundRect(C, Rect(W - 220, -110, W - 125, H + 80), 52, Soft, Soft, 0);
        FillRoundRect(C, Rect(W - 100, -80, W + 20, H + 70), 58, Softer, Softer, 0);
        FillRoundRect(C, Rect(W - 380, 28, W - 330, 38), 5, Tint, Tint, 0);
      end;
  end;
  { crisp brand edge: 8px accent rail + 3px base line }
  C.Brush.Color := AAccent;
  C.FillRect(Rect(0, 0, 8, H));
  C.FillRect(Rect(0, H - 3, W, H));
  C.Brush.Style := bsClear;
end;

end.
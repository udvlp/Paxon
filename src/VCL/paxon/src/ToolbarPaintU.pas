//
//  PAXON Packet Radio Terminal
//
//  Copyright 1996-2026 Ulf Haueisen <ulf@paxon.app>, Frankfurt, Germany
//
//  This file is part of PAXON.
//
//  SPDX-License-Identifier: MIT
//  PAXON is licensed under the MIT License; see LICENSE.md in the project root.
//


unit ToolbarPaintU;


// Drawing of the bars, menus and the status bar (ToolbarU, StatusbarU) in the
// Office XP style. All GDI drawing of these units is here: the colors derived
// from the system colors, items, frames, separators, the chevron, images
// (highlighted, with shadow, disabled) and the shadow of the popup menus.


interface


uses
  Windows, Messages, SysUtils, Classes, Graphics, Controls, Forms, ImgList;


const
  // DrawText: evaluate prefix characters, but do not underline
  DT_HIDEPREFIX = $00100000;

  ToolbarItemMargin = 2;        // button frame to content, all sides
  MenuItemMarginX = 1;          // menu item frame to content
  MenuItemMarginY = 3;
  MenuImageTextSpace = 5;       // image strip to text
  MenuCaptionMargin = 3;        // left and right of the text
  MenuSeparatorHeight = 3;
  ToolbarSeparatorWidth = 6;
  ToolbarBorder = 2;            // non-client frame of a docked bar
  PopupBorderY = 2;             // non-client frame of a popup (X: PopupBorderX)
  StatusPaneMarginLeft = 1;
  StatusPaneMarginTop = 1;
  StatusPaneMarginRight = 3;
  StatusPaneMarginBottom = 1;


type

  // Where an item is drawn
  TItemPlace = (plToolbar, plMenuBar, plPopup, plChevron);

  THover = (hvNone, hvMouse, hvKeyboard);

  TItemInfo = record
    Place: TItemPlace;
    Enabled: Boolean;
    Checked: Boolean;
    Pushed: Boolean;
    PopupParent: Boolean;       // bar button whose menu is open
    Submenu: Boolean;
    Hover: THover;
    PopupMargin: Integer;       // width of the image strip in menus
  end;


  // Shadow of a popup (as in Office XP): bottom and right edge, also
  // below the bar button the menu belongs to
  TPopupShadow = class
  private
    FParts: array [0..4] of TCustomControl;
  public
    constructor Create (ParentRect, PopupRect: TRect);
    destructor  Destroy; override;
    procedure   Show (PopupHandle: HWND);
  end;


var
  // Font of the bars and menus: the system menu font
  ToolbarFont: TFont;


// After changes of the system colors or settings
procedure   UpdateToolbarLook;

// Canvas for measuring text (font is set by the caller)
function    MeasureCanvas: TCanvas;

function    BarColor (MenuBar: Boolean): TColor;
function    PopupColor: TColor;
function    PopupBorderX (Chevron: Boolean): Integer;
function    ItemTextColor (const Info: TItemInfo): TColor;
function    StatusTextColor: TColor;

function    FillRectEx (DC: HDC; const R: TRect; Color: TColor): Boolean;

procedure   DrawToolbarButton (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
procedure   DrawMenuItem (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
procedure   DrawItemText (Canvas: TCanvas; R: TRect; const Text: String; Format: Cardinal);
procedure   DrawItemImage (Canvas: TCanvas; R: TRect; const Info: TItemInfo; Images: TCustomImageList; Index: Integer);
procedure   DrawCheckMark (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
procedure   DrawSeparator (DC: HDC; R: TRect; Place: TItemPlace; PopupMargin: Integer);
procedure   DrawChevron (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);

// Non-client frame of a docked bar; R: window rectangle from (0,0)
procedure   DrawToolbarFrame (Canvas: TCanvas; R: TRect; DockColor: TColor; MenuBar: Boolean);
// Frame of a popup; ParentRect: the bar button (window coordinates of the popup) or empty
procedure   DrawPopupFrame (Canvas: TCanvas; R: TRect; const ParentRect: TRect);

procedure   DrawStatusPane (DC: HDC; R: TRect; Last: Boolean);
procedure   DrawSizeGrip (DC: HDC; const R: TRect);


implementation


{$R-}{$Q-}


type
  TBtnState = (bsNormal, bsDisabled, bsSelected, bsPressed, bsHot, bsDisabledHot, bsSelectedHot, bsPopupParent);
  TMenuState = (msNormal, msDisabled, msHot, msDisabledHot);
  TPart = (ptBody, ptText, ptFrame);


var
  MenubarColorValue: TColor;
  ToolbarColorValue: TColor;
  PopupColorValue: TColor;
  PopupFrameColor: TColor;
  BtnColors: array [TBtnState, TPart] of TColor;
  MenuColors: array [TMenuState, TPart] of TColor;
  SeparatorColor: TColor;
  StatusPaneColor: TColor;
  HighContrast: Boolean;          // button face white or black
  WorkBitmap: TBitmap;            // 32 bit: measuring, image effects
  MonoBitmap: TBitmap;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Colors
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


const
  WeightR: Single = 0.764706;
  WeightG: Single = 1.52941;
  WeightB: Single = 0.254902;


function    RGBOf (C: TColor): TColor;
begin
  if (C < 0) then result := GetSysColor (C and $FF) else result := C;
end;


// C1 with weight W1 (of 100, or of 1000 if W1 >= 100) mixed with C2
function    Blend (C1, C2: TColor; W1: Integer): TColor;
var
  W2, D, F: Integer;

  function  Mix (Shift: Integer): Integer;
  begin
    result := ((C1 shr Shift and $FF) * W1 + (C2 shr Shift and $FF) * W2 + F) div D and $FF;
  end;

begin
  C1 := RGBOf (C1);
  C2 := RGBOf (C2);
  if (W1 >= 100) then D := 1000 else D := 100;
  W2 := D - W1;
  F := D div 2;
  result := Mix (16) shl 16 or Mix (8) shl 8 or Mix (0);
end;


function    ColorIntensity (C: TColor): Integer;
begin
  C := RGBOf (C);
  result := ((C shr 16 and $FF) * 30 + (C shr 8 and $FF) * 150 + (C and $FF) * 76) shr 8;
end;


// with Single intermediate results: Extended would round some colors differently
function    ColorDistance (C1, C2: Integer): Single;
var
  D: Integer;
begin
  D := (C1 and $FF) - (C2 and $FF);
  result := Sqr (D * WeightR);
  D := (C1 shr 8 and $FF) - (C2 shr 8 and $FF);
  result := result + Sqr (D * WeightG);
  D := (C1 shr 16) - (C2 shr 16);
  result := result + Sqr (D * WeightB);
  result := Sqrt (result);
end;


function    AdjustedThreshold (BackgroundIntensity, Threshold: Single): Single;
begin
  if (BackgroundIntensity < 220) then result := (2 - BackgroundIntensity / 220) * Threshold else result := Threshold;
end;


// Moves Color away from the background until the distance reaches Threshold
procedure   AdjustContrast (var Color: Integer; Background: Integer; Threshold: Single);
var
  X, Y, Z, R, G, B, I1, I2, S, Q, W: Single;
  RR, GG, BB: Integer;
  Invert: Boolean;
begin
  I1 := ColorDistance (Color, 0);
  I2 := ColorDistance (Background, 0);
  Threshold := AdjustedThreshold (I2, Threshold);
  if (I1 > I2) then Invert := I2 < 442 - Threshold else Invert := I2 < Threshold;
  X := (Background and $FF) * WeightR;
  Y := (Background shr 8 and $FF) * WeightG;
  Z := (Background shr 16) * WeightB;
  R := (Color and $FF) * WeightR;
  G := (Color shr 8 and $FF) * WeightG;
  B := (Color shr 16) * WeightB;
  if (Invert) then begin
    R := 195 - R;
    G := 390 - G;
    B := 65 - B;
    X := 195 - X;
    Y := 390 - Y;
    Z := 65 - Z;
  end;
  S := Sqrt (Sqr (B) + Sqr (G) + Sqr (R));
  if (S < 0.01) then S := 0.01;
  Q := (R * X + G * Y + B * Z) / S;
  X := Q / S * R - X;
  Y := Q / S * G - Y;
  Z := Q / S * B - Z;
  W := Sqrt (Sqr (Threshold) - Sqr (X) - Sqr (Y) - Sqr (Z));
  R := (Q - W) * R / S;
  G := (Q - W) * G / S;
  B := (Q - W) * B / S;
  if (Invert) then begin
    R := 195 - R;
    G := 390 - G;
    B := 65 - B;
  end;
  if (R < 0) then R := 0 else if (R > 195) then R := 195;
  if (G < 0) then G := 0 else if (G > 390) then G := 390;
  if (B < 0) then B := 0 else if (B > 65) then B := 65;
  RR := Trunc (R * (1 / WeightR) + 0.5);
  GG := Trunc (G * (1 / WeightG) + 0.5);
  BB := Trunc (B * (1 / WeightB) + 0.5);
  if (RR > $FF) then RR := $FF else if (RR < 0) then RR := 0;
  if (GG > $FF) then GG := $FF else if (GG < 0) then GG := 0;
  if (BB > $FF) then BB := $FF else if (BB < 0) then BB := 0;
  Color := (BB and $FF) shl 16 or (GG and $FF) shl 8 or (RR and $FF);
end;


procedure   SetContrast (var Color: TColor; Background: TColor; Threshold: Integer);
var
  T: Single;
begin
  Color := RGBOf (Color);
  Background := RGBOf (Background);
  T := Threshold;
  if (ColorDistance (Background, Color) <= AdjustedThreshold (ColorDistance (Background, 0), T)) then begin
    AdjustContrast (Integer(Color), Background, T);
  end;
end;


procedure   UpdateColors;
var
  HotFace, DisabledText: TColor;
begin
  HighContrast := (RGBOf (clBtnFace) = $FFFFFF) or (RGBOf (clBtnFace) = 0);

  MenubarColorValue := clBtnFace;
  ToolbarColorValue := Blend (clWindow, clBtnFace, 165);
  PopupColorValue := Blend (clBtnFace, clWindow, 143);
  PopupFrameColor := Blend (clBtnText, clBtnShadow, 20);
  SetContrast (PopupFrameColor, PopupColorValue, 100);
  HotFace := Blend (clHighlight, clWindow, 30);
  SetContrast (HotFace, ToolbarColorValue, 50);
  DisabledText := Blend (clBtnShadow, clWindow, 90);

  BtnColors[bsNormal, ptBody] := clNone;
  BtnColors[bsNormal, ptText] := clBtnText;
  SetContrast (BtnColors[bsNormal, ptText], ToolbarColorValue, 180);
  BtnColors[bsNormal, ptFrame] := clNone;
  BtnColors[bsDisabled, ptBody] := clNone;
  BtnColors[bsDisabled, ptText] := DisabledText;
  SetContrast (BtnColors[bsDisabled, ptText], ToolbarColorValue, 80);
  BtnColors[bsDisabled, ptFrame] := clNone;
  BtnColors[bsSelected, ptBody] := Blend (clHighlight, Blend (clBtnFace, clWindow, 50), 10);
  SetContrast (BtnColors[bsSelected, ptBody], ToolbarColorValue, 5);
  BtnColors[bsSelected, ptText] := BtnColors[bsNormal, ptText];
  BtnColors[bsSelected, ptFrame] := RGBOf (clHighlight);
  BtnColors[bsPressed, ptBody] := Blend (clHighlight, clWindow, 50);
  BtnColors[bsPressed, ptText] := RGBOf (clHighlightText);
  BtnColors[bsPressed, ptFrame] := RGBOf (clHighlight);
  BtnColors[bsHot, ptBody] := HotFace;
  BtnColors[bsHot, ptText] := clMenuText;
  SetContrast (BtnColors[bsHot, ptText], BtnColors[bsHot, ptBody], 180);
  BtnColors[bsHot, ptFrame] := clHighlight;
  SetContrast (BtnColors[bsHot, ptFrame], ToolbarColorValue, 100);
  BtnColors[bsDisabledHot, ptBody] := HotFace;
  BtnColors[bsDisabledHot, ptText] := DisabledText;
  BtnColors[bsDisabledHot, ptFrame] := RGBOf (clHighlight);
  BtnColors[bsSelectedHot, ptBody] := Blend (clHighlight, clWindow, 50);
  SetContrast (BtnColors[bsSelectedHot, ptBody], ToolbarColorValue, 30);
  BtnColors[bsSelectedHot, ptText] := clHighlightText;
  SetContrast (BtnColors[bsSelectedHot, ptText], BtnColors[bsSelectedHot, ptBody], 180);
  BtnColors[bsSelectedHot, ptFrame] := clHighlight;
  SetContrast (BtnColors[bsSelectedHot, ptFrame], BtnColors[bsSelectedHot, ptBody], 100);
  BtnColors[bsPopupParent, ptBody] := ToolbarColorValue;
  BtnColors[bsPopupParent, ptText] := BtnColors[bsNormal, ptText];
  BtnColors[bsPopupParent, ptFrame] := PopupFrameColor;

  MenuColors[msNormal, ptBody] := clNone;
  MenuColors[msNormal, ptText] := clWindowText;
  SetContrast (MenuColors[msNormal, ptText], PopupColorValue, 180);
  MenuColors[msNormal, ptFrame] := clNone;
  MenuColors[msDisabled, ptBody] := clNone;
  MenuColors[msDisabled, ptText] := Blend (clGrayText, clWindow, 70);
  SetContrast (MenuColors[msDisabled, ptText], PopupColorValue, 80);
  MenuColors[msDisabled, ptFrame] := clNone;
  MenuColors[msHot, ptBody] := BtnColors[bsHot, ptBody];
  MenuColors[msHot, ptText] := BtnColors[bsHot, ptText];
  MenuColors[msHot, ptFrame] := BtnColors[bsHot, ptFrame];
  MenuColors[msDisabledHot, ptBody] := PopupColorValue;
  MenuColors[msDisabledHot, ptText] := Blend (clGrayText, clWindow, 70);
  MenuColors[msDisabledHot, ptFrame] := RGBOf (clHighlight);

  SeparatorColor := Blend (clBtnShadow, clWindow, 70);
  SetContrast (SeparatorColor, ToolbarColorValue, 50);
  StatusPaneColor := Blend (clWindow, clBtnFace, 30);
  SetContrast (StatusPaneColor, clBtnFace, 30);
end;


function    BtnState (const Info: TItemInfo): TBtnState;
begin
  if (not Info.Enabled) then begin
    if (Info.Hover = hvKeyboard) then result := bsDisabledHot else result := bsDisabled;
  end else if (Info.PopupParent) then begin
    result := bsPopupParent;
  end else if (Info.Pushed) then begin
    result := bsPressed;
  end else if (Info.Checked) then begin
    if (Info.Hover <> hvNone) then result := bsSelectedHot else result := bsSelected;
  end else begin
    if (Info.Hover <> hvNone) then result := bsHot else result := bsNormal;
  end;
end;


function    BtnColor (const Info: TItemInfo; Part: TPart): TColor;
begin
  result := BtnColors[BtnState (Info), Part];
end;


// Items of the popup menus have their own colors; buttons, also in the
// chevron menu, those of the buttons
function    PartColor (const Info: TItemInfo; Part: TPart): TColor;
var
  M: TMenuState;
begin
  if (Info.Place = plPopup) then begin
    if (not Info.Enabled) then begin
      if (Info.Hover = hvKeyboard) then M := msDisabledHot else M := msDisabled;
    end else begin
      if (Info.Hover <> hvNone) then M := msHot else M := msNormal;
    end;
    result := MenuColors[M, Part];
  end else begin
    result := BtnColor (Info, Part);
  end;
end;


function    ViewColor (Place: TItemPlace): TColor;
begin
  case Place of
    plToolbar: result := ToolbarColorValue;
    plMenuBar: result := MenubarColorValue;
  else
    result := PopupColorValue;
  end;
end;


function    BarColor (MenuBar: Boolean): TColor;
begin
  if (MenuBar) then result := MenubarColorValue else result := ToolbarColorValue;
end;


function    PopupColor: TColor;
begin
  result := PopupColorValue;
end;


function    PopupBorderX (Chevron: Boolean): Integer;
begin
  if (Chevron) then result := 2 else result := 1;
end;


function    ItemTextColor (const Info: TItemInfo): TColor;
begin
  result := PartColor (Info, ptText);
end;


function    StatusTextColor: TColor;
begin
  result := BtnColors[bsNormal, ptText];
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Basic drawing
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    FillRectEx (DC: HDC; const R: TRect; Color: TColor): Boolean;
var
  Brush: HBRUSH;
begin
  result := Color <> clNone;
  if (not result) then exit;
  if (Color < 0) then begin
    Windows.FillRect (DC, R, GetSysColorBrush (Color and $FF));
  end else begin
    Brush := CreateSolidBrush (Color);
    Windows.FillRect (DC, R, Brush);
    DeleteObject (Brush);
  end;
end;


// Adjust: R afterwards is the interior of the frame
procedure   FrameRectEx (DC: HDC; var R: TRect; Color: TColor; Adjust: Boolean);
var
  Brush: HBRUSH;
begin
  if (Color <> clNone) then begin
    if (Color < 0) then begin
      Windows.FrameRect (DC, R, GetSysColorBrush (Color and $FF));
    end else begin
      Brush := CreateSolidBrush (Color);
      Windows.FrameRect (DC, R, Brush);
      DeleteObject (Brush);
    end;
  end;
  if (Adjust) then InflateRect (R, -1, -1);
end;


procedure   DrawLineEx (DC: HDC; X1, Y1, X2, Y2: Integer; Color: TColor);
var
  OldPen: HPEN;
begin
  if (Color = clNone) then exit;
  OldPen := SelectObject (DC, CreatePen (PS_SOLID, 1, RGBOf (Color)));
  MoveToEx (DC, X1, Y1, nil);
  LineTo (DC, X2, Y2);
  DeleteObject (SelectObject (DC, OldPen));
end;


procedure   PolygonEx (DC: HDC; Points: array of TPoint; Color: TColor);
var
  OldPen: HPEN;
  OldBrush: HBRUSH;
begin
  OldPen := SelectObject (DC, CreatePen (PS_SOLID, 1, RGBOf (Color)));
  OldBrush := SelectObject (DC, CreateSolidBrush (RGBOf (Color)));
  Windows.Polygon (DC, Points[0], Length (Points));
  DeleteObject (SelectObject (DC, OldBrush));
  DeleteObject (SelectObject (DC, OldPen));
end;


// Draws a monochrome bitmap (black: Color, white: transparent); R: Left, Top, Width, Height
procedure   DrawMonoBitmap (DC: HDC; const R: TRect; Bitmap: TBitmap; Color: TColor);
const
  ROP_DSPDxax = $00E20746;
var
  OldBrush: HBRUSH;
  OldTextColor, OldBkColor: TColorRef;
begin
  OldBrush := SelectObject (DC, CreateSolidBrush (RGBOf (Color)));
  OldTextColor := SetTextColor (DC, clBlack);
  OldBkColor := SetBkColor (DC, clWhite);
  BitBlt (DC, R.Left, R.Top, R.Right, R.Bottom, Bitmap.Canvas.Handle, 0, 0, ROP_DSPDxax);
  SetBkColor (DC, OldBkColor);
  SetTextColor (DC, OldTextColor);
  DeleteObject (SelectObject (DC, OldBrush));
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Images
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type
  TImageEffect = (efContrast, efHighlight, efShadow);


// Draws the image over the background with an effect: the background is copied into the
// upper half of WorkBitmap, the image drawn onto a copy in the lower half; pixels
// that the image changed are recalculated in the upper half.
procedure   DrawImageEffect (Canvas: TCanvas; const R: TRect; Images: TCustomImageList; Index: Integer;
                             Effect: TImageEffect; Density: Integer);
var
  W, H: Integer;
  Src, Dst: PCardinal;
  Fin, SC, DC, C, W1, W2, C1, C2: Cardinal;
begin
  W := R.Right - R.Left;
  if (W > Images.Width) then W := Images.Width;
  H := R.Bottom - R.Top;
  if (H > Images.Height) then H := Images.Height;
  WorkBitmap.Width := W;
  WorkBitmap.Height := H * 2;
  BitBlt (WorkBitmap.Canvas.Handle, 0, 0, W, H, Canvas.Handle, R.Left, R.Top, SRCCOPY);
  // bottom-up: the last line comes first in memory
  Src := WorkBitmap.ScanLine[H * 2 - 1];
  Dst := WorkBitmap.ScanLine[H - 1];
  Move (Dst^, Src^, W * H * SizeOf (Cardinal));
  Images.Draw (WorkBitmap.Canvas, 0, H, Index, true);
  // GDI may batch the drawing: finish it before reading the pixels
  GdiFlush;
  Fin := Cardinal(Dst);
  case Effect of
    efContrast: begin
      while (Cardinal(Src) < Fin) do begin
        SC := Src^ and $00FFFFFF;
        if (SC <> Dst^ and $00FFFFFF) then begin
          C := (SC and $00FF0000) shr 16 * 77 + (SC and $0000FF00) shr 8 * 150 + (SC and $000000FF) * 29;
          if (C > $FD00) then SC := 0 else if (C < $6400) then SC := $FFFFFF;
          // each channel brighter by 32
          C1 := SC and $FF + 32;
          C2 := SC shr 8 and $FF + 32;
          C := SC shr 16 and $FF + 32;
          if (C1 > 255) then C1 := 255;
          if (C2 > 255) then C2 := 255;
          if (C > 255) then C := 255;
          Dst^ := C1 or (C2 shl 8) or (C shl 16);
        end;
        inc (Dst);
        inc (Src);
      end;
    end;
    efHighlight: begin
      // mixed with clWindow
      W2 := 178;
      W1 := 255 - W2;
      C := Cardinal(RGBOf (clWindow));
      C := ((C and $FF) shl 16) or (C and $FF00) or ((C shr 16) and $FF);
      C1 := (C and $00FF00FF) * W1;
      C2 := (C and $0000FF00) * W1;
      while (Cardinal(Src) < Fin) do begin
        SC := Src^ and $00FFFFFF;
        if (SC <> Dst^ and $00FFFFFF) then begin
          Dst^ := (((SC and $00FF00FF) * W2 + C1) and $FF00FF00 + ((SC and $0000FF00) * W2 + C2) and $00FF0000) shr 8;
        end;
        inc (Dst);
        inc (Src);
      end;
    end;
    efShadow: begin
      if (Density = 0) then begin
        C1 := 3;
        C2 := 255 - 255 div 3;
      end else begin
        C1 := 8;
        C2 := 255 - 255 div 8;
      end;
      while (Cardinal(Src) < Fin) do begin
        SC := Src^ and $00FFFFFF;
        DC := Dst^ and $00FFFFFF;
        if (SC <> DC) then begin
          SC := (((SC and $00FF0000) shr 16 * 77 + (SC and $0000FF00) shr 8 * 150 + (SC and $000000FF) * 29) shr 8) div C1 + C2;
          Dst^ := (((DC and $00FF00FF) * SC and $FF00FF00) or ((DC and $0000FF00) * SC and $00FF0000)) shr 8;
        end;
        inc (Dst);
        inc (Src);
      end;
    end;
  end;
  BitBlt (Canvas.Handle, R.Left, R.Top, W, H, WorkBitmap.Canvas.Handle, 0, 0, SRCCOPY);
end;


// Disabled image on a dark background: the dark pixels of the image in one color
procedure   DrawImageFlat (Canvas: TCanvas; const R: TRect; Images: TCustomImageList; Index: Integer; Color: TColor);
var
  W, H: Integer;
  P: PCardinal;
  Fin, C: Cardinal;
begin
  W := R.Right - R.Left;
  if (W > Images.Width) then W := Images.Width;
  H := R.Bottom - R.Top;
  if (H > Images.Height) then H := Images.Height;
  WorkBitmap.Width := W;
  WorkBitmap.Height := H * 2;
  P := WorkBitmap.ScanLine[H - 1];
  Fin := Cardinal(P) + Cardinal(W * H * SizeOf (Cardinal));
  while (Cardinal(P) < Fin) do begin
    P^ := $00FFFFFF;
    inc (P);
  end;
  Images.Draw (WorkBitmap.Canvas, 0, 0, Index, true);
  P := WorkBitmap.ScanLine[H - 1];
  while (Cardinal(P) < Fin) do begin
    C := P^ and $00FFFFFF;
    if (C <> 0) then begin
      C := (C and $00FF0000) shr 16 * 77 + (C and $0000FF00) shr 8 * 150 + (C and $000000FF) * 29;
      if (C > 180 * 256) then P^ := 0 else P^ := $00FFFFFF;
    end;
    inc (P);
  end;
  MonoBitmap.Width := W;
  MonoBitmap.Height := H;
  MonoBitmap.Canvas.Brush.Color := clBlack;
  BitBlt (MonoBitmap.Canvas.Handle, 0, 0, W, H, WorkBitmap.Canvas.Handle, 0, 0, SRCCOPY);
  DrawMonoBitmap (Canvas.Handle, Rect (R.Left, R.Top, W, H), MonoBitmap, Color);
end;


procedure   DrawImage (Canvas: TCanvas; const R: TRect; Images: TCustomImageList; Index: Integer; Contrast: Boolean);
begin
  if (Contrast) then DrawImageEffect (Canvas, R, Images, Index, efContrast, 0)
  else Images.Draw (Canvas, R.Left, R.Top, Index);
end;


// Normal: lightened; under the mouse: with a shadow, offset up and to the left;
// disabled: grey
procedure   DrawItemImage (Canvas: TCanvas; R: TRect; const Info: TItemInfo; Images: TCustomImageList; Index: Integer);
var
  Background: TColor;
  Dark: Boolean;
begin
  Background := BtnColor (Info, ptBody);
  if (Background = clNone) then Background := ViewColor (Info.Place);
  Dark := ColorIntensity (Background) < 80;
  if (not Info.Enabled) then begin
    if (not Dark) then DrawImageEffect (Canvas, R, Images, Index, efShadow, 0)
    else DrawImageFlat (Canvas, R, Images, Index, clBtnShadow);
  end else if (Info.Checked) or (Info.Pushed) or (Info.Hover <> hvNone) then begin
    if not ((Info.Checked) or (Info.Pushed) and not (Info.PopupParent)) then begin
      DrawImageEffect (Canvas, R, Images, Index, efShadow, 1);
      OffsetRect (R, 1, 1);
      DrawImageEffect (Canvas, R, Images, Index, efShadow, 1);
      OffsetRect (R, -2, -2);
    end;
    DrawImage (Canvas, R, Images, Index, Dark);
  end else if (Dark) or (HighContrast) then begin
    DrawImage (Canvas, R, Images, Index, Dark);
  end else begin
    DrawImageEffect (Canvas, R, Images, Index, efHighlight, 0);
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Items
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


procedure   DrawToolbarButton (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
var
  DC: HDC;
  F: TRect;
begin
  DC := Canvas.Handle;
  F := R;
  FrameRectEx (DC, F, BtnColor (Info, ptFrame), true);
  FillRectEx (DC, F, BtnColor (Info, ptBody));
end;


procedure   DrawMenuItem (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
var
  DC: HDC;
  F: TRect;
  X, Y: Integer;
  C: TColor;
begin
  DC := Canvas.Handle;
  // image strip in the color of the bars, then the item
  F := R;
  F.Right := F.Left + Info.PopupMargin + 2;
  FillRectEx (DC, F, ToolbarColorValue);
  F.Left := R.Left + 1;
  F.Right := R.Right - 1;
  FrameRectEx (DC, F, PartColor (Info, ptFrame), true);
  FillRectEx (DC, F, PartColor (Info, ptBody));
  if (Info.Submenu) then begin
    C := PartColor (Info, ptText);
    Y := R.Bottom div 2;
    X := R.Right - GetSystemMetrics (SM_CXMENUCHECK) * 2 div 3 - 1;
    PolygonEx (DC, [Point (X, Y - 3), Point (X, Y + 3), Point (X + 3, Y)], C);
  end;
  // checked: framed box behind image or check mark
  if (Info.Checked) and (Info.Enabled) then begin
    F := R;
    F.Left := R.Left + 1;
    F.Right := F.Left + Info.PopupMargin;
    InflateRect (F, -1, -1);
    FrameRectEx (DC, F, BtnColor (Info, ptFrame), true);
    FillRectEx (DC, F, BtnColor (Info, ptBody));
  end;
end;


procedure   DrawItemText (Canvas: TCanvas; R: TRect; const Text: String; Format: Cardinal);
begin
  Canvas.Brush.Style := bsClear;
  Windows.DrawText (Canvas.Handle, PChar(Text), Length (Text), R, Format);
  Canvas.Brush.Style := bsSolid;
end;


procedure   DrawCheckMark (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
const
  Pattern: array [0..6] of TPoint = ((X: -3; Y: -1), (X: -1; Y: 1), (X: 3; Y: -3), (X: 3; Y: -2),
                                     (X: -1; Y: 2), (X: -3; Y: 0), (X: -3; Y: -1));
var
  DC: HDC;
  P: array [0..6] of TPoint;
  I, X, Y: Integer;
  OldPen: HPEN;
begin
  DC := Canvas.Handle;
  X := (R.Left + R.Right) div 2;
  Y := (R.Top + R.Bottom) div 2;
  for I := 0 to High (P) do P[I] := Point (Pattern[I].X + X, Pattern[I].Y + Y);
  OldPen := SelectObject (DC, CreatePen (PS_SOLID, 1, RGBOf (BtnColor (Info, ptText))));
  Windows.Polyline (DC, P, Length (P));
  DeleteObject (SelectObject (DC, OldPen));
end;


// Bars: vertical line; menus: horizontal line next to the image strip
procedure   DrawSeparator (DC: HDC; R: TRect; Place: TItemPlace; PopupMargin: Integer);
var
  F: TRect;
begin
  if (Place in [plPopup, plChevron]) then begin
    F := R;
    F.Right := PopupMargin + 2;
    FillRectEx (DC, F, ToolbarColorValue);
    inc (R.Left, PopupMargin + 9);
    R.Top := (R.Top + R.Bottom) div 2;
    DrawLineEx (DC, R.Left, R.Top, R.Right, R.Top, SeparatorColor);
  end else begin
    R.Left := (R.Left + R.Right) div 2;
    DrawLineEx (DC, R.Left, R.Top, R.Left, R.Bottom, SeparatorColor);
  end;
end;


// Button with two small arrows to the right ('>>' turned downwards)
procedure   DrawChevron (Canvas: TCanvas; const R: TRect; const Info: TItemInfo);
const
  Pattern: array [0..15] of Byte = ($CC, 0, $66, 0, $33, 0, $66, 0, $CC, 0, 0, 0, 0, 0, 0, 0);
var
  Bmp: TBitmap;
  G: TRect;
begin
  DrawToolbarButton (Canvas, R, Info);
  G.Left := (R.Left + R.Right + 1 - 8) div 2;
  G.Top := (R.Top + 4 + R.Top + 9 + 1 - 5) div 2;
  G.Right := 8;
  G.Bottom := 5;
  Bmp := TBitmap.Create;
  try
    Bmp.Handle := CreateBitmap (8, 8, 1, 1, @Pattern);
    DrawMonoBitmap (Canvas.Handle, G, Bmp, PartColor (Info, ptText));
  finally
    Bmp.Free;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Frames
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


// Rounded rectangle in the color of the bar on the dock color; with very light or
// dark button face (high contrast) a hatched edge
procedure   DrawToolbarFrame (Canvas: TCanvas; R: TRect; DockColor: TColor; MenuBar: Boolean);
var
  C: TColor;
begin
  FillRectEx (Canvas.Handle, R, DockColor);
  C := BarColor (MenuBar);
  if (ColorIntensity (clBtnFace) in [50..254]) or (MenuBar) then begin
    InflateRect (R, -1, -1);
    dec (R.Right);
    dec (R.Bottom);
    Canvas.Pen.Color := C;
    Canvas.Pen.Style := psSolid;
    Canvas.Brush.Color := C;
    Canvas.Brush.Style := bsSolid;
    Canvas.Polygon ([Point (R.Left + 1, R.Top), Point (R.Right - 1, R.Top), Point (R.Right, R.Top + 1),
                     Point (R.Right, R.Bottom - 1), Point (R.Right - 1, R.Bottom), Point (R.Left + 1, R.Bottom),
                     Point (R.Left, R.Bottom - 1), Point (R.Left, R.Top + 1)]);
  end else begin
    Canvas.Brush.Bitmap := AllocPatternBitmap (ToolbarColorValue, BtnColors[bsDisabled, ptText]);
    Canvas.FillRect (Rect (R.Left + 1, R.Top, R.Right - 1, R.Top + 1));
    Canvas.FillRect (Rect (R.Left + 1, R.Bottom - 1, R.Right - 1, R.Bottom));
    Canvas.FillRect (Rect (R.Left, R.Top + 1, R.Left + 1, R.Bottom - 1));
    Canvas.FillRect (Rect (R.Right - 1, R.Top + 1, R.Right, R.Bottom - 1));
    InflateRect (R, -1, -1);
    Canvas.Brush.Color := C;
    Canvas.FillRect (R);
  end;
end;


// Dark frame; where the popup touches its bar button, the edge is open
procedure   DrawPopupFrame (Canvas: TCanvas; R: TRect; const ParentRect: TRect);
var
  P: TRect;
begin
  Canvas.Brush.Color := PopupFrameColor;
  Canvas.FrameRect (R);
  InflateRect (R, -1, -1);
  Canvas.Brush.Color := PopupColorValue;
  Canvas.FillRect (R);
  if (IsRectEmpty (ParentRect)) then exit;
  P := ParentRect;
  Canvas.Pen.Color := ToolbarColorValue;
  if (P.Bottom = R.Top) then begin
    if (P.Left <= R.Left) then P.Left := R.Left - 1;
    if (P.Right >= R.Right) then P.Right := R.Right + 1;
    Canvas.MoveTo (P.Left + 1, P.Bottom - 1);
    Canvas.LineTo (P.Right - 1, P.Bottom - 1);
  end else if (P.Top = R.Bottom) then begin
    if (P.Left <= R.Left) then P.Left := R.Left - 1;
    if (P.Right >= R.Right) then P.Right := R.Right + 1;
    Canvas.MoveTo (P.Left + 1, P.Top);
    Canvas.LineTo (P.Right - 1, P.Top);
  end;
end;


procedure   DrawStatusPane (DC: HDC; R: TRect; Last: Boolean);
begin
  if (not Last) then dec (R.Right, 2);
  FrameRectEx (DC, R, StatusPaneColor, false);
end;


// Three groups of diagonal lines in the bottom right corner of R
procedure   DrawSizeGrip (DC: HDC; const R: TRect);
var
  D, Sz, I: Integer;

  procedure DiagLine (C: TColor);
  begin
    DrawLineEx (DC, R.Right - 1 - D, R.Bottom - 1, R.Right, R.Bottom - D - 2, C);
    inc (D);
  end;

begin
  D := 0;
  Sz := R.Right - R.Left;
  if (R.Bottom - R.Top < Sz) then Sz := R.Bottom - R.Top;
  for I := 1 to 3 do begin
    case Sz of
      0..8: begin
        DiagLine (clBtnShadow);
        DiagLine (clBtnHighlight);
      end;
      9..11: begin
        DiagLine (clBtnFace);
        DiagLine (clBtnShadow);
        DiagLine (clBtnHighlight);
      end;
      12..14: begin
        DiagLine (clBtnShadow);
        DiagLine (clBtnShadow);
        DiagLine (clBtnHighlight);
      end;
    else
      DiagLine (clBtnFace);
      DiagLine (clBtnShadow);
      DiagLine (clBtnShadow);
      DiagLine (clBtnHighlight);
    end;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Shadow of the popups
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


const
  ShadowSize = 4;
  ShadowOpacity = 61;


type
  // Layered window with alpha gradient: a horizontal strip (below) or a vertical
  // strip (right); the start (top or left) and the end can fade out diagonally
  TShadowStrip = class (TCustomControl)
  private
    FVertical: Boolean;
    FFadeStart: Boolean;
    FFadeEnd: Boolean;
    procedure   Render;
    procedure   WMNCHitTest (var Message: TMessage); message WM_NCHITTEST;
  protected
    procedure   CreateParams (var Params: TCreateParams); override;
  public
    constructor Create (const Bounds: TRect; Vertical, FadeStart, FadeEnd: Boolean); reintroduce;
  end;


constructor TShadowStrip.Create (const Bounds: TRect; Vertical, FadeStart, FadeEnd: Boolean);
begin
  inherited Create (nil);
  Hide;
  ParentWindow := Application.Handle;
  BoundsRect := Bounds;
  FVertical := Vertical;
  FFadeStart := FadeStart;
  FFadeEnd := FadeEnd;
  Render;
end;


procedure   TShadowStrip.CreateParams (var Params: TCreateParams);
begin
  inherited CreateParams (Params);
  Params.Style := (Params.Style and not (WS_CHILD or WS_GROUP or WS_TABSTOP)) or WS_POPUP;
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW;
end;


procedure   TShadowStrip.WMNCHitTest (var Message: TMessage);
begin
  Message.Result := HTTRANSPARENT;
end;


procedure   TShadowStrip.Render;
var
  Buffer: TBitmap;
  W, H, L1, L3: Integer;

  // Alpha (premultiplied black): falls linearly from the shadow edge outwards
  procedure Linear (const R: TRect);
  var
    I, J: Integer;
    P: PCardinal;
  begin
    for J := R.Top to R.Bottom - 1 do begin
      P := Buffer.ScanLine[J];
      inc (P, R.Left);
      for I := 0 to R.Right - R.Left - 1 do begin
        if (FVertical) then P^ := Cardinal(255 - I shl 8 div (R.Right - R.Left)) shl 24
        else P^ := Cardinal(255 - (J - R.Top) shl 8 div (R.Bottom - R.Top)) shl 24;
        inc (P);
      end;
    end;
  end;

  // Corner: falls off around the point (CX, CY) relative to R
  procedure Corner (const R: TRect; CX, CY: Integer);
  var
    I, J, A, B, D, DMax: Integer;
    P: PCardinal;
  begin
    DMax := R.Right - R.Left;
    if (R.Bottom - R.Top > DMax) then DMax := R.Bottom - R.Top;
    for J := 0 to R.Bottom - R.Top - 1 do begin
      P := Buffer.ScanLine[J + R.Top];
      inc (P, R.Left);
      for I := 0 to R.Right - R.Left - 1 do begin
        A := Abs (I - CX);
        B := Abs (J - CY);
        D := A;
        if (B > A) then D := B;
        D := (A + B + D) * 128 div DMax;
        if (D < 255) then P^ := Cardinal(255 - D) shl 24 else P^ := 0;
        inc (P);
      end;
    end;
  end;

var
  DstDC: HDC;
  SrcPos, DstPos: TPoint;
  Sz: TSize;
  Blend: TBlendFunction;
  R: TRect;
  DMax, Across, Along: Integer;
begin
  W := Width;
  H := Height;
  if (FVertical) then begin
    Across := W;
    Along := H;
  end else begin
    Across := H;
    Along := W;
  end;
  if (FFadeStart) then L1 := Across else L1 := 0;
  if (FFadeEnd) then L3 := Across else L3 := 0;
  if (L1 + L3 > Along) then begin
    if (L1 > 0) and (L3 > 0) then begin
      L1 := Along div 2;
      L3 := L1;
    end else if (L1 > 0) then L1 := Along
    else L3 := Along;
  end;

  Buffer := TBitmap.Create;
  try
    Buffer.PixelFormat := pf32bit;
    Buffer.Width := W;
    Buffer.Height := H;
    if (FVertical) then begin
      R := Rect (0, 0, W, L1);
      if (L1 > 0) then begin
        DMax := W;
        if (L1 > DMax) then DMax := L1;
        Corner (R, W - DMax, DMax - 1);                       // top: fades towards the top right
      end;
      R := Rect (0, L1, W, H - L3);
      if (R.Bottom > R.Top) then Linear (R);
      R := Rect (0, H - L3, W, H);
      if (L3 > 0) then begin
        DMax := W;
        if (L3 > DMax) then DMax := L3;
        Corner (R, W - DMax, L3 - DMax);                      // bottom right corner
      end;
    end else begin
      R := Rect (0, 0, L1, H);
      if (L1 > 0) then begin
        DMax := L1;
        if (H > DMax) then DMax := H;
        Corner (R, DMax - 1, H - DMax);                       // left: fades towards the bottom left
      end;
      R := Rect (L1, 0, W - L3, H);
      if (R.Right > R.Left) then Linear (R);
      R := Rect (W - L3, 0, W, H);
      if (L3 > 0) then begin
        DMax := L3;
        if (H > DMax) then DMax := H;
        Corner (R, L3 - DMax, H - DMax);                      // bottom right corner
      end;
    end;

    SetWindowLong (Handle, GWL_EXSTYLE, GetWindowLong (Handle, GWL_EXSTYLE) or WS_EX_LAYERED);
    DstDC := GetDC (0);
    try
      SrcPos := Point (0, 0);
      DstPos := Point (Left, Top);
      Sz.cx := W;
      Sz.cy := H;
      Blend.BlendOp := AC_SRC_OVER;
      Blend.BlendFlags := 0;
      Blend.SourceConstantAlpha := ShadowOpacity;
      Blend.AlphaFormat := AC_SRC_ALPHA;
      UpdateLayeredWindow (Handle, DstDC, @DstPos, @Sz, Buffer.Canvas.Handle, @SrcPos, 0, @Blend, ULW_ALPHA);
    finally
      ReleaseDC (0, DstDC);
    end;
  finally
    Buffer.Free;
  end;
end;


// ParentRect empty: shadow of the popup only. Otherwise the popup lies below or above
// the bar button (ParentRect) and the shadow runs around both.
constructor TPopupShadow.Create (ParentRect, PopupRect: TRect);
var
  R1, R2, R: TRect;
  S: Integer;
begin
  inherited Create;
  S := ShadowSize;
  if (IsRectEmpty (ParentRect)) then begin
    R := PopupRect;
    FParts[0] := TShadowStrip.Create (Rect (R.Right, R.Top + S, R.Right + S, R.Bottom), true, true, false);
    FParts[1] := TShadowStrip.Create (Rect (R.Left + S, R.Bottom, R.Right + S, R.Bottom + S), false, true, true);
    exit;
  end;
  if not ((ParentRect.Bottom <= PopupRect.Top + 2) or (ParentRect.Top >= PopupRect.Bottom - 2)) then exit;
  // R1 the upper, R2 the lower rectangle
  if (ParentRect.Top > PopupRect.Top) then begin
    R1 := PopupRect;
    R2 := ParentRect;
  end else begin
    R1 := ParentRect;
    R2 := PopupRect;
  end;
  if (R1.Left + S < R2.Left) then begin
    FParts[0] := TShadowStrip.Create (Rect (R1.Left + S, R1.Bottom, R2.Left, R1.Bottom + S), false, true, false);
  end;
  FParts[1] := TShadowStrip.Create (Rect (R2.Left + S, R2.Bottom, R2.Right + S, R2.Bottom + S), false, true, true);
  FParts[2] := TShadowStrip.Create (Rect (R1.Right, R1.Top + S, R1.Right + S, R1.Bottom), true, true, false);
  if (R1.Right > R2.Right) then begin
    // the upper one is wider: below its protruding part
    FParts[4] := TShadowStrip.Create (Rect (R2.Right, R1.Bottom, R1.Right + S, R1.Bottom + S), false, true, true);
  end;
  if (R1.Right + S < R2.Right) then begin
    FParts[3] := TShadowStrip.Create (Rect (R2.Right, R2.Top + S, R2.Right + S, R2.Bottom), true, true, false);
  end else begin
    FParts[3] := TShadowStrip.Create (Rect (R2.Right, R2.Top + 1, R2.Right + S, R2.Bottom), true, false, false);
  end;
end;


destructor  TPopupShadow.Destroy;
var
  I: Integer;
begin
  for I := High (FParts) downto 0 do FreeAndNil (FParts[I]);
  inherited Destroy;
end;


procedure   TPopupShadow.Show (PopupHandle: HWND);
var
  I: Integer;
begin
  for I := 0 to High (FParts) do begin
    if (assigned (FParts[I])) then begin
      SetWindowPos (FParts[I].Handle, PopupHandle, 0, 0, 0, 0,
                    SWP_NOACTIVATE or SWP_NOSENDCHANGING or SWP_NOMOVE or SWP_NOOWNERZORDER or SWP_NOSIZE or SWP_SHOWWINDOW);
    end;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    MeasureCanvas: TCanvas;
begin
  result := WorkBitmap.Canvas;
end;


procedure   UpdateToolbarLook;
var
  NCM: TNonClientMetrics;
begin
  if (not assigned (ToolbarFont)) then ToolbarFont := TFont.Create;
  FillChar (NCM, SizeOf (NCM), 0);
  NCM.cbSize := SizeOf (NCM);
  if (SystemParametersInfo (SPI_GETNONCLIENTMETRICS, SizeOf (NCM), @NCM, 0)) then begin
    ToolbarFont.Handle := CreateFontIndirect (NCM.lfMenuFont);
  end else begin
    ToolbarFont.Handle := GetStockObject (DEFAULT_GUI_FONT);
  end;
  ToolbarFont.Color := clBtnText;
  UpdateColors;
end;


initialization
  WorkBitmap := TBitmap.Create;
  WorkBitmap.PixelFormat := pf32bit;
  MonoBitmap := TBitmap.Create;
  MonoBitmap.Monochrome := true;
  UpdateToolbarLook;

finalization
  FreeAndNil (ToolbarFont);
  FreeAndNil (MonoBitmap);
  FreeAndNil (WorkBitmap);

end.

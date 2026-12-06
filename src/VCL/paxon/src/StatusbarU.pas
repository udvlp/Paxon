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


unit StatusbarU;


// Status bar of the main window: panels of fixed width side by side, at most one
// stretches into the remaining space. A panel can hold a control instead of text.


interface


uses
  Windows, Messages, SysUtils, Classes, Graphics, Controls, Forms;


type

  TPaxonStatusbar = class;

  TPercent = 0..100;

  TTextTruncation = (twNone, twEndEllipsis, twPathEllipsis);


  TStatusbarPanel = class (TCollectionItem)
  private
    FAlignment: TAlignment;
    FCaption: TCaption;
    FControl: TControl;
    FFramed: Boolean;
    FHint: String;
    FMaxSize: Integer;
    FSize: Integer;
    FStretchPriority: TPercent;
    FTag: Integer;
    FTextTruncation: TTextTruncation;
    FBounds: TRect;           // client coordinates; empty: not visible
    FCurrentSize: Integer;
    procedure   SetAlignment (Value: TAlignment);
    procedure   SetCaption (const Value: TCaption);
    procedure   SetControl (Value: TControl);
    procedure   SetFramed (Value: Boolean);
    procedure   SetMaxSize (Value: Integer);
    procedure   SetSize (Value: Integer);
    procedure   SetStretchPriority (Value: TPercent);
    procedure   SetTextTruncation (Value: TTextTruncation);
    function    Statusbar: TPaxonStatusbar;
  public
    constructor Create (Collection: TCollection); override;
    property    BoundsRect: TRect read FBounds;
  published
    property    Alignment: TAlignment read FAlignment write SetAlignment default taLeftJustify;
    property    Caption: TCaption read FCaption write SetCaption;
    property    Control: TControl read FControl write SetControl;
    property    Framed: Boolean read FFramed write SetFramed default true;
    property    Hint: String read FHint write FHint;
    property    MaxSize: Integer read FMaxSize write SetMaxSize default 0;
    property    Size: Integer read FSize write SetSize default 50;
    property    StretchPriority: TPercent read FStretchPriority write SetStretchPriority default 0;
    property    Tag: Integer read FTag write FTag;
    property    TextTruncation: TTextTruncation read FTextTruncation write SetTextTruncation default twNone;
  end;


  TStatusbarPanels = class (TCollection)
  private
    FStatusbar: TPaxonStatusbar;
    function    GetItem (Index: Integer): TStatusbarPanel;
  protected
    function    GetOwner: TPersistent; override;
    procedure   Update (Item: TCollectionItem); override;
  public
    constructor Create (AStatusbar: TPaxonStatusbar);
    function    Add: TStatusbarPanel;
    property    Items[Index: Integer]: TStatusbarPanel read GetItem; default;
  end;


  TPaxonStatusbar = class (TCustomControl)
  private
    FPanels: TStatusbarPanels;
    procedure   SetPanels (Value: TStatusbarPanels);
    procedure   CMFontChanged (var Message: TMessage); message CM_FONTCHANGED;
    procedure   CMHintShow (var Message: TCMHintShow); message CM_HINTSHOW;
    procedure   WMEraseBkgnd (var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure   WMNCHitTest (var Message: TWMNCHitTest); message WM_NCHITTEST;
    function    GripRect: TRect;
    function    GripVisible: Boolean;
  protected
    procedure   AlignControls (AControl: TControl; var Rect: TRect); override;
    procedure   CreateParams (var Params: TCreateParams); override;
    procedure   CreateWnd; override;
    procedure   Loaded; override;
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
    procedure   Paint; override;
    procedure   Resize; override;
  public
    constructor Create (AOwner: TComponent); override;
    destructor  Destroy; override;
    function    PanelAt (const P: TPoint): TStatusbarPanel;
    procedure   UpdatePanels;
  published
    property    Align default alBottom;
    property    DoubleBuffered default true;
    property    Font;
    property    Height default 22;
    property    Panels: TStatusbarPanels read FPanels write SetPanels;
    property    ParentFont;
    property    ParentShowHint;
    property    ShowHint;
    property    Visible;
  end;


procedure   Register;


implementation


uses
  ToolbarPaintU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TStatusbarPanel
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TStatusbarPanel.Create (Collection: TCollection);
begin
  inherited Create (Collection);
  FSize := 50;
  FFramed := true;
end;


function    TStatusbarPanel.Statusbar: TPaxonStatusbar;
begin
  result := TStatusbarPanels(Collection).FStatusbar;
end;


procedure   TStatusbarPanel.SetAlignment (Value: TAlignment);
begin
  FAlignment := Value;
  Changed (false);
end;


procedure   TStatusbarPanel.SetCaption (const Value: TCaption);
begin
  if (FCaption <> Value) then begin
    FCaption := Value;
    Changed (false);
  end;
end;


procedure   TStatusbarPanel.SetControl (Value: TControl);
begin
  if (FControl <> Value) then begin
    FControl := Value;
    if (assigned (Value)) then begin
      Value.FreeNotification (Statusbar);
      Value.Parent := Statusbar;
    end;
    Changed (true);
  end;
end;


procedure   TStatusbarPanel.SetFramed (Value: Boolean);
begin
  if (FFramed <> Value) then begin
    FFramed := Value;
    Changed (true);
  end;
end;


procedure   TStatusbarPanel.SetMaxSize (Value: Integer);
begin
  if (FMaxSize <> Value) then begin
    FMaxSize := Value;
    Changed (true);
  end;
end;


procedure   TStatusbarPanel.SetSize (Value: Integer);
begin
  if (FSize <> Value) then begin
    FSize := Value;
    Changed (true);
  end;
end;


procedure   TStatusbarPanel.SetStretchPriority (Value: TPercent);
begin
  if (FStretchPriority <> Value) then begin
    FStretchPriority := Value;
    Changed (true);
  end;
end;


procedure   TStatusbarPanel.SetTextTruncation (Value: TTextTruncation);
begin
  FTextTruncation := Value;
  Changed (false);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TStatusbarPanels
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TStatusbarPanels.Create (AStatusbar: TPaxonStatusbar);
begin
  inherited Create (TStatusbarPanel);
  FStatusbar := AStatusbar;
end;


function    TStatusbarPanels.Add: TStatusbarPanel;
begin
  result := TStatusbarPanel(inherited Add);
end;


function    TStatusbarPanels.GetItem (Index: Integer): TStatusbarPanel;
begin
  result := TStatusbarPanel(inherited GetItem (Index));
end;


function    TStatusbarPanels.GetOwner: TPersistent;
begin
  result := FStatusbar;
end;


procedure   TStatusbarPanels.Update (Item: TCollectionItem);
begin
  if (csLoading in FStatusbar.ComponentState) then exit;
  if (Item = nil) then FStatusbar.UpdatePanels else FStatusbar.Invalidate;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TPaxonStatusbar
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TPaxonStatusbar.Create (AOwner: TComponent);
begin
  inherited Create (AOwner);
  ControlStyle := [csAcceptsControls, csCaptureMouse, csClickEvents, csDoubleClicks];
  if (not (csDesigning in ComponentState)) then ControlStyle := ControlStyle - [csOpaque];
  Height := 22;
  Align := alBottom;
  Width := 150;
  FPanels := TStatusbarPanels.Create (self);
  DoubleBuffered := true;
end;


destructor  TPaxonStatusbar.Destroy;
begin
  FreeAndNil (FPanels);
  inherited Destroy;
end;


procedure   TPaxonStatusbar.CreateParams (var Params: TCreateParams);
begin
  inherited CreateParams (Params);
  Params.WindowClass.style := Params.WindowClass.style and not (CS_HREDRAW or CS_VREDRAW);
end;


procedure   TPaxonStatusbar.CreateWnd;
begin
  inherited CreateWnd;
  if (not (csLoading in ComponentState)) then UpdatePanels;
end;


procedure   TPaxonStatusbar.Loaded;
begin
  inherited Loaded;
  UpdatePanels;
end;


procedure   TPaxonStatusbar.SetPanels (Value: TStatusbarPanels);
begin
  FPanels.Assign (Value);
end;


procedure   TPaxonStatusbar.Notification (AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
begin
  inherited Notification (AComponent, Operation);
  if (Operation = opRemove) and (assigned (FPanels)) then begin
    for I := 0 to FPanels.Count - 1 do begin
      if (FPanels[I].FControl = AComponent) then FPanels[I].FControl := nil;
    end;
  end;
end;


procedure   TPaxonStatusbar.AlignControls (AControl: TControl; var Rect: TRect);
begin
  // the controls of the panels are placed by UpdatePanels, all others stay where they are
  if (not (csDestroying in ComponentState)) and
     (((AControl = nil) and (FPanels.Count > 0)) or (AControl is TWinControl)) then begin
    UpdatePanels;
  end;
end;


procedure   TPaxonStatusbar.CMFontChanged (var Message: TMessage);
begin
  inherited;
  UpdatePanels;
end;


procedure   TPaxonStatusbar.Resize;
begin
  UpdatePanels;
  inherited Resize;
end;


function    TPaxonStatusbar.PanelAt (const P: TPoint): TStatusbarPanel;
var
  I: Integer;
begin
  for I := 0 to FPanels.Count - 1 do begin
    result := FPanels[I];
    if (PtInRect (result.FBounds, P)) then exit;
  end;
  result := nil;
end;


procedure   TPaxonStatusbar.CMHintShow (var Message: TCMHintShow);
var
  Panel: TStatusbarPanel;
begin
  Panel := PanelAt (Message.HintInfo.CursorPos);
  if (assigned (Panel)) then begin
    Message.HintInfo.HintStr := Panel.Hint;
    Message.HintInfo.CursorRect := Panel.FBounds;
  end;
end;


// Content area of a panel: inside the frame
function    ContentRect (Panel: TStatusbarPanel): TRect;
begin
  result := Panel.FBounds;
  if (Panel.Framed) then begin
    inc (result.Left, StatusPaneMarginLeft);
    inc (result.Top, StatusPaneMarginTop);
    dec (result.Right, StatusPaneMarginRight);
    dec (result.Bottom, StatusPaneMarginBottom);
  end;
end;


// Panels side by side from the left, 2 pixels below the top edge. Space that is left over goes
// to the panels with StretchPriority (up to their MaxSize); panels that start beyond the
// right edge are hidden.
procedure   TPaxonStatusbar.UpdatePanels;
var
  CR: TRect;
  I, Position, WorkWidth, Delta, NewSize, Best: Integer;
  Panel: TStatusbarPanel;
  Stretching: TList;
begin
  Invalidate;
  if (FPanels.Count = 0) then exit;
  CR := ClientRect;
  inc (CR.Top, 2);
  WorkWidth := CR.Right - CR.Left;
  Delta := WorkWidth;
  Stretching := TList.Create;
  try
    for I := 0 to FPanels.Count - 1 do begin
      Panel := FPanels[I];
      Panel.FCurrentSize := Panel.Size;
      dec (Delta, Panel.Size);
      if (Panel.StretchPriority > 0) then Stretching.Add (Panel);
    end;
    // the panel with the highest StretchPriority first; only a panel limited by
    // MaxSize reduces the remaining space
    while (Delta > 0) and (Stretching.Count > 0) do begin
      Best := 0;
      for I := 1 to Stretching.Count - 1 do begin
        if (TStatusbarPanel(Stretching[I]).StretchPriority >= TStatusbarPanel(Stretching[Best]).StretchPriority) then Best := I;
      end;
      Panel := TStatusbarPanel(Stretching[Best]);
      Stretching.Delete (Best);
      NewSize := Panel.FCurrentSize + Delta;
      if (Panel.MaxSize > Panel.FCurrentSize) and (NewSize > Panel.MaxSize) then begin
        NewSize := Panel.MaxSize;
        dec (Delta, NewSize - Panel.FCurrentSize);
      end;
      Panel.FCurrentSize := NewSize;
    end;
  finally
    Stretching.Free;
  end;

  Position := 0;
  for I := 0 to FPanels.Count - 1 do begin
    Panel := FPanels[I];
    if (Position < WorkWidth) then begin
      Panel.FBounds := CR;
      Panel.FBounds.Left := Position;
      inc (Position, Panel.FCurrentSize);
      Panel.FBounds.Right := Position;
    end else begin
      Panel.FBounds := Rect (0, 0, 0, 0);
    end;
    if (assigned (Panel.Control)) then begin
      if (IsRectEmpty (Panel.FBounds)) then Panel.Control.BoundsRect := Rect (0, 0, 0, 0)
      else Panel.Control.BoundsRect := ContentRect (Panel);
    end;
  end;
end;


procedure   TPaxonStatusbar.WMEraseBkgnd (var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;


function    TPaxonStatusbar.GripRect: TRect;
begin
  result := ClientRect;
  inc (result.Top, 3);
  result.Left := result.Right - GetSystemMetrics (SM_CXVSCROLL);
end;


// Size grip only if the bar sits in the bottom right corner of a form that is not maximized
function    TPaxonStatusbar.GripVisible: Boolean;
var
  Form: TCustomForm;
  P1, P2: TPoint;
begin
  result := false;
  Form := GetParentForm (self);
  if (assigned (Form)) and (Form.WindowState = wsNormal) then begin
    P1 := Form.ClientToScreen (Form.ClientRect.BottomRight);
    P2 := ClientToScreen (ClientRect.BottomRight);
    result := (P1.X = P2.X) and (P1.Y = P2.Y);
  end;
end;


procedure   TPaxonStatusbar.WMNCHitTest (var Message: TWMNCHitTest);
var
  P: TPoint;
begin
  inherited;
  if (Message.Result = HTCLIENT) and (GripVisible) then begin
    P := ScreenToClient (SmallPointToPoint (Message.Pos));
    if (PtInRect (GripRect, P)) then Message.Result := HTBOTTOMRIGHT;
  end;
end;


procedure   TPaxonStatusbar.Paint;
const
  Alignments: array [TAlignment] of Cardinal = (DT_LEFT, DT_RIGHT, DT_CENTER);
  Truncations: array [TTextTruncation] of Cardinal = (0, DT_END_ELLIPSIS, DT_PATH_ELLIPSIS);
var
  I: Integer;
  R: TRect;
  Panel: TStatusbarPanel;
begin
  FillRectEx (Canvas.Handle, ClientRect, clBtnFace);
  for I := 0 to FPanels.Count - 1 do begin
    Panel := FPanels[I];
    if (IsRectEmpty (Panel.FBounds)) or (not RectVisible (Canvas.Handle, Panel.FBounds)) then continue;
    if (Panel.Framed) then DrawStatusPane (Canvas.Handle, Panel.FBounds, Panel.FBounds.Right = ClientWidth);
    Canvas.Font := Font;
    Canvas.Font.Color := StatusTextColor;
    R := ContentRect (Panel);
    InflateRect (R, -1, 0);
    DrawItemText (Canvas, R, Panel.Caption,
                  DT_SINGLELINE or DT_VCENTER or Alignments[Panel.Alignment] or Truncations[Panel.TextTruncation]);
  end;
  if (GripVisible) then DrawSizeGrip (Canvas.Handle, GripRect);
end;


procedure   Register;
begin
  RegisterComponents ('Paxon', [TPaxonStatusbar]);
end;


end.

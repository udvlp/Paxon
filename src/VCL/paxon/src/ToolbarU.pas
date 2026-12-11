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


unit ToolbarU;


// Bars and menus of the main window.
//
//   TToolbarDock        Area at the top of the window or in a splitter bar; arranges the
//                       bars in rows one below the other and adjusts its height.
//   TPaxonToolbar       Command, menu or channel bar at a fixed position in a dock;
//                       wrapping or chevron if there is not enough space.
//   TToolbarElement     Button or menu item, can be bound to an action;
//   TToolbarSubmenu  with subitems; TToolbarSeparator separator line.
//   TToolbarPopupMenu   Context menu (Popup returns only after a selection).
//
// Drawing: ToolbarPaintU.


interface


uses
  Windows, Messages, SysUtils, Classes, Graphics, Controls, Forms, ImgList, ActnList,
  Menus, ToolbarPaintU;


type

  TToolbarDock = class;
  TPaxonToolbar = class;
  TToolbarElement = class;


  // What an item shows in a bar (in a menu always image and text)
  TToolbarDisplay = (anStandard,       // image, text only without image
                     anImageAndText);

  // Behaviour of a bar when its space is not sufficient
  TToolbarShrink = (lkChevron,       // surplus items behind a chevron
                    lkWrap);         // items on several lines


  TToolbarElementActionLink = class (TActionLink)
  protected
    FClient: TToolbarElement;
    procedure   AssignClient (AClient: TObject); override;
    function    IsCaptionLinked: Boolean; override;
    function    IsCheckedLinked: Boolean; override;
    function    IsEnabledLinked: Boolean; override;
    function    IsGroupIndexLinked: Boolean; override;
    function    IsHintLinked: Boolean; override;
    function    IsImageIndexLinked: Boolean; override;
    function    IsShortCutLinked: Boolean; override;
    function    IsVisibleLinked: Boolean; override;
    function    IsOnExecuteLinked: Boolean; override;
    procedure   SetCaption (const Value: String); override;
    procedure   SetChecked (Value: Boolean); override;
    procedure   SetEnabled (Value: Boolean); override;
    procedure   SetGroupIndex (Value: Integer); override;
    procedure   SetHint (const Value: String); override;
    procedure   SetImageIndex (Value: Integer); override;
    procedure   SetShortCut (Value: TShortCut); override;
    procedure   SetVisible (Value: Boolean); override;
    procedure   SetOnExecute (Value: TNotifyEvent); override;
  end;


  TToolbarElement = class (TComponent)
  private
    FActionLink: TToolbarElementActionLink;
    FDisplayMode: TToolbarDisplay;
    FCaption: String;
    FChecked: Boolean;
    FParentElement: TToolbarElement;
    FEnabled: Boolean;
    FBoldText: Boolean;
    FGroupIndex: Integer;
    FHint: String;
    FImageIndex: TImageIndex;
    FChildren: TList;
    FShortCut: TShortCut;
    FVisible: Boolean;
    FRootOf: TComponent;      // bar or popup menu if this is its root
    FOnClick: TNotifyEvent;
    function    GetAction: TBasicAction;
    function    GetCount: Integer;
    function    GetItem (Index: Integer): TToolbarElement;
    function    IsCaptionStored: Boolean;
    function    IsCheckedStored: Boolean;
    function    IsEnabledStored: Boolean;
    function    IsHintStored: Boolean;
    function    IsImageIndexStored: Boolean;
    function    IsOnClickStored: Boolean;
    function    IsShortCutStored: Boolean;
    function    IsVisibleStored: Boolean;
    procedure   SetAction (Value: TBasicAction);
    procedure   SetDisplayMode (Value: TToolbarDisplay);
    procedure   SetCaption (const Value: String);
    procedure   SetChecked (Value: Boolean);
    procedure   SetEnabled (Value: Boolean);
    procedure   SetBoldText (Value: Boolean);
    procedure   SetGroupIndex (Value: Integer);
    procedure   SetImageIndex (Value: TImageIndex);
    procedure   SetShortCut (Value: TShortCut);
    procedure   SetVisible (Value: Boolean);
    procedure   DoActionChange (Sender: TObject);
    procedure   DeselectGroup;
  protected
    procedure   ActionChange (Sender: TObject; CheckDefaults: Boolean); virtual;
    procedure   SignalChange (ArrangeElements: Boolean);
    procedure   GetChildren (Proc: TGetChildProc; Root: TComponent); override;
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
    procedure   SetChildOrder (Child: TComponent; Order: Integer); override;
    procedure   SetParentComponent (Value: TComponent); override;
  public
    constructor Create (AOwner: TComponent); override;
    destructor  Destroy; override;
    function    GetParentComponent: TComponent; override;
    function    HasParent: Boolean; override;
    procedure   Add (Element: TToolbarElement);
    procedure   Insert (Index: Integer; Element: TToolbarElement);
    procedure   Remove (Element: TToolbarElement);
    function    IndexOf (Element: TToolbarElement): Integer;
    procedure   Click; virtual;
    procedure   InitiateAction; virtual;
    function    IsSubmenu: Boolean; virtual;
    function    IsSeparator: Boolean; virtual;
    function    TreeRoot: TToolbarElement;
    function    OwnerToolbar: TPaxonToolbar;
    function    ShortcutLabel: String;
    function    AcceleratorChar: Char;
    property    Count: Integer read GetCount;
    property    Items[Index: Integer]: TToolbarElement read GetItem; default;
    property    Parent: TToolbarElement read FParentElement;
  published
    property    Action: TBasicAction read GetAction write SetAction;
    property    DisplayMode: TToolbarDisplay read FDisplayMode write SetDisplayMode default anStandard;
    property    Caption: String read FCaption write SetCaption stored IsCaptionStored;
    property    Checked: Boolean read FChecked write SetChecked stored IsCheckedStored default false;
    property    Enabled: Boolean read FEnabled write SetEnabled stored IsEnabledStored default true;
    property    BoldText: Boolean read FBoldText write SetBoldText default false;
    property    GroupIndex: Integer read FGroupIndex write SetGroupIndex default 0;
    property    Hint: String read FHint write FHint stored IsHintStored;
    property    ImageIndex: TImageIndex read FImageIndex write SetImageIndex stored IsImageIndexStored default -1;
    property    ShortCut: TShortCut read FShortCut write SetShortCut stored IsShortCutStored default 0;
    property    Visible: Boolean read FVisible write SetVisible stored IsVisibleStored default true;
    property    OnClick: TNotifyEvent read FOnClick write FOnClick stored IsOnClickStored;
  end;


  TToolbarSubmenu = class (TToolbarElement)
  public
    function    IsSubmenu: Boolean; override;
  end;


  TToolbarSeparator = class (TToolbarElement)
  public
    function    IsSeparator: Boolean; override;
  end;


  // How the items of a bar or popup are drawn
  TElementView = record
    Place: TItemPlace;
    ImageOverText: Boolean;
    Images: TCustomImageList;
    PopupBorder: Integer;       // width of the image strip in menus
    HidePrefix: Boolean;
  end;


  // Position of an item in a bar or popup (client coordinates)
  TElementSlot = record
    Element: TToolbarElement;
    R: TRect;
  end;
  TElementSlots = array of TElementSlot;


  TToolbarDock = class (TCustomControl)
  private
    FArranging: Boolean;
    procedure   CMColorChanged (var Message: TMessage); message CM_COLORCHANGED;
    procedure   WMEraseBkgnd (var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
  protected
    procedure   AlignControls (AControl: TControl; var Rect: TRect); override;
    procedure   Loaded; override;
    procedure   Paint; override;
    procedure   Resize; override;
  public
    constructor Create (AOwner: TComponent); override;
    procedure   ArrangeElements;
    function    EffectiveColor: TColor;
  published
    property    Color default clNone;
    property    Cursor;
    property    Visible;
    property    OnMouseDown;
    property    OnMouseMove;
    property    OnMouseUp;
    property    OnResize;
  end;


  TPaxonToolbar = class (TCustomControl)
  private
    FUpdateLevel: Integer;
    FArrangeNeeded: Boolean;
    FChevronHot: Boolean;
    FChevronOpen: Boolean;
    FImageOverText: Boolean;
    FImages: TCustomImageList;
    FImagesLink: TChangeLink;
    FChevron: TRect;
    FDockRow: Integer;
    FPressedElement: TToolbarElement;
    FHotElement: TToolbarElement;
    FShrink: TToolbarShrink;
    FMenuBar: Boolean;
    FOpenElement: TToolbarElement;        // item whose popup is currently open
    FElementSlots: TElementSlots;
    FProcessShortCuts: Boolean;
    FStretch: Boolean;
    FKeyboard: TToolbarElement;     // item selected via keyboard (menu bar)
    FUpdateActions: Boolean;
    FHiddenElements: TList;              // items behind the chevron
    FRootElement: TToolbarElement;
    procedure   ImagesChanged (Sender: TObject);
    function    GetCurrentDock: TToolbarDock;
    procedure   SetImageOverText (Value: Boolean);
    procedure   SetImages (Value: TCustomImageList);
    procedure   SetDockRow (Value: Integer);
    procedure   SetShrink (Value: TToolbarShrink);
    procedure   SetMenuBar (Value: Boolean);
    procedure   SetStretch (Value: Boolean);
    procedure   CMHintShow (var Message: TCMHintShow); message CM_HINTSHOW;
    procedure   CMMouseLeave (var Message: TMessage); message CM_MOUSELEAVE;
    procedure   CMVisibleChanged (var Message: TMessage); message CM_VISIBLECHANGED;
    procedure   WMEraseBkgnd (var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure   WMNCCalcSize (var Message: TWMNCCalcSize); message WM_NCCALCSIZE;
    procedure   WMNCHitTest (var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure   WMNCPaint (var Message: TMessage); message WM_NCPAINT;
    function    CalculateLayout (LengthValue: Integer; ApplyLayout: Boolean): TPoint;
    procedure   SetElements;
    procedure   ForgetElement (Element: TToolbarElement);
    procedure   DrawNC (Clip: HRGN);
  protected
    procedure   CreateParams (var Params: TCreateParams); override;
    procedure   Resize; override;
    procedure   GetChildren (Proc: TGetChildProc; Root: TComponent); override;
    procedure   Loaded; override;
    procedure   MouseDown (Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure   MouseMove (Shift: TShiftState; X, Y: Integer); override;
    procedure   MouseUp (Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
    procedure   Paint; override;
    procedure   SetParent (AParent: TWinControl); override;
    procedure   SetChildOrder (Child: TComponent; Order: Integer); override;
  public
    constructor Create (AOwner: TComponent); override;
    destructor  Destroy; override;
    procedure   BeginUpdate;
    procedure   EndUpdate;
    procedure   InitiateAction; override;
    procedure   ElementChanged (Element: TToolbarElement; ArrangeElements: Boolean);
    function    ElementAt (const P: TPoint): TToolbarElement;
    function    ElementRect (Element: TToolbarElement): TRect;
    procedure   InvalidateElementArea (Element: TToolbarElement);
    function    EffectiveColor: TColor;
    function    NonClientBorder: Integer;
    function    ContentSize (LengthValue: Integer): TPoint;
    function    MinimumLength: Integer;
    procedure   ArrangeElements;
    function    IsShortCut (ShortcutKey: TShortCut): Boolean;
    procedure   OpenMenu (Element: TToolbarElement; ByKeyboard: Boolean);
    procedure   KeyboardMode;
    function    SearchAccelerator (C: Char): TToolbarElement;
    function    ElementView: TElementView;
    property    CurrentDock: TToolbarDock read GetCurrentDock;
    property    ImageOverText: Boolean read FImageOverText write SetImageOverText;
    property    Items: TToolbarElement read FRootElement;
  published
    property    Caption;
    property    DockRow: Integer read FDockRow write SetDockRow default 0;
    property    Images: TCustomImageList read FImages write SetImages;
    property    Shrink: TToolbarShrink read FShrink write SetShrink default lkChevron;
    property    MenuBar: Boolean read FMenuBar write SetMenuBar default false;
    property    ParentShowHint;
    property    ProcessShortCuts: Boolean read FProcessShortCuts write FProcessShortCuts default false;
    property    ShowHint;
    property    Stretch: Boolean read FStretch write SetStretch default false;
    property    UpdateActions: Boolean read FUpdateActions write FUpdateActions default true;
    property    Visible;
  end;


  TToolbarPopupMenu = class (TComponent)
  private
    FImages: TCustomImageList;
    FRootElement: TToolbarElement;
    procedure   SetImages (Value: TCustomImageList);
  protected
    procedure   GetChildren (Proc: TGetChildProc; Root: TComponent); override;
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
    procedure   SetChildOrder (Child: TComponent; Order: Integer); override;
  public
    constructor Create (AOwner: TComponent); override;
    destructor  Destroy; override;
    procedure   Popup (X, Y: Integer);
    property    Items: TToolbarElement read FRootElement;
  published
    property    Images: TCustomImageList read FImages write SetImages;
  end;


procedure   Register;


implementation


uses
  MultiMon, MMSystem;


const
  SPI_GETKEYBOARDCUES = $100A;
  SPI_GETMENUSHOWDELAY_ = 106;
  ChevronSize = 13;
  ButtonGap = 1;      // room between two neighbouring buttons with images on a line
  TimerSubmenu = 1;


type
  TPopupWindow = class;
  TMenuLoop = class;


  // Where a popup appears
  TPopupAnchor = (paBelow,      // below a bar button or the chevron
                  paRight,      // submenu: beside a menu entry
                  paPoint);     // context menu at a point


  // Menu, submenu, chevron menu or context menu
  TPopupWindow = class (TCustomControl)
  private
    FLoop: TMenuLoop;
    FItems: TList;                 // the items shown (children of an item or hidden items of the bar)
    FElementSlots: TElementSlots;
    FSelectedSlot: Integer;
    FByMouse: Boolean;
    FChild: TPopupWindow;          // open submenu
    FChildIndex: Integer;          // its entry
    FAnchorRect: TRect;            // screen
    FAnchor: TPopupAnchor;
    FOpposite: Boolean;            // submenu to the left of the parent (deeper ones follow)
    FView: TElementView;
    FShadow: TPopupShadow;
    procedure   CMHintShow (var Message: TCMHintShow); message CM_HINTSHOW;
    procedure   WMEraseBkgnd (var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure   WMMouseActivate (var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure   WMNCCalcSize (var Message: TWMNCCalcSize); message WM_NCCALCSIZE;
    procedure   WMNCPaint (var Message: TMessage); message WM_NCPAINT;
    procedure   WMTimer (var Message: TWMTimer); message WM_TIMER;
    function    FrameParentRect: TRect;
  protected
    procedure   CreateParams (var Params: TCreateParams); override;
    procedure   Paint; override;
  public
    constructor Create (ALoop: TMenuLoop; AItems: TList; APlace: TItemPlace; AImages: TCustomImageList); reintroduce;
    destructor  Destroy; override;
    function    Border: TPoint;
    procedure   ArrangeElements;
    procedure   ShowPopup (const AnchorRect: TRect; Anchor: TPopupAnchor);
    function    ElementIndexAt (P: TPoint): Integer;
    procedure   SelectEntry (Index: Integer; ByMouse: Boolean);
    procedure   SelectStep (From, Step: Integer);
    function    SelectedElement: TToolbarElement;
    procedure   InvalidateSlot (Index: Integer);
    function    IsSelectable (Index: Integer): Boolean;
    function    NextIndex (Index, Step: Integer): Integer;
  end;


  // Modal menu loop (as with Windows menus): mouse and keyboard go to the
  // popups and the menu bar until an item is selected or the menu is left.
  // A component only for FreeNotification: bar and form may be freed by messages that
  // ExecuteLoop dispatches.
  TMenuLoop = class (TComponent)
  private
    FOwnerToolbar: TPaxonToolbar;  // nil: context menu
    FWindows: TList;               // open popups, the topmost last
    FClick: TToolbarElement;       // chosen item
    FEndRequested: Boolean;
    FKeyboard: Boolean;            // operated with the keyboard: underlines visible
    FLoopForm: TCustomForm;
    FMouseStart: TPoint;
    FMouseMoved: Boolean;
    FLastMouse: TPoint;            // last evaluated mouse position
    function    TopmostPopup: TPopupWindow;
    function    WindowAt (const P: TPoint): TPopupWindow;
    function    ToolbarHit (const P: TPoint; var E: TToolbarElement): Boolean;
    procedure   CloseFrom (MenuLevel: Integer);
    function    AddPopup (Parent: TPopupWindow; Items: TList; Place: TItemPlace; Images: TCustomImageList;
                          const AnchorRect: TRect; Anchor: TPopupAnchor): TPopupWindow;
    procedure   OpenToolbarElement (E: TToolbarElement; ByKeyboard: Boolean);
    procedure   OpenSubmenu (F: TPopupWindow; Index: Integer; ByKeyboard: Boolean);
    procedure   ChooseItem (F: TPopupWindow; Index: Integer; ByKeyboard: Boolean);
    procedure   ChooseBarElement (E: TToolbarElement);
    procedure   MouseMoved (const P: TPoint);
    procedure   MousePressed (const P: TPoint);
    procedure   MouseReleased (const P: TPoint);
    function    HandleKey (Key: Word): Boolean;
    procedure   HandleChar (C: Char);
    procedure   SwitchToolbar (Step: Integer);
    procedure   QuitLoop;
  protected
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create (AOwnerToolbar: TPaxonToolbar; AOwningForm: TCustomForm); reintroduce;
    destructor  Destroy; override;
    function    ExecuteLoop: TToolbarElement;
    procedure   OpenChevron;
    procedure   ElementChanged;
    procedure   ElementRemoved (E: TToolbarElement);
    procedure   TimerSubmenu (F: TPopupWindow);
  end;


  // Hooks into the window procedure of a form: Alt, F10 and Alt+letter
  // for the menu bar and bars, system settings.
  TFormHook = class (TComponent)
  private
    FForm: TCustomForm;
    FOldProcedure: TWndMethod;
    FToolbars: TList;
    procedure   NewProcedure (var Message: TMessage);
  protected
    procedure   Notification (AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create (AForm: TCustomForm); reintroduce;
    destructor  Destroy; override;
    function    MenuBarToolbar: TPaxonToolbar;
  end;


  TControlAccess = class (TControl);


var
  ActiveLoop: TMenuLoop = nil;
  FormHooks: TList = nil;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  Helper functions
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    HookFor (Form: TCustomForm; CreateIfMissing: Boolean): TFormHook;
var
  I: Integer;
begin
  result := nil;
  if (not assigned (Form)) then exit;
  if (assigned (FormHooks)) then begin
    for I := 0 to FormHooks.Count - 1 do begin
      if (TFormHook(FormHooks[I]).FForm = Form) then begin
        result := TFormHook(FormHooks[I]);
        exit;
      end;
    end;
  end;
  if (CreateIfMissing) and (not (csDesigning in Form.ComponentState)) then begin
    if (not assigned (FormHooks)) then FormHooks := TList.Create;
    // Free the hooks of destroyed forms (see TFormHook.Notification); Destroy removes them
    // from FormHooks.
    for I := FormHooks.Count - 1 downto 0 do begin
      if (TFormHook(FormHooks[I]).FForm = nil) then TFormHook(FormHooks[I]).Free;
    end;
    result := TFormHook.Create (Form);
    FormHooks.Add (result);
  end;
end;


function    OwnerFormOf (C: TComponent): TCustomForm;
begin
  result := nil;
  while (assigned (C)) do begin
    if (C is TCustomForm) then begin
      result := TCustomForm(C);
      exit;
    end;
    C := C.Owner;
  end;
end;


// Registers the bar with the hook of its form (Alt, F10, shortcuts).
// From Create (also bars created in code) and Loaded; registering twice does no harm.
procedure   RegisterToolbar (L: TPaxonToolbar);
var
  H: TFormHook;
begin
  if (csDesigning in L.ComponentState) then exit;
  H := HookFor (OwnerFormOf (L), true);
  if (assigned (H)) and (H.FToolbars.IndexOf (L) < 0) then H.FToolbars.Add (L);
end;


procedure   SelectNCUpdateRgn (Wnd: HWND; DC: HDC; Rgn: HRGN);
var
  R: TRect;
  NewRgn: HRGN;
begin
  if (Rgn <> 0) and (Rgn <> 1) then begin
    GetWindowRect (Wnd, R);
    NewRgn := CreateRectRgn (0, 0, 0, 0);
    try
      if (CombineRgn (NewRgn, Rgn, 0, RGN_COPY) <> ERROR) then begin
        OffsetRgn (NewRgn, -R.Left, -R.Top);
        SelectClipRgn (DC, NewRgn);
      end;
    finally
      DeleteObject (NewRgn);
    end;
  end;
end;


function    ScreenWorkArea (const P: TPoint): TRect;
var
  M: HMONITOR;
  MI: TMonitorInfo;
begin
  M := MonitorFromPoint (P, MONITOR_DEFAULTTONEAREST);
  MI.cbSize := SizeOf (MI);
  if (M <> 0) and (GetMonitorInfo (M, @MI)) then begin
    result := MI.rcWork;
  end else begin
    SystemParametersInfo (SPI_GETWORKAREA, 0, @result, 0);
  end;
end;


function    KeyboardCuesOn: Boolean;
var
  B: BOOL;
begin
  B := true;
  if (SystemParametersInfo (SPI_GETKEYBOARDCUES, 0, @B, 0)) then result := B else result := true;
end;


procedure   MenuSound (const Name: String);
begin
  PlaySound (PChar(Name), 0, SND_ALIAS or SND_ASYNC or SND_NODEFAULT or SND_NOSTOP);
end;


// Text without prefix characters; index (1-based) of the underlined character in UnderlinePos
// (0: none). '&&' becomes '&'.
function    WithoutPrefix (const Text: String; var UnderlinePos: Integer): String;
var
  I: Integer;
begin
  result := '';
  UnderlinePos := 0;
  I := 1;
  while (I <= Length (Text)) do begin
    if (Text[I] = '&') and (I < Length (Text)) then begin
      inc (I);
      if (Text[I] <> '&') and (UnderlinePos = 0) then UnderlinePos := Length (result) + 1;
    end;
    result := result + Text[I];
    inc (I);
  end;
end;


// Width of a text without prefix characters in the DC's font
function    TextWidthWithoutPrefix (DC: HDC; S: String): Integer;
var
  U: Integer;
  SizeValue: TSize;
begin
  S := WithoutPrefix (S, U);
  SizeValue.cx := 0;
  GetTextExtentPoint32 (DC, PChar(S), Length (S), SizeValue);
  result := SizeValue.cx;
end;


// Text for bar buttons: without trailing "..." and ':'
function    ToolbarCaption (const S: String): String;
begin
  result := S;
  if (Copy (result, Length (result) - 2, 3) = '...') then begin
    SetLength (result, Length (result) - 3);
  end else if (Length (result) > 0) and (result[Length (result)] = ':') then begin
    SetLength (result, Length (result) - 1);
  end;
end;


function    IsToolbarStyle (const A: TElementView): Boolean;
begin
  result := A.Place in [plToolbar, plMenuBar];
end;


function    IsImageShown (E: TToolbarElement; const A: TElementView): Boolean;
begin
  result := (E.ImageIndex >= 0) and assigned (A.Images) and (E.ImageIndex < A.Images.Count);
end;


function    TextShown (E: TToolbarElement; const A: TElementView): Boolean;
begin
  if (E.Caption = '') then begin
    result := false;
  end else if (not IsToolbarStyle (A)) or (A.ImageOverText) or (E.DisplayMode = anImageAndText) then begin
    // image above text always shows the text
    result := true;
  end else begin
    result := not IsImageShown (E, A);
  end;
end;


function    ImageExtent (const A: TElementView): TSize;
begin
  if (assigned (A.Images)) then begin
    result.cx := A.Images.Width;
    result.cy := A.Images.Height;
  end else begin
    result.cx := 0;
    result.cy := 0;
  end;
end;


procedure   SelectFont (Canvas: TCanvas; E: TToolbarElement);
begin
  Canvas.Font := ToolbarFont;
  if (E.BoldText) then Canvas.Font.Style := Canvas.Font.Style + [fsBold];
end;


function    CalcTextSize (Canvas: TCanvas; const Text: String; Flags: Cardinal): TSize;
var
  R: TRect;
begin
  if (Text = '') then begin
    result.cx := 0;
    result.cy := 0;
    exit;
  end;
  R := Rect (0, 0, 1, 0);
  DrawText (Canvas.Handle, PChar(Text), Length (Text), R, Flags or DT_CALCRECT);
  result.cx := R.Right;
  result.cy := R.Bottom;
end;


// Width of the image strip on the left in menus
function    CalculatePopupBorder (Images: TCustomImageList): Integer;
var
  Sz: TSize;
  TM: TTextMetric;
  H, M2: Integer;
begin
  Sz.cx := 0;
  Sz.cy := 0;
  if (assigned (Images)) then begin
    Sz.cx := Images.Width;
    Sz.cy := Images.Height;
  end;
  if (Sz.cx = 0) or (Sz.cy = 0) then begin
    Sz.cx := 16;
    Sz.cy := 16;
  end;
  MeasureCanvas.Font := ToolbarFont;
  GetTextMetrics (MeasureCanvas.Handle, TM);
  M2 := 2 * MenuItemMarginY;
  result := TM.tmHeight + TM.tmExternalLeading + M2;
  H := Sz.cy + M2;
  if (H > result) then result := H;
  result := (Sz.cx + M2) * result div H;
end;


function    MeasureElement (Canvas: TCanvas; E: TToolbarElement; const A: TElementView): TPoint;
var
  Img, T: TSize;
  WithText: Boolean;
  S: String;
  Flags: Cardinal;
  TM: TTextMetric;
begin

  if (E.IsSeparator) then begin
    if (IsToolbarStyle (A)) then result := Point (ToolbarSeparatorWidth, ToolbarSeparatorWidth)
    else result := Point (0, MenuSeparatorHeight);
    exit;
  end;

  Img := ImageExtent (A);
  if (Img.cx <= 0) or (Img.cy <= 0) then begin
    Img.cx := 0;
    Img.cy := 0;
  end;

  WithText := TextShown (E, A);
  SelectFont (Canvas, E);

  if (WithText) then begin
    if (IsToolbarStyle (A)) then begin
      S := ToolbarCaption (E.Caption);
      Flags := 0;
    end else begin
      S := E.Caption;
      Flags := DT_SINGLELINE;
    end;
    T := CalcTextSize (Canvas, S, Flags);
  end else begin
    T.cx := 0;
    T.cy := 0;
  end;

  if (IsToolbarStyle (A)) then begin

    result.X := 6;
    result.Y := 6;
    if (WithText) then begin
      inc (result.X, T.cx + 4);
      inc (result.Y, T.cy);
    end;
    if (IsImageShown (E, A)) and (Img.cx > 0) then begin
      if (not A.ImageOverText) then begin
        inc (result.X, Img.cx + 1);
        if (result.Y < Img.cy + 6) then result.Y := Img.cy + 6;
      end else begin
        inc (result.Y, Img.cy);
        if (result.X < Img.cx + 7) then result.X := Img.cx + 7;
      end;
    end;

  end else begin

    GetTextMetrics (Canvas.Handle, TM);
    inc (T.cy, TM.tmExternalLeading);
    result.X := T.cx;
    result.Y := T.cy;
    if (Img.cy = 0) then Img.cy := 16;
    if (result.Y < Img.cy) then result.Y := Img.cy;
    inc (result.X, 2 * MenuItemMarginX + A.PopupBorder + MenuImageTextSpace + 2 * MenuCaptionMargin);
    inc (result.Y, 2 * MenuItemMarginY);
    S := E.ShortcutLabel;
    if (S <> '') then inc (result.X, (result.Y - 6) + TextWidthWithoutPrefix (Canvas.Handle, S));
    inc (result.X, result.Y);

  end;

end;


// Draws an item. The area starts at (0,0); PaintElement moves the origin beforehand.
procedure   DrawElementInner (Canvas: TCanvas; E: TToolbarElement; const A: TElementView;
                              const AreaRect: TRect; IsHot, KeyboardHot, IsPressed, PopupOpen: Boolean);
var
  Info: TItemInfo;
  R, TextR, ImageR: TRect;
  Img, T: TSize;
  HasImage, WithText, ToolbarStyle: Boolean;
  S: String;
  Flags: Cardinal;
  TM: TTextMetric;
  MarginBottom: Integer;
  C: TColor;
begin

  ToolbarStyle := IsToolbarStyle (A);

  if (E.IsSeparator) then begin
    DrawSeparator (Canvas.Handle, AreaRect, A.Place, A.PopupBorder);
    exit;
  end;

  HasImage := IsImageShown (E, A);
  if (HasImage) then Img := ImageExtent (A);
  if (not HasImage) or (Img.cx <= 0) or (Img.cy <= 0) then begin
    HasImage := false;
    Img.cx := 0;
    Img.cy := 0;
  end;

  Info.Place := A.Place;
  Info.Enabled := E.Enabled;
  Info.Checked := E.Checked;
  Info.Pushed := IsPressed;
  Info.PopupParent := ToolbarStyle and PopupOpen;
  Info.Submenu := E.IsSubmenu;
  Info.PopupMargin := A.PopupBorder;
  // disabled items only show the keyboard selection
  Info.Hover := hvNone;
  if (IsHot) or (KeyboardHot) then begin
    if (Info.Enabled) then Info.Hover := hvMouse
    else if (not IsHot) then Info.Hover := hvKeyboard;
  end;

  SelectFont (Canvas, E);
  C := ItemTextColor (Info);
  Canvas.Font.Color := C;

  if (A.HidePrefix) then Flags := DT_HIDEPREFIX else Flags := 0;
  WithText := TextShown (E, A);
  if (WithText) then begin
    if (ToolbarStyle) then S := ToolbarCaption (E.Caption) else S := E.Caption;
    if (not ToolbarStyle) then Flags := Flags or DT_SINGLELINE;
    T := CalcTextSize (Canvas, S, Flags);
  end else begin
    S := '';
    T.cx := 0;
    T.cy := 0;
  end;

  R := AreaRect;
  if (ToolbarStyle) then begin
    DrawToolbarButton (Canvas, R, Info);
    InflateRect (R, -ToolbarItemMargin, -ToolbarItemMargin);
    MarginBottom := ToolbarItemMargin;
  end else begin
    DrawMenuItem (Canvas, R, Info);
    InflateRect (R, -MenuItemMarginX, -MenuItemMarginY);
    MarginBottom := MenuItemMarginY;
  end;

  // Text
  if (WithText) then begin
    if (ToolbarStyle) then begin
      TextR := R;
      Flags := Flags or DT_CENTER or DT_VCENTER;
      if (HasImage) then begin
        if (not A.ImageOverText) then begin
          inc (TextR.Left, Img.cx + 3);
          TextR.Top := (TextR.Top + TextR.Bottom - T.cy) div 2;
          TextR.Bottom := TextR.Top + T.cy;
          TextR.Left := (TextR.Left + TextR.Right - T.cx) div 2;
          TextR.Right := TextR.Left + T.cx;
          Flags := Flags and not DT_CENTER;
        end else begin
          inc (TextR.Top, Img.cy + 1);
          TextR.Top := (TextR.Top + TextR.Bottom - T.cy) div 2;
          TextR.Bottom := TextR.Top + T.cy;
          TextR.Left := (TextR.Left + TextR.Right - T.cx) div 2;
          TextR.Right := TextR.Left + T.cx;
          Flags := Flags and not DT_VCENTER;
        end;
      end else begin
        TextR.Left := (TextR.Left + R.Right - T.cx) div 2;
        TextR.Top := (TextR.Top + R.Bottom - T.cy) div 2;
        TextR.Right := TextR.Left + T.cx;
        TextR.Bottom := TextR.Top + T.cy;
      end;
    end else begin
      Flags := DT_LEFT or DT_VCENTER or Flags;
      GetTextMetrics (Canvas.Handle, TM);
      TextR := R;
      inc (TextR.Left, A.PopupBorder + MenuImageTextSpace + MenuCaptionMargin);
      if ((TextR.Bottom - TextR.Top) - (TM.tmHeight + TM.tmExternalLeading) = MarginBottom) then dec (TextR.Bottom);
      inc (TextR.Top, TM.tmExternalLeading);
      TextR.Right := TextR.Left + T.cx;
    end;
    Canvas.Font.Color := C;
    DrawItemText (Canvas, TextR, S, Flags);
  end;

  // Shortcut (menus only)
  if (not ToolbarStyle) then begin
    S := E.ShortcutLabel;
    if (S <> '') then begin
      GetTextMetrics (Canvas.Handle, TM);
      TextR := R;
      TextR.Left := TextR.Right - (TextR.Bottom - TextR.Top) - TextWidthWithoutPrefix (Canvas.Handle, S);
      if ((TextR.Bottom - TextR.Top) - (TM.tmHeight + TM.tmExternalLeading) = MarginBottom) then dec (TextR.Bottom);
      inc (TextR.Top, TM.tmExternalLeading);
      Canvas.Font.Color := C;
      DrawItemText (Canvas, TextR, S, DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
    end;
  end;

  // Image or check mark
  if (HasImage) or ((not ToolbarStyle) and E.Checked) then begin
    ImageR := R;
    if (ToolbarStyle) then begin
      if (not A.ImageOverText) then begin
        ImageR.Right := ImageR.Left + Img.cx + ToolbarItemMargin;
      end else begin
        ImageR.Top := (ImageR.Top + ImageR.Bottom - Img.cy - 2 - T.cy) div 2;
        ImageR.Bottom := ImageR.Top + Img.cy + ToolbarItemMargin;
      end;
    end else begin
      ImageR.Right := ImageR.Left + AreaRect.Bottom - AreaRect.Top;
    end;
    if (HasImage) then begin
      ImageR.Left := ImageR.Left + ((ImageR.Right - ImageR.Left) - Img.cx) div 2;
      ImageR.Top := ImageR.Top + ((ImageR.Bottom - ImageR.Top) - Img.cy) div 2;
      ImageR.Right := ImageR.Left + Img.cx;
      ImageR.Bottom := ImageR.Top + Img.cy;
      DrawItemImage (Canvas, ImageR, Info, A.Images, E.ImageIndex);
    end else begin
      DrawCheckMark (Canvas, ImageR, Info);
    end;
  end;

end;


// Origin at the top left corner of the item, clipped to the item, brush origin
// adjusted: the drawing routines expect rectangles starting at (0,0).
procedure   PaintElement (Canvas: TCanvas; E: TToolbarElement; const A: TElementView;
                          const AreaRect: TRect; IsHot, KeyboardHot, IsPressed, PopupOpen: Boolean);
var
  DC: HDC;
  Marker: Integer;
  Org: TPoint;
begin
  if (IsRectEmpty (AreaRect)) then exit;
  Canvas.Refresh;
  DC := Canvas.Handle;
  Marker := SaveDC (DC);
  try
    IntersectClipRect (DC, AreaRect.Left, AreaRect.Top, AreaRect.Right, AreaRect.Bottom);
    GetWindowOrgEx (DC, Org);
    SetWindowOrgEx (DC, Org.X - AreaRect.Left, Org.Y - AreaRect.Top, nil);
    if (GetWindowOrgEx (DC, Org)) then SetBrushOrgEx (DC, -Org.X, -Org.Y, nil);
    DrawElementInner (Canvas, E, A, Rect (0, 0, AreaRect.Right - AreaRect.Left, AreaRect.Bottom - AreaRect.Top),
                      IsHot, KeyboardHot, IsPressed, PopupOpen);
  finally
    Canvas.Refresh;
    RestoreDC (DC, Marker);
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TToolbarElementActionLink
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


procedure   TToolbarElementActionLink.AssignClient (AClient: TObject);
begin
  FClient := AClient as TToolbarElement;
end;


function    TToolbarElementActionLink.IsCaptionLinked: Boolean;
begin
  result := inherited IsCaptionLinked and (FClient.Caption = (Action as TCustomAction).Caption);
end;


function    TToolbarElementActionLink.IsCheckedLinked: Boolean;
begin
  result := inherited IsCheckedLinked and (FClient.Checked = (Action as TCustomAction).Checked);
end;


function    TToolbarElementActionLink.IsEnabledLinked: Boolean;
begin
  result := inherited IsEnabledLinked and (FClient.Enabled = (Action as TCustomAction).Enabled);
end;


function    TToolbarElementActionLink.IsGroupIndexLinked: Boolean;
begin
  result := inherited IsGroupIndexLinked and (FClient.GroupIndex = (Action as TCustomAction).GroupIndex);
end;


function    TToolbarElementActionLink.IsHintLinked: Boolean;
begin
  result := inherited IsHintLinked and (FClient.Hint = (Action as TCustomAction).Hint);
end;


function    TToolbarElementActionLink.IsImageIndexLinked: Boolean;
begin
  result := inherited IsImageIndexLinked and (FClient.ImageIndex = (Action as TCustomAction).ImageIndex);
end;


function    TToolbarElementActionLink.IsShortCutLinked: Boolean;
begin
  result := inherited IsShortCutLinked and (FClient.ShortCut = (Action as TCustomAction).ShortCut);
end;


function    TToolbarElementActionLink.IsVisibleLinked: Boolean;
begin
  result := inherited IsVisibleLinked and (FClient.Visible = (Action as TCustomAction).Visible);
end;


function    TToolbarElementActionLink.IsOnExecuteLinked: Boolean;
begin
  result := inherited IsOnExecuteLinked and (@FClient.OnClick = @Action.OnExecute);
end;


procedure   TToolbarElementActionLink.SetCaption (const Value: String);
begin
  if (IsCaptionLinked) then FClient.Caption := Value;
end;


procedure   TToolbarElementActionLink.SetChecked (Value: Boolean);
begin
  if (IsCheckedLinked) then FClient.Checked := Value;
end;


procedure   TToolbarElementActionLink.SetEnabled (Value: Boolean);
begin
  if (IsEnabledLinked) then FClient.Enabled := Value;
end;


procedure   TToolbarElementActionLink.SetGroupIndex (Value: Integer);
begin
  if (IsGroupIndexLinked) then FClient.GroupIndex := Value;
end;


procedure   TToolbarElementActionLink.SetHint (const Value: String);
begin
  if (IsHintLinked) then FClient.Hint := Value;
end;


procedure   TToolbarElementActionLink.SetImageIndex (Value: Integer);
begin
  if (IsImageIndexLinked) then FClient.ImageIndex := Value;
end;


procedure   TToolbarElementActionLink.SetShortCut (Value: TShortCut);
begin
  if (IsShortCutLinked) then FClient.ShortCut := Value;
end;


procedure   TToolbarElementActionLink.SetVisible (Value: Boolean);
begin
  if (IsVisibleLinked) then FClient.Visible := Value;
end;


procedure   TToolbarElementActionLink.SetOnExecute (Value: TNotifyEvent);
begin
  if (IsOnExecuteLinked) then FClient.OnClick := Value;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TToolbarElement
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TToolbarElement.Create (AOwner: TComponent);
begin
  inherited Create (AOwner);
  FEnabled := true;
  FVisible := true;
  FImageIndex := -1;
  FChildren := TList.Create;
end;


destructor  TToolbarElement.Destroy;
var
  I: Integer;
  K: TToolbarElement;
begin
  if (assigned (ActiveLoop)) then ActiveLoop.ElementRemoved (self);
  if (assigned (FParentElement)) then FParentElement.Remove (self);
  // Children belong to the item, even if the form owns them
  for I := FChildren.Count - 1 downto 0 do begin
    K := TToolbarElement(FChildren[I]);
    K.FParentElement := nil;
    FChildren.Delete (I);
    K.Free;
  end;
  FreeAndNil (FChildren);
  FreeAndNil (FActionLink);
  inherited Destroy;
end;


function    TToolbarElement.GetCount: Integer;
begin
  result := FChildren.Count;
end;


function    TToolbarElement.GetItem (Index: Integer): TToolbarElement;
begin
  result := TToolbarElement(FChildren[Index]);
end;


procedure   TToolbarElement.Add (Element: TToolbarElement);
begin
  Insert (FChildren.Count, Element);
end;


procedure   TToolbarElement.Insert (Index: Integer; Element: TToolbarElement);
begin
  if (Element.FParentElement = self) then exit;
  if (assigned (Element.FParentElement)) then Element.FParentElement.Remove (Element);
  if (Index < 0) then Index := 0;
  if (Index > FChildren.Count) then Index := FChildren.Count;
  FChildren.Insert (Index, Element);
  Element.FParentElement := self;
  SignalChange (true);
end;


procedure   TToolbarElement.Remove (Element: TToolbarElement);
var
  L: TPaxonToolbar;
begin
  if (FChildren.Remove (Element) >= 0) then begin
    Element.FParentElement := nil;
    L := OwnerToolbar;
    if (assigned (L)) then begin
      if (L.FHotElement = Element) then L.FHotElement := nil;
      if (L.FPressedElement = Element) then L.FPressedElement := nil;
      if (L.FKeyboard = Element) then L.FKeyboard := nil;
      if (L.FOpenElement = Element) then L.FOpenElement := nil;
      L.ForgetElement (Element);
    end;
    SignalChange (true);
  end;
end;


function    TToolbarElement.IndexOf (Element: TToolbarElement): Integer;
begin
  result := FChildren.IndexOf (Element);
end;


function    TToolbarElement.TreeRoot: TToolbarElement;
begin
  result := self;
  while (assigned (result.FParentElement)) do result := result.FParentElement;
end;


function    TToolbarElement.OwnerToolbar: TPaxonToolbar;
var
  W: TToolbarElement;
begin
  W := TreeRoot;
  if (W.FRootOf is TPaxonToolbar) then result := TPaxonToolbar(W.FRootOf) else result := nil;
end;


function    TToolbarElement.ShortcutLabel: String;
begin
  if (FShortCut <> 0) then result := ShortCutToText (FShortCut) else result := '';
end;


function    TToolbarElement.AcceleratorChar: Char;
var
  U: Integer;
  S: String;
begin
  S := WithoutPrefix (FCaption, U);
  if (U > 0) then result := AnsiUpperCase (S[U])[1] else result := #0;
end;


function    TToolbarElement.IsSubmenu: Boolean;
begin
  result := false;
end;


function    TToolbarElement.IsSeparator: Boolean;
begin
  result := false;
end;


procedure   TToolbarElement.SignalChange (ArrangeElements: Boolean);
var
  L: TPaxonToolbar;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  L := OwnerToolbar;
  if (assigned (L)) then L.ElementChanged (self, ArrangeElements);
  if (assigned (ActiveLoop)) then ActiveLoop.ElementChanged;
end;


// Items with the same GroupIndex behave like radio buttons
procedure   TToolbarElement.DeselectGroup;
var
  I: Integer;
  E: TToolbarElement;
begin
  if (FGroupIndex = 0) or (not assigned (FParentElement)) then exit;
  for I := 0 to FParentElement.Count - 1 do begin
    E := FParentElement[I];
    if (E <> self) and (E.FGroupIndex = FGroupIndex) and (E.FChecked) then E.Checked := false;
  end;
end;


procedure   TToolbarElement.Click;
begin
  if (not FEnabled) then exit;
  if (assigned (FOnClick)) and ((Action = nil) or (@FOnClick <> @Action.OnExecute)) then begin
    FOnClick (self);
  end else if (not (csDesigning in ComponentState)) and (assigned (FActionLink)) then begin
    FActionLink.Execute (self);
  end else if (assigned (FOnClick)) then begin
    FOnClick (self);
  end;
end;


procedure   TToolbarElement.InitiateAction;
begin
  if (assigned (FActionLink)) then FActionLink.Update;
end;


function    TToolbarElement.GetAction: TBasicAction;
begin
  if (assigned (FActionLink)) then result := FActionLink.Action else result := nil;
end;


procedure   TToolbarElement.SetAction (Value: TBasicAction);
begin
  if (Value = nil) then begin
    FreeAndNil (FActionLink);
  end else begin
    if (FActionLink = nil) then FActionLink := TToolbarElementActionLink.Create (self);
    FActionLink.Action := Value;
    FActionLink.OnChange := DoActionChange;
    ActionChange (Value, csLoading in Value.ComponentState);
    Value.FreeNotification (self);
  end;
end;


procedure   TToolbarElement.DoActionChange (Sender: TObject);
begin
  if (Sender = Action) then ActionChange (Sender, false);
end;


procedure   TToolbarElement.ActionChange (Sender: TObject; CheckDefaults: Boolean);
begin
  if (Sender is TCustomAction) then with TCustomAction(Sender) do begin
    if (not CheckDefaults) or (self.Caption = '') then self.Caption := Caption;
    if (not CheckDefaults) or (self.Checked = false) then self.Checked := Checked;
    if (not CheckDefaults) or (self.Enabled = true) then self.Enabled := Enabled;
    if (not CheckDefaults) or (self.GroupIndex = 0) then self.GroupIndex := GroupIndex;
    if (not CheckDefaults) or (self.Hint = '') then self.Hint := Hint;
    if (not CheckDefaults) or (self.ImageIndex = -1) then self.ImageIndex := ImageIndex;
    if (not CheckDefaults) or (self.ShortCut = scNone) then self.ShortCut := ShortCut;
    if (not CheckDefaults) or (self.Visible = true) then self.Visible := Visible;
    if (not CheckDefaults) or not assigned (self.OnClick) then self.OnClick := OnExecute;
  end;
end;


procedure   TToolbarElement.Notification (AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification (AComponent, Operation);
  if (Operation = opRemove) and (AComponent = Action) then Action := nil;
end;


function    TToolbarElement.IsCaptionStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsCaptionLinked;
end;


function    TToolbarElement.IsCheckedStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsCheckedLinked;
end;


function    TToolbarElement.IsEnabledStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsEnabledLinked;
end;


function    TToolbarElement.IsHintStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsHintLinked;
end;


function    TToolbarElement.IsImageIndexStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsImageIndexLinked;
end;


function    TToolbarElement.IsOnClickStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsOnExecuteLinked;
end;


function    TToolbarElement.IsShortCutStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsShortCutLinked;
end;


function    TToolbarElement.IsVisibleStored: Boolean;
begin
  result := (FActionLink = nil) or not FActionLink.IsVisibleLinked;
end;


procedure   TToolbarElement.SetDisplayMode (Value: TToolbarDisplay);
begin
  if (FDisplayMode <> Value) then begin
    FDisplayMode := Value;
    SignalChange (true);
  end;
end;


procedure   TToolbarElement.SetCaption (const Value: String);
begin
  if (FCaption <> Value) then begin
    FCaption := Value;
    SignalChange (true);
  end;
end;


procedure   TToolbarElement.SetChecked (Value: Boolean);
begin
  if (FChecked <> Value) then begin
    FChecked := Value;
    if (Value) then DeselectGroup;
    SignalChange (false);
  end;
end;


procedure   TToolbarElement.SetEnabled (Value: Boolean);
begin
  if (FEnabled <> Value) then begin
    FEnabled := Value;
    SignalChange (false);
  end;
end;


procedure   TToolbarElement.SetBoldText (Value: Boolean);
begin
  if (FBoldText <> Value) then begin
    FBoldText := Value;
    SignalChange (true);
  end;
end;


procedure   TToolbarElement.SetGroupIndex (Value: Integer);
begin
  if (FGroupIndex <> Value) then begin
    FGroupIndex := Value;
    if (FChecked) then DeselectGroup;
  end;
end;


procedure   TToolbarElement.SetImageIndex (Value: TImageIndex);
begin
  if (FImageIndex <> Value) then begin
    FImageIndex := Value;
    SignalChange (true);
  end;
end;


procedure   TToolbarElement.SetShortCut (Value: TShortCut);
begin
  if (FShortCut <> Value) then begin
    FShortCut := Value;
    SignalChange (false);
  end;
end;


procedure   TToolbarElement.SetVisible (Value: Boolean);
begin
  if (FVisible <> Value) then begin
    FVisible := Value;
    SignalChange (true);
  end;
end;


procedure   TToolbarElement.GetChildren (Proc: TGetChildProc; Root: TComponent);
var
  I: Integer;
begin
  for I := 0 to FChildren.Count - 1 do begin
    if (TToolbarElement(FChildren[I]).Owner = Root) then Proc (TToolbarElement(FChildren[I]));
  end;
end;


function    TToolbarElement.GetParentComponent: TComponent;
begin
  if (assigned (FParentElement)) then begin
    if (assigned (FParentElement.FRootOf)) then result := FParentElement.FRootOf else result := FParentElement;
  end else begin
    result := nil;
  end;
end;


function    TToolbarElement.HasParent: Boolean;
begin
  result := true;
end;


procedure   TToolbarElement.SetParentComponent (Value: TComponent);
begin
  if (assigned (FParentElement)) then FParentElement.Remove (self);
  if (Value is TPaxonToolbar) then begin
    TPaxonToolbar(Value).Items.Add (self);
  end else if (Value is TToolbarPopupMenu) then begin
    TToolbarPopupMenu(Value).Items.Add (self);
  end else if (Value is TToolbarElement) then begin
    TToolbarElement(Value).Add (self);
  end;
end;


procedure   TToolbarElement.SetChildOrder (Child: TComponent; Order: Integer);
var
  I: Integer;
begin
  I := FChildren.IndexOf (Child);
  if (I >= 0) and (Order >= 0) and (Order < FChildren.Count) then FChildren.Move (I, Order);
end;


function    TToolbarSubmenu.IsSubmenu: Boolean;
begin
  result := true;
end;


function    TToolbarSeparator.IsSeparator: Boolean;
begin
  result := true;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TToolbarDock
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TToolbarDock.Create (AOwner: TComponent);
begin
  inherited Create (AOwner);
  ControlStyle := ControlStyle + [csAcceptsControls] - [csOpaque];
  Color := clNone;
  Align := alTop;
  Height := 9;
end;


// own color, otherwise that of the parent
function    TToolbarDock.EffectiveColor: TColor;
begin
  if (Color <> clNone) then begin
    result := Color;
  end else if (assigned (Parent)) then begin
    result := TControlAccess(Parent).Color;
  end else begin
    result := clBtnFace;
  end;
end;


procedure   TToolbarDock.WMEraseBkgnd (var Message: TWMEraseBkgnd);
begin
  FillRectEx (Message.DC, ClientRect, EffectiveColor);
  Message.Result := 1;
end;


procedure   TToolbarDock.Paint;
begin
  if (csDesigning in ComponentState) then begin
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Style := psDot;
    Canvas.Rectangle (ClientRect);
  end;
end;


// the frames of the bars show the color of the dock
procedure   TToolbarDock.CMColorChanged (var Message: TMessage);
begin
  inherited;
  if (HandleAllocated) then RedrawWindow (Handle, nil, 0, RDW_FRAME or RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN);
end;


procedure   TToolbarDock.Loaded;
begin
  inherited Loaded;
  ArrangeElements;
end;


procedure   TToolbarDock.Resize;
begin
  inherited Resize;
  ArrangeElements;
end;


procedure   TToolbarDock.AlignControls (AControl: TControl; var Rect: TRect);
begin
  // The bars are arranged by ArrangeElements, not by the VCL
  ArrangeElements;
end;


// Rows by DockRow one below the other; within a row the bars in component order
// from the left. If there is not enough space, bars are shortened down to their minimum length; a
// stretched bar (menu bar) fills the rest of its row.
procedure   TToolbarDock.ArrangeElements;
type
  TEntry = record
    L: TPaxonToolbar;
    RowNo, Pos, LengthValue, MinLen: Integer;
  end;
var
  E: array of TEntry;
  RowNumbers: array of Integer;
  RowNo: array of Integer;     // indices into E for the current row
  N, I, J, K, Across, Thickness, P, RemainingSpace, Extra, D: Integer;
begin

  if (FArranging) or (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  if (not assigned (Parent)) then exit;
  FArranging := true;
  try

    N := 0;
    SetLength (E, ControlCount);
    for I := 0 to ControlCount - 1 do begin
      if (Controls[I] is TPaxonToolbar) and ((Controls[I].Visible) or (csDesigning in ComponentState)) then begin
        E[N].L := TPaxonToolbar(Controls[I]);
        E[N].RowNo := E[N].L.FDockRow;
        E[N].LengthValue := E[N].L.ContentSize (0).X;
        E[N].MinLen := E[N].L.MinimumLength;
        if (E[N].MinLen > E[N].LengthValue) then E[N].MinLen := E[N].LengthValue;
        inc (N);
      end;
    end;
    SetLength (E, N);

    // make row numbers contiguous
    SetLength (RowNumbers, 0);
    for I := 0 to N - 1 do begin
      K := 0;
      while (K < Length (RowNumbers)) and (RowNumbers[K] < E[I].RowNo) do inc (K);
      if (K >= Length (RowNumbers)) or (RowNumbers[K] <> E[I].RowNo) then begin
        SetLength (RowNumbers, Length (RowNumbers) + 1);
        for J := High (RowNumbers) downto K + 1 do RowNumbers[J] := RowNumbers[J - 1];
        RowNumbers[K] := E[I].RowNo;
      end;
    end;
    for I := 0 to N - 1 do begin
      for K := 0 to High (RowNumbers) do begin
        if (RowNumbers[K] = E[I].RowNo) then begin
          E[I].RowNo := K;
          E[I].L.FDockRow := K;
          break;
        end;
      end;
    end;

    Across := 0;
    for K := 0 to High (RowNumbers) do begin

      SetLength (RowNo, 0);
      for I := 0 to N - 1 do begin
        if (E[I].RowNo = K) then begin
          SetLength (RowNo, Length (RowNo) + 1);
          RowNo[High (RowNo)] := I;
        end;
      end;

      // from the left, shorten if necessary so that the following ones fit with their minimum length
      P := 0;
      for I := 0 to High (RowNo) do begin
        E[RowNo[I]].Pos := P;
        RemainingSpace := ClientWidth - P;
        for J := I + 1 to High (RowNo) do dec (RemainingSpace, E[RowNo[J]].MinLen);
        if (E[RowNo[I]].LengthValue > RemainingSpace) then begin
          if (RemainingSpace > E[RowNo[I]].MinLen) then
            E[RowNo[I]].LengthValue := RemainingSpace
          else
            E[RowNo[I]].LengthValue := E[RowNo[I]].MinLen;
        end;
        P := P + E[RowNo[I]].LengthValue;
      end;
      // stretched bar (menu bar) fills the rest of the row
      for I := 0 to High (RowNo) do begin
        if (E[RowNo[I]].L.Stretch) then begin
          Extra := ClientWidth - P;
          if (Extra > 0) then begin
            inc (E[RowNo[I]].LengthValue, Extra);
            for J := I + 1 to High (RowNo) do inc (E[RowNo[J]].Pos, Extra);
          end;
          break;
        end;
      end;

      // height of the row: the highest bar (wrapping bars get taller depending on the width)
      Thickness := 0;
      for I := 0 to High (RowNo) do begin
        D := E[RowNo[I]].L.ContentSize (E[RowNo[I]].LengthValue).Y;
        if (D > Thickness) then Thickness := D;
      end;
      for I := 0 to High (RowNo) do begin
        E[RowNo[I]].L.SetBounds (E[RowNo[I]].Pos, Across, E[RowNo[I]].LengthValue, Thickness);
      end;
      inc (Across, Thickness);

    end;

    if (not (csDesigning in ComponentState)) or (N > 0) then begin
      if (Height <> Across) then Height := Across;
    end;

  finally
    FArranging := false;
  end;

end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TPaxonToolbar
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TPaxonToolbar.Create (AOwner: TComponent);
begin
  inherited Create (AOwner);
  ControlStyle := ControlStyle + [csCaptureMouse, csClickEvents, csDoubleClicks] - [csOpaque, csAcceptsControls];
  FRootElement := TToolbarElement.Create (nil);
  FRootElement.FRootOf := self;
  FImagesLink := TChangeLink.Create;
  FImagesLink.OnChange := ImagesChanged;
  FHiddenElements := TList.Create;
  FUpdateActions := true;
  Width := 23;
  Height := 22;
  RegisterToolbar (self);
end;


destructor  TPaxonToolbar.Destroy;
var
  H: TFormHook;
begin
  H := HookFor (OwnerFormOf (self), false);
  if (assigned (H)) then H.FToolbars.Remove (self);
  FreeAndNil (FRootElement);
  FreeAndNil (FHiddenElements);
  FreeAndNil (FImagesLink);
  inherited Destroy;
end;


procedure   TPaxonToolbar.CreateParams (var Params: TCreateParams);
begin
  inherited CreateParams (Params);
  Params.WindowClass.style := Params.WindowClass.style and not (CS_HREDRAW or CS_VREDRAW);
end;


procedure   TPaxonToolbar.Loaded;
begin
  inherited Loaded;
  RegisterToolbar (self);
  ArrangeElements;
end;


procedure   TPaxonToolbar.GetChildren (Proc: TGetChildProc; Root: TComponent);
begin
  FRootElement.GetChildren (Proc, Root);
end;


procedure   TPaxonToolbar.SetChildOrder (Child: TComponent; Order: Integer);
begin
  FRootElement.SetChildOrder (Child, Order);
end;


procedure   TPaxonToolbar.Notification (AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification (AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FImages) then Images := nil;
end;


procedure   TPaxonToolbar.SetParent (AParent: TWinControl);
var
  PrevDock: TToolbarDock;
begin
  if (Parent is TToolbarDock) then PrevDock := TToolbarDock(Parent) else PrevDock := nil;
  inherited SetParent (AParent);
  if (AParent is TToolbarDock) then Align := alNone;
  if (HandleAllocated) then begin
    SetWindowPos (Handle, 0, 0, 0, 0, 0, SWP_FRAMECHANGED or SWP_NOACTIVATE or SWP_NOZORDER or SWP_NOMOVE or SWP_NOSIZE);
  end;
  if (assigned (PrevDock)) and (PrevDock <> AParent) and not (csDestroying in PrevDock.ComponentState) then begin
    PrevDock.ArrangeElements;
  end;
end;


function    TPaxonToolbar.GetCurrentDock: TToolbarDock;
begin
  if (Parent is TToolbarDock) then result := TToolbarDock(Parent) else result := nil;
end;


function    TPaxonToolbar.EffectiveColor: TColor;
begin
  result := BarColor (FMenuBar);
end;


// Width of the frame in the non-client area (only in a dock)
function    TPaxonToolbar.NonClientBorder: Integer;
begin
  if (Parent is TToolbarDock) then result := ToolbarBorder else result := 0;
end;


function    TPaxonToolbar.MinimumLength: Integer;
var
  I, A: Integer;
  G: TPoint;
  ElemView: TElementView;
begin
  result := 2 * NonClientBorder;
  if (FShrink = lkWrap) then begin
    // widest item
    ElemView := ElementView;
    A := 0;
    for I := 0 to FRootElement.Count - 1 do begin
      if (FRootElement[I].Visible) then begin
        G := MeasureElement (MeasureCanvas, FRootElement[I], ElemView);
        if (G.X > A) then A := G.X;
      end;
    end;
    inc (result, A);
  end else begin
    inc (result, ChevronSize);
  end;
end;


// Arranges the items for a client length (0: unlimited) and returns the
// size of the content in the client. ApplyLayout: apply the item positions.
function    TPaxonToolbar.CalculateLayout (LengthValue: Integer; ApplyLayout: Boolean): TPoint;
type
  TLayoutLine = record
    SpanStart, SpanEnd: Integer;      // indices into ItemList
    Thickness: Integer;
  end;
var
  ItemList: array of TToolbarElement;
  Gr: array of TPoint;
  Along, Pos: array of Integer;
  LayoutLines: array of TLayoutLine;
  TextLine: array of Integer;
  ElemView: TElementView;
  N, I, Z, Interior, P, Q, MaxL, Displayable, A, Dk, Gap: Integer;
  WrapRow, Chevron, Started: Boolean;
begin

  ElemView := ElementView;

  N := 0;
  SetLength (ItemList, FRootElement.Count);
  for I := 0 to FRootElement.Count - 1 do begin
    if (FRootElement[I].Visible) or (csDesigning in ComponentState) then begin
      ItemList[N] := FRootElement[I];
      inc (N);
    end;
  end;
  SetLength (ItemList, N);
  SetLength (Gr, N);
  SetLength (Along, N);
  SetLength (Pos, N);
  SetLength (TextLine, N);
  for I := 0 to N - 1 do begin
    Gr[I] := MeasureElement (MeasureCanvas, ItemList[I], ElemView);
    Along[I] := Gr[I].X;
  end;

  if (LengthValue > 0) then Interior := LengthValue else Interior := MaxInt div 2;
  WrapRow := FShrink = lkWrap;
  Chevron := false;
  Displayable := N;

  // form lines or cut off items for the chevron
  SetLength (LayoutLines, 0);
  P := 0;
  // whether the line has an item yet (a separator starting a wrapped line takes no room,
  // so P alone does not tell)
  Started := false;
  for I := 0 to N - 1 do begin
    Gap := 0;
    if (I > 0) and (IsImageShown (ItemList[I - 1], ElemView)) and (IsImageShown (ItemList[I], ElemView)) then Gap := ButtonGap;
    if (WrapRow) and (P > 0) and (P + Gap + Along[I] > Interior) then begin
      LayoutLines[High (LayoutLines)].SpanEnd := I - 1;
      P := 0;
      Started := false;
    end;
    if (Started) then begin
      inc (P, Gap);
    end else begin
      Started := true;
      SetLength (LayoutLines, Length (LayoutLines) + 1);
      LayoutLines[High (LayoutLines)].SpanStart := I;
      LayoutLines[High (LayoutLines)].Thickness := 0;
      // separators at the start of a line (after a wrap) are dropped
      if (WrapRow) and (ItemList[I].IsSeparator) and (Length (LayoutLines) > 1) then begin
        Along[I] := 0;
      end;
    end;
    Pos[I] := P;
    TextLine[I] := High (LayoutLines);
    inc (P, Along[I]);
  end;
  if (Length (LayoutLines) > 0) then LayoutLines[High (LayoutLines)].SpanEnd := N - 1;

  if (not WrapRow) and (N > 0) and (P > Interior) then begin
    Chevron := true;
    Displayable := 0;
    while (Displayable < N) and (Pos[Displayable] + Along[Displayable] <= Interior - ChevronSize) do inc (Displayable);
    while (Displayable > 0) and (ItemList[Displayable - 1].IsSeparator) do dec (Displayable);
  end;

  // thickness of the lines
  for I := 0 to Displayable - 1 do begin
    Dk := Gr[I].Y;
    if (ItemList[I].IsSeparator) then Dk := 0;
    if (Dk > LayoutLines[TextLine[I]].Thickness) then LayoutLines[TextLine[I]].Thickness := Dk;
  end;
  for Z := 0 to High (LayoutLines) do begin
    if (LayoutLines[Z].Thickness = 0) then begin
      MeasureCanvas.Font := ToolbarFont;
      LayoutLines[Z].Thickness := MeasureCanvas.TextHeight ('Ag') + 10;
    end;
  end;

  // extent
  MaxL := 0;
  for I := 0 to Displayable - 1 do begin
    if (Pos[I] + Along[I] > MaxL) then MaxL := Pos[I] + Along[I];
  end;
  if (Chevron) then inc (MaxL, ChevronSize);
  Q := 0;
  for Z := 0 to High (LayoutLines) do begin
    if (Displayable > 0) and (LayoutLines[Z].SpanStart < Displayable) then inc (Q, LayoutLines[Z].Thickness);
  end;
  if (N = 0) then begin
    MeasureCanvas.Font := ToolbarFont;
    Q := MeasureCanvas.TextHeight ('Ag') + 10;
    MaxL := 8;
  end;

  result.X := MaxL;
  result.Y := Q;

  if (ApplyLayout) then begin
    SetLength (FElementSlots, Displayable);
    FHiddenElements.Clear;
    for I := Displayable to N - 1 do FHiddenElements.Add (ItemList[I]);
    // line starts across the bar
    Q := 0;
    for Z := 0 to High (LayoutLines) do begin
      A := LayoutLines[Z].Thickness;
      // Without wrapping, the single line fills the whole thickness of the bar
      if (not WrapRow) and (Length (LayoutLines) = 1) then begin
        A := ClientHeight;
        if (A < LayoutLines[Z].Thickness) then A := LayoutLines[Z].Thickness;
      end;
      for I := LayoutLines[Z].SpanStart to LayoutLines[Z].SpanEnd do begin
        if (I >= Displayable) then break;
        FElementSlots[I].Element := ItemList[I];
        FElementSlots[I].R := Rect (Pos[I], Q, Pos[I] + Along[I], Q + A);
      end;
      inc (Q, A);
    end;
    if (Chevron) then FChevron := Rect (ClientWidth - ChevronSize, 0, ClientWidth, ClientHeight)
    else FChevron := Rect (0, 0, 0, 0);
  end;

end;


// Total size of the window (with border) for a window width (0: unlimited)
function    TPaxonToolbar.ContentSize (LengthValue: Integer): TPoint;
var
  B, L: Integer;
begin
  B := NonClientBorder;
  L := LengthValue;
  if (L > 0) then begin
    dec (L, 2 * B);
    if (L < 1) then L := 1;
  end;
  result := CalculateLayout (L, false);
  inc (result.X, 2 * B);
  inc (result.Y, 2 * B);
end;


procedure   TPaxonToolbar.Resize;
begin
  inherited Resize;
  SetElements;
end;


procedure   TPaxonToolbar.SetElements;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  CalculateLayout (ClientWidth, true);
  Invalidate;
end;


// A removed item may be freed before the layout is calculated again (BeginUpdate):
// paint, hit test, hint and accelerators must not see it any longer.
procedure   TPaxonToolbar.ForgetElement (Element: TToolbarElement);
var
  I, K: Integer;
begin
  K := 0;
  for I := 0 to High (FElementSlots) do begin
    if (FElementSlots[I].Element <> Element) then begin
      FElementSlots[K] := FElementSlots[I];
      inc (K);
    end;
  end;
  if (K < Length (FElementSlots)) then begin
    SetLength (FElementSlots, K);
    if (HandleAllocated) then Invalidate;
  end;
  if (assigned (FHiddenElements)) then FHiddenElements.Remove (Element);
end;


// The dock determines position and size of the bar
procedure   TPaxonToolbar.ArrangeElements;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  if (FUpdateLevel > 0) then begin
    FArrangeNeeded := true;
    exit;
  end;
  if (assigned (CurrentDock)) then CurrentDock.ArrangeElements;
  SetElements;
end;


procedure   TPaxonToolbar.BeginUpdate;
begin
  inc (FUpdateLevel);
end;


procedure   TPaxonToolbar.EndUpdate;
begin
  if (FUpdateLevel > 0) then dec (FUpdateLevel);
  if (FUpdateLevel = 0) and (FArrangeNeeded) then begin
    FArrangeNeeded := false;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.ElementChanged (Element: TToolbarElement; ArrangeElements: Boolean);
var
  R: TRect;
begin
  if (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  if (Element.Parent <> FRootElement) and (Element <> FRootElement) then exit;   // the bar does not see subitems
  if (ArrangeElements) then begin
    if (FUpdateLevel > 0) then FArrangeNeeded := true else self.ArrangeElements;
  end else if (HandleAllocated) then begin
    R := ElementRect (Element);
    if (IsRectEmpty (R)) then Invalidate else InvalidateRect (Handle, @R, false);
  end;
end;


procedure   TPaxonToolbar.ImagesChanged (Sender: TObject);
begin
  ArrangeElements;
end;


procedure   TPaxonToolbar.SetImages (Value: TCustomImageList);
begin
  if (FImages <> Value) then begin
    if (assigned (FImages)) then FImages.UnRegisterChanges (FImagesLink);
    FImages := Value;
    if (assigned (FImages)) then begin
      FImages.RegisterChanges (FImagesLink);
      FImages.FreeNotification (self);
    end;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.SetImageOverText (Value: Boolean);
begin
  if (FImageOverText <> Value) then begin
    FImageOverText := Value;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.SetDockRow (Value: Integer);
begin
  if (FDockRow <> Value) then begin
    FDockRow := Value;
    if (assigned (CurrentDock)) and not (csLoading in ComponentState) then CurrentDock.ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.SetShrink (Value: TToolbarShrink);
begin
  if (FShrink <> Value) then begin
    FShrink := Value;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.SetMenuBar (Value: Boolean);
begin
  if (FMenuBar <> Value) then begin
    FMenuBar := Value;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.SetStretch (Value: Boolean);
begin
  if (FStretch <> Value) then begin
    FStretch := Value;
    ArrangeElements;
  end;
end;


procedure   TPaxonToolbar.CMVisibleChanged (var Message: TMessage);
begin
  inherited;
  if (csLoading in ComponentState) or (csDestroying in ComponentState) then exit;
  if (assigned (CurrentDock)) then CurrentDock.ArrangeElements;
end;


procedure   TPaxonToolbar.InitiateAction;
var
  I: Integer;
begin
  inherited InitiateAction;
  if (FUpdateActions) and not (csDesigning in ComponentState) then begin
    for I := 0 to FRootElement.Count - 1 do FRootElement[I].InitiateAction;
  end;
end;


function    TPaxonToolbar.ElementAt (const P: TPoint): TToolbarElement;
var
  I: Integer;
begin
  result := nil;
  for I := 0 to High (FElementSlots) do begin
    if (PtInRect (FElementSlots[I].R, P)) then begin
      result := FElementSlots[I].Element;
      if (result.IsSeparator) then result := nil;
      exit;
    end;
  end;
end;


function    TPaxonToolbar.ElementRect (Element: TToolbarElement): TRect;
var
  I: Integer;
begin
  for I := 0 to High (FElementSlots) do begin
    if (FElementSlots[I].Element = Element) then begin
      result := FElementSlots[I].R;
      exit;
    end;
  end;
  result := Rect (0, 0, 0, 0);
end;


// only have the area of one item redrawn (otherwise, without a buffer, the whole bar would flicker)
procedure   TPaxonToolbar.InvalidateElementArea (Element: TToolbarElement);
var
  R: TRect;
begin
  if (Element = nil) or (not HandleAllocated) then exit;
  R := ElementRect (Element);
  if (not IsRectEmpty (R)) then InvalidateRect (Handle, @R, false);
end;


function    TPaxonToolbar.ElementView: TElementView;
begin
  FillChar (result, SizeOf (result), 0);
  if (FMenuBar) then result.Place := plMenuBar else result.Place := plToolbar;
  result.ImageOverText := FImageOverText;
  result.Images := FImages;
  // underlines despite hidden keyboard cues while the bar is operated with the keyboard
  result.HidePrefix := FMenuBar and not KeyboardCuesOn and
                       not (assigned (ActiveLoop) and (ActiveLoop.FOwnerToolbar = self) and ActiveLoop.FKeyboard);
end;


procedure   TPaxonToolbar.WMEraseBkgnd (var Message: TWMEraseBkgnd);
begin
  // everything in Paint
  Message.Result := 1;
end;


// Draws directly into the window, without a memory bitmap: only then can Windows render text and
// lines sharply at high resolution with GDI scaling (manifest). The items
// are drawn one by one, clipped. To avoid flicker, state changes only invalidate
// the affected items; Paint skips items outside the invalid region.
procedure   TPaxonToolbar.Paint;
var
  ElemView: TElementView;
  I: Integer;
  E: TToolbarElement;
  Info: TItemInfo;
  IsHot, IsPressed: Boolean;
begin
  if (ClientWidth <= 0) or (ClientHeight <= 0) then exit;
  FillRectEx (Canvas.Handle, ClientRect, EffectiveColor);
  ElemView := ElementView;
  for I := 0 to High (FElementSlots) do begin
    if (not RectVisible (Canvas.Handle, FElementSlots[I].R)) then continue;
    E := FElementSlots[I].Element;
    // the item with an open popup is selected and pressed
    IsHot := ((E = FHotElement) and ((FPressedElement = nil) or (FPressedElement = E)) and (FOpenElement = nil)) or
             (E = FOpenElement);
    IsPressed := ((E = FPressedElement) and (E = FHotElement)) or (E = FOpenElement);
    PaintElement (Canvas, E, ElemView, FElementSlots[I].R, IsHot, (E = FKeyboard), IsPressed, (E = FOpenElement));
  end;
  if (not IsRectEmpty (FChevron)) then begin
    FillChar (Info, SizeOf (Info), 0);
    Info.Place := ElemView.Place;
    Info.Enabled := true;
    Info.Pushed := FChevronOpen;
    Info.PopupParent := FChevronOpen;
    if (FChevronHot) or (FChevronOpen) then Info.Hover := hvMouse;
    DrawChevron (Canvas, FChevron, Info);
  end;
end;


procedure   TPaxonToolbar.WMNCCalcSize (var Message: TWMNCCalcSize);
begin
  InflateRect (Message.CalcSize_Params^.rgrc[0], -NonClientBorder, -NonClientBorder);
  Message.Result := 0;
end;


procedure   TPaxonToolbar.DrawNC (Clip: HRGN);
var
  WndDC, DC, BufDC: HDC;
  BufBitmap: HBITMAP;
  R, R2: TRect;
  Canvas: TCanvas;
begin
  if (not assigned (CurrentDock)) or (not HandleAllocated) then exit;
  GetWindowRect (Handle, R);
  WndDC := GetWindowDC (Handle);
  try
    BufDC := CreateCompatibleDC (WndDC);
    BufBitmap := CreateCompatibleBitmap (WndDC, R.Right - R.Left, R.Bottom - R.Top);
    SelectObject (BufDC, BufBitmap);
    DC := BufDC;
    try
      SelectNCUpdateRgn (Handle, WndDC, Clip);
      R2 := ClientRect;
      MapWindowPoints (Handle, 0, R2, 2);
      OffsetRect (R2, -R.Left, -R.Top);
      ExcludeClipRect (WndDC, R2.Left, R2.Top, R2.Right, R2.Bottom);
      OffsetRect (R, -R.Left, -R.Top);
      Canvas := TCanvas.Create;
      try
        Canvas.Handle := DC;
        DrawToolbarFrame (Canvas, R, CurrentDock.EffectiveColor, FMenuBar);
      finally
        Canvas.Handle := 0;
        Canvas.Free;
      end;
      BitBlt (WndDC, 0, 0, R.Right, R.Bottom, DC, 0, 0, SRCCOPY);
    finally
      DeleteDC (BufDC);
      DeleteObject (BufBitmap);
    end;
  finally
    ReleaseDC (Handle, WndDC);
  end;
end;


procedure   TPaxonToolbar.WMNCPaint (var Message: TMessage);
begin
  DrawNC (HRGN(Message.WParam));
  Message.Result := 0;
end;


procedure   TPaxonToolbar.WMNCHitTest (var Message: TWMNCHitTest);
var
  R: TRect;
begin
  // The border also delivers client mouse messages (coordinates are then negative)
  GetWindowRect (Handle, R);
  if (PtInRect (R, Point (Message.XPos, Message.YPos))) then Message.Result := HTCLIENT
  else inherited;
end;


procedure   TPaxonToolbar.CMHintShow (var Message: TCMHintShow);
var
  E: TToolbarElement;
begin
  with Message.HintInfo^ do begin
    E := ElementAt (CursorPos);
    if (assigned (E)) and (E.Hint <> '') and (FOpenElement = nil) then begin
      HintStr := GetShortHint (E.Hint);
      CursorRect := ElementRect (E);
      Message.Result := 0;
    end else begin
      Message.Result := 1;
    end;
  end;
end;


procedure   TPaxonToolbar.CMMouseLeave (var Message: TMessage);
begin
  inherited;
  if (FHotElement <> nil) or (FChevronHot) then begin
    InvalidateElementArea (FHotElement);
    if (FChevronHot) and (HandleAllocated) then InvalidateRect (Handle, @FChevron, false);
    FHotElement := nil;
    FChevronHot := false;
  end;
end;


procedure   TPaxonToolbar.MouseMove (Shift: TShiftState; X, Y: Integer);
var
  E: TToolbarElement;
  C: Boolean;
begin
  inherited MouseMove (Shift, X, Y);
  E := ElementAt (Point (X, Y));
  C := PtInRect (FChevron, Point (X, Y));
  if (E <> FHotElement) or (C <> FChevronHot) then begin
    if (E <> FHotElement) then begin
      InvalidateElementArea (FHotElement);
      InvalidateElementArea (E);
    end;
    if (C <> FChevronHot) and (HandleAllocated) then InvalidateRect (Handle, @FChevron, false);
    FHotElement := E;
    FChevronHot := C;
  end;
end;


procedure   TPaxonToolbar.MouseDown (Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  E: TToolbarElement;
  P: TPoint;
begin
  inherited MouseDown (Button, Shift, X, Y);
  if (Button <> mbLeft) or (csDesigning in ComponentState) then exit;
  P := Point (X, Y);
  if (PtInRect (FChevron, P)) then begin
    OpenMenu (nil, false);
    exit;
  end;
  E := ElementAt (P);
  if (E = nil) then exit;
  if (E.IsSubmenu) then begin
    OpenMenu (E, false);
    exit;
  end;
  if (not E.Enabled) then exit;
  InvalidateElementArea (FHotElement);
  FPressedElement := E;
  FHotElement := E;
  InvalidateElementArea (E);
end;


procedure   TPaxonToolbar.MouseUp (Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  E: TToolbarElement;
begin
  inherited MouseUp (Button, Shift, X, Y);
  if (Button <> mbLeft) then exit;
  E := FPressedElement;
  FPressedElement := nil;
  if (assigned (E)) then begin
    InvalidateElementArea (E);
    if (ElementAt (Point (X, Y)) = E) then begin
      Update;
      E.Click;
    end;
  end;
end;


function    TPaxonToolbar.IsShortCut (ShortcutKey: TShortCut): Boolean;

  function  SearchElement (W: TToolbarElement): TToolbarElement;
  var
    I: Integer;
  begin
    result := nil;
    for I := 0 to W.Count - 1 do begin
      if (W[I].Visible) then begin
        W[I].InitiateAction;
        if (W[I].ShortCut = ShortcutKey) and (W[I].Enabled) and not (W[I].IsSubmenu) then begin
          result := W[I];
          exit;
        end;
        if (W[I].Count > 0) then begin
          result := SearchElement (W[I]);
          if (assigned (result)) then exit;
        end;
      end;
    end;
  end;

var
  E: TToolbarElement;
begin
  result := false;
  if (ShortcutKey = 0) or (not Visible) then exit;
  E := SearchElement (FRootElement);
  if (assigned (E)) then begin
    result := true;
    E.Click;
  end;
end;


function    TPaxonToolbar.SearchAccelerator (C: Char): TToolbarElement;
var
  I: Integer;
  B: Char;
begin
  result := nil;
  B := AnsiUpperCase (C)[1];
  for I := 0 to High (FElementSlots) do begin
    if (FElementSlots[I].Element.AcceleratorChar = B) and (FElementSlots[I].Element.Enabled) then begin
      result := FElementSlots[I].Element;
      exit;
    end;
  end;
end;


// Plays the menu sound and executes the item selected in a menu loop (nil: none)
procedure   ExecuteSelection (E: TToolbarElement);
begin
  if (assigned (E)) then begin
    MenuSound ('MenuCommand');
    E.Click;
  end;
end;


// Next item of the bar after Current in direction Step (cyclic, without separators);
// Current nil: the first or last one. nil if the bar has none.
function    NextBarElement (L: TPaxonToolbar; Current: TToolbarElement; Step: Integer): TToolbarElement;
var
  N, I, K: Integer;
begin
  result := nil;
  N := Length (L.FElementSlots);
  I := -1;
  for K := 0 to N - 1 do begin
    if (L.FElementSlots[K].Element = Current) then I := K;
  end;
  for K := 1 to N do begin
    I := I + Step;
    if (I < 0) then I := N - 1;
    if (I >= N) then I := 0;
    if (not L.FElementSlots[I].Element.IsSeparator) then begin
      result := L.FElementSlots[I].Element;
      exit;
    end;
  end;
end;


function    ScreenRect (C: TControl; const R: TRect): TRect;
begin
  result.TopLeft := C.ClientToScreen (R.TopLeft);
  result.BottomRight := C.ClientToScreen (R.BottomRight);
end;


// Element nil: the chevron
procedure   TPaxonToolbar.OpenMenu (Element: TToolbarElement; ByKeyboard: Boolean);
var
  S: TMenuLoop;
  Selection: TToolbarElement;
begin
  if (assigned (ActiveLoop)) then exit;
  S := TMenuLoop.Create (self, OwnerFormOf (self));
  try
    S.FKeyboard := ByKeyboard;
    if (Element = nil) then begin
      FChevronOpen := true;
      Invalidate;
      S.OpenChevron;
    end else begin
      S.OpenToolbarElement (Element, ByKeyboard);
    end;
    Selection := S.ExecuteLoop;
  finally
    S.Free;
  end;
  ExecuteSelection (Selection);
end;


// Alt or F10: the first item of the bar is selected, no menu is open
procedure   TPaxonToolbar.KeyboardMode;
var
  S: TMenuLoop;
  Selection: TToolbarElement;
begin
  if (assigned (ActiveLoop)) or (Length (FElementSlots) = 0) then exit;
  S := TMenuLoop.Create (self, OwnerFormOf (self));
  try
    S.FKeyboard := true;
    FKeyboard := NextBarElement (self, nil, 1);
    Invalidate;
    Selection := S.ExecuteLoop;
  finally
    S.Free;
  end;
  ExecuteSelection (Selection);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TPopupWindow
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TPopupWindow.Create (ALoop: TMenuLoop; AItems: TList; APlace: TItemPlace; AImages: TCustomImageList);
begin
  inherited Create (nil);
  FLoop := ALoop;
  FItems := AItems;
  FSelectedSlot := -1;
  FChildIndex := -1;
  Visible := false;
  if (assigned (FLoop.FLoopForm)) and (FLoop.FLoopForm.HandleAllocated) then begin
    ParentWindow := FLoop.FLoopForm.Handle;
  end;
  FillChar (FView, SizeOf (FView), 0);
  FView.Place := APlace;
  FView.Images := AImages;
  FView.PopupBorder := CalculatePopupBorder (AImages);
  FView.HidePrefix := (not KeyboardCuesOn) and (not FLoop.FKeyboard);
end;


destructor  TPopupWindow.Destroy;
begin
  if (HandleAllocated) then KillTimer (Handle, TimerSubmenu);
  FreeAndNil (FShadow);
  inherited Destroy;
end;


procedure   TPopupWindow.CreateParams (var Params: TCreateParams);
begin
  inherited CreateParams (Params);
  Params.Style := WS_POPUP or WS_CLIPSIBLINGS;
  Params.ExStyle := WS_EX_TOPMOST or WS_EX_TOOLWINDOW;
  Params.WindowClass.style := (Params.WindowClass.style or CS_SAVEBITS) and not CS_DBLCLKS;
end;


function    TPopupWindow.Border: TPoint;
begin
  result.X := PopupBorderX (FView.Place = plChevron);
  result.Y := PopupBorderY;
end;


procedure   TPopupWindow.WMMouseActivate (var Message: TWMMouseActivate);
begin
  Message.Result := MA_NOACTIVATE;
end;


procedure   TPopupWindow.CMHintShow (var Message: TCMHintShow);
begin
  Message.Result := 1;
end;


procedure   TPopupWindow.WMNCCalcSize (var Message: TWMNCCalcSize);
var
  B: TPoint;
begin
  B := Border;
  InflateRect (Message.CalcSize_Params^.rgrc[0], -B.X, -B.Y);
  Message.Result := 0;
end;


// Below a bar button the frame leaves out the edge the button touches
function    TPopupWindow.FrameParentRect: TRect;
var
  R: TRect;
begin
  SetRectEmpty (result);
  if (FAnchor = paBelow) and not (IsRectEmpty (FAnchorRect)) then begin
    GetWindowRect (Handle, R);
    result := FAnchorRect;
    OffsetRect (result, -R.Left, -R.Top);
  end;
end;


procedure   TPopupWindow.WMNCPaint (var Message: TMessage);
var
  DC: HDC;
  R, R2: TRect;
  B: TPoint;
  Canvas: TCanvas;
begin
  DC := GetWindowDC (Handle);
  try
    SelectNCUpdateRgn (Handle, DC, HRGN(Message.WParam));
    Canvas := TCanvas.Create;
    try
      Canvas.Handle := DC;
      GetWindowRect (Handle, R);
      OffsetRect (R, -R.Left, -R.Top);
      B := Border;
      R2 := R;
      InflateRect (R2, -B.X, -B.Y);
      ExcludeClipRect (Canvas.Handle, R2.Left, R2.Top, R2.Right, R2.Bottom);
      DrawPopupFrame (Canvas, R, FrameParentRect);
    finally
      Canvas.Handle := 0;
      Canvas.Free;
    end;
  finally
    ReleaseDC (Handle, DC);
  end;
  Message.Result := 0;
end;


procedure   TPopupWindow.WMEraseBkgnd (var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;


// directly into the window (see TPaxonToolbar.Paint)
procedure   TPopupWindow.Paint;
var
  I: Integer;
begin
  if (ClientWidth <= 0) or (ClientHeight <= 0) then exit;
  FillRectEx (Canvas.Handle, ClientRect, PopupColor);
  for I := 0 to High (FElementSlots) do begin
    if (not RectVisible (Canvas.Handle, FElementSlots[I].R)) then continue;
    PaintElement (Canvas, FElementSlots[I].Element, FView, FElementSlots[I].R,
                  (I = FSelectedSlot) and (FByMouse), (I = FSelectedSlot) and (not FByMouse),
                  (I = FChildIndex), false);
  end;
end;


// Visible items one below the other; separators at the start, at the end and duplicates are dropped
procedure   TPopupWindow.ArrangeElements;
var
  ItemList: TList;
  I, Y, W: Integer;
  G: array of TPoint;
begin
  ItemList := TList.Create;
  try
    for I := 0 to FItems.Count - 1 do begin
      if (TToolbarElement(FItems[I]).Visible) then ItemList.Add (FItems[I]);
    end;
    while (ItemList.Count > 0) and (TToolbarElement(ItemList[0]).IsSeparator) do ItemList.Delete (0);
    while (ItemList.Count > 0) and (TToolbarElement(ItemList[ItemList.Count - 1]).IsSeparator) do
      ItemList.Delete (ItemList.Count - 1);
    for I := ItemList.Count - 1 downto 1 do begin
      if (TToolbarElement(ItemList[I]).IsSeparator) and (TToolbarElement(ItemList[I - 1]).IsSeparator) then ItemList.Delete (I);
    end;
    SetLength (G, ItemList.Count);
    W := 40;
    for I := 0 to ItemList.Count - 1 do begin
      G[I] := MeasureElement (MeasureCanvas, TToolbarElement(ItemList[I]), FView);
      if (G[I].X > W) then W := G[I].X;
    end;
    SetLength (FElementSlots, ItemList.Count);
    Y := 0;
    for I := 0 to ItemList.Count - 1 do begin
      FElementSlots[I].Element := TToolbarElement(ItemList[I]);
      FElementSlots[I].R := Rect (0, Y, W, Y + G[I].Y);
      inc (Y, G[I].Y);
    end;
    ClientWidth := W;
    ClientHeight := Y;
  finally
    ItemList.Free;
  end;
end;


// Office XP alignment: the popup touches its bar button without overlapping
procedure   TPopupWindow.ShowPopup (const AnchorRect: TRect; Anchor: TPopupAnchor);
var
  B: TPoint;
  X, Y, W, H: Integer;
  A, PR, BR: TRect;
begin
  HandleNeeded;
  ArrangeElements;
  B := Border;
  W := ClientWidth + 2 * B.X;
  H := ClientHeight + 2 * B.Y;
  FAnchorRect := AnchorRect;
  FAnchor := Anchor;
  A := ScreenWorkArea (AnchorRect.TopLeft);

  case Anchor of

    paPoint: begin
      // one pixel up and to the left, calculated with width and height reduced by one
      X := AnchorRect.Left - 1;
      Y := AnchorRect.Top - 1;
      dec (W);
      dec (H);
      if (Y + H > A.Bottom) and (AnchorRect.Top - H >= A.Top) then Y := AnchorRect.Top - H;
      if (Y + H > A.Bottom) then Y := A.Bottom - H;
      if (X + W > A.Right) then X := X - W;
      inc (W);
      inc (H);
    end;

    paRight: begin
      // at the right edge of the item. If it does not fit on the right, it goes to the
      // left, and deeper submenus follow this direction until space runs out.
      if (FOpposite) and (AnchorRect.Left - W < A.Left) then FOpposite := false;
      if (not FOpposite) and (AnchorRect.Right + W > A.Right) then FOpposite := true;
      if (FOpposite) then X := AnchorRect.Left - W else X := AnchorRect.Right;
      Y := AnchorRect.Top;
      if (Y + H > A.Bottom) then Y := A.Bottom - H;
    end;

  else
    X := AnchorRect.Left;
    Y := AnchorRect.Bottom - 1;
    if (Y + H > A.Bottom) then Y := AnchorRect.Top - H + 1;
    if (X + W > A.Right) then X := A.Right - W;
  end;
  if (X < A.Left) then X := A.Left;
  if (Y < A.Top) then Y := A.Top;

  // first position and size, then show without changing the Z order (WS_EX_TOPMOST
  // is already in the style). Done in one step with HWND_TOPMOST, under Windows 11 the
  // parent popup loses its system shadow.
  SetWindowPos (Handle, 0, X, Y, W, H, SWP_NOACTIVATE or SWP_NOZORDER or SWP_FRAMECHANGED);
  SetWindowPos (Handle, 0, 0, 0, 0, 0, SWP_NOACTIVATE or SWP_NOZORDER or SWP_NOMOVE or SWP_NOSIZE or SWP_SHOWWINDOW);

  // Shadow; below a bar button it also runs around the button
  SetRectEmpty (PR);
  if (Anchor = paBelow) then PR := AnchorRect;
  GetWindowRect (Handle, BR);
  FreeAndNil (FShadow);
  FShadow := TPopupShadow.Create (PR, BR);
  FShadow.Show (Handle);
  UpdateWindow (Handle);
end;


// Selectable entry at a screen point; -1: none
function    TPopupWindow.ElementIndexAt (P: TPoint): Integer;
var
  I: Integer;
begin
  result := -1;
  P := ScreenToClient (P);
  for I := 0 to High (FElementSlots) do begin
    if (PtInRect (FElementSlots[I].R, P)) then begin
      if (not FElementSlots[I].Element.IsSeparator) then result := I;
      exit;
    end;
  end;
end;


function    TPopupWindow.IsSelectable (Index: Integer): Boolean;
begin
  result := (Index >= 0) and (Index <= High (FElementSlots)) and not FElementSlots[Index].Element.IsSeparator;
end;


function    TPopupWindow.SelectedElement: TToolbarElement;
begin
  if (IsSelectable (FSelectedSlot)) then result := FElementSlots[FSelectedSlot].Element else result := nil;
end;


// Next selectable entry after Index in direction Step (cyclic)
function    TPopupWindow.NextIndex (Index, Step: Integer): Integer;
var
  N, K: Integer;
begin
  result := Index;
  N := Length (FElementSlots);
  for K := 1 to N do begin
    Index := Index + Step;
    if (Index < 0) then Index := N - 1;
    if (Index >= N) then Index := 0;
    if (IsSelectable (Index)) then begin
      result := Index;
      exit;
    end;
  end;
end;


procedure   TPopupWindow.InvalidateSlot (Index: Integer);
var
  R: TRect;
begin
  if (Index < 0) or (Index > High (FElementSlots)) or (not HandleAllocated) then exit;
  R := FElementSlots[Index].R;
  InvalidateRect (Handle, @R, false);
end;


procedure   TPopupWindow.SelectEntry (Index: Integer; ByMouse: Boolean);
var
  ShowDelay: Integer;
begin
  if (Index = FSelectedSlot) and (ByMouse = FByMouse) then exit;
  // only the old and new entry: otherwise, without a buffer, the whole menu would flicker
  InvalidateSlot (FSelectedSlot);
  FSelectedSlot := Index;
  FByMouse := ByMouse;
  InvalidateSlot (FSelectedSlot);
  if (HandleAllocated) then begin
    KillTimer (Handle, TimerSubmenu);
    if (ByMouse) then begin
      ShowDelay := 400;
      SystemParametersInfo (SPI_GETMENUSHOWDELAY_, 0, @ShowDelay, 0);
      if (ShowDelay < 1) then ShowDelay := 1;
      SetTimer (Handle, TimerSubmenu, ShowDelay, nil);
    end;
  end;
end;


procedure   TPopupWindow.SelectStep (From, Step: Integer);
begin
  SelectEntry (NextIndex (From, Step), false);
end;


procedure   TPopupWindow.WMTimer (var Message: TWMTimer);
begin
  if (Message.TimerID = TimerSubmenu) then begin
    KillTimer (Handle, TimerSubmenu);
    FLoop.TimerSubmenu (self);
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TMenuLoop
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TMenuLoop.Create (AOwnerToolbar: TPaxonToolbar; AOwningForm: TCustomForm);
begin
  inherited Create (nil);
  FOwnerToolbar := AOwnerToolbar;
  FLoopForm := AOwningForm;
  if (not assigned (FLoopForm)) then FLoopForm := Screen.ActiveCustomForm;
  if (assigned (FOwnerToolbar)) then FOwnerToolbar.FreeNotification (self);
  if (assigned (FLoopForm)) then FLoopForm.FreeNotification (self);
  FWindows := TList.Create;
  ActiveLoop := self;
end;


procedure   TMenuLoop.Notification (AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification (AComponent, Operation);
  if (Operation = opRemove) then begin
    if (AComponent = FOwnerToolbar) then begin
      FOwnerToolbar := nil;
      QuitLoop;
    end;
    if (AComponent = FLoopForm) then begin
      FLoopForm := nil;
      QuitLoop;
    end;
  end;
end;


destructor  TMenuLoop.Destroy;
begin
  CloseFrom (0);
  if (assigned (FOwnerToolbar)) then begin
    FOwnerToolbar.FOpenElement := nil;
    FOwnerToolbar.FKeyboard := nil;
    FOwnerToolbar.FChevronOpen := false;
    FOwnerToolbar.FHotElement := nil;
    FOwnerToolbar.FPressedElement := nil;
    if (FOwnerToolbar.HandleAllocated) then FOwnerToolbar.Invalidate;
  end;
  if (ActiveLoop = self) then ActiveLoop := nil;
  FreeAndNil (FWindows);
  inherited Destroy;
end;


function    TMenuLoop.TopmostPopup: TPopupWindow;
begin
  if (FWindows.Count > 0) then result := TPopupWindow(FWindows[FWindows.Count - 1]) else result := nil;
end;


function    TMenuLoop.WindowAt (const P: TPoint): TPopupWindow;
var
  I: Integer;
  R: TRect;
begin
  result := nil;
  for I := FWindows.Count - 1 downto 0 do begin
    GetWindowRect (TPopupWindow(FWindows[I]).Handle, R);
    if (PtInRect (R, P)) then begin
      result := TPopupWindow(FWindows[I]);
      exit;
    end;
  end;
end;


// Is P (screen) on the bar? E: the item there
function    TMenuLoop.ToolbarHit (const P: TPoint; var E: TToolbarElement): Boolean;
var
  R: TRect;
begin
  result := false;
  E := nil;
  if (not assigned (FOwnerToolbar)) or (not FOwnerToolbar.HandleAllocated) then exit;
  GetWindowRect (FOwnerToolbar.Handle, R);
  result := PtInRect (R, P);
  if (result) then E := FOwnerToolbar.ElementAt (FOwnerToolbar.ScreenToClient (P));
end;


// Closes the popups from MenuLevel on (0: all)
procedure   TMenuLoop.CloseFrom (MenuLevel: Integer);
var
  I: Integer;
  F: TPopupWindow;
begin
  if (MenuLevel < 0) then MenuLevel := 0;
  for I := FWindows.Count - 1 downto MenuLevel do begin
    F := TPopupWindow(FWindows[I]);
    FWindows.Delete (I);
    F.Free;
  end;
  // only redraw if a submenu really closed (otherwise the entry would appear pressed when
  // opening)
  if (MenuLevel > 0) and (MenuLevel <= FWindows.Count) then begin
    F := TPopupWindow(FWindows[MenuLevel - 1]);
    if (F.FChildIndex >= 0) or (assigned (F.FChild)) then F.Invalidate;
    F.FChild := nil;
    F.FChildIndex := -1;
  end;
end;


// Creates and shows a popup with the items in Items; Parent: the popup whose entry opens it
function    TMenuLoop.AddPopup (Parent: TPopupWindow; Items: TList; Place: TItemPlace; Images: TCustomImageList;
                                const AnchorRect: TRect; Anchor: TPopupAnchor): TPopupWindow;
begin
  result := TPopupWindow.Create (self, Items, Place, Images);
  FWindows.Add (result);
  if (assigned (Parent)) then begin
    Parent.FChild := result;
    result.FOpposite := Parent.FOpposite;
  end;
  result.ShowPopup (AnchorRect, Anchor);
  MenuSound ('MenuPopup');
end;


function    HasVisibleChildren (E: TToolbarElement): Boolean;
var
  I: Integer;
begin
  result := false;
  for I := 0 to E.Count - 1 do begin
    E[I].InitiateAction;
    if (E[I].Visible) and not (E[I].IsSeparator) then result := true;
  end;
end;


// Selects an item of the bar and opens its menu if it has one
procedure   TMenuLoop.OpenToolbarElement (E: TToolbarElement; ByKeyboard: Boolean);
var
  F: TPopupWindow;
  OldOpen, OldKeyboard, OldHot: TToolbarElement;

  // with the mouse only the affected items (otherwise the bar flickers when moving across the
  // menu bar); with the keyboard everything, because then the underlines of all entries appear
  procedure Redraw;
  begin
    if (ByKeyboard) then begin
      FOwnerToolbar.Invalidate;
    end else begin
      FOwnerToolbar.InvalidateElementArea (OldOpen);
      FOwnerToolbar.InvalidateElementArea (OldKeyboard);
      FOwnerToolbar.InvalidateElementArea (OldHot);
      FOwnerToolbar.InvalidateElementArea (E);
    end;
  end;

begin
  if (not assigned (FOwnerToolbar)) then exit;
  OldOpen := FOwnerToolbar.FOpenElement;
  OldKeyboard := FOwnerToolbar.FKeyboard;
  OldHot := FOwnerToolbar.FHotElement;
  CloseFrom (0);
  FOwnerToolbar.FOpenElement := nil;
  FOwnerToolbar.FKeyboard := E;
  FOwnerToolbar.FHotElement := nil;
  if (ByKeyboard) then FKeyboard := true;
  if (assigned (E)) and (E.IsSubmenu) and (E.Enabled) and (HasVisibleChildren (E)) then begin
    FOwnerToolbar.FOpenElement := E;
    FOwnerToolbar.FKeyboard := nil;
    Redraw;
    FOwnerToolbar.Update;
    F := AddPopup (nil, E.FChildren, plPopup, FOwnerToolbar.Images,
                   ScreenRect (FOwnerToolbar, FOwnerToolbar.ElementRect (E)), paBelow);
    if (ByKeyboard) then F.SelectStep (-1, 1);
  end;
  Redraw;
end;


procedure   TMenuLoop.OpenChevron;
begin
  if (not assigned (FOwnerToolbar)) or (FOwnerToolbar.FHiddenElements.Count = 0) then exit;
  AddPopup (nil, FOwnerToolbar.FHiddenElements, plChevron, FOwnerToolbar.Images,
            ScreenRect (FOwnerToolbar, FOwnerToolbar.FChevron), paBelow);
end;


procedure   TMenuLoop.OpenSubmenu (F: TPopupWindow; Index: Integer; ByKeyboard: Boolean);
var
  E: TToolbarElement;
  K: TPopupWindow;
begin
  if (not F.IsSelectable (Index)) then exit;
  E := F.FElementSlots[Index].Element;
  if (not E.IsSubmenu) or (not E.Enabled) or (not HasVisibleChildren (E)) then exit;
  if (F.FChildIndex = Index) and (assigned (F.FChild)) then begin
    if (ByKeyboard) and (F.FChild.FSelectedSlot < 0) then F.FChild.SelectStep (-1, 1);
    exit;
  end;
  CloseFrom (FWindows.IndexOf (F) + 1);
  // no redraw of the parent popup: the entry now counts as pressed, but this only becomes
  // visible when it is redrawn anyway (e.g. after selection via accelerator)
  F.FChildIndex := Index;
  K := AddPopup (F, E.FChildren, plPopup, F.FView.Images, ScreenRect (F, F.FElementSlots[Index].R), paRight);
  if (ByKeyboard) then K.SelectStep (-1, 1);
end;


// Entry of a popup selected with a click, Enter or its accelerator
procedure   TMenuLoop.ChooseItem (F: TPopupWindow; Index: Integer; ByKeyboard: Boolean);
var
  E: TToolbarElement;
begin
  if (not F.IsSelectable (Index)) then exit;
  E := F.FElementSlots[Index].Element;
  if (not E.Enabled) then exit;
  if (E.IsSubmenu) then begin
    OpenSubmenu (F, Index, ByKeyboard);
  end else begin
    FClick := E;
    QuitLoop;
  end;
end;


// Item of the bar selected with Enter or its accelerator
procedure   TMenuLoop.ChooseBarElement (E: TToolbarElement);
begin
  if (E.IsSubmenu) then begin
    OpenToolbarElement (E, true);
  end else if (E.Enabled) then begin
    FClick := E;
    QuitLoop;
  end;
end;


procedure   TMenuLoop.QuitLoop;
begin
  FEndRequested := true;
end;


procedure   TMenuLoop.ElementChanged;
var
  I: Integer;
begin
  for I := 0 to FWindows.Count - 1 do TPopupWindow(FWindows[I]).Invalidate;
end;


procedure   TMenuLoop.ElementRemoved (E: TToolbarElement);
begin
  // A displayed item disappears: close the menu
  if (FClick = E) then FClick := nil;
  CloseFrom (0);
  QuitLoop;
end;


// The mouse rested on an entry: open its submenu or close the other one
procedure   TMenuLoop.TimerSubmenu (F: TPopupWindow);
var
  E: TToolbarElement;
begin
  if (FWindows.IndexOf (F) < 0) then exit;
  E := F.SelectedElement;
  if (assigned (E)) and (E.IsSubmenu) then begin
    if (F.FChildIndex <> F.FSelectedSlot) then OpenSubmenu (F, F.FSelectedSlot, false);
  end else if (assigned (F.FChild)) and (F.FSelectedSlot <> F.FChildIndex) then begin
    CloseFrom (FWindows.IndexOf (F) + 1);
  end;
end;


procedure   TMenuLoop.MouseMoved (const P: TPoint);
var
  F: TPopupWindow;
  I: Integer;
  E: TToolbarElement;
begin
  // Windows also sends WM_MOUSEMOVE without movement (when windows open or close);
  // that must not overwrite the keyboard selection
  if (P.X = FLastMouse.X) and (P.Y = FLastMouse.Y) then exit;
  FLastMouse := P;
  if (P.X <> FMouseStart.X) or (P.Y <> FMouseStart.Y) then FMouseMoved := true;
  F := WindowAt (P);
  if (assigned (F)) then begin
    I := F.ElementIndexAt (P);
    if (I < 0) and (assigned (F.FChild)) then I := F.FChildIndex;
    F.SelectEntry (I, true);
  end else if (ToolbarHit (P, E)) then begin
    if (FWindows.Count > 0) and (assigned (FOwnerToolbar.FOpenElement)) then begin
      // another menu of the bar
      if (assigned (E)) and (E <> FOwnerToolbar.FOpenElement) and (E.IsSubmenu) then OpenToolbarElement (E, false);
    end else if (FWindows.Count = 0) and (assigned (E)) and (E <> FOwnerToolbar.FKeyboard) then begin
      FOwnerToolbar.InvalidateElementArea (FOwnerToolbar.FKeyboard);
      FOwnerToolbar.FKeyboard := E;
      FOwnerToolbar.InvalidateElementArea (E);
    end;
  end else begin
    // outside: select nothing in the lowest popup without an open submenu
    F := TopmostPopup;
    if (assigned (F)) and (F.FChild = nil) and (F.FByMouse) then F.SelectEntry (-1, true);
  end;
end;


procedure   TMenuLoop.MousePressed (const P: TPoint);
var
  F: TPopupWindow;
  E: TToolbarElement;
begin
  FMouseMoved := true;
  F := WindowAt (P);
  if (assigned (F)) then begin
    OpenSubmenu (F, F.ElementIndexAt (P), false);
  end else if (ToolbarHit (P, E)) and (assigned (E)) and (E.IsSubmenu) and (E <> FOwnerToolbar.FOpenElement) then begin
    OpenToolbarElement (E, false);
  end else begin
    // Click on the open item, the chevron or outside: close the menu
    QuitLoop;
  end;
end;


procedure   TMenuLoop.MouseReleased (const P: TPoint);
var
  F: TPopupWindow;
begin
  // the release of the click that opened the menu does not select anything
  if (not FMouseMoved) then exit;
  F := WindowAt (P);
  if (assigned (F)) then ChooseItem (F, F.ElementIndexAt (P), false);
end;


// Left and right in the bar; an open menu moves along
procedure   TMenuLoop.SwitchToolbar (Step: Integer);
var
  E: TToolbarElement;
begin
  if (not assigned (FOwnerToolbar)) then exit;
  if (assigned (FOwnerToolbar.FOpenElement)) then begin
    E := NextBarElement (FOwnerToolbar, FOwnerToolbar.FOpenElement, Step);
    if (assigned (E)) then OpenToolbarElement (E, true);
  end else begin
    E := NextBarElement (FOwnerToolbar, FOwnerToolbar.FKeyboard, Step);
    if (assigned (E)) then begin
      FOwnerToolbar.FKeyboard := E;
      FOwnerToolbar.Invalidate;
    end;
  end;
end;


function    TMenuLoop.HandleKey (Key: Word): Boolean;
var
  F: TPopupWindow;
  E: TToolbarElement;
begin
  result := true;
  F := TopmostPopup;
  FKeyboard := true;
  case Key of
    VK_ESCAPE: begin
      if (FWindows.Count > 1) then begin
        CloseFrom (FWindows.Count - 1);
      end else if (FWindows.Count = 1) and (assigned (FOwnerToolbar)) and (assigned (FOwnerToolbar.FOpenElement)) then begin
        // back to the bar, the item stays selected
        E := FOwnerToolbar.FOpenElement;
        CloseFrom (0);
        FOwnerToolbar.FOpenElement := nil;
        FOwnerToolbar.FKeyboard := E;
        FOwnerToolbar.Invalidate;
      end else begin
        QuitLoop;
      end;
    end;
    VK_MENU, VK_F10: QuitLoop;
    VK_UP: if (assigned (F)) then F.SelectStep (F.FSelectedSlot, -1);
    VK_DOWN: begin
      if (assigned (F)) then F.SelectStep (F.FSelectedSlot, 1)
      else if (assigned (FOwnerToolbar)) and (assigned (FOwnerToolbar.FKeyboard)) then OpenToolbarElement (FOwnerToolbar.FKeyboard, true);
    end;
    VK_HOME: if (assigned (F)) then F.SelectStep (-1, 1);
    VK_END: if (assigned (F)) then F.SelectStep (Length (F.FElementSlots), -1);
    VK_RIGHT: begin
      E := nil;
      if (assigned (F)) then E := F.SelectedElement;
      if (assigned (E)) and (E.IsSubmenu) and (E.Enabled) then OpenSubmenu (F, F.FSelectedSlot, true) else SwitchToolbar (1);
    end;
    VK_LEFT: begin
      if (FWindows.Count > 1) then CloseFrom (FWindows.Count - 1) else SwitchToolbar (-1);
    end;
    VK_RETURN: begin
      if (assigned (F)) then begin
        if (F.FSelectedSlot >= 0) then ChooseItem (F, F.FSelectedSlot, true);
      end else if (assigned (FOwnerToolbar)) and (assigned (FOwnerToolbar.FKeyboard)) then begin
        ChooseBarElement (FOwnerToolbar.FKeyboard);
      end;
    end;
  else
    result := false;
  end;
end;


// Accelerator: with one match the entry is chosen, with several the next one is selected
procedure   TMenuLoop.HandleChar (C: Char);
var
  F: TPopupWindow;
  I, FirstFound, Quantity, NextFound: Integer;
  B: Char;
  E: TToolbarElement;
begin
  if (C < ' ') then exit;
  B := AnsiUpperCase (C)[1];
  F := TopmostPopup;
  if (assigned (F)) then begin
    FirstFound := -1;
    NextFound := -1;
    Quantity := 0;
    for I := 0 to High (F.FElementSlots) do begin
      if (F.IsSelectable (I)) and (F.FElementSlots[I].Element.AcceleratorChar = B) then begin
        inc (Quantity);
        if (FirstFound < 0) then FirstFound := I;
        if (NextFound < 0) and (I > F.FSelectedSlot) then NextFound := I;
      end;
    end;
    if (Quantity = 1) then begin
      F.SelectEntry (FirstFound, false);
      ChooseItem (F, FirstFound, true);
    end else if (Quantity > 1) then begin
      if (NextFound < 0) then NextFound := FirstFound;
      F.SelectEntry (NextFound, false);
    end else begin
      MessageBeep (0);
    end;
  end else if (assigned (FOwnerToolbar)) then begin
    E := FOwnerToolbar.SearchAccelerator (C);
    if (assigned (E)) then ChooseBarElement (E) else MessageBeep (0);
  end;
end;


// Returns the chosen item (nil: none)
function    TMenuLoop.ExecuteLoop: TToolbarElement;
var
  Msg: TMsg;
  P: TPoint;
  CaptureWindow: HWND;
begin
  result := nil;
  if (FWindows.Count = 0) and ((FOwnerToolbar = nil) or (FOwnerToolbar.FKeyboard = nil) and (FOwnerToolbar.FOpenElement = nil)) then
    exit;
  if (assigned (FLoopForm)) and (FLoopForm.HandleAllocated) then CaptureWindow := FLoopForm.Handle
  else if (FWindows.Count > 0) then CaptureWindow := TPopupWindow(FWindows[0]).Handle
  else CaptureWindow := FOwnerToolbar.Handle;
  GetCursorPos (FMouseStart);
  FLastMouse := FMouseStart;
  Application.CancelHint;
  SetCapture (CaptureWindow);
  Windows.SetCursor (Screen.Cursors[crDefault]);
  try
    while (not FEndRequested) do begin
      if (GetCapture <> CaptureWindow) then break;
      if (not PeekMessage (Msg, 0, 0, 0, PM_REMOVE)) then begin
        WaitMessage;
        continue;
      end;
      case Msg.message of
        WM_MOUSEMOVE, WM_NCMOUSEMOVE: begin
          GetCursorPos (P);
          MouseMoved (P);
        end;
        WM_LBUTTONDOWN, WM_RBUTTONDOWN, WM_MBUTTONDOWN,
        WM_LBUTTONDBLCLK, WM_RBUTTONDBLCLK, WM_MBUTTONDBLCLK,
        WM_NCLBUTTONDOWN, WM_NCRBUTTONDOWN, WM_NCMBUTTONDOWN: begin
          GetCursorPos (P);
          MousePressed (P);
        end;
        WM_LBUTTONUP, WM_RBUTTONUP, WM_NCLBUTTONUP, WM_NCRBUTTONUP: begin
          GetCursorPos (P);
          MouseReleased (P);
        end;
        WM_MBUTTONUP, WM_MOUSEWHEEL: ;
        WM_KEYDOWN, WM_SYSKEYDOWN: begin
          if (not HandleKey (Msg.wParam)) then TranslateMessage (Msg);
        end;
        WM_CHAR, WM_SYSCHAR: HandleChar (Char(Msg.wParam));
        WM_KEYUP, WM_SYSKEYUP, WM_DEADCHAR, WM_SYSDEADCHAR: ;
        WM_QUIT: begin
          PostQuitMessage (Msg.wParam);
          QuitLoop;
        end;
      else
        TranslateMessage (Msg);
        DispatchMessage (Msg);
      end;
    end;
  finally
    if (GetCapture = CaptureWindow) then ReleaseCapture;
    CloseFrom (0);
  end;
  result := FClick;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TToolbarPopupMenu
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TToolbarPopupMenu.Create (AOwner: TComponent);
begin
  inherited Create (AOwner);
  FRootElement := TToolbarElement.Create (nil);
  FRootElement.FRootOf := self;
end;


destructor  TToolbarPopupMenu.Destroy;
begin
  FreeAndNil (FRootElement);
  inherited Destroy;
end;


procedure   TToolbarPopupMenu.GetChildren (Proc: TGetChildProc; Root: TComponent);
begin
  FRootElement.GetChildren (Proc, Root);
end;


procedure   TToolbarPopupMenu.SetChildOrder (Child: TComponent; Order: Integer);
begin
  FRootElement.SetChildOrder (Child, Order);
end;


procedure   TToolbarPopupMenu.Notification (AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification (AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FImages) then FImages := nil;
end;


procedure   TToolbarPopupMenu.SetImages (Value: TCustomImageList);
begin
  FImages := Value;
  if (assigned (Value)) then Value.FreeNotification (self);
end;


procedure   TToolbarPopupMenu.Popup (X, Y: Integer);
var
  S: TMenuLoop;
  Selection: TToolbarElement;
begin
  if (assigned (ActiveLoop)) then exit;
  if (not HasVisibleChildren (FRootElement)) then exit;
  S := TMenuLoop.Create (nil, OwnerFormOf (self));
  try
    S.AddPopup (nil, FRootElement.FChildren, plPopup, FImages, Rect (X, Y, X, Y), paPoint);
    Selection := S.ExecuteLoop;
  finally
    S.Free;
  end;
  ExecuteSelection (Selection);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
//  TFormHook
////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TFormHook.Create (AForm: TCustomForm);
begin
  inherited Create (nil);
  FForm := AForm;
  FToolbars := TList.Create;
  FOldProcedure := FForm.WindowProc;
  FForm.WindowProc := NewProcedure;
  FForm.FreeNotification (self);
end;


destructor  TFormHook.Destroy;
begin
  if (assigned (FForm)) then begin
    FForm.WindowProc := FOldProcedure;
    FForm.RemoveFreeNotification (self);
  end;
  FreeAndNil (FToolbars);
  if (assigned (FormHooks)) then FormHooks.Remove (self);
  inherited Destroy;
end;


procedure   TFormHook.Notification (AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification (AComponent, Operation);
  // The hook is not freed here: the form may be destroyed from a message that is still
  // running in NewProcedure. HookFor frees it the next time a hook is created, the
  // finalization at the latest.
  if (Operation = opRemove) and (AComponent = FForm) then begin
    FForm.WindowProc := FOldProcedure;
    FForm := nil;
  end;
end;


function    TFormHook.MenuBarToolbar: TPaxonToolbar;
var
  I: Integer;
  L: TPaxonToolbar;
begin
  result := nil;
  for I := 0 to FToolbars.Count - 1 do begin
    L := TPaxonToolbar(FToolbars[I]);
    if (L.MenuBar) and (L.Visible) and (L.HandleAllocated) and (IsWindowVisible (L.Handle)) then begin
      result := L;
      exit;
    end;
  end;
end;


procedure   TFormHook.NewProcedure (var Message: TMessage);
var
  C: Char;
  I: Integer;
  L: TPaxonToolbar;
  E: TToolbarElement;
  K: TShortCut;
  SavedWndProc: TWndMethod;
begin

  SavedWndProc := FOldProcedure;

  case Message.Msg of

    WM_SYSCOMMAND: begin
      if ((Message.WParam and $FFF0) = SC_KEYMENU) and (ActiveLoop = nil) then begin
        C := Char(Message.LParam and $FF);
        if (C = #0) then begin
          // Alt alone or F10: menu bar via keyboard
          L := MenuBarToolbar;
          if (assigned (L)) then begin
            L.KeyboardMode;
            Message.Result := 0;
            exit;
          end;
        end else if (C <> ' ') and (C <> '-') then begin
          // Alt+letter: first bars with ProcessShortCuts, then the menu bar
          K := ShortCut (Ord (AnsiUpperCase (C)[1]), [ssAlt]);
          for I := 0 to FToolbars.Count - 1 do begin
            L := TPaxonToolbar(FToolbars[I]);
            if (L.ProcessShortCuts) and (L.Visible) and (L.IsShortCut (K)) then begin
              Message.Result := 0;
              exit;
            end;
          end;
          L := MenuBarToolbar;
          if (assigned (L)) then begin
            E := L.SearchAccelerator (C);
            if (assigned (E)) then begin
              if (E.IsSubmenu) then L.OpenMenu (E, true) else E.Click;
              Message.Result := 0;
              exit;
            end;
          end;
        end;
      end;
    end;

    // colors and font come from the system settings
    WM_SETTINGCHANGE, WM_SYSCOLORCHANGE, WM_THEMECHANGED, WM_DISPLAYCHANGE: begin
      SavedWndProc (Message);
      UpdateToolbarLook;
      for I := 0 to FToolbars.Count - 1 do TPaxonToolbar(FToolbars[I]).ArrangeElements;
      if (assigned (FForm)) and (FForm.HandleAllocated) then begin
        RedrawWindow (FForm.Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_FRAME or RDW_ALLCHILDREN);
      end;
      exit;
    end;

  end;

  SavedWndProc (Message);

end;


procedure   Register;
begin
  RegisterComponents ('Paxon', [TToolbarDock, TPaxonToolbar, TToolbarPopupMenu]);
end;


initialization
  RegisterClasses ([TToolbarElement, TToolbarSubmenu, TToolbarSeparator, TPaxonToolbar, TToolbarDock, TToolbarPopupMenu]);

finalization
  while (assigned (FormHooks)) and (FormHooks.Count > 0) do TFormHook(FormHooks[FormHooks.Count - 1]).Free;
  FreeAndNil (FormHooks);

end.

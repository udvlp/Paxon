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


unit FormU;


interface


uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics, Controls, Forms,
  Dialogs;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  TFormUlf = class (TForm)
    procedure Loaded; override;
  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation

uses
  DebOutU, Registry, StdCtrls, ExtCtrls;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  // Wine's themed buttons, radio buttons and multi-line check boxes select their font, let the
  // parent paint their background into the same DC (WM_ERASEBKGND, WM_PRINTCLIENT) and then draw
  // the caption without selecting the font again. Group boxes and panels paint through a TCanvas,
  // which leaves SYSTEM_FONT selected when it lets go of the DC: the caption came out in Wine's
  // bold system font. Windows restores the DC itself. The guard does that for the parent; it is
  // owned by the control, so it stays with it when the settings pages move their controls.
  TPrintClientGuard = class (TComponent)
  private
    FControl: TWinControl;
    FOldWndProc: TWndMethod;
    procedure   WndProc (var Message: TMessage);
  public
    constructor CreateFor (Control: TWinControl);
    destructor  Destroy; override;
  end;


constructor TPrintClientGuard.CreateFor (Control: TWinControl);
begin
  inherited Create (Control);
  FControl := Control;
  FOldWndProc := Control.WindowProc;
  Control.WindowProc := WndProc;
end;


destructor  TPrintClientGuard.Destroy;
begin
  if (TMethod (FControl.WindowProc).Data = self) then begin
    FControl.WindowProc := FOldWndProc;
  end;
  inherited;
end;


procedure   TPrintClientGuard.WndProc (var Message: TMessage);
var
  DC: HDC;
  Saved: Integer;
begin
  if (Message.Msg = WM_PRINTCLIENT) or (Message.Msg = WM_ERASEBKGND) then begin
    DC := HDC (Message.WParam);
    Saved := SaveDC (DC);
    try
      FOldWndProc (Message);
    finally
      RestoreDC (DC, Saved);
    end;
  end else begin
    FOldWndProc (Message);
  end;
end;


procedure   GuardPrintClient (Parent: TWinControl);
var
  I: Integer;
  C: TControl;
begin
  for I := 0 to Parent.ControlCount - 1 do begin
    C := Parent.Controls[I];
    if (C is TWinControl) then begin
      if (C is TCustomGroupBox) or (C is TCustomPanel) then begin
        TPrintClientGuard.CreateFor (TWinControl (C));
      end;
      GuardPrintClient (TWinControl (C));
    end;
  end;
end;


type
  TControlAccess = class (TControl);


function    IsOldDialogFont (F: TFont): Boolean;
begin
  result := SameText (F.Name, 'MS Shell Dlg') or SameText (F.Name, 'MS Sans Serif');
end;


// Controls with a font of their own (ParentFont = False) do not follow the form's font
procedure   UseShellDlg2 (Parent: TWinControl);
var
  I: Integer;
  C: TControl;
begin
  for I := 0 to Parent.ControlCount - 1 do begin
    C := Parent.Controls[I];
    if (not TControlAccess (C).ParentFont) and IsOldDialogFont (TControlAccess (C).Font) then begin
      TControlAccess (C).Font.Name := 'MS Shell Dlg 2';
    end;
    if (C is TWinControl) then begin
      UseShellDlg2 (TWinControl (C));
    end;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


procedure TFormUlf.Loaded;
const
  MethodName = 'Loaded';
var
  R: TRegistry;
  UseMSShellDlg2: Boolean;

begin
  DebOut (self, MethodName, 'begin...');
  inherited;
  UseMSShellDlg2 := false;
  R := TRegistry.create (KEY_READ);
  try
    R.RootKey := HKEY_LOCAL_MACHINE;
    if (R.OpenKey ('\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes', false)) then begin
      if (R.ValueExists ('MS Shell Dlg 2')) then begin
        UseMSShellDlg2 := true;
      end;
      R.CloseKey;
    end;
  finally
    R.free;
  end;
  if (UseMSShellDlg2) then begin
    if IsOldDialogFont (Font) then begin
      Font.Name := 'MS Shell Dlg 2';
    end;
    UseShellDlg2 (self);
  end;
  GuardPrintClient (self);
  DebOut (self, MethodName, 'end.');
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.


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


unit TncDeviceSettingsU;

// Settings of a KISS or 6PACK TNC (TncDeviceU); the device fills in its name and hides what
// its protocol does not have.


interface


uses
  Windows, Messages, SysUtils, Classes, Graphics, Controls,
  Forms, Dialogs, FormU,
  StdCtrls, ComCtrls, ExtCtrls, PanelUlfU, Ax25ParamsU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type
  TTncDeviceSettingsForm = class (TFormUlf)
    PageControl: TPageControl;
    TabSheet: TTabSheet;
    BtnOk: TButton;
    BtnCancelDialog: TButton;
    PanelUlf1: TPanelUlf;
    StatusLabel: TLabel;
    PortLabel: TLabel;
    PortComboBox: TComboBox;
    BaudrateLabel: TLabel;
    BaudrateComboBox: TComboBox;
    TxDelayLabel: TLabel;
    TxDelayEdit: TEdit;
    PersistLabel: TLabel;
    PersistEdit: TEdit;
    SlotTimeLabel: TLabel;
    SlotTimeEdit: TEdit;
    TxTailLabel: TLabel;
    TxTailEdit: TEdit;
    FullDuplexCheckBox: TCheckBox;
    RtsCtsCheckBox: TCheckBox;
    SendParamsCheckBox: TCheckBox;
    KissPortLabel: TLabel;
    KissPortEdit: TEdit;
    TabSheetAx25: TTabSheet;
    PanelUlf2: TPanelUlf;
    MaxFrameLabel: TLabel;
    RttLabel: TLabel;
    TriesLabel: TLabel;
    T2Label: TLabel;
    T3Label: TLabel;
    IPollLabel: TLabel;
    MaxLinksLabel: TLabel;
    MaxFrameEdit: TEdit;
    RttEdit: TEdit;
    TriesEdit: TEdit;
    T2Edit: TEdit;
    T3Edit: TEdit;
    IPollEdit: TEdit;
    MaxLinksEdit: TEdit;
    DigipeatCheckBox: TCheckBox;
    UIPollCheckBox: TCheckBox;
  private
  public
    function    Ax25Controls: TAx25ParamControls;
  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

implementation

{$R *.DFM}

////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    TTncDeviceSettingsForm.Ax25Controls: TAx25ParamControls;
begin
  Result.MaxFrame := MaxFrameEdit;
  Result.Rtt := RttEdit;
  Result.Tries := TriesEdit;
  Result.T2 := T2Edit;
  Result.T3 := T3Edit;
  Result.IPoll := IPollEdit;
  Result.MaxLinks := MaxLinksEdit;
  Result.Digipeat := DigipeatCheckBox;
  Result.UIPoll := UIPollCheckBox;
end;


end.

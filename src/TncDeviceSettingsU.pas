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
  StdCtrls, ComCtrls, ExtCtrls, PanelUlfU;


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
    ParamsLabel: TLabel;
    ParamsMemo: TMemo;
    ParamsHelpLabel: TLabel;
  private
  public
  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

implementation

{$R *.DFM}

////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.

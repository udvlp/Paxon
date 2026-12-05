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


unit AxudpDeviceSettingsU;


interface


uses
  Windows, Messages, SysUtils, Classes, Graphics, Controls,
  Forms, Dialogs, FormU,
  StdCtrls, ComCtrls, ExtCtrls, PanelUlfU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type
  TAxudpDeviceSettingsForm = class (TFormUlf)
    PageControl: TPageControl;
    TabSheet: TTabSheet;
    BtnOk: TButton;
    BtnCancelDialog: TButton;
    PanelUlf1: TPanelUlf;
    StatusLabel: TLabel;
    HostLabel: TLabel;
    HostEdit: TEdit;
    RemotePortLabel: TLabel;
    RemotePortEdit: TEdit;
    LocalPortLabel: TLabel;
    LocalPortEdit: TEdit;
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

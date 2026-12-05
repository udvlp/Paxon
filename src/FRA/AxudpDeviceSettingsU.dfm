object AxudpDeviceSettingsForm: TAxudpDeviceSettingsForm
  Left = 298
  Top = 152
  BorderIcons = [biSystemMenu, biHelp]
  BorderStyle = bsDialog
  Caption = 'Propri'#233't'#233's AXUDP'
  ClientHeight = 346
  ClientWidth = 403
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'MS Shell Dlg'
  Font.Style = []
  KeyPreview = True
  OldCreateOrder = True
  Position = poOwnerFormCenter
  PrintScale = poNone
  PixelsPerInch = 96
  TextHeight = 13
  object PageControl: TPageControl
    Left = 6
    Top = 6
    Width = 391
    Height = 307
    ActivePage = TabSheet
    TabOrder = 0
    object TabSheet: TTabSheet
      Caption = 'AXUDP'
      object PanelUlf1: TPanelUlf
        Left = 0
        Top = 0
        Width = 383
        Height = 279
        Align = alClient
        BevelOuter = bvNone
        FullRepaint = False
        TabOrder = 0
        object StatusLabel: TLabel
          Left = 12
          Top = 12
          Width = 355
          Height = 26
          AutoSize = False
          Caption = 'Status'
          Transparent = True
          WordWrap = True
        end
        object HostLabel: TLabel
          Left = 12
          Top = 46
          Width = 355
          Height = 13
          AutoSize = False
          Caption = 'Station &distante (adresse ou nom)'
          FocusControl = HostEdit
          Transparent = True
        end
        object RemotePortLabel: TLabel
          Left = 12
          Top = 92
          Width = 169
          Height = 13
          AutoSize = False
          Caption = 'Port &UDP de la station distante'
          FocusControl = RemotePortEdit
          Transparent = True
        end
        object LocalPortLabel: TLabel
          Left = 198
          Top = 92
          Width = 169
          Height = 13
          AutoSize = False
          Caption = 'Port UDP &local'
          FocusControl = LocalPortEdit
          Transparent = True
        end
        object ParamsLabel: TLabel
          Left = 12
          Top = 138
          Width = 355
          Height = 13
          AutoSize = False
          Caption = 'Param'#232'tres &AX.25 (comme TheFirmware)'
          FocusControl = ParamsMemo
          Transparent = True
        end
        object ParamsHelpLabel: TLabel
          Left = 144
          Top = 154
          Width = 223
          Height = 110
          AutoSize = False
          Caption = 
            'O maxframe, F RTT initial, N essais (0 = illimit'#233'), @T2 d'#233'la' +
            'i d''acquittement, @T3 contr'#244'le de liaison (0 = arr'#234't), @I po' +
            'll avec une trame I plus courte, R digipeater (0/1), Y liais' +
            'ons au plus, @U UI avec poll (0/1). Temps en 10 ms.'
          Transparent = True
          WordWrap = True
        end
        object HostEdit: TEdit
          Left = 12
          Top = 62
          Width = 355
          Height = 21
          TabOrder = 0
        end
        object RemotePortEdit: TEdit
          Left = 12
          Top = 108
          Width = 80
          Height = 21
          TabOrder = 1
        end
        object LocalPortEdit: TEdit
          Left = 198
          Top = 108
          Width = 80
          Height = 21
          TabOrder = 2
        end
        object ParamsMemo: TMemo
          Left = 12
          Top = 154
          Width = 120
          Height = 110
          ScrollBars = ssVertical
          TabOrder = 3
        end
      end
    end
  end
  object BtnOk: TButton
    Left = 234
    Top = 318
    Width = 79
    Height = 23
    Caption = 'OK'
    Default = True
    ModalResult = 1
    TabOrder = 1
  end
  object BtnCancelDialog: TButton
    Left = 318
    Top = 318
    Width = 79
    Height = 23
    Cancel = True
    Caption = 'Annuler'
    ModalResult = 2
    TabOrder = 2
    TabStop = False
  end
end

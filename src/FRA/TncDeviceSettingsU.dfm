object TncDeviceSettingsForm: TTncDeviceSettingsForm
  Left = 298
  Top = 152
  BorderIcons = [biSystemMenu, biHelp]
  BorderStyle = bsDialog
  Caption = 'Propri'#233't'#233's TNC'
  ClientHeight = 397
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
    Height = 358
    ActivePage = TabSheet
    TabOrder = 0
    object TabSheet: TTabSheet
      Caption = 'TNC'
      object PanelUlf1: TPanelUlf
        Left = 0
        Top = 0
        Width = 383
        Height = 330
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
        object PortLabel: TLabel
          Left = 12
          Top = 46
          Width = 169
          Height = 13
          AutoSize = False
          Caption = 'Port &s'#233'rie'
          FocusControl = PortComboBox
          Transparent = True
        end
        object BaudrateLabel: TLabel
          Left = 198
          Top = 46
          Width = 169
          Height = 13
          AutoSize = False
          Caption = '&D'#233'bit (bauds)'
          FocusControl = BaudrateComboBox
          Transparent = True
        end
        object TxDelayLabel: TLabel
          Left = 12
          Top = 92
          Width = 85
          Height = 13
          AutoSize = False
          Caption = 'T&XDELAY (10 ms)'
          FocusControl = TxDelayEdit
          Transparent = True
        end
        object PersistLabel: TLabel
          Left = 101
          Top = 92
          Width = 85
          Height = 13
          AutoSize = False
          Caption = '&Persistance'
          FocusControl = PersistEdit
          Transparent = True
        end
        object SlotTimeLabel: TLabel
          Left = 190
          Top = 92
          Width = 85
          Height = 13
          AutoSize = False
          Caption = 'Slot&time (10 ms)'
          FocusControl = SlotTimeEdit
          Transparent = True
        end
        object TxTailLabel: TLabel
          Left = 279
          Top = 92
          Width = 88
          Height = 13
          AutoSize = False
          Caption = 'TXTA&IL (10 ms)'
          FocusControl = TxTailEdit
          Transparent = True
        end
        object KissPortLabel: TLabel
          Left = 198
          Top = 166
          Width = 85
          Height = 13
          AutoSize = False
          Caption = 'P&ort KISS'
          FocusControl = KissPortEdit
          Transparent = True
        end
        object ParamsLabel: TLabel
          Left = 12
          Top = 192
          Width = 355
          Height = 13
          AutoSize = False
          Caption = 'Param'#232'tres &AX.25 (comme TheFirmware)'
          FocusControl = ParamsMemo
          Transparent = True
        end
        object ParamsHelpLabel: TLabel
          Left = 144
          Top = 208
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
        object PortComboBox: TComboBox
          Left = 12
          Top = 62
          Width = 169
          Height = 21
          ItemHeight = 13
          TabOrder = 0
        end
        object BaudrateComboBox: TComboBox
          Left = 198
          Top = 62
          Width = 100
          Height = 21
          ItemHeight = 13
          TabOrder = 1
        end
        object TxDelayEdit: TEdit
          Left = 12
          Top = 108
          Width = 50
          Height = 21
          TabOrder = 2
        end
        object PersistEdit: TEdit
          Left = 101
          Top = 108
          Width = 50
          Height = 21
          TabOrder = 3
        end
        object SlotTimeEdit: TEdit
          Left = 190
          Top = 108
          Width = 50
          Height = 21
          TabOrder = 4
        end
        object TxTailEdit: TEdit
          Left = 279
          Top = 108
          Width = 50
          Height = 21
          TabOrder = 5
        end
        object FullDuplexCheckBox: TCheckBox
          Left = 12
          Top = 140
          Width = 169
          Height = 17
          Caption = 'D&uplex int'#233'gral'
          TabOrder = 6
        end
        object RtsCtsCheckBox: TCheckBox
          Left = 198
          Top = 140
          Width = 169
          Height = 17
          Caption = 'Contr'#244'le &RTS/CTS'
          TabOrder = 7
        end
        object SendParamsCheckBox: TCheckBox
          Left = 12
          Top = 164
          Width = 169
          Height = 17
          Caption = 'Para&m'#232'tres au TNC'
          TabOrder = 8
        end
        object KissPortEdit: TEdit
          Left = 290
          Top = 162
          Width = 40
          Height = 21
          TabOrder = 9
        end
        object ParamsMemo: TMemo
          Left = 12
          Top = 208
          Width = 120
          Height = 110
          ScrollBars = ssVertical
          TabOrder = 10
        end
      end
    end
  end
  object BtnOk: TButton
    Left = 234
    Top = 369
    Width = 79
    Height = 23
    Caption = 'OK'
    Default = True
    ModalResult = 1
    TabOrder = 1
  end
  object BtnCancelDialog: TButton
    Left = 318
    Top = 369
    Width = 79
    Height = 23
    Cancel = True
    Caption = 'Annuler'
    ModalResult = 2
    TabOrder = 2
    TabStop = False
  end
end

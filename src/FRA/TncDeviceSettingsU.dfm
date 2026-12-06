object TncDeviceSettingsForm: TTncDeviceSettingsForm
  Left = 298
  Top = 152
  BorderIcons = [biSystemMenu, biHelp]
  BorderStyle = bsDialog
  Caption = 'Propri'#233't'#233's TNC'
  ClientHeight = 328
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
    Height = 289
    ActivePage = TabSheet
    TabOrder = 0
    object TabSheet: TTabSheet
      Caption = 'TNC'
      object PanelUlf1: TPanelUlf
        Left = 0
        Top = 0
        Width = 383
        Height = 261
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
      end
    end
    object TabSheetAx25: TTabSheet
      Caption = 'AX.25'
      ImageIndex = 1
      object PanelUlf2: TPanelUlf
        Left = 0
        Top = 0
        Width = 383
        Height = 261
        Align = alClient
        BevelOuter = bvNone
        FullRepaint = False
        TabOrder = 0
        object MaxFrameLabel: TLabel
          Left = 12
          Top = 16
          Width = 260
          Height = 13
          AutoSize = False
          Caption = '&Maxframe (1-7)'
          FocusControl = MaxFrameEdit
          Transparent = True
        end
        object RttLabel: TLabel
          Left = 12
          Top = 44
          Width = 260
          Height = 13
          AutoSize = False
          Caption = 'RTT &initial (ms)'
          FocusControl = RttEdit
          Transparent = True
        end
        object TriesLabel: TLabel
          Left = 12
          Top = 72
          Width = 260
          Height = 13
          AutoSize = False
          Caption = '&Essais (0 = illimit'#233')'
          FocusControl = TriesEdit
          Transparent = True
        end
        object T2Label: TLabel
          Left = 12
          Top = 100
          Width = 260
          Height = 13
          AutoSize = False
          Caption = 'D'#233'lai d''a&cquittement T2 (ms)'
          FocusControl = T2Edit
          Transparent = True
        end
        object T3Label: TLabel
          Left = 12
          Top = 128
          Width = 260
          Height = 13
          AutoSize = False
          Caption = 'Contr'#244'le de &liaison T3 (s, 0 = arr'#234't)'
          FocusControl = T3Edit
          Transparent = True
        end
        object IPollLabel: TLabel
          Left = 12
          Top = 156
          Width = 260
          Height = 13
          AutoSize = False
          Caption = '&Poll avec trame I sous (octets)'
          FocusControl = IPollEdit
          Transparent = True
        end
        object MaxLinksLabel: TLabel
          Left = 12
          Top = 184
          Width = 260
          Height = 13
          AutoSize = False
          Caption = 'Liaisons au plu&s'
          FocusControl = MaxLinksEdit
          Transparent = True
        end
        object MaxFrameEdit: TEdit
          Left = 280
          Top = 12
          Width = 60
          Height = 21
          TabOrder = 0
        end
        object RttEdit: TEdit
          Left = 280
          Top = 40
          Width = 60
          Height = 21
          TabOrder = 1
        end
        object TriesEdit: TEdit
          Left = 280
          Top = 68
          Width = 60
          Height = 21
          TabOrder = 2
        end
        object T2Edit: TEdit
          Left = 280
          Top = 96
          Width = 60
          Height = 21
          TabOrder = 3
        end
        object T3Edit: TEdit
          Left = 280
          Top = 124
          Width = 60
          Height = 21
          TabOrder = 4
        end
        object IPollEdit: TEdit
          Left = 280
          Top = 152
          Width = 60
          Height = 21
          TabOrder = 5
        end
        object MaxLinksEdit: TEdit
          Left = 280
          Top = 180
          Width = 60
          Height = 21
          TabOrder = 6
        end
        object DigipeatCheckBox: TCheckBox
          Left = 12
          Top = 210
          Width = 260
          Height = 17
          Caption = '&Digipeater'
          TabOrder = 7
        end
        object UIPollCheckBox: TCheckBox
          Left = 12
          Top = 234
          Width = 260
          Height = 17
          Caption = 'Trames &UI avec poll'
          TabOrder = 8
        end
      end
    end
  end
  object BtnOk: TButton
    Left = 234
    Top = 300
    Width = 79
    Height = 23
    Caption = 'OK'
    Default = True
    ModalResult = 1
    TabOrder = 1
  end
  object BtnCancelDialog: TButton
    Left = 318
    Top = 300
    Width = 79
    Height = 23
    Cancel = True
    Caption = 'Annuler'
    ModalResult = 2
    TabOrder = 2
    TabStop = False
  end
end

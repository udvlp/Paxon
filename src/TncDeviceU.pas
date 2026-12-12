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


unit TncDeviceU;

// TNCs in KISS mode on a serial port, which only key the transmitter and do HDLC. Paxon runs
// layer 2 itself (Ax25DeviceU, Ax25U); this unit adds the serial port, the framing and the
// settings.
//
// KISS: frames between FEND bytes, FEND and FESC in the data escaped; the first byte names
// the port of the TNC and the command (0 = data, 1..5 = parameters).


interface


uses
  Classes, Windows, SysUtils, Controls,
  GlobalU, InterfacesU, DeviceU, Ax25DeviceU, SerialPortU;


type

  TTncParams = record
    Port: String;           // "COM3"; "\\.\pipe\..." for tests
    Baudrate: Integer;
    RtsCts: Boolean;
    TxDelay: Integer;       // 10 ms
    Persistence: Integer;   // 0..255
    SlotTime: Integer;      // 10 ms
    TxTail: Integer;        // 10 ms (KISS)
    FullDuplex: Boolean;
    KissPort: Integer;      // port of a TNC with several (KISS)
    SendParams: Boolean;    // send TXDELAY and the others to the TNC (KISS)
    Ax25: String;           // layer 2 parameters as in TheFirmware, one per line ("O 7")
  end;


  TTncDevice = class (TAx25Device)
  private

    FParams: TTncParams;          // changed in the main thread under CriticalSection
    FNewParams: TTncParams;
    FHasNewParams: Boolean;

    FPort: TSerialPort;           // device thread
    FFrames: TStringList;         // received, not yet handed to layer 2
    FFailure: String;
    FGone: Boolean;               // device thread: FFailure says the port has gone

    procedure   UpdateParameterText;
    function    Poll: Boolean;

  protected

    FRun: TTncParams;             // device thread: the parameters it runs with

    function    TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean; override;
    procedure   TransportClose; override;
    function    TransportReceive (var aFrame: String): Boolean; override;
    procedure   TransportSend (aOutbox: TStrings); override;
    function    TransportEvent: THandle; override;
    function    TransportService (aNow: Cardinal; var aError: String): Cardinal; override;
    function    TransportGone: Boolean; override;
    function    Ax25ParamsText: String; override;

    // the protocol (device thread)
    function    RadioID: String; virtual; abstract;
    // after the port has been opened
    procedure   ProtocolStart; virtual;
    // bytes from the TNC; complete frames go to Received
    procedure   ProtocolInput (const aData: String); virtual; abstract;
    // frames from layer 2 (AX.25 without FCS)
    procedure   ProtocolSend (aOutbox: TStrings); virtual; abstract;

    procedure   WritePort (const aData: String);
    procedure   Received (const aFrame: String);

  public

    constructor Create; override;
    destructor  Destroy; override;
    function    SettingsDialog (AOwner: TComponent): Integer; override;
    procedure   CancelSettings; override;
    procedure   ApplySettings; override;
    procedure   Init; override;
    procedure   Save; override;

  end;


  TKissDevice = class (TTncDevice)
  private
    FFrame: String;
    FEscape: Boolean;
    FOverflow: Boolean;
    function    Encode (aCommand: Integer; const aData: String): String;
  protected
    function    RadioID: String; override;
    procedure   ProtocolStart; override;
    procedure   ProtocolInput (const aData: String); override;
    procedure   ProtocolSend (aOutbox: TStrings); override;
  public
    class function Name: String; override;
  end;


implementation


uses
  Registry, Forms,
  Ax25ParamsU, TncDeviceSettingsU;


resourcestring
  STncNoPort = 'Keine Schnittstelle eingetragen';


const
  DefaultBaudrate = 9600;
  Baudrates: array[0..7] of Integer = (1200, 4800, 9600, 19200, 38400, 57600, 115200, 230400);

  // a received frame longer than this is discarded (AX.25 with 256 bytes of data and eight
  // digipeaters is 330 bytes)
  MaxFrame = 400;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    Clamp (aValue, aMin, aMax: Integer): Integer;
begin
  if (aValue < aMin) then Result := aMin else if (aValue > aMax) then Result := aMax else Result := aValue;
end;


function    SameTransport (const A, B: TTncParams): Boolean;
begin
  Result := (A.Port = B.Port) and (A.Baudrate = B.Baudrate) and (A.RtsCts = B.RtsCts) and
            (A.TxDelay = B.TxDelay) and (A.Persistence = B.Persistence) and (A.SlotTime = B.SlotTime) and
            (A.TxTail = B.TxTail) and (A.FullDuplex = B.FullDuplex) and (A.KissPort = B.KissPort) and
            (A.SendParams = B.SendParams);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TTncDevice.Create;
begin
  inherited;
  FParams.Port := '';
  FParams.Baudrate := DefaultBaudrate;
  FParams.RtsCts := false;
  FParams.TxDelay := 25;
  FParams.Persistence := 63;
  FParams.SlotTime := 10;
  FParams.TxTail := 3;
  FParams.FullDuplex := false;
  FParams.KissPort := 0;
  FParams.SendParams := true;
  FParams.Ax25 := DefaultAx25ParamsText;
  FHasNewParams := false;
  FPort := TSerialPort.Create;
  FFrames := TStringList.Create;
end;


destructor  TTncDevice.Destroy;
begin
  // the device thread has ended (DeInit)
  FPort.Free;
  FFrames.Free;
  inherited;
end;


procedure   TTncDevice.UpdateParameterText;
begin
  if (FParams.Port = '') then ParameterText := '-' else ParameterText := Format ('%s, %d', [FParams.Port, FParams.Baudrate]);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Settings


function    TTncDevice.SettingsDialog (AOwner: TComponent): Integer;
var
  P: TTncParams;
  N: Integer;
  S: String;
begin
  if (FHasNewParams) then P := FNewParams else P := FParams;
  with TTncDeviceSettingsForm.Create (AOwner) do begin
    try
      // Self.Name: inside "with" a plain Name would be the form's component name
      Caption := StringReplace (Caption, 'TNC', Self.Name, []);
      TabSheet.Caption := Self.Name;
      StatusLabel.Caption := StatusText;

      ListSerialPorts (PortComboBox.Items);
      PortComboBox.Text := P.Port;
      BaudrateComboBox.Items.Clear;
      for N := 0 to High (Baudrates) do BaudrateComboBox.Items.Add (IntToStr (Baudrates[N]));
      BaudrateComboBox.Text := IntToStr (P.Baudrate);
      RtsCtsCheckBox.Checked := P.RtsCts;

      TxDelayEdit.Text := IntToStr (P.TxDelay);
      PersistEdit.Text := IntToStr (P.Persistence);
      SlotTimeEdit.Text := IntToStr (P.SlotTime);
      TxTailEdit.Text := IntToStr (P.TxTail);
      FullDuplexCheckBox.Checked := P.FullDuplex;
      KissPortEdit.Text := IntToStr (P.KissPort);
      SendParamsCheckBox.Checked := P.SendParams;

      ShowAx25Params (P.Ax25, Ax25Controls);

      Result := ShowModal;

      if (Result = mrOk) then begin
        S := Trim (PortComboBox.Text);
        if (CompareText (Copy (S, 1, 3), 'COM') = 0) then S := UpperCase (S);
        P.Port := S;
        P.Baudrate := Clamp (StrToIntDef (Trim (BaudrateComboBox.Text), P.Baudrate), 50, 4000000);
        P.RtsCts := RtsCtsCheckBox.Checked;
        P.TxDelay := Clamp (StrToIntDef (Trim (TxDelayEdit.Text), P.TxDelay), 0, 255);
        P.Persistence := Clamp (StrToIntDef (Trim (PersistEdit.Text), P.Persistence), 0, 255);
        P.SlotTime := Clamp (StrToIntDef (Trim (SlotTimeEdit.Text), P.SlotTime), 0, 255);
        P.TxTail := Clamp (StrToIntDef (Trim (TxTailEdit.Text), P.TxTail), 0, 255);
        P.FullDuplex := FullDuplexCheckBox.Checked;
        P.KissPort := Clamp (StrToIntDef (Trim (KissPortEdit.Text), P.KissPort), 0, 15);
        P.SendParams := SendParamsCheckBox.Checked;
        P.Ax25 := ReadAx25Params (Ax25Controls, P.Ax25);
        FNewParams := P;
        FHasNewParams := true;
      end;
    finally
      Release;
    end;
  end;
end;


procedure   TTncDevice.CancelSettings;
begin
  FHasNewParams := false;
end;


procedure   TTncDevice.ApplySettings;
var
  Restart: Boolean;
begin
  Restart := (Status <> gs_ready);
  if (FHasNewParams) then begin
    if (not SameTransport (FNewParams, FParams)) then Restart := true;
    CriticalSection.Enter;
    try
      FParams := FNewParams;
    finally
      CriticalSection.Leave;
    end;
    FHasNewParams := false;
    UpdateParameterText;
    // new links use the new parameters; the connections remain
    if (not Restart) then UpdateAx25Params (FParams.Ax25);
  end;
  if (Restart) then begin
    // Init would otherwise read the parameters saved before
    FRegKey := '';
    Init;
  end;
end;


procedure   TTncDevice.Init;
var
  Registry: TRegistry;
  P: TTncParams;
begin
  if (FRegKey <> '') then begin
    P := FParams;
    Registry := TRegistry.Create (KEY_READ);
    try
      Registry.RootKey := HKEY_CURRENT_USER;
      if (Registry.OpenKey (FRegKey, false)) then begin
        try
          if (Registry.ValueExists ('Port')) then P.Port := Registry.ReadString ('Port');
          if (Registry.ValueExists ('Baudrate')) then P.Baudrate := Clamp (Registry.ReadInteger ('Baudrate'), 50, 4000000);
          if (Registry.ValueExists ('RtsCts')) then P.RtsCts := Registry.ReadBool ('RtsCts');
          if (Registry.ValueExists ('TxDelay')) then P.TxDelay := Clamp (Registry.ReadInteger ('TxDelay'), 0, 255);
          if (Registry.ValueExists ('Persistence')) then P.Persistence := Clamp (Registry.ReadInteger ('Persistence'), 0, 255);
          if (Registry.ValueExists ('SlotTime')) then P.SlotTime := Clamp (Registry.ReadInteger ('SlotTime'), 0, 255);
          if (Registry.ValueExists ('TxTail')) then P.TxTail := Clamp (Registry.ReadInteger ('TxTail'), 0, 255);
          if (Registry.ValueExists ('FullDuplex')) then P.FullDuplex := Registry.ReadBool ('FullDuplex');
          if (Registry.ValueExists ('KissPort')) then P.KissPort := Clamp (Registry.ReadInteger ('KissPort'), 0, 15);
          if (Registry.ValueExists ('SendParams')) then P.SendParams := Registry.ReadBool ('SendParams');
          if (Registry.ValueExists ('Parameters')) then P.Ax25 := Registry.ReadString ('Parameters');
        except
        end;
        Registry.CloseKey;
      end;
    finally
      Registry.Free;
    end;
    CriticalSection.Enter;
    try
      FParams := P;
    finally
      CriticalSection.Leave;
    end;
  end;
  UpdateParameterText;
  // ends a device thread that still runs
  inherited;
end;


procedure   TTncDevice.Save;
var
  Registry: TRegistry;
begin
  inherited;
  Registry := TRegistry.Create (KEY_READ or KEY_WRITE);
  try
    Registry.RootKey := HKEY_CURRENT_USER;
    if (Registry.OpenKey (FRegKey, true)) then begin
      try
        Registry.WriteString ('', ClassName);
        Registry.WriteString ('Port', FParams.Port);
        Registry.WriteInteger ('Baudrate', FParams.Baudrate);
        Registry.WriteBool ('RtsCts', FParams.RtsCts);
        Registry.WriteInteger ('TxDelay', FParams.TxDelay);
        Registry.WriteInteger ('Persistence', FParams.Persistence);
        Registry.WriteInteger ('SlotTime', FParams.SlotTime);
        Registry.WriteBool ('FullDuplex', FParams.FullDuplex);
        Registry.WriteInteger ('TxTail', FParams.TxTail);
        Registry.WriteInteger ('KissPort', FParams.KissPort);
        Registry.WriteBool ('SendParams', FParams.SendParams);
        Registry.WriteString ('Parameters', FParams.Ax25);
      except
      end;
      Registry.CloseKey;
    end;
  finally
    Registry.Free;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Transport (device thread)


function    TTncDevice.Ax25ParamsText: String;
begin
  CriticalSection.Enter;
  try
    Result := FParams.Ax25;
  finally
    CriticalSection.Leave;
  end;
end;


function    TTncDevice.TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean;
var
  P: TTncParams;
begin
  Result := false;

  CriticalSection.Enter;
  try
    P := FParams;
  finally
    CriticalSection.Leave;
  end;

  if (P.Port = '') then begin
    SetStatus (gs_error, STncNoPort);
    exit;
  end;

  SetStatus (gs_init, P.Port);

  if (not FPort.Open (P.Port, P.Baudrate, P.RtsCts)) then begin
    SetStatus (gs_error, FPort.LastError);
    exit;
  end;

  // also after the port has gone: the protocol starts afresh (KISS parameters sent again)
  FRun := P;
  FFrames.Clear;
  FFailure := '';
  FGone := false;

  ProtocolStart;
  if (FFailure <> '') then begin
    FPort.Close;
    SetStatus (gs_error, FFailure);
    exit;
  end;

  aRadioName := Format ('%s %s', [Name, P.Port]);
  // stored (UI channel, connect history): the port, which only one device can have
  aRadioID := RadioID;
  aReadyText := Format ('%s, %d', [P.Port, P.Baudrate]);
  Result := true;
end;


procedure   TTncDevice.TransportClose;
begin
  FPort.Close;
  FFrames.Clear;
end;


function    TTncDevice.TransportGone: Boolean;
begin
  Result := FGone;
end;


procedure   TTncDevice.WritePort (const aData: String);
begin
  if (FFailure = '') and (not FPort.Write (aData)) then begin
    FFailure := FPort.LastError;
    FGone := FPort.Gone;
  end;
end;


procedure   TTncDevice.Received (const aFrame: String);
begin
  // two addresses and the control byte at least; layer 2 checks the rest
  if (Length (aFrame) >= 15) then FFrames.Add (aFrame);
end;


function    TTncDevice.Poll: Boolean;
var
  S: String;
begin
  Result := false;
  if (FFailure <> '') then exit;
  S := '';
  if (not FPort.Read (S)) then begin
    FFailure := FPort.LastError;
    FGone := FPort.Gone;
    exit;
  end;
  if (S <> '') then ProtocolInput (S);
  Result := (FFailure = '');
end;


function    TTncDevice.TransportReceive (var aFrame: String): Boolean;
begin
  Result := false;
  if (FFrames.Count = 0) then Poll;
  if (FFrames.Count > 0) then begin
    aFrame := FFrames[0];
    FFrames.Delete (0);
    Result := true;
  end;
end;


procedure   TTncDevice.TransportSend (aOutbox: TStrings);
begin
  if (aOutbox.Count > 0) and (FFailure = '') then ProtocolSend (aOutbox);
  aOutbox.Clear;
end;


function    TTncDevice.TransportEvent: THandle;
begin
  Result := FPort.Event;
end;


function    TTncDevice.TransportService (aNow: Cardinal; var aError: String): Cardinal;
begin
  Result := INFINITE;
  aError := FFailure;
end;


procedure   TTncDevice.ProtocolStart;
begin
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// KISS


const
  KissFend = #$C0;
  KissFesc = #$DB;
  KissTfend = #$DC;
  KissTfesc = #$DD;


class function TKissDevice.Name: String;
begin
  Result := 'KISS';
end;


function    TKissDevice.RadioID: String;
begin
  Result := Format ('KISS:%s:%d', [FRun.Port, FRun.KissPort]);
end;


function    TKissDevice.Encode (aCommand: Integer; const aData: String): String;
var
  N, L: Integer;
  S: String;
begin
  // the type byte is escaped as well: KISS port 12 gives FEND
  S := Chr (((FRun.KissPort shl 4) or aCommand) and $FF) + aData;
  SetLength (Result, 2 * Length (S) + 2);
  Result[1] := KissFend;
  L := 1;
  for N := 1 to Length (S) do begin
    case S[N] of
      KissFend: begin
        Result[L + 1] := KissFesc;
        Result[L + 2] := KissTfend;
        Inc (L, 2);
      end;
      KissFesc: begin
        Result[L + 1] := KissFesc;
        Result[L + 2] := KissTfesc;
        Inc (L, 2);
      end;
      else begin
        Result[L + 1] := S[N];
        Inc (L);
      end;
    end;
  end;
  Result[L + 1] := KissFend;
  SetLength (Result, L + 1);
end;


procedure   TKissDevice.ProtocolStart;
begin
  FFrame := '';
  FEscape := false;
  FOverflow := false;
  if (FRun.SendParams) then begin
    WritePort (Encode (1, Chr (FRun.TxDelay)) +
               Encode (2, Chr (FRun.Persistence)) +
               Encode (3, Chr (FRun.SlotTime)) +
               Encode (4, Chr (FRun.TxTail)) +
               Encode (5, Chr (Ord (FRun.FullDuplex))));
  end;
end;


procedure   TKissDevice.ProtocolInput (const aData: String);
var
  N: Integer;
  C: Char;
begin
  for N := 1 to Length (aData) do begin
    C := aData[N];
    if (C = KissFend) then begin
      // data frames of our port; parameters and the like are not for the host
      if (not FOverflow) and (Length (FFrame) > 1) and (Ord (FFrame[1]) = (FRun.KissPort shl 4)) then begin
        Received (Copy (FFrame, 2, MaxInt));
      end;
      FFrame := '';
      FEscape := false;
      FOverflow := false;
    end else if (C = KissFesc) then begin
      FEscape := true;
    end else begin
      if (FEscape) then begin
        if (C = KissTfend) then C := KissFend else if (C = KissTfesc) then C := KissFesc;
        FEscape := false;
      end;
      if (Length (FFrame) <= MaxFrame) then FFrame := FFrame + C else FOverflow := true;
    end;
  end;
end;


procedure   TKissDevice.ProtocolSend (aOutbox: TStrings);
var
  N: Integer;
  S: String;
begin
  S := '';
  for N := 0 to aOutbox.Count - 1 do S := S + Encode (0, aOutbox[N]);
  WritePort (S);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


initialization

  RegisterDevice (TKissDevice);

end.

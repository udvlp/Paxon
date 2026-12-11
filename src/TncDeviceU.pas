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

// TNCs on a serial port that only key the transmitter and do HDLC: KISS and 6PACK. Paxon runs
// layer 2 itself (Ax25DeviceU, Ax25U); this unit adds the serial port, the framing of the two
// protocols and the settings.
//
// KISS: frames between FEND bytes, FEND and FESC in the data escaped; the first byte names
// the port of the TNC and the command (0 = data, 1..5 = parameters).
//
// 6PACK: the host also does the channel access (p-persistence with the DCD the TNC reports)
// and keeps the TNC in step: the TNC sends a priority byte with its state every so often,
// the host answers each with the state of the LEDs (the watchdog of the TNC). Frames are
// coded in six-bit characters, with TXDELAY in front and a checksum behind. As in the 6PACK
// driver of Linux, one TNC (channel 0).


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
    FReadyText: String;

    function    TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean; override;
    procedure   TransportClose; override;
    function    TransportReceive (var aFrame: String): Boolean; override;
    procedure   TransportSend (aOutbox: TStrings); override;
    function    TransportEvent: THandle; override;
    function    TransportService (aNow: Cardinal; var aError: String): Cardinal; override;
    function    TransportGone: Boolean; override;
    function    Ax25ParamsText: String; override;

    // the protocol (device thread)
    class function KissOptions: Boolean; virtual;
    function    RadioID: String; virtual; abstract;
    // after the port has been opened; may wait for the TNC (WaitInput)
    procedure   ProtocolStart; virtual;
    // bytes from the TNC; complete frames go to Received
    procedure   ProtocolInput (const aData: String); virtual; abstract;
    // frames from layer 2 (AX.25 without FCS)
    procedure   ProtocolSend (aOutbox: TStrings); virtual; abstract;
    // ms until it wants to be called again
    function    ProtocolService (aNow: Cardinal): Cardinal; virtual;

    procedure   WritePort (const aData: String);
    procedure   Received (const aFrame: String);
    // the port has failed (read or write); the device thread ends, or opens a port that has
    // gone again (TransportGone)
    function    Failed: Boolean;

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
    class function KissOptions: Boolean; override;
    function    RadioID: String; override;
    procedure   ProtocolStart; override;
    procedure   ProtocolInput (const aData: String); override;
    procedure   ProtocolSend (aOutbox: TStrings); override;
  public
    class function Name: String; override;
  end;


  TSixpackDevice = class (TTncDevice)
  private
    FStatus: Integer;             // state of the TNC (TX, RX, DCD) from the last priority byte
    FStatus1: Integer;
    FLed: Char;                   // LED state, sent back for every priority byte
    FRaw: array[0..2] of Integer; // six-bit characters of the group being received
    FRawCount: Integer;
    FCooked: String;              // the bytes of the frame being received
    FOverflow: Boolean;
    FInSync: Boolean;
    FShownSync: Boolean;
    FLastSync: Cardinal;
    FQueue: String;               // coded frames waiting for the channel (half duplex)
    FNextTry: Cardinal;
    procedure   Resync;
    procedure   Priority (B: Integer);
    procedure   Standard (B: Integer);
    procedure   DataChar (B: Integer);
    procedure   EndOfFrame;
    function    Encode (const aFrame: String): String;
  protected
    function    RadioID: String; override;
    procedure   ProtocolStart; override;
    procedure   ProtocolInput (const aData: String); override;
    procedure   ProtocolSend (aOutbox: TStrings); override;
    function    ProtocolService (aNow: Cardinal): Cardinal; override;
  public
    class function Name: String; override;
  end;


implementation


uses
  Registry, Forms,
  Ax25ParamsU, DebOutU, TncDeviceSettingsU;


resourcestring
  STncNoPort = 'Keine Schnittstelle eingetragen';
  STncNoAnswer = 'TNC antwortet nicht';


const
  DefaultBaudrate = 9600;
  Baudrates: array[0..7] of Integer = (1200, 4800, 9600, 19200, 38400, 57600, 115200, 230400);

  // a received frame longer than this is discarded (AX.25 with 256 bytes of data and eight
  // digipeaters is 330 bytes)
  MaxFrame = 400;

  // 6PACK
  SixFoundTnc = $E9;
  SixResync = $E8;
  SixLedIdle = #$60;
  SixLedConnected = #$68;
  SixLedTx = #$70;
  SixResyncTimeout = 5000;      // without TNC: send the resync byte again after
  SixSyncTimeout = 1500;        // in step: resync when no priority byte came for
  SixMaxQueue = 8192;           // coded bytes waiting for the channel at most (half duplex)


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


// The address field of an AX.25 frame: 2 to 10 addresses of 7 bytes, the last one with the
// extension bit, the call signs in upper case letters, digits and blanks; a control byte after it.
function    ValidAx25Address (const S: String): Boolean;
var
  I, Last: Integer;
  C: Char;
begin
  Result := false;
  Last := 0;
  for I := 1 to Length (S) do begin
    if ((Ord (S[I]) and 1) <> 0) then begin
      Last := I;
      break;
    end;
  end;
  if (Last < 14) or (Last > 70) or ((Last mod 7) <> 0) or (Length (S) <= Last) then exit;
  for I := 1 to Last do begin
    if (((I - 1) mod 7) < 6) then begin
      C := Chr (Ord (S[I]) shr 1);
      if (not (C in ['A'..'Z', '0'..'9', ' '])) then exit;
    end;
  end;
  Result := true;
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


class function TTncDevice.KissOptions: Boolean;
begin
  Result := false;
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

      TxTailLabel.Visible := KissOptions;
      TxTailEdit.Visible := KissOptions;
      KissPortLabel.Visible := KissOptions;
      KissPortEdit.Visible := KissOptions;
      SendParamsCheckBox.Visible := KissOptions;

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
        if (KissOptions) then begin
          Registry.WriteInteger ('TxTail', FParams.TxTail);
          Registry.WriteInteger ('KissPort', FParams.KissPort);
          Registry.WriteBool ('SendParams', FParams.SendParams);
        end;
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

  // also after the port has gone: the protocol starts afresh (KISS parameters sent again,
  // 6PACK finds the TNC again)
  FRun := P;
  FFrames.Clear;
  FFailure := '';
  FGone := false;
  FReadyText := Format ('%s, %d', [P.Port, P.Baudrate]);

  ProtocolStart;
  if (FFailure <> '') then begin
    FPort.Close;
    SetStatus (gs_error, FFailure);
    exit;
  end;

  aRadioName := Format ('%s %s', [Name, P.Port]);
  // stored (UI channel, connect history): the port, which only one device can have
  aRadioID := RadioID;
  aReadyText := FReadyText;
  Result := true;
end;


procedure   TTncDevice.TransportClose;
begin
  FPort.Close;
  FFrames.Clear;
end;


function    TTncDevice.Failed: Boolean;
begin
  Result := (FFailure <> '');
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
  if (FFailure = '') then Result := ProtocolService (aNow) else Result := INFINITE;
  aError := FFailure;
end;


procedure   TTncDevice.ProtocolStart;
begin
end;


function    TTncDevice.ProtocolService (aNow: Cardinal): Cardinal;
begin
  Result := INFINITE;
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


class function TKissDevice.KissOptions: Boolean;
begin
  Result := true;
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
// 6PACK


class function TSixpackDevice.Name: String;
begin
  Result := '6PACK';
end;


function    TSixpackDevice.RadioID: String;
begin
  Result := '6PACK:' + FRun.Port;
end;


procedure   TSixpackDevice.ProtocolStart;
var
  T: Cardinal;
begin
  FStatus := 1;
  FStatus1 := 1;
  FLed := SixLedIdle;
  FRawCount := 0;
  FCooked := '';
  FOverflow := false;
  FQueue := '';
  FInSync := false;
  // the device thread shows "ready" after the start; ProtocolService corrects it
  FShownSync := true;
  WritePort (Chr (SixResync));
  FLastSync := GetTickCount;
  // wait a little for the TNC, so the status is right from the start
  T := GetTickCount;
  while (not FInSync) and (not Failed) and (not Terminated) and (GetTickCount - T < 1500) do begin
    WaitForSingleObject (TransportEvent, 100);
    Poll;
  end;
end;


procedure   TSixpackDevice.Resync;
begin
  FRawCount := 0;
  FCooked := '';
  FOverflow := false;
  FStatus := 1;
  FStatus1 := 1;
  // as in Linux: what waits for the channel is dropped; layer 2 sends it again
  FQueue := '';
  FLed := SixLedIdle;
  FInSync := false;
  WritePort (SixLedIdle + Chr (SixResync));
end;


procedure   TSixpackDevice.Priority (B: Integer);
begin
  if ((B and $38) <> 0) then begin
    // RX and DCD can only be set together when DCD has come before without RX; otherwise
    // something went wrong in the transmission, and the data that follows is not read
    if ((FStatus and $08) = 0) and ((B and $18) = $18) then begin
      if (FStatus <> 1) then DebOut (self, 'Priority', '6PACK: Protokollfehler');
      B := B and (not $18);
    end;
    FStatus := B and $38;
  end;
  // the watchdog of the TNC
  WritePort (FLed);
  if (FInSync) then FLastSync := GetTickCount;
  FStatus1 := B and $38;
end;


procedure   TSixpackDevice.DataChar (B: Integer);
var
  S: String;
begin
  if (FRawCount <> 3) then begin
    FRaw[FRawCount] := B;
    Inc (FRawCount);
    exit;
  end;
  FRawCount := 0;
  if (Length (FCooked) + 3 > MaxFrame) then begin
    FOverflow := true;
    exit;
  end;
  SetLength (S, 3);
  S[1] := Chr ((FRaw[0] or ((FRaw[1] shl 2) and $C0)) and $FF);
  S[2] := Chr (((FRaw[1] and $0F) or ((FRaw[2] shl 2) and $F0)) and $FF);
  S[3] := Chr (((FRaw[2] and $03) or (B shl 2)) and $FF);
  FCooked := FCooked + S;
end;


procedure   TSixpackDevice.EndOfFrame;
var
  Rest, N, Sum: Integer;
  A, B: String;
begin
  if (FRawCount = 0) and (FCooked = '') then begin
    // start of a frame
    if ((FStatus and $18) = $18) then begin
      FLed := SixLedConnected;
      WritePort (FLed);
    end;
    exit;
  end;

  FLed := SixLedIdle;
  WritePort (FLed);

  // fill the last group with zeros; 2 characters carry one byte, 3 carry two
  Rest := FRawCount;
  if (Rest <> 0) then begin
    for N := Rest to 3 do DataChar (0);
    if (Rest = 2) then SetLength (FCooked, Length (FCooked) - 2)
    else if (Rest = 3) then SetLength (FCooked, Length (FCooked) - 1);
  end;

  Sum := 0;
  for N := 1 to Length (FCooked) do Inc (Sum, Ord (FCooked[N]));
  if (FOverflow) then begin
    DebOut (self, 'EndOfFrame', '6PACK: Frame zu lang');
  end else if ((Sum and $FF) <> $FF) then begin
    DebOut (self, 'EndOfFrame', '6PACK: Pr'#$FC'fsumme falsch (%2.2x)', [Sum and $FF]);
  end else if (Length (FCooked) > 2) then begin
    // As sent: one byte in front (TXDELAY when sending), the checksum behind. Linux skips
    // the first byte, but keeps the checksum; a TNC that sends nothing in front would lose
    // the first byte of the address. Take the frame whose address field is valid.
    A := Copy (FCooked, 2, Length (FCooked) - 2);
    B := Copy (FCooked, 1, Length (FCooked) - 1);
    if (ValidAx25Address (A)) then Received (A)
    else if (ValidAx25Address (B)) then Received (B)
    else DebOut (self, 'EndOfFrame', '6PACK: Frame ohne g'#$FC'ltige Adresse');
  end;
  FCooked := '';
  FOverflow := false;
  FRawCount := 0;
end;


procedure   TSixpackDevice.Standard (B: Integer);
begin
  case (B and $F8) of
    $40: EndOfFrame;
    $48, $50, $58: begin
      case (B and $F8) of
        $48: DebOut (self, 'Standard', '6PACK: TX-Unterlauf');
        $50: DebOut (self, 'Standard', '6PACK: RX-'#$DC'berlauf');
        else DebOut (self, 'Standard', '6PACK: RX-Puffer voll');
      end;
      FRawCount := 0;
      FCooked := '';
      FOverflow := false;
    end;
  end;
end;


procedure   TSixpackDevice.ProtocolInput (const aData: String);
var
  N, B: Integer;
begin
  for N := 1 to Length (aData) do begin
    B := Ord (aData[N]);
    if (B = SixFoundTnc) then begin
      FInSync := true;
      FLastSync := GetTickCount;
    end;
    if ((B and $80) <> 0) then begin
      Priority (B);
    end else if ((B and $40) <> 0) then begin
      Standard (B);
    end else if ((FStatus and $18) = $18) then begin
      DataChar (B);
    end;
  end;
end;


function    TSixpackDevice.Encode (const aFrame: String): String;
var
  Buf: String;
  N, I, G, L, Sum, B0, B1, B2: Integer;
begin
  Buf := Chr (FRun.TxDelay and $FF) + aFrame;
  Sum := 0;
  for N := 1 to Length (Buf) do Inc (Sum, Ord (Buf[N]));
  Buf := Buf + Chr ((255 - Sum) and $FF);

  N := Length (Buf);
  SetLength (Result, 4 + (N div 3 + 1) * 4);
  Result[1] := #$A0;          // priority command: TX
  Result[2] := #$40;          // start of frame
  L := 2;
  I := 1;
  while (I <= N) do begin
    G := N - I + 1;
    B0 := Ord (Buf[I]);
    if (G >= 2) then B1 := Ord (Buf[I + 1]) else B1 := 0;
    if (G >= 3) then B2 := Ord (Buf[I + 2]) else B2 := 0;
    Result[L + 1] := Chr (B0 and $3F);
    Result[L + 2] := Chr (((B0 shr 6) shl 4) or (B1 and $0F));
    Inc (L, 2);
    if (G >= 2) then begin
      Result[L + 1] := Chr (((B1 shr 4) shl 2) or (B2 and $03));
      Inc (L);
    end;
    if (G >= 3) then begin
      Result[L + 1] := Chr (B2 shr 2);
      Inc (L);
    end;
    Inc (I, 3);
  end;
  Result[L + 1] := #$40;      // end of frame
  SetLength (Result, L + 1);
end;


procedure   TSixpackDevice.ProtocolSend (aOutbox: TStrings);
var
  N: Integer;
  S: String;
begin
  S := '';
  for N := 0 to aOutbox.Count - 1 do S := S + Encode (aOutbox[N]);
  if (FRun.FullDuplex) then begin
    WritePort (SixLedTx + S + SixLedIdle);
  end else begin
    if (FQueue = '') then FNextTry := GetTickCount;
    FQueue := FQueue + S;
    // While the channel is busy, T1 adds repetitions of frames already waiting: drop the
    // oldest frames (each starts with the TX priority byte, which the coded data never has).
    while (Length (FQueue) > SixMaxQueue) do begin
      N := Pos (#$A0, Copy (FQueue, 2, MaxInt));
      if (N = 0) then break;
      Delete (FQueue, 1, N);
    end;
  end;
end;


function    TSixpackDevice.ProtocolService (aNow: Cardinal): Cardinal;
var
  Limit, T: Cardinal;
begin
  // keep in step with the TNC
  if (FInSync) then Limit := SixSyncTimeout else Limit := SixResyncTimeout;
  if (aNow - FLastSync >= Limit) then begin
    if (FInSync) then DebOut (self, 'ProtocolService', '6PACK: TNC antwortet nicht, Resync');
    Resync;
    FLastSync := aNow;
    Limit := SixResyncTimeout;
  end;
  Result := Limit - (aNow - FLastSync);

  // channel access: p-persistence while the TNC reports no DCD
  if (FQueue <> '') then begin
    if (Integer (aNow - FNextTry) >= 0) then begin
      // p = (P + 1) / 256 as in KISS; P = 0 must still send
      if ((FStatus1 and $08) = 0) and (Random (256) <= FRun.Persistence) then begin
        WritePort (SixLedTx + FQueue + SixLedIdle);
        FQueue := '';
      end else begin
        FNextTry := aNow + Cardinal ((FRun.SlotTime + 1) * 10);
      end;
    end;
    if (FQueue <> '') then begin
      T := FNextTry - aNow;
      if (Integer (T) < 0) then T := 0;
      if (T < Result) then Result := T;
    end;
  end;

  // status (outside every lock: SetStatus waits for the main thread)
  if (FInSync <> FShownSync) then begin
    FShownSync := FInSync;
    if (FInSync) then SetStatus (gs_ready, FReadyText) else SetStatus (gs_init, Format ('%s - %s', [FRun.Port, STncNoAnswer]));
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


initialization

  RegisterDevice (TKissDevice);
  RegisterDevice (TSixpackDevice);

end.

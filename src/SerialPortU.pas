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


unit SerialPortU;

// A serial port for a device thread that waits on events: a read is always pending, and its
// event is signalled when bytes have arrived. Binary, 8N1, no software handshake.
//
// The port name is "COMn"; a name that starts with "\\" is opened as it is (a named pipe,
// for instance), without the settings of a serial port.


interface


uses
  Windows, SysUtils, Classes;


type

  TSerialPort = class
  private
    FHandle: THandle;
    FReadOv: TOverlapped;
    FWriteOv: TOverlapped;
    FReadBuf: array[0..4095] of Char;
    FReadPending: Boolean;
    FLastError: String;
    FLastErrorCode: DWord;
    procedure   Fail (const aWhat: String);
  public
    constructor Create;
    destructor  Destroy; override;
    // False: LastError says why.
    function    Open (const aPort: String; aBaudrate: Integer; aRtsCts: Boolean): Boolean;
    procedure   Close;
    function    Opened: Boolean;
    // Appends the bytes that have arrived to aData. False when the port has failed.
    function    Read (var aData: String): Boolean;
    // Writes all bytes (waits until they have been handed to the port). False when the port
    // has failed or the write timed out.
    function    Write (const aData: String): Boolean;
    // Signalled when bytes may have arrived (or the pending read has ended otherwise).
    function    Event: THandle;
    // After Read or Write failed: whether the port has gone (USB adapter pulled, Bluetooth
    // link lost, the other end of a pipe closed), as Paxon NT tells it. Timeouts are not.
    function    Gone: Boolean;
    property    LastError: String read FLastError;
  end;


// The serial ports of this computer ("COM1", ...), sorted by number.
procedure   ListSerialPorts (aList: TStrings);


implementation


uses
  Registry;


const
  // a write that does not finish in this time fails (hardware handshake stuck)
  WriteTimeout = 10000;
  // Windows errors of a port whose device is no longer there: access denied, bad command, gen
  // failure, broken pipe, pipe not connected, no such device, operation aborted, device not
  // connected
  GoneErrors: array[0..7] of DWord = (5, 22, 31, 109, 233, 433, 995, 1167);


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    ComNumber (const S: String): Integer;
begin
  if (CompareText (Copy (S, 1, 3), 'COM') = 0) then Result := StrToIntDef (Copy (S, 4, MaxInt), MaxInt) else Result := MaxInt;
end;


function    CompareComPorts (List: TStringList; Index1, Index2: Integer): Integer;
var
  A, B: Integer;
begin
  A := ComNumber (List[Index1]);
  B := ComNumber (List[Index2]);
  if (A < B) then Result := -1 else if (A > B) then Result := 1 else Result := CompareText (List[Index1], List[Index2]);
end;


procedure   ListSerialPorts (aList: TStrings);
var
  Registry: TRegistry;
  Names, Ports: TStringList;
  N: Integer;
  S: String;
begin
  Names := TStringList.Create;
  Ports := TStringList.Create;
  try
    Registry := TRegistry.Create (KEY_READ);
    try
      Registry.RootKey := HKEY_LOCAL_MACHINE;
      if (Registry.OpenKeyReadOnly ('HARDWARE\DEVICEMAP\SERIALCOMM')) then begin
        try
          Registry.GetValueNames (Names);
          for N := 0 to Names.Count - 1 do begin
            try
              S := Trim (Registry.ReadString (Names[N]));
              if (S <> '') and (Ports.IndexOf (S) < 0) then Ports.Add (S);
            except
            end;
          end;
        except
        end;
        Registry.CloseKey;
      end;
    finally
      Registry.Free;
    end;
    Ports.CustomSort (CompareComPorts);
    aList.Assign (Ports);
  finally
    Ports.Free;
    Names.Free;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TSerialPort.Create;
begin
  inherited;
  FHandle := INVALID_HANDLE_VALUE;
  FillChar (FReadOv, SizeOf (FReadOv), 0);
  FillChar (FWriteOv, SizeOf (FWriteOv), 0);
  FReadOv.hEvent := CreateEvent (nil, true, false, nil);
  FWriteOv.hEvent := CreateEvent (nil, true, false, nil);
end;


destructor  TSerialPort.Destroy;
begin
  Close;
  CloseHandle (FReadOv.hEvent);
  CloseHandle (FWriteOv.hEvent);
  inherited;
end;


procedure   TSerialPort.Fail (const aWhat: String);
var
  E: DWord;
begin
  E := GetLastError;
  FLastErrorCode := E;
  FLastError := Format ('%s: %s', [aWhat, SysErrorMessage (E)]);
end;


function    TSerialPort.Gone: Boolean;
var
  N: Integer;
begin
  Result := false;
  for N := Low (GoneErrors) to High (GoneErrors) do begin
    if (FLastErrorCode = GoneErrors[N]) then Result := true;
  end;
end;


function    TSerialPort.Opened: Boolean;
begin
  Result := (FHandle <> INVALID_HANDLE_VALUE);
end;


function    TSerialPort.Event: THandle;
begin
  Result := FReadOv.hEvent;
end;


function    TSerialPort.Open (const aPort: String; aBaudrate: Integer; aRtsCts: Boolean): Boolean;
var
  Path: String;
  DCB: TDCB;
  T: TCommTimeouts;
begin
  Result := false;
  Close;
  FLastError := '';
  FLastErrorCode := 0;

  if (Copy (aPort, 1, 2) = '\\') then Path := aPort else Path := '\\.\' + aPort;
  FHandle := CreateFile (PChar (Path), GENERIC_READ or GENERIC_WRITE, 0, nil, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0);
  if (FHandle = INVALID_HANDLE_VALUE) then begin
    Fail (aPort);
    exit;
  end;

  if (GetFileType (FHandle) = FILE_TYPE_CHAR) then begin

    SetupComm (FHandle, 4096, 4096);

    FillChar (DCB, SizeOf (DCB), 0);
    DCB.DCBlength := SizeOf (DCB);
    if (not GetCommState (FHandle, DCB)) then begin
      Fail (aPort);
      Close;
      exit;
    end;
    DCB.BaudRate := aBaudrate;
    DCB.ByteSize := 8;
    DCB.Parity := NOPARITY;
    DCB.StopBits := ONESTOPBIT;
    DCB.Flags := (1 shl  0)                          // fBinary
              or (0 shl  1)                          // fParity
              or (Ord (aRtsCts) shl 2)               // fOutxCtsFlow
              or (0 shl  3)                          // fOutxDsrFlow
              or (DTR_CONTROL_ENABLE shl 4)          // fDtrControl
              or (0 shl  6)                          // fDsrSensitivity
              or (1 shl  7)                          // fTXContinueOnXoff
              or (0 shl  8)                          // fOutX
              or (0 shl  9)                          // fInX
              or (0 shl 10)                          // fErrorChar
              or (0 shl 11)                          // fNull
              or (0 shl 14);                         // fAbortOnError
    if (aRtsCts) then begin
      DCB.Flags := DCB.Flags or (RTS_CONTROL_HANDSHAKE shl 12);
    end else begin
      DCB.Flags := DCB.Flags or (RTS_CONTROL_ENABLE shl 12);
    end;
    if (not SetCommState (FHandle, DCB)) then begin
      Fail (aPort);
      Close;
      exit;
    end;

    // A read returns as soon as at least one byte has arrived, or after one second without
    // any (it is then started again).
    T.ReadIntervalTimeout := MAXDWORD;
    T.ReadTotalTimeoutMultiplier := MAXDWORD;
    T.ReadTotalTimeoutConstant := 1000;
    T.WriteTotalTimeoutMultiplier := 0;
    T.WriteTotalTimeoutConstant := WriteTimeout;
    if (not SetCommTimeouts (FHandle, T)) then begin
      Fail (aPort);
      Close;
      exit;
    end;

    PurgeComm (FHandle, PURGE_RXCLEAR or PURGE_TXCLEAR);

  end;

  FReadPending := false;
  Result := true;
end;


procedure   TSerialPort.Close;
var
  N: DWord;
begin
  if (FHandle <> INVALID_HANDLE_VALUE) then begin
    CancelIo (FHandle);
    // the cancelled read may still write into FReadOv and FReadBuf until it has ended
    if (FReadPending) then GetOverlappedResult (FHandle, FReadOv, N, true);
    CloseHandle (FHandle);
    FHandle := INVALID_HANDLE_VALUE;
  end;
  FReadPending := false;
  // a thread waiting on the event must not keep waiting for a read that is gone
  SetEvent (FReadOv.hEvent);
end;


function    TSerialPort.Read (var aData: String): Boolean;
var
  N: DWord;
  L, Rounds: Integer;
  E: DWord;
begin
  Result := false;
  if (FHandle = INVALID_HANDLE_VALUE) then exit;

  Rounds := 0;
  while (Rounds < 16) do begin
    Inc (Rounds);

    if (FReadPending) then begin
      if (GetOverlappedResult (FHandle, FReadOv, N, false)) then begin
        FReadPending := false;
      end else begin
        E := GetLastError;
        if (E = ERROR_IO_INCOMPLETE) then break;
        FReadPending := false;
        // cancelled by a write that timed out: start a new read
        if (E = ERROR_OPERATION_ABORTED) then continue;
        Fail ('ReadFile');
        exit;
      end;
    end else begin
      ResetEvent (FReadOv.hEvent);
      if (not ReadFile (FHandle, FReadBuf, SizeOf (FReadBuf), N, @FReadOv)) then begin
        E := GetLastError;
        if (E = ERROR_IO_PENDING) then begin
          FReadPending := true;
          continue;
        end;
        Fail ('ReadFile');
        exit;
      end;
    end;

    // a read has ended with N bytes
    if (N > 0) then begin
      L := Length (aData);
      SetLength (aData, L + Integer (N));
      Move (FReadBuf, aData[L + 1], N);
    end else begin
      // timeout without bytes; the next round starts a new read
    end;
  end;

  // with 16 rounds of data in a row, the event is still set from the last read: the caller
  // comes back at once
  Result := true;
end;


function    TSerialPort.Write (const aData: String): Boolean;
var
  N: DWord;
  E: DWord;
begin
  Result := false;
  if (FHandle = INVALID_HANDLE_VALUE) then exit;
  if (aData = '') then begin
    Result := true;
    exit;
  end;
  ResetEvent (FWriteOv.hEvent);
  if (not WriteFile (FHandle, aData[1], Length (aData), N, @FWriteOv)) then begin
    E := GetLastError;
    if (E <> ERROR_IO_PENDING) then begin
      Fail ('WriteFile');
      exit;
    end;
    if (WaitForSingleObject (FWriteOv.hEvent, WriteTimeout + 2000) <> WAIT_OBJECT_0) then begin
      // also cancels the pending read; Read starts a new one
      CancelIo (FHandle);
      GetOverlappedResult (FHandle, FWriteOv, N, true);
      FLastError := 'WriteFile: Timeout';
      FLastErrorCode := 0;
      exit;
    end;
    if (not GetOverlappedResult (FHandle, FWriteOv, N, false)) then begin
      Fail ('WriteFile');
      exit;
    end;
  end;
  if (Integer (N) <> Length (aData)) then begin
    FLastError := 'WriteFile: Timeout';
    FLastErrorCode := 0;
    exit;
  end;
  Result := true;
end;


end.

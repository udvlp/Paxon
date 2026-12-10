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


unit AxudpSocketU;

// AXUDP: AX.25 frames in UDP datagrams (as ax25ipd, BPQ, XNet, (X)Net and FlexNet nodes
// speak it). Every datagram holds one frame without flags and bit stuffing, followed by its
// frame check sequence (CRC-16 of X.25, low byte first).
//
// The socket signals arriving datagrams with an event (WSAEventSelect), so the device thread
// can wait for it together with its other events instead of polling.


interface


uses
  Windows, SysUtils, WinSock;


type

  TAxudpSocket = class
  private
    FSocket: TSocket;
    FEvent: THandle;
    FRemoteAddr: TSockAddrIn;
    FLocalPort: Integer;
    FRemoteHost: String;
    FRemotePort: Integer;
    FLastError: String;
    FRemoteIsName: Boolean;
    FResolved: Boolean;
    FForeign: Boolean;
    function    Resolve (const Host: String; var Addr: Longint): Boolean;
  public
    constructor Create;
    destructor  Destroy; override;
    // Resolves the host, binds the local port and arms the event. False: LastError says why.
    // A host name that cannot be resolved (yet) does not fail: the socket opens unresolved
    // (Resolved false, LastError says why) and sends nothing until Reresolve succeeds.
    function    Open (const aRemoteHost: String; aRemotePort, aLocalPort: Integer): Boolean;
    procedure   Close;
    function    Opened: Boolean;
    // Resolves the remote host again (dynamic addresses); keeps the old address on failure.
    // Also the first resolution of a host not resolved by Open.
    function    Reresolve: Boolean;
    // True once after a datagram from another address than the remote station's has arrived:
    // the remote station may have a new address.
    function    TakeForeign: Boolean;
    // Sends one frame (without FCS; it is appended here).
    function    Send (const Frame: String): Boolean;
    // Sends an empty datagram. It keeps the port mapping of a NAT router open; the remote
    // station discards it as too short.
    function    SendKeepalive: Boolean;
    // Reads one datagram. Returns false when none is waiting any more. Frame holds the frame
    // of the remote station; it is empty when the datagram was discarded (another sender, too
    // short, or a wrong FCS: BadFcs). Returning for every datagram lets the caller limit how
    // many it reads in a row. Resets the event before reading, so that a datagram arriving
    // meanwhile signals it again.
    function    Receive (var Frame: String; var BadFcs: Boolean): Boolean;
    // Signalled while datagrams are waiting.
    property    Event: THandle read FEvent;
    property    LastError: String read FLastError;
    property    RemoteHost: String read FRemoteHost;
    property    RemotePort: Integer read FRemotePort;
    property    LocalPort: Integer read FLocalPort;
    // The remote host is a name, not a numeric address; its address can change.
    property    RemoteIsName: Boolean read FRemoteIsName;
    // The remote host has an address; false while a name could not be resolved yet.
    property    Resolved: Boolean read FResolved;
  end;


function    AxFcs (const S: String; Start, Len: Integer): Word;


implementation


const
  FD_READ_BIT = 0;
  FD_READ = 1 shl FD_READ_BIT;


function    WSAEventSelect (s: TSocket; hEventObject: THandle; lNetworkEvents: Longint): Integer; stdcall;
            external 'ws2_32.dll' name 'WSAEventSelect';


var
  FcsTable: array[Byte] of Word;
  WsaStarted: Boolean;
  WsaLock: TRTLCriticalSection;


procedure   InitFcsTable;
var
  N, B: Integer;
  C: Word;
begin
  for N := 0 to 255 do begin
    C := N;
    for B := 1 to 8 do begin
      if ((C and 1) <> 0) then C := (C shr 1) xor $8408 else C := C shr 1;
    end;
    FcsTable[N] := C;
  end;
end;


function    AxFcs (const S: String; Start, Len: Integer): Word;
var
  N: Integer;
  C: Word;
begin
  C := $FFFF;
  for N := Start to Start + Len - 1 do begin
    C := (C shr 8) xor FcsTable[(C xor Byte (S[N])) and $FF];
  end;
  Result := C xor $FFFF;
end;


function    StartWsa: Boolean;
var
  D: TWSAData;
begin
  EnterCriticalSection (WsaLock);
  try
    if (not WsaStarted) then WsaStarted := (WSAStartup ($0202, D) = 0);
    Result := WsaStarted;
  finally
    LeaveCriticalSection (WsaLock);
  end;
end;


function    WsaErrorText (Code: Integer): String;
begin
  Result := SysErrorMessage (Code);
  if (Result = '') then Result := Format ('Winsock-Fehler %d', [Code]);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TAxudpSocket.Create;
begin
  inherited;
  FSocket := INVALID_SOCKET;
  FEvent := CreateEvent (nil, true, false, nil);
end;


destructor  TAxudpSocket.Destroy;
begin
  Close;
  if (FEvent <> 0) then CloseHandle (FEvent);
  inherited;
end;


function    TAxudpSocket.Resolve (const Host: String; var Addr: Longint): Boolean;
var
  A: Longint;
  H: PHostEnt;
begin
  Result := false;
  if (Host = '') then begin
    FLastError := 'Keine Adresse angegeben';
    exit;
  end;
  A := inet_addr (PChar (Host));
  if (A = Longint (INADDR_NONE)) then begin
    H := gethostbyname (PChar (Host));
    if (H = nil) or (H^.h_addr_list = nil) or (H^.h_addr_list^ = nil) then begin
      FLastError := Format ('Adresse %s nicht gefunden', [Host]);
      exit;
    end;
    A := PLongint (H^.h_addr_list^)^;
  end;
  Addr := A;
  Result := true;
end;


function    TAxudpSocket.Open (const aRemoteHost: String; aRemotePort, aLocalPort: Integer): Boolean;
var
  A: Longint;
  L: TSockAddrIn;
begin
  Close;
  Result := false;
  FRemoteHost := aRemoteHost;
  FRemotePort := aRemotePort;
  FLocalPort := aLocalPort;

  if (not StartWsa) then begin
    FLastError := 'Winsock nicht verf'#$FC'gbar';
    exit;
  end;

  FRemoteIsName := (inet_addr (PChar (aRemoteHost)) = Longint (INADDR_NONE));
  FResolved := Resolve (aRemoteHost, A);
  if (not FResolved) then begin
    // a name may become resolvable later (network not up yet, dynamic DNS)
    if (not FRemoteIsName) or (aRemoteHost = '') then exit;
    A := 0;
  end;
  FForeign := false;

  FillChar (FRemoteAddr, SizeOf (FRemoteAddr), 0);
  FRemoteAddr.sin_family := AF_INET;
  FRemoteAddr.sin_port := htons (aRemotePort);
  FRemoteAddr.sin_addr.S_addr := A;

  FSocket := socket (AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if (FSocket = INVALID_SOCKET) then begin
    FLastError := WsaErrorText (WSAGetLastError);
    exit;
  end;

  FillChar (L, SizeOf (L), 0);
  L.sin_family := AF_INET;
  L.sin_port := htons (aLocalPort);
  L.sin_addr.S_addr := INADDR_ANY;
  if (bind (FSocket, L, SizeOf (L)) <> 0) then begin
    FLastError := Format ('UDP-Port %d: %s', [aLocalPort, WsaErrorText (WSAGetLastError)]);
    Close;
    exit;
  end;

  // makes the socket non-blocking as well
  ResetEvent (FEvent);
  if (WSAEventSelect (FSocket, FEvent, FD_READ) <> 0) then begin
    FLastError := WsaErrorText (WSAGetLastError);
    Close;
    exit;
  end;

  // without an address LastError tells why
  if (FResolved) then FLastError := '';
  Result := true;
end;


procedure   TAxudpSocket.Close;
begin
  if (FSocket <> INVALID_SOCKET) then begin
    WSAEventSelect (FSocket, 0, 0);
    closesocket (FSocket);
    FSocket := INVALID_SOCKET;
  end;
  if (FEvent <> 0) then ResetEvent (FEvent);
end;


function    TAxudpSocket.Opened: Boolean;
begin
  Result := (FSocket <> INVALID_SOCKET);
end;


function    TAxudpSocket.Reresolve: Boolean;
var
  A: Longint;
begin
  Result := Resolve (FRemoteHost, A);
  if (Result) then begin
    FRemoteAddr.sin_addr.S_addr := A;
    FResolved := true;
  end;
end;


function    TAxudpSocket.TakeForeign: Boolean;
begin
  Result := FForeign;
  FForeign := false;
end;


function    TAxudpSocket.Send (const Frame: String): Boolean;
var
  S: String;
  C: Word;
begin
  Result := false;
  if (FSocket = INVALID_SOCKET) or (not FResolved) or (Frame = '') then exit;
  C := AxFcs (Frame, 1, Length (Frame));
  S := Frame + Chr (C and $FF) + Chr (C shr 8);
  Result := (sendto (FSocket, S[1], Length (S), 0, TSockAddr (FRemoteAddr), SizeOf (FRemoteAddr)) = Length (S));
end;


function    TAxudpSocket.SendKeepalive: Boolean;
var
  Dummy: Char;
begin
  Result := false;
  if (FSocket = INVALID_SOCKET) or (not FResolved) then exit;
  Dummy := #0;
  Result := (sendto (FSocket, Dummy, 0, 0, TSockAddr (FRemoteAddr), SizeOf (FRemoteAddr)) = 0);
end;


function    TAxudpSocket.Receive (var Frame: String; var BadFcs: Boolean): Boolean;
var
  Buf: array[0..2047] of Char;
  From: TSockAddrIn;
  FromLen, N: Integer;
  C: Word;
begin
  Result := false;
  Frame := '';
  BadFcs := false;
  if (FSocket = INVALID_SOCKET) then exit;
  ResetEvent (FEvent);
  FromLen := SizeOf (From);
  N := recvfrom (FSocket, Buf, SizeOf (Buf), 0, TSockAddr (From), FromLen);
  if (N = SOCKET_ERROR) then begin
    // WSAECONNRESET: an ICMP "port unreachable" of an earlier datagram; there may be more
    Result := (WSAGetLastError = WSAECONNRESET);
    exit;
  end;
  Result := true;
  // only the station that was set up may talk to us
  if (From.sin_addr.S_addr <> FRemoteAddr.sin_addr.S_addr) then begin
    FForeign := true;
    exit;
  end;
  // address fields (at least 14 bytes), control field and FCS
  if (N < 17) then exit;
  SetString (Frame, Buf, N - 2);
  C := AxFcs (Frame, 1, N - 2);
  if (Byte (Buf[N - 2]) <> (C and $FF)) or (Byte (Buf[N - 1]) <> (C shr 8)) then begin
    Frame := '';
    BadFcs := true;
  end;
end;


initialization

  InitFcsTable;
  InitializeCriticalSection (WsaLock);
  WsaStarted := false;

finalization

  if (WsaStarted) then WSACleanup;
  DeleteCriticalSection (WsaLock);

end.

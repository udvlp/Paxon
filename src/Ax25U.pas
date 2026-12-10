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


unit Ax25U;

// AX.25 layer 2 with the behaviour of TheFirmware 2.7b: the same state tables, timers T1, T2
// and T3, round trip measurement, poll with an I frame, frame collector after a single lost
// frame, own busy and digipeater. The behaviour was reimplemented from its description; no
// code of TheFirmware was taken over.
//
// The engine is pure logic. It neither reads the clock nor sends itself: Advance passes the
// elapsed time, Input passes a received frame (without FCS), and the frames to send and the
// events for the host wait in TakeOutbox and TakeEvents. The caller serialises all calls
// (Lock/Unlock).
//
// Deviations from TheFirmware:
// * An incoming SABM is not answered at once: ae_incoming asks the host, which answers with
//   Accept or Refuse (Paxon decides about incoming connects itself).
// * Incoming links start with T1 = 2 x F instead of the last outgoing value.
// * An FRMR repeated after T1 goes to the station of the link as a response.
// * A SABME to an own call is answered with FRMR, so that AX.25 2.2 stations fall back to
//   SABM at once.
// * An I frame with a too long information field gets an FRMR with Y set ($04), as in AX.25.
// * A SABM in information transfer is a link reset also when the other station has sent only
//   S frames on the link, not only after an I frame from it.
// * A DISC in the disconnected state is always answered with DM (final = its poll).
// * DAMA is not supported; the monitor only shows the marker.
// * In own busy at most 64 received I frames are kept; further ones are not acknowledged and
//   answered with RNR.
// * SendData refuses data once the DISC has been sent.
// * A disconnect requested after the data (Disconnect without aNow) survives a link reset:
//   the data waiting to be sent is dropped with the reset and the DISC follows.
// * Frames with an invalid call in an address field (other characters than A-Z and 0-9) are
//   only monitored.


interface


uses
  SysUtils, Classes, SyncObjs;


const

  AxMaxDigis = 8;
  AxMaxInfo = 256;
  AxInfinite = Cardinal ($FFFFFFFF);

  // frame kinds; 1..10 are the FT_* values of the monitor (ChannelsU)
  AX_I = 1;
  AX_RR = 2;
  AX_RNR = 3;
  AX_REJ = 4;
  AX_SABM = 5;
  AX_DISC = 6;
  AX_DM = 7;
  AX_UA = 8;
  AX_FRMR = 9;
  AX_UI = 10;
  AX_SREJ = 11;
  AX_SABME = 12;
  AX_OTHER = 13;

  // link states, numbered as in TheFirmware
  ST_DSCED = 0;   // disconnected
  ST_LKSUP = 1;   // link setup
  ST_FRREJ = 2;   // frame reject
  ST_DSCRQ = 3;   // disconnect request
  ST_IXFER = 4;   // information transfer
  ST_RS = 5;      // REJ sent
  ST_WA = 6;      // waiting acknowledge
  ST_DBS = 7;     // device busy
  ST_RBS = 8;     // remote busy
  ST_BBS = 9;     // both busy
  ST_WADBS = 10;  // waiting ack and device busy
  ST_WARBS = 11;  // waiting ack and remote busy
  ST_WABBS = 12;  // waiting ack and both busy
  ST_RSDBS = 13;  // REJ sent and device busy
  ST_RSRBS = 14;  // REJ sent and remote busy
  ST_RSBBS = 15;  // REJ sent and both busy


type

  TAx25Id = record
    Call: String[6];
    Ssid: Byte;
  end;

  TAx25Path = record
    Count: Integer;
    Id: array[0..AxMaxDigis - 1] of TAx25Id;
    Done: array[0..AxMaxDigis - 1] of Boolean;  // H bit: has repeated the frame
  end;

  TAx25Frame = record
    Dest, Src: TAx25Id;
    Via: TAx25Path;
    Kind: Integer;
    Ctl: Byte;        // control field including the P/F bit
    Cmd: Boolean;     // command (V2 only; V1 frames count as responses)
    PF: Boolean;      // poll/final (V2 only)
    V2: Boolean;
    Dama: Boolean;    // DAMA master marker
    NR, NS: Byte;
    Pid: Byte;        // I and UI
    Info: String;
  end;

  TAx25Params = record
    MaxFrame: Integer;  // O: I frames per burst, 1..7
    Irtt: Integer;      // F: initial round trip time in ms
    N2: Integer;        // N: tries, 0 = unlimited
    T2: Integer;        // @T2: delay of the acknowledgement in ms
    T3: Integer;        // @T3: link check in ms, 0 = off
    IPoll: Integer;     // @I: poll with an I frame shorter than this
    Digipeat: Boolean;  // R
    MaxLinks: Integer;  // Y: links at most, incoming SABMs above are refused
    UIPoll: Boolean;    // @U: UI frames with poll bit
  end;

  TAx25Reason = (ar_normal, ar_busy, ar_linkfailure);

  TAx25EventKind = (
    ae_connected,       // CONNECTED to: an outgoing link (or a link set up again) is up
    ae_incoming,        // a SABM waits for Accept or Refuse
    ae_disconnected,    // DISCONNECTED fm (ar_normal), BUSY fm (ar_busy), LINK FAILURE (ar_linkfailure)
    ae_linkreset,       // LINK RESET fm/to (Remote)
    ae_framereject,     // FRAME REJECT fm/to (Remote); Text: the three FRMR bytes
    ae_connectrequest,  // CONNECT REQUEST fm: SABM refused without asking (no free link, V1)
    ae_data,            // received text
    ae_monitor          // received or sent frame (Sent)
  );

  TAx25Event = class
  public
    Kind: TAx25EventKind;
    Handle: Integer;
    Reason: TAx25Reason;
    Remote: Boolean;
    MyCall: String;
    Path: String;       // the other station and the digipeaters towards it
    Text: String;
    Frame: TAx25Frame;
    Sent: Boolean;
  end;

  TAx25LinkInfo = record
    State: Integer;
    Tries: Integer;
    Unack: Integer;     // I frames not yet acknowledged or not yet sent
    T1: Integer;        // current T1 value in ms
    MaxFrame: Integer;
  end;

  TAx25ConnectResult = (cr_ok, cr_exists, cr_badcall);

  TAx25Link = class
  public
    Handle: Integer;
    State: Integer;
    Pending: Boolean;       // incoming SABM, not yet answered
    PendingPF: Boolean;
    My, Peer: TAx25Id;
    Via: TAx25Path;         // towards the other station
    VS, VR, VA: Integer;
    LtxdNR, OldVS, RttNR, XpctVR, LastVR, Colled: Integer;
    Flags: Integer;
    T1, T2, T3: Integer;    // remaining ms, 0 = off
    Rtt, Srtt, Irtt, It1: Integer;
    Tries, N2, K: Integer;
    RSType: Byte;           // response to send when T2 expires
    Frmr: array[0..2] of Byte;
    SendList: TStringList;  // I frames: the unacknowledged ones first, then the unsent
    RcvdList: TStringList;  // received, not yet passed to the host
    CollList: TStringList;  // frame collector
    HostRoom: Integer;      // frames the host still takes
    constructor Create;
    destructor  Destroy; override;
  end;

  TAx25Engine = class
  private
    FLock: TCriticalSection;
    FLinks: TList;
    FEvents: TList;
    FOutbox: TStringList;
    FOwn: array of TAx25Id;
    FParams: TAx25Params;
    FNextHandle: Integer;
    FMonitoring: Boolean;
    FRx: TAx25Frame;        // the frame being processed
    FInRx: Boolean;
    function    NewEvent (aKind: TAx25EventKind; L: TAx25Link): TAx25Event;
    procedure   EventLink (aKind: TAx25EventKind; L: TAx25Link);
    procedure   EventReason (L: TAx25Link; aReason: TAx25Reason);
    procedure   EventMonitor (const F: TAx25Frame; aSent: Boolean);
    function    IsOwn (const A: TAx25Id): Boolean;
    function    IsLinkCall (const A: TAx25Id): Boolean;
    function    FindLink (const aMy, aPeer: TAx25Id): TAx25Link;
    function    LinkByHandle (aHandle: Integer): TAx25Link;
    function    ActiveLinks: Integer;
    procedure   Purge;
    procedure   InitLink (L: TAx25Link);
    procedure   Emit (const F: TAx25Frame);
    procedure   LinkFrame (var F: TAx25Frame; L: TAx25Link; aCmd, aPF: Boolean; aCtl: Byte);
    procedure   ReplyFrame (var F: TAx25Frame; L: TAx25Link; aCtl: Byte);
    procedure   SetT1 (L: TAx25Link);
    procedure   ClrT1 (L: TAx25Link);
    procedure   SetT2 (L: TAx25Link; aType: Byte);
    procedure   ClrT2 (L: TAx25Link);
    procedure   SetT3 (L: TAx25Link);
    procedure   SetISrtt (L: TAx25Link);
    procedure   ClrRtt (L: TAx25Link);
    procedure   ResLnk (L: TAx25Link);
    procedure   ClrLnk (L: TAx25Link);
    procedure   ResetData (L: TAx25Link);
    procedure   MClrLk (L: TAx25Link);
    procedure   Disc (L: TAx25Link);
    procedure   SendS (L: TAx25Link; aType: Byte; aCommand: Boolean);
    procedure   SendReplyU (L: TAx25Link; aCtl: Byte);
    procedure   SendCommandU (L: TAx25Link; aCtl: Byte);
    procedure   SendFrmr (L: TAx25Link);
    procedure   SdFrmr (L: TAx25Link; aZyxw: Byte);
    procedure   Sdi (L: TAx25Link; aMax: Integer);
    procedure   Sdoi (L: TAx25Link);
    procedure   SdiPoll (L: TAx25Link);
    function    SrxdNR (L: TAx25Link): Boolean;
    function    IsNxtI (L: TAx25Link): Integer;
    procedure   Deliver (L: TAx25Link; aAll: Boolean);
    procedure   Stma (L: TAx25Link; const A; const S);
    procedure   DoAction (L: TAx25Link; A: Integer);
    function    Digipeat (const Raw: String; const F: TAx25Frame): Boolean;
    procedure   Receive (L: TAx25Link);
    procedure   ReceiveU (L: TAx25Link; St: Integer);
  public
    constructor Create;
    destructor  Destroy; override;
    procedure   Lock;
    procedure   Unlock;
    procedure   SetParams (const aParams: TAx25Params);
    property    Params: TAx25Params read FParams;
    // own calls with SSID ("DG1FAZ-3"): incoming connects, digipeater
    procedure   SetOwnCalls (aCalls: TStrings);
    property    Monitoring: Boolean read FMonitoring write FMonitoring;
    // C: sets up a link from aMyCall to aPath ("CALL DIGI DIGI")
    function    Connect (const aMyCall, aPath: String; var aHandle: Integer): TAx25ConnectResult;
    function    LinkExists (const aMyCall, aCall: String): Boolean;
    // D: the first call ends the link after the data, the second (or aNow) at once
    procedure   Disconnect (aHandle: Integer; aNow: Boolean = false);
    // ends the link at once and without waiting for an answer
    procedure   Kill (aHandle: Integer);
    procedure   KillAll;
    procedure   Accept (aHandle: Integer);
    procedure   Refuse (aHandle: Integer; aSendDm: Boolean);
    function    SendData (aHandle: Integer; const aData: String): Boolean;
    procedure   SetHostRoom (aHandle, aRoom: Integer);
    function    SendUI (const aMyCall, aPath, aText: String): Boolean;
    function    LinkInfo (aHandle: Integer; var Info: TAx25LinkInfo): Boolean;
    // A link across a restart of the program. ExportLink writes what the link shares with the
    // other station: calls, path, sequence numbers, the I frames not yet acknowledged or not
    // yet sent, and received ones not yet passed to the host. Only a link in information
    // transfer that is not being cleared.
    function    ExportLink (aHandle: Integer; aValues: TStrings): Boolean;
    // Sets up an exported link again under aHandle and asks the other station for its state
    // at once (RR command with poll, as after T1). False: invalid values or the link exists.
    function    ImportLink (aHandle: Integer; aValues: TStrings): Boolean;
    // Removes the link without a frame and without an event
    procedure   Forget (aHandle: Integer);
    // a received frame without FCS
    procedure   Input (const Raw: String);
    // timers
    procedure   Advance (aElapsed: Cardinal);
    // sends I frames, passes received data to the host, own busy
    procedure   Process;
    // ms until the next timer expires; AxInfinite if none runs
    function    NextTimeout: Cardinal;
    procedure   TakeOutbox (aList: TStrings);
    procedure   TakeEvents (aList: TList);
    function    HasOutput: Boolean;
  end;


function    IdToStr (const A: TAx25Id): String;
// "DG1FAZ-3" (case and surrounding blanks ignored); the SSID is "-0" .. "-15", decimal without
// leading zeros
function    StrToId (const S: String; var A: TAx25Id): Boolean;
function    SameId (const A, B: TAx25Id): Boolean;
// The words of S with SSIDs as older versions took them (Val: "-$F", "-+3", "--0", "-03")
// written as StrToId takes them ("-15", "-3", "-0"); everything else stays as it is. For
// settings written by older versions.
function    NormalizeLegacySsids (const S: String): String;
// "CALL DIGI DIGI", also with commas, "VIA" or "V"
function    ParsePath (const S: String; var Dest: TAx25Id; var Via: TAx25Path): Boolean;
// the digipeaters separated by blanks; aMarks: a star after the last one that has repeated
function    ViaToStr (const Via: TAx25Path; aMarks: Boolean): String;
function    EncodeFrame (const F: TAx25Frame): String;
function    DecodeFrame (const S: String; var F: TAx25Frame): Boolean;
function    DefaultAx25Params: TAx25Params;


implementation


const

  CTL_RR = $01;
  CTL_RNR = $05;
  CTL_REJ = $09;
  CTL_SABM = $2F;
  CTL_SABME = $6F;
  CTL_DISC = $43;
  CTL_DM = $0F;
  CTL_UA = $63;
  CTL_FRMR = $87;
  CTL_UI = $03;
  CTL_PF = $10;

  PID_TEXT = $F0;

  LF_FIRCVD = $01;  // an I frame has been received on this link
  LF_DIRTY = $02;   // T1 expired: the running round trip measurement is invalid
  LF_MAXF1 = $04;   // after REJ: one I frame at a time
  LF_BUSY = $08;    // own busy
  LF_DSLE = $10;    // disconnect when everything has been sent
  LF_PEERUP = $20;  // an I or S frame came in information transfer: the other station has the
                    // UA, a SABM from it is a link reset and not a repeated SABM

  A3 = 2;           // T1 = A3 x SRTT
  RTT_MIN = 100;
  RTT_MAX = 40950;
  // received I frames a link keeps for a host that takes nothing; further ones are not taken
  // (and answered with RNR)
  RCVD_MAX = 64;

  // actions of the state tables
  aNull = 0;
  aDM = 1;          // DM response
  aUA = 2;          // UA response
  aFRMR = 3;        // FRMR again
  aRRr = 4;         // RR response
  aRNRr = 5;        // RNR response
  aREJr = 6;        // REJ response
  aT2RR = 7;        // RR response after T2
  aT2RNR = 8;       // RNR response after T2
  aT2REJ = 9;       // REJ response after T2
  aRRc = 10;        // RR command with poll
  aRNRc = 11;       // RNR command with poll
  aSABM = 12;
  aDISC = 13;
  aIPoll = 14;      // poll with an I frame or RR command


type
  TActRow = array[0..15] of Byte;
  TStRow = array[0..15] of Byte;


const

  NoActs: TActRow = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);

  // I frame with poll; RR, REJ and RNR commands with poll
  PollActs: TActRow = (aDM, aNull, aFRMR, aDM, aRRr, aRRr, aRRr, aRNRr, aRRr, aRNRr, aRNRr, aRRr, aRNRr, aRNRr, aRRr, aRNRr);
  // I frame without poll
  stbl01A: TActRow = (aNull, aNull, aNull, aNull, aT2RR, aT2RR, aT2RR, aT2RNR, aT2RR, aT2RNR, aT2RNR, aT2RR, aT2RNR, aT2RNR,
                      aT2RR, aT2RNR);
  stbl00S: TStRow = (0, 1, 2, 3, 4, 4, 6, 7, 8, 9, 10, 11, 12, 13, 8, 15);
  // RR or REJ: command (with poll: PollActs), response without final
  stbl02S: TStRow = (0, 1, 2, 3, 4, 5, 6, 7, 4, 7, 10, 6, 10, 13, 5, 13);
  // RR or REJ response with final
  stbl10S: TStRow = (0, 1, 2, 3, 4, 5, 4, 7, 4, 7, 7, 4, 7, 13, 5, 13);
  // RNR: command (with poll: PollActs), response without final
  stbl06S: TStRow = (0, 1, 2, 3, 8, 14, 11, 9, 8, 9, 12, 11, 12, 15, 14, 15);
  // RNR response with final
  stbl14S: TStRow = (0, 1, 2, 3, 8, 14, 8, 9, 8, 9, 9, 8, 9, 15, 14, 15);
  // SABM
  stbl08A: TActRow = (aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA);
  stbl08S: TStRow = (4, 4, 4, 0, 4, 4, 4, 7, 4, 7, 7, 4, 7, 7, 4, 7);
  // DISC
  stbl09A: TActRow = (aDM, aDM, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA, aUA);
  AllZero: TStRow = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  // UA
  stbl16A: TActRow = (aNull, aNull, aNull, aNull, aNull, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM,
                      aSABM, aSABM);
  stbl16S: TStRow = (0, 4, 2, 0, 4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1);
  // FRMR
  stbl18A: TActRow = (aNull, aNull, aSABM, aNull, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM, aSABM,
                      aSABM, aSABM);
  stbl18S: TStRow = (0, 1, 1, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1);
  // own busy begins
  stbl21S: TStRow = (0, 1, 2, 3, 7, 13, 10, 7, 9, 9, 10, 12, 12, 13, 15, 15);
  // own busy ends
  stbl22A: TActRow = (aNull, aNull, aNull, aNull, aNull, aNull, aNull, aRRc, aNull, aRRc, aRRc, aNull, aRRc, aRRc, aNull, aRRc);
  stbl22S: TStRow = (0, 1, 2, 3, 4, 5, 6, 4, 8, 8, 6, 11, 11, 5, 14, 14);
  // T1 expired
  stbl23A: TActRow = (aNull, aSABM, aFRMR, aDISC, aIPoll, aIPoll, aIPoll, aRNRc, aRRc, aRNRc, aRNRc, aRRc, aRNRc, aRNRc,
                      aRRc, aRNRc);
  stbl23S: TStRow = (0, 1, 2, 3, 6, 6, 6, 10, 11, 12, 10, 11, 12, 10, 11, 12);
  // T3 expired
  stbl24A: TActRow = (aNull, aSABM, aFRMR, aDISC, aRRc, aRRc, aNull, aRNRc, aRRc, aRNRc, aNull, aNull, aNull, aRNRc, aRRc,
                      aRNRc);
  // I frame out of sequence, without and with poll
  stbl26A: TActRow = (aNull, aNull, aNull, aNull, aT2REJ, aNull, aNull, aT2RNR, aT2REJ, aT2RNR, aNull, aNull, aNull, aT2RNR,
                      aNull, aT2RNR);
  stb26bA: TActRow = (aDM, aNull, aFRMR, aDM, aREJr, aREJr, aREJr, aRNRr, aREJr, aRNRr, aRNRr, aREJr, aRNRr, aRNRr, aREJr,
                      aRNRr);
  stbl26S: TStRow = (0, 1, 2, 3, 5, 5, 6, 7, 14, 9, 10, 11, 12, 13, 14, 15);


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    DefaultAx25Params: TAx25Params;
begin
  with Result do begin
    MaxFrame := 2;
    Irtt := 5000;
    N2 := 10;
    T2 := 1500;
    T3 := 180000;
    IPoll := 60;
    Digipeat := false;
    MaxLinks := 10;
    UIPoll := false;
  end;
end;


// 1 to 6 letters A-Z and digits; DecodeFrame takes the address fields as they come
function    ValidId (const A: TAx25Id): Boolean;
var
  N: Integer;
begin
  Result := false;
  if (Length (A.Call) < 1) or (Length (A.Call) > 6) then exit;
  for N := 1 to Length (A.Call) do begin
    if (not (A.Call[N] in ['A'..'Z', '0'..'9'])) then exit;
  end;
  Result := true;
end;


// "DG1FAZ-3"; characters outside ! .. ~ (of an invalid call received) are shown as "?"
function    IdToStr (const A: TAx25Id): String;
var
  N: Integer;
begin
  Result := A.Call;
  for N := 1 to Length (Result) do begin
    if (not (Result[N] in [#$21..#$7E])) then Result[N] := '?';
  end;
  if (A.Ssid <> 0) then Result := Result + '-' + IntToStr (A.Ssid);
end;


// The SSID "0" .. "15" (decimal, no leading zero, no sign); -1 if S is none
function    ParseSsid (const S: String): Integer;
begin
  Result := -1;
  if (Length (S) < 1) or (Length (S) > 2) then exit;
  if (not (S[1] in ['0'..'9'])) then exit;
  if (Length (S) = 2) then begin
    if (S[1] = '0') or (not (S[2] in ['0'..'9'])) then exit;
    Result := (Ord (S[1]) - Ord ('0')) * 10 + Ord (S[2]) - Ord ('0');
    if (Result > 15) then Result := -1;
  end else begin
    Result := Ord (S[1]) - Ord ('0');
  end;
end;


function    StrToId (const S: String; var A: TAx25Id): Boolean;
var
  T, C: String;
  N, V: Integer;
begin
  Result := false;
  T := UpperCase (Trim (S));
  N := Pos ('-', T);
  if (N > 0) then begin
    C := Copy (T, 1, N - 1);
    V := ParseSsid (Copy (T, N + 1, MaxInt));
    if (V < 0) then exit;
  end else begin
    C := T;
    V := 0;
  end;
  if (Length (C) < 1) or (Length (C) > 6) then exit;
  for N := 1 to Length (C) do begin
    if (not (C[N] in ['A'..'Z', '0'..'9'])) then exit;
  end;
  A.Call := C;
  A.Ssid := V;
  Result := true;
end;


function    SameId (const A, B: TAx25Id): Boolean;
begin
  Result := (A.Ssid = B.Ssid) and (A.Call = B.Call);
end;


function    NormalizeLegacySsids (const S: String): String;

  // the word with its SSID written anew; unchanged if it has none a former version took
  function    Word (const W: String): String;
  var
    N, I, V: Integer;
    T: String;
    Neg, Hex: Boolean;
  begin
    Result := W;
    N := Pos ('-', W);
    if (N <= 1) then exit;
    T := Trim (Copy (W, N + 1, MaxInt));
    Neg := false;
    if (T <> '') and (T[1] in ['-', '+']) then begin
      Neg := (T[1] = '-');
      Delete (T, 1, 1);
    end;
    Hex := (T <> '') and (T[1] = '$');
    if (Hex) then Delete (T, 1, 1);
    if (T = '') then exit;
    V := 0;
    for I := 1 to Length (T) do begin
      if (Hex) and (T[I] in ['0'..'9']) then V := V * 16 + Ord (T[I]) - Ord ('0')
      else if (Hex) and (T[I] in ['A'..'F']) then V := V * 16 + Ord (T[I]) - Ord ('A') + 10
      else if (Hex) and (T[I] in ['a'..'f']) then V := V * 16 + Ord (T[I]) - Ord ('a') + 10
      else if (not Hex) and (T[I] in ['0'..'9']) then V := V * 10 + Ord (T[I]) - Ord ('0')
      else exit;
      if (V > 15) then exit;
    end;
    if (Neg) and (V <> 0) then exit;
    Result := Copy (W, 1, N) + IntToStr (V);
  end;

var
  N, P: Integer;
begin
  Result := '';
  P := 1;
  for N := 1 to Length (S) + 1 do begin
    if (N > Length (S)) or (S[N] = ' ') then begin
      Result := Result + Word (Copy (S, P, N - P));
      if (N <= Length (S)) then Result := Result + ' ';
      P := N + 1;
    end;
  end;
end;


function    ParsePath (const S: String; var Dest: TAx25Id; var Via: TAx25Path): Boolean;
var
  T, W: String;
  N: Integer;
  First: Boolean;
begin
  Result := false;
  Via.Count := 0;
  T := UpperCase (S);
  for N := 1 to Length (T) do begin
    if (T[N] in [',', #9]) then T[N] := ' ';
  end;
  First := true;
  while (true) do begin
    T := TrimLeft (T);
    if (T = '') then break;
    N := Pos (' ', T);
    if (N = 0) then N := Length (T) + 1;
    W := Copy (T, 1, N - 1);
    Delete (T, 1, N);
    if (W = 'VIA') or (W = 'V') then continue;
    if (First) then begin
      if (not StrToId (W, Dest)) then exit;
      First := false;
    end else begin
      if (Via.Count >= AxMaxDigis) then exit;
      if (not StrToId (W, Via.Id[Via.Count])) then exit;
      Via.Done[Via.Count] := false;
      Inc (Via.Count);
    end;
  end;
  Result := not First;
end;


function    ViaToStr (const Via: TAx25Path; aMarks: Boolean): String;
var
  N, M: Integer;
begin
  Result := '';
  M := -1;
  if (aMarks) then begin
    for N := 0 to Via.Count - 1 do begin
      if (Via.Done[N]) then M := N;
    end;
  end;
  for N := 0 to Via.Count - 1 do begin
    if (N > 0) then Result := Result + ' ';
    Result := Result + IdToStr (Via.Id[N]);
    if (N = M) then Result := Result + '*';
  end;
end;


procedure   PutId (var S: String; const A: TAx25Id; aBit7, aLast: Boolean);
var
  N: Integer;
  B: Byte;
begin
  for N := 1 to 6 do begin
    if (N <= Length (A.Call)) then B := Byte (A.Call[N]) else B := Byte (' ');
    S := S + Chr (B shl 1);
  end;
  B := $60 or ((A.Ssid and $0F) shl 1);
  if (aBit7) then B := B or $80;
  if (aLast) then B := B or $01;
  S := S + Chr (B);
end;


procedure   GetId (const S: String; P: Integer; var A: TAx25Id);
var
  N: Integer;
  C: String;
begin
  C := '';
  for N := 0 to 5 do C := C + Chr (Byte (S[P + N]) shr 1);
  A.Call := TrimRight (C);
  A.Ssid := (Byte (S[P + 6]) shr 1) and $0F;
end;


function    EncodeFrame (const F: TAx25Frame): String;
var
  N: Integer;
begin
  Result := '';
  PutId (Result, F.Dest, F.V2 and F.Cmd, false);
  PutId (Result, F.Src, F.V2 and not F.Cmd, F.Via.Count = 0);
  for N := 0 to F.Via.Count - 1 do PutId (Result, F.Via.Id[N], F.Via.Done[N], N = F.Via.Count - 1);
  Result := Result + Chr (F.Ctl);
  if (F.Kind = AX_I) or (F.Kind = AX_UI) then Result := Result + Chr (F.Pid);
  Result := Result + F.Info;
end;


function    CtlKind (aCtl: Byte): Integer;
begin
  if ((aCtl and $01) = 0) then begin
    Result := AX_I;
  end else if ((aCtl and $03) = $01) then begin
    case ((aCtl shr 2) and $03) of
      0: Result := AX_RR;
      1: Result := AX_RNR;
      2: Result := AX_REJ;
      else Result := AX_SREJ;
    end;
  end else begin
    case (aCtl and not CTL_PF) of
      CTL_SABM: Result := AX_SABM;
      CTL_SABME: Result := AX_SABME;
      CTL_DISC: Result := AX_DISC;
      CTL_DM: Result := AX_DM;
      CTL_UA: Result := AX_UA;
      CTL_FRMR: Result := AX_FRMR;
      CTL_UI: Result := AX_UI;
      else Result := AX_OTHER;
    end;
  end;
end;


function    DecodeFrame (const S: String; var F: TAx25Frame): Boolean;
var
  P: Integer;
  B: Byte;
  Last, CD, CS: Boolean;
begin
  Result := false;
  if (Length (S) < 15) then exit;
  if ((Byte (S[7]) and $01) <> 0) then exit;
  GetId (S, 1, F.Dest);
  CD := ((Byte (S[7]) and $80) <> 0);
  GetId (S, 8, F.Src);
  B := Byte (S[14]);
  CS := ((B and $80) <> 0);
  F.Dama := ((B and $20) = 0);
  Last := ((B and $01) <> 0);
  F.Via.Count := 0;
  P := 15;
  while (not Last) do begin
    if (F.Via.Count >= AxMaxDigis) then exit;
    if (P + 7 > Length (S)) then exit;
    GetId (S, P, F.Via.Id[F.Via.Count]);
    B := Byte (S[P + 6]);
    F.Via.Done[F.Via.Count] := ((B and $80) <> 0);
    Last := ((B and $01) <> 0);
    Inc (F.Via.Count);
    Inc (P, 7);
  end;
  if (P > Length (S)) then exit;
  F.Ctl := Byte (S[P]);
  Inc (P);
  F.V2 := (CD <> CS);
  F.Cmd := F.V2 and CD;
  F.PF := F.V2 and ((F.Ctl and CTL_PF) <> 0);
  F.NR := F.Ctl shr 5;
  F.NS := (F.Ctl shr 1) and $07;
  F.Pid := 0;
  F.Kind := CtlKind (F.Ctl);
  if (F.Kind = AX_I) or (F.Kind = AX_UI) then begin
    if (P > Length (S)) then exit;
    F.Pid := Byte (S[P]);
    Inc (P);
  end;
  F.Info := Copy (S, P, MaxInt);
  Result := true;
end;


procedure   ReversePath (const Src: TAx25Path; var Dest: TAx25Path);
var
  N: Integer;
begin
  Dest.Count := Src.Count;
  for N := 0 to Src.Count - 1 do begin
    Dest.Id[N] := Src.Id[Src.Count - 1 - N];
    Dest.Done[N] := false;
  end;
end;


function    SamePath (const A, B: TAx25Path): Boolean;
var
  N: Integer;
begin
  Result := false;
  if (A.Count <> B.Count) then exit;
  for N := 0 to A.Count - 1 do begin
    if (not SameId (A.Id[N], B.Id[N])) then exit;
  end;
  Result := true;
end;


function    LinkPath (L: TAx25Link): String;
begin
  Result := IdToStr (L.Peer);
  if (L.Via.Count > 0) then Result := Result + ' ' + ViaToStr (L.Via, false);
end;


// I frames in ExportLink: hexadecimal, they may contain any byte
function    HexStr (const S: String): String;
const
  Digits: array[0..15] of Char = '0123456789ABCDEF';
var
  N: Integer;
begin
  SetLength (Result, 2 * Length (S));
  for N := 1 to Length (S) do begin
    Result[2 * N - 1] := Digits[Ord (S[N]) shr 4];
    Result[2 * N] := Digits[Ord (S[N]) and $0F];
  end;
end;


function    UnHexStr (const S: String; var R: String): Boolean;
var
  N, V: Integer;
begin
  Result := (Length (S) mod 2 = 0);
  if (not Result) then exit;
  SetLength (R, Length (S) div 2);
  for N := 1 to Length (R) do begin
    Result := TryStrToInt ('$' + Copy (S, 2 * N - 1, 2), V);
    if (not Result) then exit;
    R[N] := Chr (V);
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TAx25Link.Create;
begin
  inherited;
  SendList := TStringList.Create;
  RcvdList := TStringList.Create;
  CollList := TStringList.Create;
  HostRoom := 16;
  XpctVR := 8;
end;


destructor  TAx25Link.Destroy;
begin
  SendList.Free;
  RcvdList.Free;
  CollList.Free;
  inherited;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TAx25Engine.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FLinks := TList.Create;
  FEvents := TList.Create;
  FOutbox := TStringList.Create;
  FParams := DefaultAx25Params;
  FNextHandle := 1;
end;


destructor  TAx25Engine.Destroy;
var
  N: Integer;
begin
  for N := 0 to FLinks.Count - 1 do TAx25Link (FLinks[N]).Free;
  FLinks.Free;
  for N := 0 to FEvents.Count - 1 do TAx25Event (FEvents[N]).Free;
  FEvents.Free;
  FOutbox.Free;
  FLock.Free;
  inherited;
end;


procedure   TAx25Engine.Lock;
begin
  FLock.Enter;
end;


procedure   TAx25Engine.Unlock;
begin
  FLock.Leave;
end;


procedure   TAx25Engine.SetParams (const aParams: TAx25Params);
begin
  FParams := aParams;
  if (FParams.MaxFrame < 1) then FParams.MaxFrame := 1;
  if (FParams.MaxFrame > 7) then FParams.MaxFrame := 7;
  if (FParams.Irtt < 100) then FParams.Irtt := 100;
  if (FParams.N2 < 0) then FParams.N2 := 0;
  if (FParams.T2 < 10) then FParams.T2 := 10;
  if (FParams.T3 < 0) then FParams.T3 := 0;
  if (FParams.IPoll < 0) then FParams.IPoll := 0;
  if (FParams.MaxLinks < 1) then FParams.MaxLinks := 1;
end;


procedure   TAx25Engine.SetOwnCalls (aCalls: TStrings);
var
  N, M: Integer;
  A: TAx25Id;
begin
  SetLength (FOwn, aCalls.Count);
  M := 0;
  for N := 0 to aCalls.Count - 1 do begin
    if (StrToId (aCalls[N], A)) then begin
      FOwn[M] := A;
      Inc (M);
    end;
  end;
  SetLength (FOwn, M);
end;


function    TAx25Engine.NewEvent (aKind: TAx25EventKind; L: TAx25Link): TAx25Event;
begin
  Result := TAx25Event.Create;
  Result.Kind := aKind;
  if (assigned (L)) then begin
    Result.Handle := L.Handle;
    Result.MyCall := IdToStr (L.My);
    Result.Path := LinkPath (L);
  end;
  FEvents.Add (Result);
end;


procedure   TAx25Engine.EventLink (aKind: TAx25EventKind; L: TAx25Link);
begin
  NewEvent (aKind, L);
end;


procedure   TAx25Engine.EventReason (L: TAx25Link; aReason: TAx25Reason);
begin
  NewEvent (ae_disconnected, L).Reason := aReason;
end;


procedure   TAx25Engine.EventMonitor (const F: TAx25Frame; aSent: Boolean);
var
  E: TAx25Event;
begin
  E := NewEvent (ae_monitor, nil);
  E.Frame := F;
  E.Sent := aSent;
end;


function    TAx25Engine.IsOwn (const A: TAx25Id): Boolean;
var
  N: Integer;
begin
  Result := true;
  for N := 0 to High (FOwn) do begin
    if (SameId (FOwn[N], A)) then exit;
  end;
  Result := false;
end;


function    TAx25Engine.IsLinkCall (const A: TAx25Id): Boolean;
var
  N: Integer;
begin
  Result := true;
  for N := 0 to FLinks.Count - 1 do begin
    if (SameId (TAx25Link (FLinks[N]).My, A)) then exit;
  end;
  Result := false;
end;


function    TAx25Engine.FindLink (const aMy, aPeer: TAx25Id): TAx25Link;
var
  N: Integer;
begin
  for N := 0 to FLinks.Count - 1 do begin
    Result := TAx25Link (FLinks[N]);
    if (SameId (Result.My, aMy)) and (SameId (Result.Peer, aPeer)) then exit;
  end;
  Result := nil;
end;


function    TAx25Engine.LinkByHandle (aHandle: Integer): TAx25Link;
var
  N: Integer;
begin
  for N := 0 to FLinks.Count - 1 do begin
    Result := TAx25Link (FLinks[N]);
    if (Result.Handle = aHandle) then exit;
  end;
  Result := nil;
end;


function    TAx25Engine.ActiveLinks: Integer;
begin
  Result := FLinks.Count;
end;


procedure   TAx25Engine.Purge;
var
  N: Integer;
  L: TAx25Link;
begin
  for N := FLinks.Count - 1 downto 0 do begin
    L := TAx25Link (FLinks[N]);
    if (L.State = ST_DSCED) and (not L.Pending) then begin
      FLinks.Delete (N);
      L.Free;
    end;
  end;
end;


procedure   TAx25Engine.InitLink (L: TAx25Link);
begin
  L.Irtt := FParams.Irtt;
  L.K := FParams.MaxFrame;
  L.N2 := FParams.N2;
  L.It1 := A3 * L.Irtt;
  ResLnk (L);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Sending


// Sends a frame built by LinkFrame or ReplyFrame; kind and sequence numbers follow from the
// control field.
procedure   TAx25Engine.Emit (const F: TAx25Frame);
var
  G: TAx25Frame;
begin
  G := F;
  G.Kind := CtlKind (G.Ctl);
  G.NR := G.Ctl shr 5;
  G.NS := (G.Ctl shr 1) and $07;
  FOutbox.Add (EncodeFrame (G));
  if (FMonitoring) then EventMonitor (G, true);
end;


procedure   TAx25Engine.LinkFrame (var F: TAx25Frame; L: TAx25Link; aCmd, aPF: Boolean; aCtl: Byte);
var
  N: Integer;
begin
  F.Dest := L.Peer;
  F.Src := L.My;
  F.Via := L.Via;
  for N := 0 to F.Via.Count - 1 do F.Via.Done[N] := false;
  F.V2 := true;
  F.Cmd := aCmd;
  F.PF := aPF;
  if (aPF) then F.Ctl := aCtl or CTL_PF else F.Ctl := aCtl;
  F.Kind := 0;
  F.Pid := 0;
  F.Dama := false;
  F.Info := '';
end;


// A response to the frame being processed: back on its path, final = its poll. Without a
// received frame: to the station of the link, without final.
procedure   TAx25Engine.ReplyFrame (var F: TAx25Frame; L: TAx25Link; aCtl: Byte);
begin
  if (FInRx) then begin
    F.Dest := FRx.Src;
    F.Src := FRx.Dest;
    ReversePath (FRx.Via, F.Via);
    F.V2 := FRx.V2;
    F.Cmd := false;
    F.PF := FRx.PF;
    if (F.PF) then F.Ctl := aCtl or CTL_PF else F.Ctl := aCtl;
    F.Kind := 0;
    F.Pid := 0;
    F.Dama := false;
    F.Info := '';
  end else begin
    LinkFrame (F, L, false, false, aCtl);
  end;
end;


// Also called when a frame is sent: T1 starts then (in TheFirmware when the frame has left
// the transmitter).
procedure   TAx25Engine.SetT1 (L: TAx25Link);
begin
  L.T1 := L.It1;
  L.T3 := 0;
end;


procedure   TAx25Engine.ClrT1 (L: TAx25Link);
begin
  L.T1 := 0;
  L.Tries := 0;
  SetT3 (L);
end;


procedure   TAx25Engine.SetT2 (L: TAx25Link; aType: Byte);
begin
  L.RSType := aType;
  L.T2 := FParams.T2;
end;


procedure   TAx25Engine.ClrT2 (L: TAx25Link);
begin
  L.RSType := 0;
  L.T2 := 0;
end;


procedure   TAx25Engine.SetT3 (L: TAx25Link);
begin
  L.T3 := FParams.T3;
end;


procedure   TAx25Engine.SetISrtt (L: TAx25Link);
begin
  L.Srtt := (L.Via.Count + 1) * L.Irtt;
  L.It1 := A3 * L.Srtt;
  L.Rtt := 0;
end;


procedure   TAx25Engine.ClrRtt (L: TAx25Link);
begin
  if ((L.Flags and LF_DIRTY) = 0) and (L.Rtt <> 0) then begin
    if (L.Rtt < RTT_MIN) then L.Rtt := RTT_MIN else if (L.Rtt > RTT_MAX) then L.Rtt := RTT_MAX;
    L.Srtt := (10 * L.Srtt + L.Rtt) div 11;
    L.It1 := A3 * L.Srtt;
  end;
  L.Rtt := 0;
  L.Flags := L.Flags and not LF_DIRTY;
end;


procedure   TAx25Engine.ResLnk (L: TAx25Link);
begin
  L.VS := 0;
  L.Rtt := 0;
  L.VR := 0;
  L.LtxdNR := 0;
  L.VA := 0;
  L.Flags := 0;
  L.XpctVR := 8;
  L.Srtt := L.Irtt;
  L.CollList.Clear;
  L.Colled := 0;
  ClrT1 (L);
  ClrT2 (L);
end;


// Clears the link; the state remains until the state table sets it.
procedure   TAx25Engine.ClrLnk (L: TAx25Link);
begin
  ResLnk (L);
  L.RcvdList.Clear;
  L.SendList.Clear;
  L.T3 := 0;
end;


// Link reset (SABM or UA on a connected link): the host ends the connection and starts a
// new one (ae_linkreset). What has been received still goes to the old connection; what waits
// to be sent belongs to it as well and is dropped, as the I frame queue in AX.25 2.2. Own busy
// remains, so that it fits the state the state table sets; Process ends it. A disconnect
// requested after the data (LF_DSLE) remains too: with the data gone Process sends the DISC.
procedure   TAx25Engine.ResetData (L: TAx25Link);
var
  Keep: Integer;
begin
  Deliver (L, true);
  Keep := L.Flags and (LF_BUSY or LF_DSLE);
  ResLnk (L);
  L.Flags := L.Flags or Keep;
  L.SendList.Clear;
end;


procedure   TAx25Engine.MClrLk (L: TAx25Link);
begin
  EventReason (L, ar_normal);
  ClrLnk (L);
end;


procedure   TAx25Engine.Disc (L: TAx25Link);
begin
  ResLnk (L);
  SendCommandU (L, CTL_DISC);
  L.State := ST_DSCRQ;
end;


procedure   TAx25Engine.SendS (L: TAx25Link; aType: Byte; aCommand: Boolean);
var
  F: TAx25Frame;
begin
  ClrT2 (L);
  L.LtxdNR := L.VR;
  if (aCommand) then begin
    LinkFrame (F, L, true, true, (L.VR shl 5) or aType);
    Emit (F);
    SetT1 (L);
  end else begin
    ReplyFrame (F, L, (L.VR shl 5) or aType);
    Emit (F);
  end;
end;


procedure   TAx25Engine.SendReplyU (L: TAx25Link; aCtl: Byte);
var
  F: TAx25Frame;
begin
  ReplyFrame (F, L, aCtl);
  Emit (F);
end;


procedure   TAx25Engine.SendCommandU (L: TAx25Link; aCtl: Byte);
var
  F: TAx25Frame;
begin
  LinkFrame (F, L, true, true, aCtl);
  Emit (F);
  SetT1 (L);
end;


procedure   TAx25Engine.SendFrmr (L: TAx25Link);
var
  F: TAx25Frame;
begin
  ReplyFrame (F, L, CTL_FRMR);
  F.Info := Chr (L.Frmr[0]) + Chr (L.Frmr[1]) + Chr (L.Frmr[2]);
  Emit (F);
  SetT1 (L);
end;


// FRMR for the frame being processed; ZYXW: $01 control field invalid, $03 info field not
// allowed, $04 info field too long, $08 N(R) invalid
procedure   TAx25Engine.SdFrmr (L: TAx25Link; aZyxw: Byte);
var
  E: TAx25Event;
begin
  if (L.State >= ST_IXFER) then begin
    L.Frmr[0] := FRx.Ctl;
    L.Frmr[1] := (L.VR shl 5) or (L.VS shl 1);
    if (not FRx.Cmd) then L.Frmr[1] := L.Frmr[1] or $10;
    L.Frmr[2] := aZyxw;
    L.State := ST_FRREJ;
    ClrT1 (L);
    E := NewEvent (ae_framereject, L);
    E.Remote := false;
    E.Text := Format ('%2.2X %2.2X %2.2X', [L.Frmr[0], L.Frmr[1], L.Frmr[2]]);
    SendFrmr (L);
  end;
end;


// Sends up to aMax I frames from the start of the send list (V(S) = V(A)).
procedure   TAx25Engine.Sdi (L: TAx25Link; aMax: Integer);
var
  N: Integer;
  F: TAx25Frame;
  Ctl: Byte;
  Last: Boolean;
begin
  N := 0;
  while (N < L.SendList.Count) and (N < aMax) do begin
    Ctl := (L.VR shl 5) or (L.VS shl 1);
    L.LtxdNR := L.VR;
    L.VS := (L.VS + 1) and $07;
    Last := (N = aMax - 1) or (N = L.SendList.Count - 1);
    if (Last) and (L.Rtt = 0) then L.RttNR := L.VS;
    LinkFrame (F, L, true, false, Ctl);
    F.Kind := AX_I;
    F.Pid := PID_TEXT;
    F.Info := L.SendList[N];
    Emit (F);
    if (Last) then begin
      SetT1 (L);
      if (L.Rtt = 0) then L.Rtt := 1;
    end;
    ClrT2 (L);
    L.T3 := 0;
    Inc (N);
  end;
end;


// after REJ: the first unacknowledged frame again, then one at a time
procedure   TAx25Engine.Sdoi (L: TAx25Link);
begin
  L.Rtt := 0;
  if (L.VS <> L.VA) then begin
    L.Flags := L.Flags or LF_MAXF1;
    L.OldVS := L.VS;
    L.VS := L.VA;
    Sdi (L, 1);
    L.VS := L.OldVS;
  end;
end;


// T1 expired: a short first I frame with poll instead of RR, if there is one
procedure   TAx25Engine.SdiPoll (L: TAx25Link);
var
  F: TAx25Frame;
begin
  if (L.SendList.Count > 0) and (Length (L.SendList[0]) < FParams.IPoll) and (L.Tries < 3) then begin
    L.LtxdNR := L.VR;
    LinkFrame (F, L, true, true, (L.VR shl 5) or (L.VA shl 1));
    F.Kind := AX_I;
    F.Pid := PID_TEXT;
    F.Info := L.SendList[0];
    Emit (F);
    SetT1 (L);
    ClrT2 (L);
    L.T3 := 0;
  end else begin
    SendS (L, CTL_RR, true);
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Receiving


// Takes over the N(R) of the frame being processed. False: invalid, FRMR sent.
function    TAx25Engine.SrxdNR (L: TAx25Link): Boolean;
var
  Outstd, NewOk: Integer;
begin
  Result := true;
  if (L.State < ST_IXFER) then exit;
  Outstd := (L.VS - L.VA) and $07;
  NewOk := (FRx.NR - L.VA) and $07;
  if (Outstd <> 0) and (NewOk <> 0) then begin
    if (NewOk <= Outstd) then begin
      // The round trip measurement ends when the frame it was started with is acknowledged.
      // TheFirmware compares the other way round (srxdNR: ">= newok"). With that, an
      // acknowledgement reaching beyond that frame (after a repeated frame, when the other
      // station had kept the following ones) lets the measurement run on into the next
      // burst, and one of a part of the burst ends it too early.
      if (NewOk >= ((L.RttNR - L.VA) and $07)) then ClrRtt (L);
      L.VA := FRx.NR;
      ClrT1 (L);
      if (NewOk <> Outstd) then begin
        if ((L.Flags and LF_MAXF1) <> 0) then L.VS := FRx.NR else SetT1 (L);
      end else begin
        L.Flags := L.Flags and not LF_MAXF1;
      end;
      while (NewOk > 0) and (L.SendList.Count > 0) do begin
        L.SendList.Delete (0);
        Dec (NewOk);
      end;
    end else begin
      SdFrmr (L, $08);
      Result := false;
      exit;
    end;
  end;
  if (not FRx.Cmd) and (FRx.PF) then begin
    ClrT1 (L);
    L.Rtt := 0;
    L.Flags := L.Flags and not LF_DIRTY;
    L.VS := L.VA;
  end else if (L.State in [ST_WA, ST_WADBS, ST_WARBS, ST_WABBS]) then begin
    if (L.T1 = 0) then SetT1 (L);
  end;
end;


// The I frame being processed: 1 = the expected one (or no information transfer), 2 = into
// the frame collector, 0 = discard
function    TAx25Engine.IsNxtI (L: TAx25Link): Integer;
var
  Ns: Integer;
begin
  Result := 1;
  if (L.State < ST_IXFER) then exit;
  Ns := FRx.NS;
  if (Ns = L.VR) then begin
    if (((L.LtxdNR + 7) and $07) <> Ns) then begin
      L.VR := (Ns + 1) and $07;
    end else begin
      SdFrmr (L, $01);
      Result := 0;
    end;
    exit;
  end;
  if (FRx.PF) then Stma (L, stb26bA, stbl26S) else Stma (L, stbl26A, stbl26S);
  if (L.Colled = 0) then begin
    // only one frame lost?
    if (Ns = ((L.VR + 1) and $07)) and (Ns <> L.XpctVR) then begin
      Inc (L.Colled);
      L.XpctVR := L.VR;
    end;
  end else if (Ns = L.LastVR) then begin
    Inc (L.Colled);
  end else begin
    Result := 0;
    exit;
  end;
  if (L.Colled <> 0) then begin
    L.LastVR := (Ns + 1) and $07;
    Result := 2;
  end else begin
    Result := 0;
  end;
end;


procedure   TAx25Engine.Deliver (L: TAx25Link; aAll: Boolean);
var
  E: TAx25Event;
begin
  while (L.RcvdList.Count > 0) and ((aAll) or (L.HostRoom > 0)) do begin
    E := NewEvent (ae_data, L);
    E.Text := L.RcvdList[0];
    L.RcvdList.Delete (0);
    Dec (L.HostRoom);
  end;
end;


procedure   TAx25Engine.Stma (L: TAx25Link; const A; const S);
begin
  DoAction (L, TActRow (A)[L.State]);
  L.State := TStRow (S)[L.State];
end;


procedure   TAx25Engine.DoAction (L: TAx25Link; A: Integer);
begin
  case A of
    aDM: SendReplyU (L, CTL_DM);
    aUA: SendReplyU (L, CTL_UA);
    aFRMR: SendFrmr (L);
    aRRr: SendS (L, CTL_RR, false);
    aRNRr: SendS (L, CTL_RNR, false);
    aREJr: SendS (L, CTL_REJ, false);
    aT2RR: SetT2 (L, CTL_RR);
    aT2RNR: SetT2 (L, CTL_RNR);
    aT2REJ: SetT2 (L, CTL_REJ);
    aRRc: SendS (L, CTL_RR, true);
    aRNRc: SendS (L, CTL_RNR, true);
    aSABM: SendCommandU (L, CTL_SABM);
    aDISC: SendCommandU (L, CTL_DISC);
    aIPoll: SdiPoll (L);
  end;
end;


// True: the frame still has to be repeated by a digipeater and is not for us; repeats it if
// we are the next digipeater.
function    TAx25Engine.Digipeat (const Raw: String; const F: TAx25Frame): Boolean;
var
  N, Idx, P: Integer;
  S: String;
  G: TAx25Frame;
begin
  Idx := -1;
  for N := 0 to F.Via.Count - 1 do begin
    if (not F.Via.Done[N]) then begin
      Idx := N;
      break;
    end;
  end;
  Result := (Idx >= 0);
  if (Result) and (FParams.Digipeat) and (IsOwn (F.Via.Id[Idx])) then begin
    S := Raw;
    P := 15 + 7 * Idx + 6;
    S[P] := Chr (Byte (S[P]) or $80);
    FOutbox.Add (S);
    if (FMonitoring) then begin
      G := F;
      G.Via.Done[Idx] := true;
      EventMonitor (G, true);
    end;
  end;
end;


procedure   TAx25Engine.Input (const Raw: String);
var
  F: TAx25Frame;
  L, Temp: TAx25Link;
  N: Integer;
begin
  if (not DecodeFrame (Raw, F)) then exit;
  if (FMonitoring) then EventMonitor (F, false);
  // a call with other characters than A-Z and 0-9 (or blanks inside) is no station: such a
  // frame is only monitored
  if (not ValidId (F.Src)) or (not ValidId (F.Dest)) then exit;
  for N := 0 to F.Via.Count - 1 do begin
    if (not ValidId (F.Via.Id[N])) then exit;
  end;
  if (Digipeat (Raw, F)) then exit;

  FRx := F;
  FInRx := true;
  Temp := nil;
  try
    L := FindLink (F.Dest, F.Src);
    if (assigned (L)) then begin
      // a pending link is answered by Accept or Refuse
      if (not L.Pending) then Receive (L);
    end else if (IsOwn (F.Dest)) then begin
      // a free link block
      Temp := TAx25Link.Create;
      Temp.My := F.Dest;
      Temp.Peer := F.Src;
      ReversePath (F.Via, Temp.Via);
      InitLink (Temp);
      Receive (Temp);
      // a link that became active is in FLinks now
      if (FLinks.IndexOf (Temp) >= 0) then Temp := nil;
    end else if (IsLinkCall (F.Dest)) then begin
      if (F.PF) and (F.Cmd) then begin
        SendReplyU (nil, CTL_DM);
        if (F.Kind = AX_SABM) then NewEvent (ae_connectrequest, nil).Path := IdToStr (F.Src);
      end;
    end;
  finally
    FInRx := false;
    Temp.Free;
  end;
  Purge;
end;


procedure   TAx25Engine.Receive (L: TAx25Link);
var
  St, I, N: Integer;
  Keep: Boolean;
begin
  if (L.T3 <> 0) then SetT3 (L);
  St := L.State;
  if (St >= ST_IXFER) and (FRx.Kind in [AX_I, AX_RR, AX_RNR, AX_REJ]) then L.Flags := L.Flags or LF_PEERUP;

  case FRx.Kind of

    AX_UI: begin
      // a poll on a link in information transfer gets RR or RNR with final; a DM would end
      // the link at the other station
      if (FRx.PF) and (FRx.Cmd) then begin
        if (St >= ST_IXFER) then DoAction (L, PollActs[St]) else SendReplyU (L, CTL_DM);
      end;
    end;

    AX_I: begin
      if (SrxdNR (L)) then begin
        // The host takes nothing and the other station ignores our RNR: nothing more is kept.
        // V(R) stays, so the frame is not acknowledged and comes again after the busy state;
        // the answer is RNR (TheFirmware has no such limit).
        if (St >= ST_IXFER) and (L.RcvdList.Count >= RCVD_MAX) then begin
          if ((L.Flags and LF_BUSY) = 0) then begin
            L.Flags := L.Flags or LF_BUSY;
            Stma (L, NoActs, stbl21S);
          end;
          if (FRx.PF) then SendS (L, CTL_RNR, false) else SetT2 (L, CTL_RNR);
          exit;
        end;
        I := IsNxtI (L);
        if (I <> 0) then begin
          if (Length (FRx.Info) <= AxMaxInfo) then begin
            if (I = 1) then begin
              Keep := (St >= ST_IXFER) and ((L.Flags and LF_DSLE) = 0);
              if (Keep) and (FRx.Pid = PID_TEXT) then begin
                L.RcvdList.Add (FRx.Info);
                L.Flags := L.Flags or LF_FIRCVD;
              end;
              // IsNxtI has counted the collected frames as received: V(R) moves past them
              // whatever their PID, only text goes to the host
              if (L.Colled > 0) then begin
                if (Keep) then begin
                  for N := 0 to L.CollList.Count - 1 do begin
                    if (Integer (L.CollList.Objects[N]) = PID_TEXT) then L.RcvdList.Add (L.CollList[N]);
                  end;
                end;
                L.CollList.Clear;
                L.Colled := 0;
                L.VR := L.LastVR;
              end else if (Keep) and (FRx.Pid = PID_TEXT) then begin
                L.XpctVR := 8;
              end;
            end else begin
              L.CollList.AddObject (FRx.Info, TObject (FRx.Pid));
              exit;
            end;
            if (FRx.PF) then Stma (L, PollActs, stbl00S) else Stma (L, stbl01A, stbl00S);
          end else begin
            SdFrmr (L, $04);
          end;
        end;
      end;
    end;

    AX_RR, AX_RNR, AX_REJ, AX_SREJ: begin
      if (SrxdNR (L)) then begin
        if (FRx.Info = '') then begin
          case FRx.Kind of
            AX_RR, AX_REJ: begin
              if (FRx.Cmd) then begin
                if (FRx.PF) then Stma (L, PollActs, stbl02S) else Stma (L, NoActs, stbl02S);
              end else begin
                if (FRx.PF) then Stma (L, NoActs, stbl10S) else Stma (L, NoActs, stbl02S);
              end;
              if (FRx.Kind = AX_REJ) and (St >= ST_IXFER) then Sdoi (L);
            end;
            AX_RNR: begin
              if (FRx.Cmd) then begin
                if (FRx.PF) then Stma (L, PollActs, stbl06S) else Stma (L, NoActs, stbl06S);
              end else begin
                if (FRx.PF) then Stma (L, NoActs, stbl14S) else Stma (L, NoActs, stbl06S);
              end;
            end;
            else begin
              SdFrmr (L, $01);
            end;
          end;
        end else begin
          SdFrmr (L, $03);
        end;
      end;
    end;

    AX_FRMR: begin
      if (St >= ST_IXFER) or (St = ST_FRREJ) then begin
        for I := 0 to 2 do begin
          if (I < Length (FRx.Info)) then L.Frmr[I] := Byte (FRx.Info[I + 1]) else L.Frmr[I] := 0;
        end;
        with NewEvent (ae_framereject, L) do begin
          Remote := true;
          Text := Format ('%2.2X %2.2X %2.2X', [L.Frmr[0], L.Frmr[1], L.Frmr[2]]);
        end;
      end;
      Stma (L, stbl18A, stbl18S);
    end;

    else begin
      if (FRx.Info = '') then ReceiveU (L, St) else SdFrmr (L, $03);
    end;

  end;
end;


procedure   TAx25Engine.ReceiveU (L: TAx25Link; St: Integer);
var
  V: TAx25Path;
begin
  case FRx.Kind of

    AX_SABM: begin
      case St of
        ST_DSCED: begin
          if (FRx.V2) and (ActiveLinks < FParams.MaxLinks) and (IsOwn (FRx.Dest)) then begin
            // the host decides (Accept, Refuse)
            L.Handle := FNextHandle;
            Inc (FNextHandle);
            L.Pending := true;
            L.PendingPF := FRx.PF;
            FLinks.Add (L);
            EventLink (ae_incoming, L);
          end else begin
            NewEvent (ae_connectrequest, nil).Path := IdToStr (FRx.Src);
            SendReplyU (L, CTL_DM);
          end;
          exit;
        end;
        ST_LKSUP: begin
          // both stations connect at the same time
          ReversePath (FRx.Via, V);
          if (not SamePath (V, L.Via)) or (not FRx.V2) then begin
            EventReason (L, ar_busy);
            ClrLnk (L);
            SendReplyU (L, CTL_DM);
            L.State := ST_DSCED;
            exit;
          end;
          ResLnk (L);
          EventLink (ae_connected, L);
        end;
        ST_DSCRQ: begin
          MClrLk (L);
        end;
        else begin
          // A SABM before the other station has sent anything on the link repeats the
          // connect (the UA got lost): the link stays as it is.
          if ((L.Flags and (LF_FIRCVD or LF_PEERUP)) <> 0) then begin
            ResetData (L);
            ReversePath (FRx.Via, L.Via);
            NewEvent (ae_linkreset, L).Remote := true;
          end;
        end;
      end;
      Stma (L, stbl08A, stbl08S);
    end;

    AX_DISC: begin
      if (St = ST_DSCED) then begin
        SendReplyU (L, CTL_DM);
        exit;
      end;
      if (St = ST_LKSUP) then begin
        EventReason (L, ar_busy);
        ClrLnk (L);
      end else begin
        Deliver (L, true);
        MClrLk (L);
      end;
      Stma (L, stbl09A, AllZero);
    end;

    AX_UA: begin
      if (St < ST_RS) then begin
        if (St = ST_LKSUP) then begin
          ResLnk (L);
          EventLink (ae_connected, L);
        end else if (St = ST_DSCRQ) then begin
          MClrLk (L);
        end;
      end else begin
        ResetData (L);
        NewEvent (ae_linkreset, L).Remote := false;
      end;
      Stma (L, stbl16A, stbl16S);
    end;

    AX_DM: begin
      if (St <> ST_DSCED) then begin
        if (St = ST_LKSUP) then begin
          EventReason (L, ar_busy);
          ClrLnk (L);
        end else begin
          MClrLk (L);
        end;
      end;
      Stma (L, NoActs, AllZero);
    end;

    AX_SABME: begin
      if (St = ST_DSCED) then begin
        // AX.25 2.2 stations fall back to SABM after an FRMR
        if (FRx.Cmd) and (IsOwn (FRx.Dest)) then begin
          L.Frmr[0] := FRx.Ctl;
          L.Frmr[1] := 0;
          L.Frmr[2] := $01;
          SendFrmr (L);
        end;
      end else begin
        SdFrmr (L, $01);
      end;
    end;

    else begin
      SdFrmr (L, $01);
    end;

  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Host side


function    TAx25Engine.Connect (const aMyCall, aPath: String; var aHandle: Integer): TAx25ConnectResult;
var
  My, Peer: TAx25Id;
  Via: TAx25Path;
  L: TAx25Link;
begin
  aHandle := 0;
  if (not StrToId (aMyCall, My)) or (not ParsePath (aPath, Peer, Via)) or (SameId (My, Peer)) then begin
    Result := cr_badcall;
    exit;
  end;
  if (assigned (FindLink (My, Peer))) then begin
    Result := cr_exists;
    exit;
  end;
  L := TAx25Link.Create;
  L.My := My;
  L.Peer := Peer;
  L.Via := Via;
  InitLink (L);
  SetISrtt (L);
  L.Handle := FNextHandle;
  Inc (FNextHandle);
  FLinks.Add (L);
  SendCommandU (L, CTL_SABM);
  L.State := ST_LKSUP;
  aHandle := L.Handle;
  Result := cr_ok;
end;


function    TAx25Engine.LinkExists (const aMyCall, aCall: String): Boolean;
var
  My, Peer: TAx25Id;
begin
  Result := (StrToId (aMyCall, My)) and (StrToId (aCall, Peer)) and (assigned (FindLink (My, Peer)));
end;


procedure   TAx25Engine.Disconnect (aHandle: Integer; aNow: Boolean = false);
var
  L: TAx25Link;
begin
  L := LinkByHandle (aHandle);
  if (not assigned (L)) then exit;
  if (L.Pending) then begin
    L.Pending := false;
  end else begin
    case L.State of
      ST_DSCED: ;
      ST_LKSUP: begin
        SendCommandU (L, CTL_DISC);
        MClrLk (L);
        L.State := ST_DSCED;
      end;
      ST_DSCRQ: begin
        MClrLk (L);
        L.State := ST_DSCED;
      end;
      else begin
        if ((L.Flags and LF_DSLE) <> 0) or (aNow) then begin
          Disc (L);
        end else begin
          L.Flags := L.Flags or LF_DSLE;
          L.RcvdList.Clear;
          if (L.SendList.Count = 0) then Disc (L);
        end;
      end;
    end;
  end;
  Purge;
end;


procedure   TAx25Engine.Kill (aHandle: Integer);
var
  L: TAx25Link;
begin
  L := LinkByHandle (aHandle);
  if (not assigned (L)) then exit;
  if (L.Pending) then begin
    L.Pending := false;
  end else if (L.State <> ST_DSCED) then begin
    if (L.State <> ST_DSCRQ) then SendCommandU (L, CTL_DISC);
    MClrLk (L);
    L.State := ST_DSCED;
  end;
  Purge;
end;


procedure   TAx25Engine.KillAll;
var
  N: Integer;
begin
  for N := FLinks.Count - 1 downto 0 do begin
    if (N < FLinks.Count) then Kill (TAx25Link (FLinks[N]).Handle);
  end;
end;


procedure   TAx25Engine.Accept (aHandle: Integer);
var
  L: TAx25Link;
  F: TAx25Frame;
begin
  L := LinkByHandle (aHandle);
  if (not assigned (L)) or (not L.Pending) then exit;
  L.Pending := false;
  ResLnk (L);
  L.It1 := A3 * L.Irtt;
  LinkFrame (F, L, false, L.PendingPF, CTL_UA);
  Emit (F);
  L.State := ST_IXFER;
end;


procedure   TAx25Engine.Refuse (aHandle: Integer; aSendDm: Boolean);
var
  L: TAx25Link;
  F: TAx25Frame;
begin
  L := LinkByHandle (aHandle);
  if (not assigned (L)) or (not L.Pending) then exit;
  if (aSendDm) then begin
    LinkFrame (F, L, false, L.PendingPF, CTL_DM);
    Emit (F);
  end;
  L.Pending := false;
  L.State := ST_DSCED;
  Purge;
end;


function    TAx25Engine.SendData (aHandle: Integer; const aData: String): Boolean;
var
  L: TAx25Link;
  N: Integer;
begin
  L := LinkByHandle (aHandle);
  Result := (assigned (L)) and (not L.Pending) and (L.State <> ST_DSCED) and (L.State <> ST_DSCRQ)
    and ((L.Flags and LF_DSLE) = 0);
  if (Result) then begin
    N := 1;
    while (N <= Length (aData)) do begin
      L.SendList.Add (Copy (aData, N, AxMaxInfo));
      Inc (N, AxMaxInfo);
    end;
  end;
end;


procedure   TAx25Engine.SetHostRoom (aHandle, aRoom: Integer);
var
  L: TAx25Link;
begin
  L := LinkByHandle (aHandle);
  if (assigned (L)) then L.HostRoom := aRoom;
end;


function    TAx25Engine.SendUI (const aMyCall, aPath, aText: String): Boolean;
var
  F: TAx25Frame;
  N: Integer;
begin
  Result := (StrToId (aMyCall, F.Src)) and (ParsePath (aPath, F.Dest, F.Via));
  if (not Result) then exit;
  F.V2 := true;
  F.Cmd := true;
  F.PF := FParams.UIPoll;
  if (F.PF) then F.Ctl := CTL_UI or CTL_PF else F.Ctl := CTL_UI;
  F.Kind := AX_UI;
  F.Pid := PID_TEXT;
  F.Dama := false;
  N := 1;
  repeat
    F.Info := Copy (aText, N, AxMaxInfo);
    Emit (F);
    Inc (N, AxMaxInfo);
  until (N > Length (aText));
end;


function    TAx25Engine.LinkInfo (aHandle: Integer; var Info: TAx25LinkInfo): Boolean;
var
  L: TAx25Link;
begin
  L := LinkByHandle (aHandle);
  Result := assigned (L);
  if (Result) then begin
    Info.State := L.State;
    Info.Tries := L.Tries;
    Info.Unack := L.SendList.Count;
    Info.T1 := L.It1;
    Info.MaxFrame := L.K;
  end;
end;


function    TAx25Engine.ExportLink (aHandle: Integer; aValues: TStrings): Boolean;
var
  L: TAx25Link;
  N, VS: Integer;
begin
  aValues.Clear;
  L := LinkByHandle (aHandle);
  Result := (assigned (L)) and (not L.Pending) and (L.State >= ST_IXFER) and ((L.Flags and LF_DSLE) = 0);
  if (not Result) then exit;
  // After REJ (one frame at a time) V(S) may stand at the frame to be repeated; the other
  // station may hold the frames up to the old V(S).
  if ((L.Flags and LF_MAXF1) <> 0) then VS := L.OldVS else VS := L.VS;
  if (((VS - L.VA) and $07) > L.SendList.Count) then VS := (L.VA + L.SendList.Count) and $07;
  aValues.Add ('My=' + IdToStr (L.My));
  aValues.Add ('Path=' + LinkPath (L));
  aValues.Add ('VS=' + IntToStr (VS));
  aValues.Add ('VR=' + IntToStr (L.VR));
  aValues.Add ('VA=' + IntToStr (L.VA));
  aValues.Add ('Srtt=' + IntToStr (L.Srtt));
  for N := 0 to L.SendList.Count - 1 do aValues.Add ('S=' + HexStr (L.SendList[N]));
  for N := 0 to L.RcvdList.Count - 1 do aValues.Add ('R=' + HexStr (L.RcvdList[N]));
end;


function    TAx25Engine.ImportLink (aHandle: Integer; aValues: TStrings): Boolean;
var
  L: TAx25Link;
  My, Peer: TAx25Id;
  Via: TAx25Path;
  N, VS, VR, VA, Srtt: Integer;
  S, T: String;
begin
  Result := false;
  if (aHandle <= 0) or (assigned (LinkByHandle (aHandle))) then exit;
  if (not StrToId (aValues.Values['My'], My)) or (not ParsePath (aValues.Values['Path'], Peer, Via)) or
     (SameId (My, Peer)) or (assigned (FindLink (My, Peer))) then exit;
  VS := StrToIntDef (aValues.Values['VS'], -1);
  VR := StrToIntDef (aValues.Values['VR'], -1);
  VA := StrToIntDef (aValues.Values['VA'], -1);
  Srtt := StrToIntDef (aValues.Values['Srtt'], 0);
  if (VS < 0) or (VS > 7) or (VR < 0) or (VR > 7) or (VA < 0) or (VA > 7) then exit;
  L := TAx25Link.Create;
  try
    for N := 0 to aValues.Count - 1 do begin
      S := aValues.Names[N];
      if (S = 'S') or (S = 'R') then begin
        // an I frame without data is valid (and lands in RcvdList as well)
        if (not UnHexStr (Copy (aValues[N], 3, MaxInt), T)) then exit;
        if (S = 'S') then L.SendList.Add (T) else L.RcvdList.Add (T);
      end;
    end;
    if (((VS - VA) and $07) > L.SendList.Count) then exit;
    L.My := My;
    L.Peer := Peer;
    L.Via := Via;
    InitLink (L);
    SetISrtt (L);
    if (Srtt >= RTT_MIN) and (Srtt <= RTT_MAX) then begin
      L.Srtt := Srtt;
      L.It1 := A3 * L.Srtt;
    end;
    L.VS := VS;
    L.VR := VR;
    L.VA := VA;
    L.LtxdNR := VR;
    L.Handle := aHandle;
    if (aHandle >= FNextHandle) then FNextHandle := aHandle + 1;
    FLinks.Add (L);
    // Frames may have been lost while the program was not running: ask, as after T1. The
    // answer acknowledges what has arrived; the rest is sent again.
    L.State := ST_WA;
    L.Flags := L.Flags or LF_DIRTY or LF_PEERUP;
    SendS (L, CTL_RR, true);
    Result := true;
  finally
    if (not Result) then L.Free;
  end;
end;


procedure   TAx25Engine.Forget (aHandle: Integer);
var
  L: TAx25Link;
begin
  L := LinkByHandle (aHandle);
  if (not assigned (L)) then exit;
  FLinks.Remove (L);
  L.Free;
end;


procedure   TAx25Engine.Advance (aElapsed: Cardinal);
var
  N, Dt: Integer;
  L: TAx25Link;
  F: TAx25Frame;
  T: Byte;
begin
  if (aElapsed > 3600000) then Dt := 3600000 else Dt := aElapsed;
  if (Dt = 0) then exit;
  for N := 0 to FLinks.Count - 1 do begin
    L := TAx25Link (FLinks[N]);
    if (L.Pending) or (L.State = ST_DSCED) then continue;

    if (L.T1 <> 0) then begin
      if (L.T1 <= Dt) then begin
        L.T1 := 0;
        L.Flags := L.Flags or LF_DIRTY;
        SetT3 (L);
        Inc (L.Tries);
        if (L.N2 = 0) or (L.Tries < L.N2) then begin
          Stma (L, stbl23A, stbl23S);
        end else begin
          L.Tries := 0;
          SendCommandU (L, CTL_DISC);
          EventReason (L, ar_linkfailure);
          ClrLnk (L);
          L.State := ST_DSCED;
          continue;
        end;
      end else begin
        Dec (L.T1, Dt);
      end;
    end;

    if (L.Rtt <> 0) then Inc (L.Rtt, Dt);

    if (L.RSType <> 0) then begin
      if (L.T2 <= Dt) then begin
        if ((L.Flags and LF_BUSY) <> 0) then T := CTL_RNR else T := L.RSType;
        L.LtxdNR := L.VR;
        LinkFrame (F, L, false, false, (L.VR shl 5) or T);
        Emit (F);
        L.RSType := 0;
        L.T2 := 0;
      end else begin
        Dec (L.T2, Dt);
      end;
    end;

    if (L.T3 <> 0) then begin
      if (L.T3 <= Dt) then begin
        L.T3 := 0;
        // stbl24 has the same new states as stbl23
        Stma (L, stbl24A, stbl23S);
      end else begin
        Dec (L.T3, Dt);
      end;
    end;
  end;
  Purge;
end;


procedure   TAx25Engine.Process;
var
  N: Integer;
  L: TAx25Link;
begin
  for N := 0 to FLinks.Count - 1 do begin
    L := TAx25Link (FLinks[N]);
    if (L.Pending) then continue;
    if (L.State in [ST_IXFER, ST_RS, ST_DBS, ST_RSDBS]) and (L.VS = L.VA) then begin
      if ((L.Flags and LF_MAXF1) = 0) then begin
        Sdi (L, L.K);
      end else begin
        Sdi (L, 1);
        L.VS := L.OldVS;
      end;
    end;
  end;
  for N := 0 to FLinks.Count - 1 do begin
    L := TAx25Link (FLinks[N]);
    if (L.Pending) or (L.State = ST_DSCED) then continue;
    if ((L.Flags and LF_DSLE) <> 0) and (L.SendList.Count = 0) then begin
      Disc (L);
    end else begin
      Deliver (L, false);
      if ((L.Flags and LF_BUSY) = 0) then begin
        if (L.RcvdList.Count > 0) then begin
          L.Flags := L.Flags or LF_BUSY;
          Stma (L, NoActs, stbl21S);
        end;
      end else if (L.RcvdList.Count = 0) then begin
        L.Flags := L.Flags and not LF_BUSY;
        Stma (L, stbl22A, stbl22S);
      end;
    end;
  end;
  Purge;
end;


function    TAx25Engine.NextTimeout: Cardinal;
var
  N: Integer;
  L: TAx25Link;

  procedure   Check (T: Integer);
  begin
    if (T > 0) and (Cardinal (T) < Result) then Result := T;
  end;

begin
  Result := AxInfinite;
  for N := 0 to FLinks.Count - 1 do begin
    L := TAx25Link (FLinks[N]);
    if (L.Pending) or (L.State = ST_DSCED) then continue;
    Check (L.T1);
    if (L.RSType <> 0) then Check (L.T2);
    Check (L.T3);
  end;
end;


procedure   TAx25Engine.TakeOutbox (aList: TStrings);
begin
  aList.AddStrings (FOutbox);
  FOutbox.Clear;
end;


procedure   TAx25Engine.TakeEvents (aList: TList);
var
  N: Integer;
begin
  for N := 0 to FEvents.Count - 1 do aList.Add (FEvents[N]);
  FEvents.Clear;
end;


function    TAx25Engine.HasOutput: Boolean;
begin
  Result := (FOutbox.Count > 0) or (FEvents.Count > 0);
end;


end.

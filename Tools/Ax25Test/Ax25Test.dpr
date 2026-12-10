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


program Ax25Test;

// Tests the AX.25 engine (src/Ax25U.pas): two engines on a simulated channel with a virtual
// clock, delay and frame loss; then two engines over real UDP sockets on the loopback
// interface (src/AxudpSocketU.pas, ports 10193 and 10194). Build in this directory with
// "dcc32 -Q Ax25Test.dpr"; exit code 0 if all tests pass.

{$APPTYPE CONSOLE}


uses
  Windows, SysUtils, Classes,
  Ax25U in '..\..\src\Ax25U.pas',
  AxudpSocketU in '..\..\src\AxudpSocketU.pas';


type

  TSide = class
  public
    Name: String;
    Call: String;
    Engine: TAx25Engine;
    Handle: Integer;
    Connected: Integer;     // ae_connected events
    Incoming: Integer;
    Disconnected: Boolean;
    Reason: TAx25Reason;
    Resets, RejectsFm, RejectsTo, Requests: Integer;
    Received: String;
    ToSend: String;
    SendPos: Integer;
    Room: Integer;          // frames the host takes per step
    Accept: Boolean;
    Sent: Integer;          // frames sent
    constructor Create (const aName, aCall: String);
    destructor  Destroy; override;
  end;

  TPacket = class
  public
    Due: Integer;
    Data: String;
    ToB: Boolean;
  end;


var
  A, B: TSide;
  Channel: TList;
  Now: Integer;
  LossAB, LossBA: Integer;   // percent
  DropA: Integer;            // A's frame with this number from now on (0: the next) gets lost; -1: none
  Delay: Integer;            // ms
  ADown: Boolean;            // A's program does not run: frames to A get lost
  Failed: Integer;


constructor TSide.Create (const aName, aCall: String);
var
  L: TStringList;
begin
  inherited Create;
  Name := aName;
  Call := aCall;
  Engine := TAx25Engine.Create;
  L := TStringList.Create;
  try
    L.Add (aCall);
    Engine.SetOwnCalls (L);
  finally
    L.Free;
  end;
  Room := 1000;
  Accept := true;
end;


destructor  TSide.Destroy;
begin
  Engine.Free;
  inherited;
end;


function    MakeData (Size, Seed: Integer): String;
var
  N: Integer;
begin
  SetLength (Result, Size);
  for N := 1 to Size do Result[N] := Chr (32 + ((N * 7 + Seed * 13 + N div 97) mod 90));
end;


procedure   Check (Cond: Boolean; const What: String);
begin
  if (Cond) then begin
    WriteLn ('  ok    ', What);
  end else begin
    WriteLn ('  FAIL  ', What);
    Inc (Failed);
  end;
end;


procedure   Transmit (S: TSide);
var
  L: TStringList;
  N: Integer;
  P: TPacket;
  Loss: Integer;
begin
  L := TStringList.Create;
  try
    S.Engine.TakeOutbox (L);
    if (S = A) then Loss := LossAB else Loss := LossBA;
    for N := 0 to L.Count - 1 do begin
      Inc (S.Sent);
      if (Random (100) < Loss) then continue;
      if (S = A) and (DropA >= 0) then begin
        Dec (DropA);
        if (DropA < 0) then continue;
      end;
      P := TPacket.Create;
      P.Due := Now + Delay;
      P.Data := L[N];
      P.ToB := (S = A);
      Channel.Add (P);
    end;
  finally
    L.Free;
  end;
end;


procedure   HandleEvents (S: TSide);
var
  L: TList;
  N: Integer;
  E: TAx25Event;
begin
  L := TList.Create;
  try
    S.Engine.TakeEvents (L);
    for N := 0 to L.Count - 1 do begin
      E := TAx25Event (L[N]);
      case E.Kind of
        ae_incoming: begin
          Inc (S.Incoming);
          if (S.Accept) then begin
            S.Handle := E.Handle;
            S.Engine.Accept (E.Handle);
            Inc (S.Connected);
          end else begin
            S.Engine.Refuse (E.Handle, true);
          end;
        end;
        ae_connected: Inc (S.Connected);
        ae_disconnected: begin
          S.Disconnected := true;
          S.Reason := E.Reason;
        end;
        ae_linkreset: Inc (S.Resets);
        ae_framereject: if (E.Remote) then Inc (S.RejectsFm) else Inc (S.RejectsTo);
        ae_connectrequest: Inc (S.Requests);
        ae_data: S.Received := S.Received + E.Text;
      end;
      E.Free;
    end;
  finally
    L.Free;
  end;
end;


procedure   Feed (S: TSide);
var
  Info: TAx25LinkInfo;
begin
  if (S.Connected = 0) or (S.Disconnected) then exit;
  if (S.SendPos > Length (S.ToSend)) then exit;
  if (not S.Engine.LinkInfo (S.Handle, Info)) then exit;
  while (Info.Unack < 8) and (S.SendPos <= Length (S.ToSend)) do begin
    S.Engine.SendData (S.Handle, Copy (S.ToSend, S.SendPos, 200));
    Inc (S.SendPos, 200);
    Inc (Info.Unack);
  end;
end;


// one step of 10 ms
procedure   Step;
var
  N: Integer;
  P: TPacket;
begin
  Inc (Now, 10);
  A.Engine.Advance (10);
  B.Engine.Advance (10);
  N := 0;
  while (N < Channel.Count) do begin
    P := TPacket (Channel[N]);
    if (P.Due <= Now) then begin
      if (P.ToB) then B.Engine.Input (P.Data) else if (not ADown) then A.Engine.Input (P.Data);
      Channel.Delete (N);
      P.Free;
    end else begin
      Inc (N);
    end;
  end;
  HandleEvents (A);
  HandleEvents (B);
  Feed (A);
  Feed (B);
  if (A.Handle <> 0) then A.Engine.SetHostRoom (A.Handle, A.Room);
  if (B.Handle <> 0) then B.Engine.SetHostRoom (B.Handle, B.Room);
  A.Engine.Process;
  B.Engine.Process;
  HandleEvents (A);
  HandleEvents (B);
  Transmit (A);
  Transmit (B);
end;


procedure   Setup (aLossAB, aLossBA: Integer; const P: TAx25Params);
var
  N: Integer;
begin
  A.Free;
  B.Free;
  if (assigned (Channel)) then begin
    for N := 0 to Channel.Count - 1 do TPacket (Channel[N]).Free;
    Channel.Free;
  end;
  Channel := TList.Create;
  A := TSide.Create ('A', 'DG1FAZ-1');
  B := TSide.Create ('B', 'DB0TST');
  A.Engine.SetParams (P);
  B.Engine.SetParams (P);
  LossAB := aLossAB;
  LossBA := aLossBA;
  DropA := -1;
  ADown := false;
  Delay := 40;
  Now := 0;
  RandSeed := 4711;
end;


function    TestParams: TAx25Params;
begin
  Result := DefaultAx25Params;
  Result.MaxFrame := 4;
  Result.Irtt := 500;
  Result.T2 := 100;
end;


procedure   Transfer (const Title: String; aLossAB, aLossBA, aSize, aMaxFrame: Integer; aBusy: Boolean);
var
  P: TAx25Params;
  DiscSent: Boolean;
  Limit, T0: Integer;
begin
  WriteLn (Title);
  P := TestParams;
  P.MaxFrame := aMaxFrame;
  Setup (aLossAB, aLossBA, P);
  A.ToSend := MakeData (aSize, 1);
  B.ToSend := MakeData (aSize div 2, 2);
  A.SendPos := 1;
  B.SendPos := 1;
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  DiscSent := false;
  Limit := 4 * 3600 * 1000;
  T0 := 0;
  while (Now < Limit) do begin
    if (aBusy) then begin
      // B's host takes nothing for 5 s of every 20 s
      if ((Now div 5000) mod 4 = 1) then B.Room := 0 else B.Room := 1000;
    end;
    Step;
    if (not DiscSent) and (A.Received = B.ToSend) and (B.Received = A.ToSend) then begin
      DiscSent := true;
      T0 := Now;
      A.Engine.Disconnect (A.Handle);
    end;
    if (A.Disconnected) and (B.Disconnected) then break;
  end;
  WriteLn (Format ('  %d s simulated, frames A %d, B %d, link resets %d/%d, FRMR %d/%d',
                   [Now div 1000, A.Sent, B.Sent, A.Resets, B.Resets, A.RejectsTo + A.RejectsFm, B.RejectsTo + B.RejectsFm]));
  Check (A.Connected = 1, 'A connected once');
  Check (B.Incoming = 1, 'B asked once');
  Check (B.Received = A.ToSend, Format ('B received all %d bytes in order', [Length (A.ToSend)]));
  Check (A.Received = B.ToSend, Format ('A received all %d bytes in order', [Length (B.ToSend)]));
  Check (DiscSent and A.Disconnected and B.Disconnected, 'both disconnected');
  if (A.Disconnected) and (B.Disconnected) then begin
    Check ((A.Reason = ar_normal) or (aLossAB + aLossBA > 0), 'A disconnected normally');
    Check ((B.Reason = ar_normal) or (aLossAB + aLossBA > 0), 'B disconnected normally');
  end;
  if (DiscSent) then WriteLn (Format ('  disconnect took %d ms', [Now - T0]));
end;


procedure   LinkFailure;
var
  P: TAx25Params;
begin
  WriteLn ('Link failure: B stops hearing A after the connect');
  P := TestParams;
  P.N2 := 5;
  Setup (0, 0, P);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  Check (A.Connected = 1, 'connected');
  A.ToSend := MakeData (1000, 3);
  A.SendPos := 1;
  LossAB := 100;
  while (Now < 600000) and (not A.Disconnected) do Step;
  Check (A.Disconnected and (A.Reason = ar_linkfailure), Format ('A reports link failure after %d s', [Now div 1000 - 2]));
end;


procedure   Busy;
var
  P: TAx25Params;
begin
  WriteLn ('Connect to a station that does not answer');
  P := TestParams;
  P.N2 := 3;
  Setup (0, 100, P);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 600000) and (not A.Disconnected) do Step;
  Check (A.Disconnected and (A.Reason = ar_linkfailure), Format ('link failure after %d s', [Now div 1000]));

  WriteLn ('Connect refused');
  Setup (0, 0, TestParams);
  B.Accept := false;
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 10000) and (not A.Disconnected) do Step;
  Check (A.Disconnected and (A.Reason = ar_busy), 'A reports busy');
  Check (B.Incoming = 1, 'B was asked');

  WriteLn ('Connect to a call that is not ours');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, 'DB0XXX', A.Handle);
  while (Now < 60000) and (not A.Disconnected) do Step;
  Check (A.Disconnected and (A.Reason = ar_linkfailure), 'no answer, link failure');
  Check (B.Incoming = 0, 'B was not asked');
end;


procedure   Collision;
begin
  WriteLn ('Both stations connect at the same time');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  B.Engine.Connect (B.Call, A.Call, B.Handle);
  while (Now < 10000) do Step;
  Check ((A.Connected = 1) and (B.Connected = 1), 'both connected');
  Check ((not A.Disconnected) and (not B.Disconnected), 'none disconnected');
  A.ToSend := 'hello';
  A.SendPos := 1;
  while (Now < 20000) do Step;
  Check (B.Received = 'hello', 'data arrives');
end;


procedure   Reconnect;
var
  H: Integer;
begin
  WriteLn ('B restarts and connects A again (link reset)');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  A.ToSend := 'first';
  A.SendPos := 1;
  // LINK RESET is reported only after an I or S frame has been received on the link
  B.ToSend := 'reply';
  B.SendPos := 1;
  while (Now < 5000) do Step;
  Check ((B.Received = 'first') and (A.Received = 'reply'), 'data arrives');
  // B forgets the link and connects A
  B.Engine.Free;
  B.Engine := TAx25Engine.Create;
  B.Engine.SetParams (TestParams);
  B.Handle := 0;
  B.Engine.Connect (B.Call, A.Call, H);
  B.Handle := H;
  while (Now < 10000) do Step;
  Check (A.Resets = 1, 'A reports LINK RESET fm');
  Check (B.Connected = 2, 'B connected');

  // B has only acknowledged A's data and sent no I frame: its SABM is a link reset as well,
  // otherwise A goes on with the old sequence numbers and B's REJ ends in an FRMR
  WriteLn ('B restarts after it has only acknowledged (link reset)');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  A.ToSend := 'first';
  A.SendPos := 1;
  while (Now < 5000) do Step;
  Check ((B.Received = 'first') and (A.Received = ''), 'data arrives, nothing back');
  B.Engine.Free;
  B.Engine := TAx25Engine.Create;
  B.Engine.SetParams (TestParams);
  B.Received := '';
  B.Handle := 0;
  B.Engine.Connect (B.Call, A.Call, H);
  B.Handle := H;
  while (Now < 8000) do Step;
  Check (A.Resets = 1, 'A reports LINK RESET fm');
  A.ToSend := 'after';
  A.SendPos := 1;
  while (Now < 15000) do Step;
  Check (B.Received = 'after', 'data after the reset arrives (' + B.Received + ')');
  Check ((A.RejectsTo = 0) and (A.RejectsFm = 0) and (B.RejectsTo = 0) and (B.RejectsFm = 0), 'no FRMR');
  Check ((not A.Disconnected) and (not B.Disconnected), 'link still up');
end;


// The first of three I frames gets lost. B keeps the other two, asks for the first again and
// then acknowledges all three at once, more than the one frame A measures the round trip
// with. The measurement has to end there and must not go on into the pause that follows.
procedure   RoundTrip;
var
  Info: TAx25LinkInfo;
  Data: String;
begin
  WriteLn ('Round trip time after a repeated frame');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  Data := MakeData (700, 1);
  DropA := 0;
  A.ToSend := Copy (Data, 1, 600);
  A.SendPos := 1;
  while (Now < 10000) do Step;
  Check (B.Received = Copy (Data, 1, 600), 'three frames arrive, the first one repeated');
  Check (A.Sent >= 5, 'A repeated a frame');
  // a pause, then one more frame
  while (Now < 40000) do Step;
  A.ToSend := Data;
  A.SendPos := 601;
  while (Now < 45000) do Step;
  Check (B.Received = Data, 'data after the pause arrives');
  Info.T1 := 0;
  Check (A.Engine.LinkInfo (A.Handle, Info), 'link still exists');
  Check (Info.T1 <= 2 * TestParams.Irtt, Format ('T1 not lengthened by the pause (%d ms)', [Info.T1]));
end;


// The program of S ends: a new engine without links, as after the next start
procedure   NewEngine (S: TSide);
var
  L: TStringList;
begin
  S.Engine.Free;
  S.Engine := TAx25Engine.Create;
  S.Engine.SetParams (TestParams);
  L := TStringList.Create;
  try
    L.Add (S.Call);
    S.Engine.SetOwnCalls (L);
  finally
    L.Free;
  end;
end;


function    CountSent (V: TStrings): Integer;
var
  N: Integer;
begin
  Result := 0;
  for N := 0 to V.Count - 1 do if (V.Names[N] = 'S') then Inc (Result);
end;


// A's program ends during a transfer and starts again: the link leaves A's engine with
// ExportLink, A hears nothing for two seconds, then a new engine takes the link over with
// ImportLink. All data has to arrive in order, without a link reset.
procedure   Restart;
var
  V: TStringList;
  Restarts, Carried, NextRestart, Down, Limit: Integer;
  DiscSent, Early, Twice: Boolean;
begin
  WriteLn ('A restarts four times during a transfer with 20 % loss');
  Setup (20, 20, TestParams);
  A.ToSend := MakeData (60000, 6);
  B.ToSend := MakeData (30000, 7);
  A.SendPos := 1;
  B.SendPos := 1;
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  V := TStringList.Create;
  try
    Restarts := 0;
    Carried := 0;
    NextRestart := 5000;
    Down := 0;
    DiscSent := false;
    Early := false;
    Twice := false;
    Limit := 3600 * 1000;
    while (Now < Limit) do begin
      Step;
      if (ADown) and (Now >= Down) then begin
        ADown := false;
        NewEngine (A);
        Check (A.Engine.ImportLink (A.Handle, V), Format ('link imported at %d s', [Now div 1000]));
        if (Restarts = 1) then Twice := not A.Engine.ImportLink (A.Handle, V);
      end else if (not ADown) and (Restarts < 4) and (Now >= NextRestart) and (not A.Disconnected) then begin
        if (A.Engine.ExportLink (A.Handle, V)) then begin
          Inc (Carried, CountSent (V));
          A.Engine.Forget (A.Handle);
          Inc (Restarts);
          ADown := true;
          Down := Now + 2000;
          NextRestart := Now + 7000;
        end;
      end;
      if (A.Disconnected or B.Disconnected) and (not DiscSent) then Early := true;
      if (not DiscSent) and (not ADown) and (A.Received = B.ToSend) and (B.Received = A.ToSend) then begin
        DiscSent := true;
        A.Engine.Disconnect (A.Handle);
      end;
      if (A.Disconnected) and (B.Disconnected) then break;
    end;
  finally
    V.Free;
  end;
  WriteLn (Format ('  %d s simulated, %d I frames carried over the restarts, link resets %d/%d',
                   [Now div 1000, Carried, A.Resets, B.Resets]));
  Check (Restarts = 4, 'four restarts');
  Check (Carried > 0, 'I frames waited for an acknowledgement at a restart');
  Check (Twice, 'the same link is not imported twice');
  Check (not Early, 'no disconnect before the end');
  Check ((A.Resets = 0) and (B.Resets = 0), 'no link reset');
  Check (B.Received = A.ToSend, Format ('B received all %d bytes in order', [Length (A.ToSend)]));
  Check (A.Received = B.ToSend, Format ('A received all %d bytes in order', [Length (B.ToSend)]));
  Check (A.Disconnected and B.Disconnected, 'both disconnected');

  WriteLn ('Both restart, B has forgotten the link');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  A.ToSend := 'before';
  A.SendPos := 1;
  while (Now < 4000) do Step;
  Check (B.Received = 'before', 'data arrives');
  V := TStringList.Create;
  try
    Check (A.Engine.ExportLink (A.Handle, V), 'link exported');
    NewEngine (A);
    NewEngine (B);
    B.Handle := 0;
    Check (A.Engine.ImportLink (A.Handle, V), 'link imported');
  finally
    V.Free;
  end;
  while (Now < 10000) and (not A.Disconnected) do Step;
  Check (A.Disconnected, 'A learns that the link is gone');
  Check (B.Incoming = 1, 'B was not asked again');
end;


// A UI frame with poll on a link in information transfer: the answer is RR or RNR with final,
// not DM (which would end the link at the other station).
procedure   UiPoll;
var
  P: TAx25Params;
  Info: TAx25LinkInfo;
begin
  WriteLn ('UI frame with poll on a connected link');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  Check (A.Connected = 1, 'connected');
  P := TestParams;
  P.UIPoll := true;
  A.Engine.SetParams (P);
  Check (A.Engine.SendUI (A.Call, B.Call, 'beacon'), 'UI frame sent');
  while (Now < 4000) do Step;
  Check ((not A.Disconnected) and (not B.Disconnected), 'link still up');
  Check (A.Engine.LinkInfo (A.Handle, Info) and (Info.State = ST_IXFER), 'A in information transfer');
  A.ToSend := 'after';
  A.SendPos := 1;
  while (Now < 6000) do Step;
  Check (B.Received = 'after', 'data arrives');
end;


// B restarts and connects A again while A holds data: what A had received goes to A's host
// before the reset, what A had not got acknowledged belongs to the old connection and is not
// sent on the new one. A's own busy ends after the reset.
procedure   ResetLists;
var
  H: Integer;
  Info: TAx25LinkInfo;
begin
  WriteLn ('Link reset drops the data of the old connection');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  A.ToSend := 'first';
  A.SendPos := 1;
  B.ToSend := 'reply';
  B.SendPos := 1;
  while (Now < 5000) do Step;
  Check ((B.Received = 'first') and (A.Received = 'reply'), 'data arrives');
  // A's host takes nothing: B's next data waits in A's layer 2, A reports busy
  A.Room := 0;
  B.ToSend := 'pending';
  B.SendPos := 1;
  while (Now < 7000) do Step;
  Check (A.Received = 'reply', 'A holds received data');
  // A's next data gets lost
  LossAB := 100;
  A.ToSend := 'stale';
  A.SendPos := 1;
  while (Now < 7500) do Step;
  Check (A.Engine.LinkInfo (A.Handle, Info) and (Info.Unack = 1), 'A has unacknowledged data');
  LossAB := 0;
  NewEngine (B);
  B.Received := '';
  B.Handle := 0;
  B.Engine.Connect (B.Call, A.Call, H);
  B.Handle := H;
  while (Now < 8000) do Step;
  Check (A.Resets = 1, 'A reports LINK RESET fm');
  Check (A.Received = 'replypending', 'received data went to A''s host at the reset');
  A.Room := 1000;
  B.ToSend := 'after';
  B.SendPos := 1;
  while (Now < 12000) do Step;
  Check (B.Received = '', 'old unacknowledged data not sent after the reset');
  Check (A.Received = 'replypendingafter', 'data after the reset arrives');
  Check (A.Engine.LinkInfo (A.Handle, Info) and (Info.State = ST_IXFER) and (Info.Unack = 0), 'A in information transfer');
end;


// A link exported with an empty received I frame is imported again
procedure   ImportEmpty;
var
  V: TStringList;
begin
  WriteLn ('Import of a link with an empty I frame');
  Setup (0, 0, TestParams);
  A.Engine.Connect (A.Call, B.Call, A.Handle);
  while (Now < 2000) do Step;
  A.ToSend := 'before';
  A.SendPos := 1;
  while (Now < 4000) do Step;
  V := TStringList.Create;
  try
    Check (A.Engine.ExportLink (A.Handle, V), 'link exported');
    NewEngine (A);
    V.Add ('R=4');
    Check (not A.Engine.ImportLink (A.Handle, V), 'invalid hex refused');
    V.Delete (V.Count - 1);
    // as ExportLink writes an empty received I frame
    V.Add ('R=');
    Check (A.Engine.ImportLink (A.Handle, V), 'link imported');
  finally
    V.Free;
  end;
  A.ToSend := 'after';
  A.SendPos := 1;
  while (Now < 8000) do Step;
  Check ((not A.Disconnected) and (not B.Disconnected), 'link still up');
  Check (B.Received = 'beforeafter', 'data after the import arrives');
end;


// An I frame from A to B, put into B's engine directly
procedure   InputI (NS: Integer; aPid: Byte; const aInfo: String);
var
  F: TAx25Frame;
begin
  FillChar (F, SizeOf (F), 0);
  StrToId (A.Call, F.Src);
  StrToId (B.Call, F.Dest);
  F.Kind := AX_I;
  F.Ctl := NS shl 1;
  F.Cmd := true;
  F.V2 := true;
  F.Pid := aPid;
  F.Info := aInfo;
  B.Engine.Input (EncodeFrame (F));
  B.Engine.SetHostRoom (B.Handle, 1000);
  B.Engine.Process;
  HandleEvents (B);
end;


// The frame collector with I frames of another PID (NET/ROM, $CF): V(R) moves past the
// collected frames in any case, only text reaches the host.
procedure   Collector;
var
  F: TAx25Frame;
begin
  WriteLn ('Frame collector with another PID');
  Setup (0, 0, TestParams);
  FillChar (F, SizeOf (F), 0);
  StrToId (A.Call, F.Src);
  StrToId (B.Call, F.Dest);
  F.Kind := AX_SABM;
  F.Ctl := $3F;
  F.Cmd := true;
  F.V2 := true;
  F.PF := true;
  B.Engine.Input (EncodeFrame (F));
  HandleEvents (B);
  Check (B.Connected = 1, 'B connected');
  InputI (0, $F0, 'a');
  // 1 is lost, 2 goes into the collector; 1 comes again with another PID
  InputI (2, $F0, 'c');
  InputI (1, $CF, 'b');
  // A repeats 2 (it has not seen an acknowledgement yet): out of sequence now
  InputI (2, $F0, 'c');
  InputI (3, $F0, 'd');
  Check (B.Received = 'acd', 'collected frame taken over once (' + B.Received + ')');
  // 4 is lost, 5 (another PID) goes into the collector, 4 comes again
  InputI (5, $CF, 'x');
  InputI (4, $F0, 'e');
  InputI (6, $F0, 'f');
  Check (B.Received = 'acdef', 'collected frame of another PID not passed on (' + B.Received + ')');
end;


// A frame without information field from A to B, put into B's engine directly
procedure   InputCtl (aCtl: Byte; aCmd: Boolean);
var
  F: TAx25Frame;
begin
  FillChar (F, SizeOf (F), 0);
  StrToId (A.Call, F.Src);
  StrToId (B.Call, F.Dest);
  F.Ctl := aCtl;
  F.Cmd := aCmd;
  F.V2 := true;
  B.Engine.Input (EncodeFrame (F));
  HandleEvents (B);
end;


// B's last frame sent since the last call; Kind 0 if none
procedure   LastOfB (var F: TAx25Frame);
var
  L: TStringList;
begin
  FillChar (F, SizeOf (F), 0);
  L := TStringList.Create;
  try
    B.Engine.TakeOutbox (L);
    if (L.Count > 0) then DecodeFrame (L[L.Count - 1], F);
  finally
    L.Free;
  end;
end;


// Answers to single frames: DISC without a link, a repeated SABM, an I field too long
procedure   Answers;
var
  F: TAx25Frame;
begin
  WriteLn ('Answers to single frames');
  Setup (0, 0, TestParams);
  InputCtl ($43, true);
  LastOfB (F);
  Check ((F.Kind = AX_DM) and (not F.PF), 'DISC without link and poll: DM');
  InputCtl ($53, true);
  LastOfB (F);
  Check ((F.Kind = AX_DM) and (F.PF), 'DISC without link with poll: DM with final');

  InputCtl ($3F, true);
  Check (B.Connected = 1, 'B connected');
  LastOfB (F);
  Check (F.Kind = AX_UA, 'UA');
  InputCtl ($3F, true);
  LastOfB (F);
  Check ((F.Kind = AX_UA) and (B.Resets = 0), 'repeated SABM: UA, no link reset');
  // an RR response from A: A has the UA, its next SABM is a link reset
  InputCtl ($01, false);
  InputCtl ($3F, true);
  LastOfB (F);
  Check ((F.Kind = AX_UA) and (B.Resets = 1), 'SABM after an RR from A: link reset');

  InputI (0, $F0, StringOfChar ('x', AxMaxInfo + 1));
  LastOfB (F);
  Check ((F.Kind = AX_FRMR) and (Length (F.Info) = 3) and (F.Info[3] = #$04) and (B.RejectsTo = 1),
         'I field too long: FRMR with Y');
end;


procedure   Frames;
var
  F, G: TAx25Frame;
  S: String;
  D: TAx25Id;
  V: TAx25Path;
begin
  WriteLn ('Frames and paths');
  Check (ParsePath ('db0abc-3 via dg1faz,DB0XYZ-15', D, V) and (IdToStr (D) = 'DB0ABC-3') and (V.Count = 2)
         and (ViaToStr (V, false) = 'DG1FAZ DB0XYZ-15'), 'path parsed');
  Check (not ParsePath ('DB0ABC-16', D, V), 'SSID 16 refused');
  Check (not ParsePath ('TOOLONG7', D, V), 'call too long refused');
  Check (StrToId ('dg1faz-0', D) and (IdToStr (D) = 'DG1FAZ') and StrToId ('DG1FAZ-15', D) and (D.Ssid = 15),
         'SSIDs 0 and 15 taken');
  Check ((not StrToId ('DG1FAZ-$F', D)) and (not StrToId ('DG1FAZ-03', D)) and (not StrToId ('DG1FAZ-+3', D))
         and (not StrToId ('DG1FAZ--0', D)) and (not StrToId ('DG1FAZ-', D)) and (not StrToId ('DG1FAZ-16', D)),
         'SSIDs other than -0 .. -15 refused');
  Check ((NormalizeLegacySsids ('DB0ABC-$F') = 'DB0ABC-15') and (NormalizeLegacySsids ('db0abc-$a') = 'db0abc-10')
         and (NormalizeLegacySsids ('DB0ABC-+3') = 'DB0ABC-3') and (NormalizeLegacySsids ('DB0ABC--0') = 'DB0ABC-0')
         and (NormalizeLegacySsids ('DB0ABC-03 DB0XYZ-$5') = 'DB0ABC-3 DB0XYZ-5'), 'old SSIDs normalised');
  Check ((NormalizeLegacySsids ('DB0ABC-3') = 'DB0ABC-3') and (NormalizeLegacySsids ('DB0ABC') = 'DB0ABC')
         and (NormalizeLegacySsids ('DB0ABC-16') = 'DB0ABC-16') and (NormalizeLegacySsids ('DB0ABC-$10') = 'DB0ABC-$10')
         and (NormalizeLegacySsids ('DB0ABC-') = 'DB0ABC-') and (NormalizeLegacySsids ('-3') = '-3')
         and (NormalizeLegacySsids ('') = ''), 'other texts unchanged');
  FillChar (F, SizeOf (F), 0);
  StrToId ('DG1FAZ-1', F.Src);
  StrToId ('CQ', F.Dest);
  ParsePath ('CQ DB0AB DB0CD', D, F.Via);
  F.Via.Done[0] := true;
  F.Kind := AX_UI;
  F.Ctl := $03;
  F.Cmd := true;
  F.V2 := true;
  F.Pid := $F0;
  F.Info := 'Test';
  S := EncodeFrame (F);
  Check (Length (S) = 7 * 4 + 2 + 4, 'UI frame length');
  Check (DecodeFrame (S, G) and (G.Kind = AX_UI) and (G.Cmd) and (G.Info = 'Test') and (G.Via.Count = 2) and (G.Via.Done[0])
         and (not G.Via.Done[1]) and (ViaToStr (G.Via, true) = 'DB0AB* DB0CD'), 'UI frame decoded');
end;


// Both engines in one thread, each with its own socket; waits for the socket events and the
// next timer as the device thread does.
procedure   Udp;
const
  Size = 300000;
var
  Sock: array[0..1] of TAxudpSocket;
  Eng: array[0..1] of TAx25Engine;
  Handle: array[0..1] of Integer;
  Done: array[0..1] of Boolean;
  Calls: array[0..1] of String;
  Data, Got: String;
  Pos, N, M, I, Wakeups: Integer;
  Last, T, Start, Timeout, Elapsed: Cardinal;
  Frame: String;
  Bad: Boolean;
  L: TStringList;
  Ev: TList;
  E: TAx25Event;
  Info: TAx25LinkInfo;
  Events: array[0..1] of THandle;
  DiscSent: Boolean;
  G: TAx25Frame;
begin
  WriteLn ('UDP on the loopback interface');
  Check (AxFcs ('123456789', 1, 9) = $906E, 'FCS of "123456789" is $906E');
  Calls[0] := 'DG1FAZ-2';
  Calls[1] := 'DB0UDP';
  L := TStringList.Create;
  Ev := TList.Create;
  for I := 0 to 1 do begin
    Sock[I] := TAxudpSocket.Create;
    Eng[I] := TAx25Engine.Create;
    Eng[I].SetParams (TestParams);
    L.Text := Calls[I];
    Eng[I].SetOwnCalls (L);
    Handle[I] := 0;
    Done[I] := false;
  end;
  try
    Check (Sock[0].Open ('127.0.0.1', 10194, 10193), 'socket A open ' + Sock[0].LastError);
    Check (Sock[1].Open ('localhost', 10193, 10194), 'socket B open ' + Sock[1].LastError);
    Events[0] := Sock[0].Event;
    Events[1] := Sock[1].Event;
    // keepalive: an empty datagram arrives and is discarded without counting as a bad frame
    Check (Sock[0].SendKeepalive, 'keepalive sent');
    WaitForSingleObject (Events[1], 1000);
    Check (Sock[1].Receive (Frame, Bad) and (Frame = '') and (not Bad), 'keepalive arrives and is discarded');
    Check (not Sock[1].Receive (Frame, Bad), 'nothing else waiting');
    Data := MakeData (Size, 5);
    Got := '';
    Pos := 1;
    Wakeups := 0;
    DiscSent := false;
    Eng[0].Connect (Calls[0], Calls[1], Handle[0]);
    Start := GetTickCount;
    Last := Start;
    while (GetTickCount - Start < 60000) and not (Done[0] and Done[1]) do begin
      T := GetTickCount;
      Elapsed := T - Last;
      Last := T;
      Timeout := 1000;
      for I := 0 to 1 do begin
        Eng[I].Advance (Elapsed);
        while (Sock[I].Receive (Frame, Bad)) do begin
          if (ParamStr (1) = '-v') and (GetTickCount - Start < 3000) then WriteLn (Format ('%5d %s receives %d bytes bad %d', [GetTickCount - Start, Calls[I], Length (Frame), Ord (Bad)]));
          if (Frame <> '') then Eng[I].Input (Frame);
        end;
        if (I = 0) and (Handle[0] <> 0) and (Eng[0].LinkInfo (Handle[0], Info)) then begin
          while (Info.Unack < 8) and (Pos <= Size) do begin
            Eng[0].SendData (Handle[0], Copy (Data, Pos, 256));
            Inc (Pos, 256);
            Inc (Info.Unack);
          end;
          if (not DiscSent) and (Pos > Size) and (Info.Unack = 0) and (Length (Got) = Size) then begin
            Eng[0].Disconnect (Handle[0]);
            DiscSent := true;
          end;
        end;
        if (Handle[I] <> 0) then Eng[I].SetHostRoom (Handle[I], 1000);
        Eng[I].Process;
        L.Clear;
        Eng[I].TakeOutbox (L);
        for N := 0 to L.Count - 1 do begin
          if (ParamStr (1) = '-v') and (GetTickCount - Start < 3000) then begin
            DecodeFrame (L[N], G);
            WriteLn (Format ('%5d %s sends kind %d ctl %2.2x nr %d ns %d cmd %d pf %d len %d', [GetTickCount - Start, Calls[I], G.Kind, G.Ctl, G.NR, G.NS, Ord (G.Cmd), Ord (G.PF), Length (G.Info)]));
          end;
          Sock[I].Send (L[N]);
        end;
        Eng[I].TakeEvents (Ev);
        for N := 0 to Ev.Count - 1 do begin
          E := TAx25Event (Ev[N]);
          case E.Kind of
            ae_incoming: begin
              Handle[I] := E.Handle;
              Eng[I].Accept (E.Handle);
              L.Clear;
              Eng[I].TakeOutbox (L);
              for M := 0 to L.Count - 1 do Sock[I].Send (L[M]);
            end;
            ae_data: if (I = 1) then Got := Got + E.Text;
            ae_disconnected: Done[I] := true;
          end;
          E.Free;
        end;
        Ev.Clear;
        if (Eng[I].NextTimeout < Timeout) then Timeout := Eng[I].NextTimeout;
      end;
      if (WaitForMultipleObjects (2, @Events[0], false, Timeout) <> WAIT_TIMEOUT) then Inc (Wakeups);
    end;
    T := GetTickCount - Start;
    if (T = 0) then T := 1;
    WriteLn (Format ('  %d bytes in %d ms (%d bytes/s), %d wakeups', [Length (Got), T, Int64 (Length (Got)) * 1000 div T, Wakeups]));
    Check (Got = Data, 'all data arrived in order');
    Check (Done[0] and Done[1], 'both disconnected');
  finally
    for I := 0 to 1 do begin
      Sock[I].Free;
      Eng[I].Free;
    end;
    L.Free;
    Ev.Free;
  end;
end;


begin
  Failed := 0;
  A := nil;
  B := nil;
  Channel := nil;
  try
    Frames;
    Transfer ('Transfer without loss, MAXFRAME 4', 0, 0, 100000, 4, false);
    Transfer ('Transfer with 10 % loss in each direction, MAXFRAME 4', 10, 10, 100000, 4, false);
    Transfer ('Transfer with 30 % loss in each direction, MAXFRAME 7', 30, 30, 50000, 7, false);
    Transfer ('Transfer with 20 % loss, own busy at B', 20, 20, 100000, 3, true);
    Transfer ('Transfer without loss, MAXFRAME 1', 0, 0, 20000, 1, false);
    LinkFailure;
    Busy;
    Collision;
    Reconnect;
    RoundTrip;
    Restart;
    UiPoll;
    ResetLists;
    ImportEmpty;
    Collector;
    Answers;
    Udp;
  finally
    A.Free;
    B.Free;
  end;
  WriteLn;
  if (Failed = 0) then WriteLn ('All tests passed.') else WriteLn (Failed, ' tests FAILED.');
  ExitCode := Failed;
end.

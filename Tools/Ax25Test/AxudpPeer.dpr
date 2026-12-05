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


program AxudpPeer;

// A scriptable AXUDP station for testing Paxon's AXUDP device on one computer.
//
//   AxudpPeer CALL LOCALPORT REMOTEPORT connect DEST [LINE ...]
//     connects DEST (path "DEST DIGI ..." in quotes), sends each LINE followed by CR one
//     second apart, waits for the other station to disconnect (at most 30 s) and
//     disconnects itself otherwise
//   AxudpPeer CALL LOCALPORT REMOTEPORT listen [SECONDS]
//     accepts connects and sends back what it receives
//
// The other station is 127.0.0.1. Received text and link events go to standard output;
// with -v as the last argument also every frame.

{$APPTYPE CONSOLE}


uses
  Windows, SysUtils, Classes,
  Ax25U in '..\..\src\Ax25U.pas',
  AxudpSocketU in '..\..\src\AxudpSocketU.pas';


var
  Sock: TAxudpSocket;
  Eng: TAx25Engine;
  Verbose: Boolean;
  Start: Cardinal;
  Handle: Integer;
  Connected, Disconnected: Boolean;
  Listen: Boolean;


function    Stamp: String;
begin
  Result := Format ('%6.1f ', [(GetTickCount - Start) / 1000]);
end;


function    Printable (const S: String): String;
var
  N: Integer;
begin
  Result := S;
  for N := 1 to Length (Result) do begin
    if (Result[N] = #13) then Result[N] := #10
    else if (Result[N] < ' ') and (Result[N] <> #10) then Result[N] := '.';
  end;
end;


procedure   FrameLine (const F: TAx25Frame; aSent: Boolean);
const
  Kinds: array[1..13] of String = ('I', 'RR', 'RNR', 'REJ', 'SABM', 'DISC', 'DM', 'UA', 'FRMR', 'UI', 'SREJ', 'SABME', '?');
var
  S: String;
begin
  if (aSent) then S := 'sent ' else S := 'rcvd ';
  S := S + IdToStr (F.Src) + '>' + IdToStr (F.Dest);
  if (F.Via.Count > 0) then S := S + ' v ' + ViaToStr (F.Via, true);
  S := S + ' ' + Kinds[F.Kind];
  if (F.Kind = AX_I) then S := S + Format ('%d%d', [F.NR, F.NS])
  else if (F.Kind in [AX_RR, AX_RNR, AX_REJ]) then S := S + IntToStr (F.NR);
  if (F.PF) then begin
    if (F.Cmd) then S := S + '+' else S := S + '-';
  end else begin
    if (F.Cmd) then S := S + '^' else S := S + 'v';
  end;
  if (F.Info <> '') then S := S + Format (' (%d)', [Length (F.Info)]);
  WriteLn (Stamp, S);
end;


procedure   Pump (aWait: Cardinal; aUntilConnected: Boolean = false);
var
  L: TStringList;
  Ev: TList;
  N: Integer;
  E: TAx25Event;
  Frame: String;
  Bad: Boolean;
  Last, Now, T: Cardinal;
  H: THandle;
begin
  L := TStringList.Create;
  Ev := TList.Create;
  try
    Last := GetTickCount;
    T := GetTickCount;
    repeat
      Now := GetTickCount;
      Eng.Advance (Now - Last);
      Last := Now;
      while (Sock.Receive (Frame, Bad)) do begin
        if (Bad) then WriteLn (Stamp, 'FCS error') else if (Frame <> '') then Eng.Input (Frame);
      end;
      if (Handle <> 0) then Eng.SetHostRoom (Handle, 1000);
      Eng.Process;
      Eng.TakeOutbox (L);
      for N := 0 to L.Count - 1 do Sock.Send (L[N]);
      L.Clear;
      Eng.TakeEvents (Ev);
      for N := 0 to Ev.Count - 1 do begin
        E := TAx25Event (Ev[N]);
        case E.Kind of
          ae_monitor: if (Verbose) then FrameLine (E.Frame, E.Sent);
          ae_incoming: begin
            WriteLn (Stamp, '*** CONNECT REQUEST from ', E.Path, ' to ', E.MyCall, ', accepted');
            Handle := E.Handle;
            Eng.Accept (E.Handle);
            Connected := true;
            Disconnected := false;
          end;
          ae_connected: begin
            WriteLn (Stamp, '*** CONNECTED to ', E.Path);
            Connected := true;
          end;
          ae_disconnected: begin
            case E.Reason of
              ar_busy: WriteLn (Stamp, '*** BUSY from ', E.Path);
              ar_linkfailure: WriteLn (Stamp, '*** LINK FAILURE with ', E.Path);
              else WriteLn (Stamp, '*** DISCONNECTED from ', E.Path);
            end;
            Disconnected := true;
          end;
          ae_linkreset: WriteLn (Stamp, '*** LINK RESET with ', E.Path);
          ae_framereject: WriteLn (Stamp, '*** FRAME REJECT ', E.Text);
          ae_connectrequest: WriteLn (Stamp, '*** CONNECT REQUEST from ', E.Path, ', refused');
          ae_data: begin
            Write (Printable (E.Text));
            if (Listen) then Eng.SendData (E.Handle, E.Text);
          end;
        end;
        E.Free;
      end;
      Ev.Clear;
      Eng.TakeOutbox (L);
      for N := 0 to L.Count - 1 do Sock.Send (L[N]);
      L.Clear;
      if (Disconnected) and (not Listen) then break;
      if (aUntilConnected) and (Connected) then break;
      if (GetTickCount - T >= aWait) then break;
      N := Eng.NextTimeout;
      if (Cardinal (N) > 50) then N := 50;
      H := Sock.Event;
      WaitForSingleObject (H, N);
    until (false);
  finally
    L.Free;
    Ev.Free;
  end;
end;


var
  Args: TStringList;
  N: Integer;
  P: TAx25Params;
  Calls: TStringList;

begin
  Args := TStringList.Create;
  try
    for N := 1 to ParamCount do Args.Add (ParamStr (N));
    Verbose := (Args.Count > 0) and (Args[Args.Count - 1] = '-v');
    if (Verbose) then Args.Delete (Args.Count - 1);
    if (Args.Count < 4) or ((Args[3] <> 'listen') and ((Args[3] <> 'connect') or (Args.Count < 5))) then begin
      WriteLn ('AxudpPeer CALL LOCALPORT REMOTEPORT connect DEST [LINE ...] [-v]');
      WriteLn ('AxudpPeer CALL LOCALPORT REMOTEPORT listen [SECONDS] [-v]');
      ExitCode := 2;
      exit;
    end;
    Start := GetTickCount;
    Sock := TAxudpSocket.Create;
    Eng := TAx25Engine.Create;
    Calls := TStringList.Create;
    try
      Calls.Add (Args[0]);
      Eng.SetOwnCalls (Calls);
      P := DefaultAx25Params;
      P.MaxFrame := 7;
      P.Irtt := 1000;
      P.T2 := 100;
      Eng.SetParams (P);
      Eng.Monitoring := true;
      if (not Sock.Open ('127.0.0.1', StrToInt (Args[2]), StrToInt (Args[1]))) then begin
        WriteLn ('Socket: ', Sock.LastError);
        ExitCode := 1;
        exit;
      end;
      Listen := (Args[3] = 'listen');
      if (Listen) then begin
        if (Args.Count > 4) then N := StrToInt (Args[4]) else N := 60;
        WriteLn (Stamp, 'listening as ', Args[0], ' for ', N, ' s');
        Pump (Cardinal (N) * 1000);
      end else begin
        if (Eng.Connect (Args[0], Args[4], Handle) <> cr_ok) then begin
          WriteLn ('Connect: invalid call or path');
          ExitCode := 1;
          exit;
        end;
        Pump (30000, true);
        if (Connected) and (not Disconnected) then begin
          for N := 5 to Args.Count - 1 do begin
            WriteLn (Stamp, '>>> ', Args[N]);
            Eng.SendData (Handle, Args[N] + #13);
            Pump (1000);
            if (Disconnected) then break;
          end;
          if (not Disconnected) then Pump (30000);
          if (not Disconnected) then begin
            WriteLn (Stamp, '>>> disconnect');
            Eng.Disconnect (Handle);
            Pump (30000);
          end;
        end;
      end;
      WriteLn;
      if (Connected) then ExitCode := 0 else ExitCode := 1;
    finally
      Calls.Free;
      Eng.Free;
      Sock.Free;
    end;
  finally
    Args.Free;
  end;
end.

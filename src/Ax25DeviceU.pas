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


unit Ax25DeviceU;

// Devices that run AX.25 layer 2 themselves (Ax25U, with the behaviour of TheFirmware 2.7b):
// AXUDP, and TNCs in KISS or 6PACK mode. This unit holds what they share: the connections,
// the events of the layer, incoming connects, the monitor and the device thread.
//
// The device thread does not poll: it waits for frames from the transport, for data the
// connections want to send, for a connection that has taken received data, for a call from
// the main thread (connect, disconnect, UI) and for the next AX.25 timer.
//
// A device adds the transport: it opens and closes it, reads and writes frames (AX.25
// without FCS), names the handle the thread waits on and may ask to be called again after
// some time (TransportService). All transport methods run in the device thread, none of
// them under a lock.


interface


uses
  Classes, Windows, SysUtils, SyncObjs,
  GlobalU, InterfacesU, DeviceU, Ax25U;


type

  TAx25Device = class (TDevice)
  private

    FEngine: TAx25Engine;
    FWake: THandle;
    FRunning: Boolean;            // under the engine lock

    FConnections: TInterfaceList; // under FConnLock; never held while calling elsewhere
    FConnLock: TCriticalSection;

    FRadioChannel: IRadioChannel; // under CriticalSection

    procedure   RefreshOwnCalls;
    function    FindConnection (aHandle: Integer): IConnection;
    function    TakeConnection (aHandle: Integer): IConnection;
    procedure   AddConnection (C: IConnection);
    function    Snapshot: TInterfaceList;
    procedure   HandleEvents (aEvents: TList; aMonitor: Cardinal);
    procedure   Incoming (E: TAx25Event; aReset: Boolean);
    procedure   Monitor (E: TAx25Event; aMonitor: Cardinal);

  protected

    procedure   Run; override;

    // Opens the transport and sets the status while doing so (gs_init, gs_error). Returns
    // the name and the ID of the radio channel and the text of the ready status.
    function    TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean; virtual; abstract;
    procedure   TransportClose; virtual; abstract;
    // The next received frame; false when nothing is waiting. An empty frame was discarded.
    function    TransportReceive (var aFrame: String): Boolean; virtual; abstract;
    // Sends the frames (or queues them) and clears the list; called in every round.
    procedure   TransportSend (aOutbox: TStrings); virtual; abstract;
    // Signalled when something may have arrived.
    function    TransportEvent: THandle; virtual; abstract;
    // Work of the transport outside the frames (channel access, keeping the TNC in step,
    // status). Returns the ms until it wants to be called again (INFINITE: not before the
    // next event); aError <> '' ends the device thread with this status.
    function    TransportService (aNow: Cardinal; var aError: String): Cardinal; virtual;

    // the layer 2 parameters in the notation of TheFirmware (see ParseAx25Params)
    function    Ax25ParamsText: String; virtual; abstract;
    // new links use these parameters; the connections remain
    procedure   UpdateAx25Params (const aText: String);
    // wakes the device thread
    procedure   Wake;

  public

    constructor Create; override;
    destructor  Destroy; override;
    procedure   DeInit; override;
    procedure   Restore; override;
    function    RadioChannels (var aRadioChannels: Array of IRadioChannel): Integer; override;
    function    EstablishConnection (aRadioChannel: IRadioChannel; var aCall: String; var aMyCall: String; aChannelObj: IChannel;
                                     var Connection: IConnection): TConnectError; override;
    procedure   TerminateConnection (aConnectionObj: IConnection); override;
    function    SendUI (aRadioChannel: IRadioChannel; aDestination, aMyCall, aText: String): Boolean; override;

  end;


const
  DefaultAx25ParamsText = 'O 7'#13#10'F 300'#13#10'N 10'#13#10'@T2 10'#13#10'@T3 18000'#13#10'@I 60'#13#10'R 0'#13#10'Y 10'#13#10'@U 0';


// Reads the layer 2 parameters in the notation of TheFirmware (times in 10 ms):
// O maxframe, F initial round trip time (below 16: x 50), N tries (0 = unlimited),
// @T2 delay of the acknowledgement, @T3 link check (0 = off), @I poll with an I frame
// shorter than this, R digipeater (0/1), Y links at most, @U UI frames with poll (0/1).
// Lines that cannot be read are ignored.
function    ParseAx25Params (const aText: String): TAx25Params;


implementation


uses
  DebOutU, MainU, QueueU, ConnectionU, ChannelsU, RadioChannelU, ConfigU, SsidIteratorU, MyCallsU, MyCallU,
  UnhandledExceptionU, HostmodeDeviceU;


const
  // received frames a connection may have waiting before the link reports busy
  RxLimit = 32;
  // I frames handed to layer 2 at most (sent, not yet acknowledged, or waiting)
  TxLimit = 8;
  // own calls and monitor settings are read again after this many ms
  RefreshInterval = 3000;
  // frames read in one round at most; the others get a turn first
  MaxReceive = 256;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    ParseAx25Params (const aText: String): TAx25Params;
var
  L: TStringList;
  N, I, V: Integer;
  S, K: String;
begin
  Result := DefaultAx25Params;
  L := TStringList.Create;
  try
    L.Text := aText;
    for N := 0 to L.Count - 1 do begin
      S := UpperCase (Trim (L[N]));
      I := Pos (';', S);
      if (I > 0) then S := Trim (Copy (S, 1, I - 1));
      I := Pos (' ', S);
      if (I = 0) then continue;
      K := Copy (S, 1, I - 1);
      V := StrToIntDef (Trim (Copy (S, I + 1, MaxInt)), -1);
      if (V < 0) then continue;
      if (K = 'O') then begin
        if (V >= 1) and (V <= 7) then Result.MaxFrame := V;
      end else if (K = 'F') then begin
        if (V > 0) and (V < 16) then V := V * 50;
        if (V >= 10) and (V <= 30000) then Result.Irtt := V * 10;
      end else if (K = 'N') then begin
        if (V <= 127) then Result.N2 := V;
      end else if (K = '@T2') then begin
        if (V >= 1) and (V <= 30000) then Result.T2 := V * 10;
      end else if (K = '@T3') then begin
        if (V <= 3000000) then Result.T3 := V * 10;
      end else if (K = '@I') then begin
        if (V <= AxMaxInfo + 1) then Result.IPoll := V;
      end else if (K = 'R') then begin
        Result.Digipeat := (V <> 0);
      end else if (K = 'Y') then begin
        if (V >= 1) and (V <= 100) then Result.MaxLinks := V;
      end else if (K = '@U') then begin
        Result.UIPoll := (V <> 0);
      end;
    end;
  finally
    L.Free;
  end;
end;


function    MapState (aState: Integer): Integer;
begin
  case aState of
    ST_FRREJ: Result := 3;
    ST_RS, ST_RSDBS, ST_RSRBS, ST_RSBBS: Result := 6;
    ST_WA, ST_WADBS, ST_WARBS, ST_WABBS: Result := 7;
    else Result := 0;
  end;
  if (aState in [ST_DBS, ST_BBS, ST_WADBS, ST_WABBS, ST_RSDBS, ST_RSBBS]) then Result := Result or $08;
  if (aState in [ST_RBS, ST_BBS, ST_WARBS, ST_WABBS, ST_RSRBS, ST_RSBBS]) then Result := Result or $10;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TAx25Device.Create;
begin
  inherited;
  FEngine := TAx25Engine.Create;
  FWake := CreateEvent (nil, false, false, nil);
  FConnections := TInterfaceList.Create;
  FConnLock := TCriticalSection.Create;
end;


destructor  TAx25Device.Destroy;
var
  N: Integer;
begin
  // the device thread has ended (DeInit); it disconnects its connections itself
  for N := FConnections.Count - 1 downto 0 do begin
    (FConnections[N] as IConnection).Release;
  end;
  FConnections.Free;
  FConnLock.Free;
  FEngine.Free;
  CloseHandle (FWake);
  inherited;
end;


procedure   TAx25Device.DeInit;
var
  T: TThread;
begin
  T := FThread;
  if (assigned (T)) then T.Terminate;
  SetEvent (FWake);
  inherited;
end;


procedure   TAx25Device.Restore;
begin
  // the links of the own layer 2 do not survive the end of the program
end;


procedure   TAx25Device.Wake;
begin
  SetEvent (FWake);
end;


procedure   TAx25Device.UpdateAx25Params (const aText: String);
begin
  FEngine.Lock;
  try
    FEngine.SetParams (ParseAx25Params (aText));
  finally
    FEngine.Unlock;
  end;
end;


function    TAx25Device.TransportService (aNow: Cardinal; var aError: String): Cardinal;
begin
  Result := INFINITE;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Connection list


function    TAx25Device.FindConnection (aHandle: Integer): IConnection;
var
  N: Integer;
begin
  Result := nil;
  FConnLock.Enter;
  try
    for N := 0 to FConnections.Count - 1 do begin
      if ((FConnections[N] as IConnection).Handle = aHandle) then begin
        Result := FConnections[N] as IConnection;
        break;
      end;
    end;
  finally
    FConnLock.Leave;
  end;
end;


function    TAx25Device.TakeConnection (aHandle: Integer): IConnection;
var
  N: Integer;
begin
  Result := nil;
  FConnLock.Enter;
  try
    for N := 0 to FConnections.Count - 1 do begin
      if ((FConnections[N] as IConnection).Handle = aHandle) then begin
        Result := FConnections[N] as IConnection;
        FConnections.Delete (N);
        break;
      end;
    end;
  finally
    FConnLock.Leave;
  end;
end;


procedure   TAx25Device.AddConnection (C: IConnection);
begin
  FConnLock.Enter;
  try
    FConnections.Add (C);
  finally
    FConnLock.Leave;
  end;
end;


function    TAx25Device.Snapshot: TInterfaceList;
var
  N: Integer;
begin
  Result := TInterfaceList.Create;
  FConnLock.Enter;
  try
    for N := 0 to FConnections.Count - 1 do Result.Add (FConnections[N]);
  finally
    FConnLock.Leave;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Device thread


procedure   TAx25Device.RefreshOwnCalls;
var
  L: TStringList;
  N, M: Integer;
  C: TMyCall;
begin
  // copy under the lock of the own calls only (see FlexnetDeviceU)
  L := TStringList.Create;
  try
    MyCalls.BeginRead;
    try
      for N := 0 to MyCalls.Count - 1 do begin
        C := MyCalls[N];
        for M := 0 to C.SSIDCount - 1 do L.Add (C.CallWithSSID[M]);
      end;
    finally
      MyCalls.EndRead;
    end;
    FEngine.Lock;
    try
      FEngine.SetOwnCalls (L);
    finally
      FEngine.Unlock;
    end;
  finally
    L.Free;
  end;
end;


procedure   TAx25Device.Monitor (E: TAx25Event; aMonitor: Cardinal);
var
  M: TMonitorFrame;
  B, Content: Boolean;
begin
  Content := false;
  case E.Frame.Kind of
    AX_I: begin
      B := ((aMonitor and MonitorInformation) <> 0);
      Content := ((aMonitor and MonitorInformationContent) <> 0);
    end;
    AX_UI: begin
      B := ((aMonitor and MonitorUnproto) <> 0);
      Content := true;
    end;
    else begin
      B := ((aMonitor and MonitorStatus) <> 0);
    end;
  end;
  if (not B) or (not assigned (ChannelList)) then exit;
  M.Device := No;
  M.Port := 0;
  M.Src := IdToStr (E.Frame.Src);
  M.Dest := IdToStr (E.Frame.Dest);
  M.Digis := ViaToStr (E.Frame.Via, true);
  M.Pid := E.Frame.Pid;
  if (E.Frame.Kind <= AX_UI) then M.FrameType := E.Frame.Kind else M.FrameType := 0;
  M.RXSeq := E.Frame.NR;
  M.TXSeq := E.Frame.NS;
  M.Command := E.Frame.Cmd;
  M.PollFinal := E.Frame.PF;
  M.Dama := E.Frame.Dama;
  M.TxDel := 0;
  M.Sent := E.Sent;
  if (Content) then M.Text := E.Frame.Info else M.Text := '';
  ChannelList.Monitor (M);
end;


// An incoming connect, or a link that was set up again (aReset): the old connection is gone,
// the link is up; create a new connection as for an incoming connect.
procedure   TAx25Device.Incoming (E: TAx25Event; aReset: Boolean);
const
  MethodName = 'Incoming';
var
  C: IConnection;
  Ch: IChannelForConnection;
  Keep: Boolean;
begin
  C := TConnection.Create (self);
  Keep := false;
  try
    C.Path := E.Path;
    C.RealPath := C.Path;
    C.MyCall := E.MyCall;
    C.Handle := E.Handle;
    C.Outgoing := false;

    case C.IsIncomingConnectAllowed of

      ic_accept: begin
        Ch := ChannelList.NextFreeChannel as IChannelForConnection;
        if (assigned (Ch)) then begin
          C.ChannelRef := Ch;
          C.SendConnectText := true;
          C.RemoteCommandsPossible := true;
          // the link and the connection must be known together: the next frame may already
          // carry data for the connection
          FEngine.Lock;
          try
            if (not aReset) then FEngine.Accept (E.Handle);
            AddConnection (C);
          finally
            FEngine.Unlock;
          end;
          Keep := true;
          DebOut (self, MethodName, 'Verbindungswunsch von %s angenommen.', [C.Call]);
          C.ConnectionEstablished;
        end else begin
          DebOut (self, MethodName, 'Verbindungswunsch von %s abgelehnt (kein freier Kanal).', [C.Call]);
          FEngine.Lock;
          try
            if (not aReset) then FEngine.Accept (E.Handle);
            FEngine.SendData (E.Handle, RemotePrompt + SAllPortsBusy + #13);
            FEngine.Disconnect (E.Handle);
          finally
            FEngine.Unlock;
          end;
        end;
      end;

      ic_ignore: begin
        DebOut (self, MethodName, 'Verbindungswunsch von %s ignoriert.', [C.Call]);
        FEngine.Lock;
        try
          if (aReset) then FEngine.Disconnect (E.Handle, true) else FEngine.Refuse (E.Handle, false);
        finally
          FEngine.Unlock;
        end;
      end;

      else begin
        DebOut (self, MethodName, 'Verbindungswunsch von %s abgelehnt.', [C.Call]);
        FEngine.Lock;
        try
          if (aReset) then FEngine.Disconnect (E.Handle, true) else FEngine.Refuse (E.Handle, true);
        finally
          FEngine.Unlock;
        end;
      end;

    end;

  finally
    if (not Keep) then C.Release;
    C := nil;
    SetEvent (FWake);
  end;
end;


procedure   TAx25Device.HandleEvents (aEvents: TList; aMonitor: Cardinal);
const
  MethodName = 'HandleEvents';
var
  N: Integer;
  E: TAx25Event;
  C: IConnection;
begin
  for N := 0 to aEvents.Count - 1 do begin
    E := TAx25Event (aEvents[N]);
    aEvents[N] := nil;
    try

      case E.Kind of

        ae_monitor: begin
          Monitor (E, aMonitor);
        end;

        ae_data: begin
          C := FindConnection (E.Handle);
          if (assigned (C)) then C.ReceiveTextData (E.Text);
        end;

        ae_incoming: begin
          if (not Terminated) then begin
            Incoming (E, false);
          end else begin
            FEngine.Lock;
            try
              FEngine.Refuse (E.Handle, true);
            finally
              FEngine.Unlock;
            end;
          end;
        end;

        ae_connected: begin
          C := FindConnection (E.Handle);
          if (assigned (C)) and (C.ConnectionStatus = vs_connect) then C.ConnectionEstablished;
        end;

        ae_disconnected: begin
          C := TakeConnection (E.Handle);
          if (assigned (C)) then begin
            case E.Reason of
              ar_busy: C.Disconnected (dr_busy);
              ar_linkfailure: C.Disconnected (dr_linkfailure);
              else C.Disconnected (dr_normal);
            end;
            C.Release;
          end;
        end;

        ae_linkreset: begin
          DebOut (self, MethodName, 'LINK RESET mit %s', [E.Path]);
          C := TakeConnection (E.Handle);
          if (assigned (C)) then begin
            C.Disconnected (dr_normal);
            C.Release;
            C := nil;
          end;
          if (not Terminated) then Incoming (E, true);
        end;

        ae_framereject: begin
          C := FindConnection (E.Handle);
          if (assigned (C)) then C.ChannelPrompt (Format (SFrameReject, [E.Text]), dt_pgp);
        end;

        ae_connectrequest: begin
          DebOut (self, MethodName, 'Verbindungswunsch von %s abgewiesen.', [E.Path]);
        end;

      end;

    finally
      C := nil;
      E.Free;
    end;
  end;
  aEvents.Clear;
end;


procedure   TAx25Device.Run;
const
  MethodName = 'Run';
var
  Outbox: TStringList;
  Received: TStringList;
  Events: TList;
  Conns: TInterfaceList;
  Infos: array of TAx25LinkInfo;
  Known: array of Boolean;
  Refused: array of Boolean;
  Handles: array[0..MAXIMUM_WAIT_OBJECTS - 1] of THandle;
  HandleCount: Integer;
  C: IConnection;
  Q: TStringQueue;
  N, Room: Integer;
  S, Frame, RadioName, RadioID, ReadyText, Failure: String;
  More: Boolean;
  Now, LastTick, LastRefresh, Timeout, T: Cardinal;
  Mon: Cardinal;
  R: IRadioChannel;
begin

  try

    if (not TransportOpen (RadioName, RadioID, ReadyText)) then exit;

    Outbox := TStringList.Create;
    Received := TStringList.Create;
    Events := TList.Create;
    Failure := '';

    try

      FEngine.Lock;
      try
        FEngine.KillAll;
        FEngine.TakeOutbox (Outbox);
        FEngine.TakeEvents (Events);
        FEngine.SetParams (ParseAx25Params (Ax25ParamsText));
        FRunning := true;
      finally
        FEngine.Unlock;
      end;
      Outbox.Clear;
      for N := 0 to Events.Count - 1 do TAx25Event (Events[N]).Free;
      Events.Clear;

      R := TRadioChannel.Create (self);
      R.Name := RadioName;
      R.Handle := 0;
      // the ID is stored (UI channel, connect history) and has to stay the same when devices
      // are added, removed or moved
      R.ID := RadioID;
      CriticalSection.Enter;
      try
        FRadioChannel := R;
      finally
        CriticalSection.Leave;
      end;
      R := nil;

      SetStatus (gs_ready, ReadyText);

      LastTick := GetTickCount;
      LastRefresh := LastTick - RefreshInterval;
      Mon := 0;

      while (not Terminated) do begin

        Now := GetTickCount;
        if (Now - LastRefresh >= RefreshInterval) then begin
          LastRefresh := Now;
          RefreshOwnCalls;
          if (assigned (Config)) then Mon := Config.Monitor else Mon := 0;
        end;

        // read what has arrived, outside the engine lock (a serial transport answers the
        // TNC while reading); after many frames (discarded ones count as well) the others
        // get a turn first
        More := false;
        while (Received.Count < MaxReceive) and (TransportReceive (Frame)) do Received.Add (Frame);
        if (Received.Count >= MaxReceive) then More := true;

        Conns := Snapshot;

        try

          SetLength (Infos, Conns.Count);
          SetLength (Known, Conns.Count);
          SetLength (Refused, Conns.Count);

          FEngine.Lock;
          try

            FEngine.Monitoring := ((Mon and MonitorEnabled) <> 0);

            Now := GetTickCount;
            FEngine.Advance (Now - LastTick);
            LastTick := Now;

            for N := 0 to Received.Count - 1 do begin
              if (Received[N] <> '') then FEngine.Input (Received[N]);
            end;

            for N := 0 to Conns.Count - 1 do begin
              C := Conns[N] as IConnection;
              Room := RxLimit - (C as IConnectionForModule).ReceiveQueue.Count;
              FEngine.SetHostRoom (C.Handle, Room);
              Q := C.DeviceQueue;
              Known[N] := FEngine.LinkInfo (C.Handle, Infos[N]);
              Refused[N] := false;
              if (Known[N]) then begin
                while (Infos[N].Unack < TxLimit) and (not Q.isEmpty) do begin
                  S := Q.current;
                  if (not FEngine.SendData (C.Handle, S)) then begin
                    Refused[N] := true;
                    break;
                  end;
                  Q.dequeue;
                  Inc (Infos[N].Unack);
                end;
              end;
            end;

            FEngine.Process;

            FEngine.TakeOutbox (Outbox);
            FEngine.TakeEvents (Events);

            for N := 0 to Conns.Count - 1 do begin
              C := Conns[N] as IConnection;
              if (Known[N]) then Known[N] := FEngine.LinkInfo (C.Handle, Infos[N]);
            end;

            Timeout := FEngine.NextTimeout;

          finally
            FEngine.Unlock;
          end;

          Received.Clear;

          TransportSend (Outbox);
          HandleEvents (Events, Mon);

          // channel access and the like; it may want to come back before the next timer
          T := TransportService (GetTickCount, Failure);
          if (T < Timeout) then Timeout := T;

          // status line, and what to wait for
          Handles[0] := FWake;
          Handles[1] := TransportEvent;
          HandleCount := 2;
          for N := 0 to Conns.Count - 1 do begin
            C := Conns[N] as IConnection;
            if (Known[N]) then begin
              with C.Status do begin
                Ax25state := MapState (Infos[N].State);
                Unack := Infos[N].Unack + C.DeviceQueue.Count;
                Tries := Infos[N].Tries;
                Frack := (Infos[N].T1 + 500) div 1000;
                Maxframe := Infos[N].MaxFrame;
              end;
              if (Infos[N].State = ST_DSCRQ) and (C.ConnectionStatus = vs_connected) then begin
                C.ConnectionStatus := vs_disconnect;
              end;
            end;
            if (HandleCount + 2 > MAXIMUM_WAIT_OBJECTS) then begin
              // more connections than events: look again soon
              if (Timeout > 50) then Timeout := 50;
              continue;
            end;
            // data to send, as long as layer 2 takes more. While the link is being set up
            // or cleared, layer 2 refuses data; the queue event stays set then, and waiting
            // for it would spin. The frame that ends that state wakes the loop anyway.
            if (Known[N]) and (not Refused[N]) and (Infos[N].Unack < TxLimit) then begin
              Handles[HandleCount] := C.DeviceQueue.Event.Handle;
              Inc (HandleCount);
            end;
            // received data waiting for the connection
            if ((C as IConnectionForModule).ReceiveQueue.Count >= RxLimit) then begin
              Handles[HandleCount] := (C as IConnectionForModule).ReceiveQueue.EmptyEvent.Handle;
              Inc (HandleCount);
            end;
          end;
          C := nil;

        finally
          Conns.Free;
        end;

        if (Failure <> '') then break;
        if (Terminated) then break;

        FEngine.Lock;
        try
          if (FEngine.HasOutput) then More := true;
        finally
          FEngine.Unlock;
        end;
        if (More) then continue;

        if (Timeout > 1000) then Timeout := 1000;
        Windows.WaitForMultipleObjects (HandleCount, PWOHandleArray (@Handles[0]), false, Timeout);

      end;

    finally

      // no more calls from the main thread; disconnect the links and their connections
      FEngine.Lock;
      try
        FRunning := false;
        FEngine.KillAll;
        FEngine.TakeOutbox (Outbox);
        FEngine.TakeEvents (Events);
      finally
        FEngine.Unlock;
      end;

      CriticalSection.Enter;
      try
        FRadioChannel := nil;
      finally
        CriticalSection.Leave;
      end;

      if (Failure = '') then begin
        try
          TransportSend (Outbox);
        except
        end;
      end;

      try
        HandleEvents (Events, 0);
      except
      end;

      // connections whose link did not exist (any more)
      while (true) do begin
        FConnLock.Enter;
        try
          N := FConnections.Count - 1;
          if (N >= 0) then begin
            C := FConnections[N] as IConnection;
            FConnections.Delete (N);
          end;
        finally
          FConnLock.Leave;
        end;
        if (N < 0) then break;
        try
          C.Disconnected (dr_normal);
        except
        end;
        C.Release;
        C := nil;
      end;

      try
        TransportClose;
      except
      end;
      Outbox.Free;
      Received.Free;
      for N := 0 to Events.Count - 1 do TAx25Event (Events[N]).Free;
      Events.Free;

      if (Failure <> '') then begin
        SetStatus (gs_error, Failure);
      end else if (not Terminated) then begin
        SetStatus (gs_error, 'Abbruch nach Fehler');
      end;

    end;

  except

    on E: Exception do begin
      ShowUnhandledException (E, ClassName, MethodName);
      raise;
    end;

  end;

end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Calls from the main thread


function    TAx25Device.RadioChannels (var aRadioChannels: Array of IRadioChannel): Integer;
begin
  CriticalSection.Enter;
  try
    if (assigned (FRadioChannel)) then begin
      aRadioChannels[0] := FRadioChannel;
      Result := 1;
    end else begin
      Result := 0;
    end;
  finally
    CriticalSection.Leave;
  end;
end;


function    TAx25Device.EstablishConnection (aRadioChannel: IRadioChannel; var aCall: String; var aMyCall: String;
                                             aChannelObj: IChannel; var Connection: IConnection): TConnectError;
const
  MethodName = 'EstablishConnection';
var
  C: IConnection;
  SsidIterator: TSsidIterator;
  K, Release: Boolean;
  H: Integer;
  R: TAx25ConnectResult;
  Running: Boolean;
begin
  Result := vf_unknown;
  C := TConnection.Create (self);
  Release := true;
  try
    C.Path := aCall;
    C.MyCall := aMyCall;
    C.RealPath := C.Path;
    C.Outgoing := true;
    C.SendConnectText := false;
    C.RemoteCommandsPossible := true;
    // before the link exists: its first event may follow at once
    C.ChannelRef := aChannelObj as IChannelForConnection;

    SsidIterator := TSsidIterator.Create (C.MyCall);
    try
      K := SsidIterator.Reset;
      while (true) do begin
        if (not K) then begin
          DebOut (self, MethodName, 'Keine freie SSID gefunden.');
          Result := vf_nossid;
          break;
        end;
        C.MyCall := SsidIterator.Callsign;
        R := cr_badcall;
        H := 0;
        FEngine.Lock;
        try
          Running := FRunning;
          if (Running) then begin
            R := FEngine.Connect (C.MyCall, C.Path, H);
            if (R = cr_ok) then begin
              C.Handle := H;
              AddConnection (C);
            end;
          end;
        finally
          FEngine.Unlock;
        end;
        if (not Running) then begin
          Result := vf_deviceerror;
          break;
        end;
        case R of
          cr_ok: begin
            SetEvent (FWake);
            Result := vf_ok;
            Release := false;
            break;
          end;
          cr_exists: begin
            K := SsidIterator.Next;
          end;
          else begin
            DebOut (self, MethodName, 'Ung'#$FC'ltiger Pfad: %s > %s', [C.MyCall, C.Path]);
            Result := vf_unknown;
            break;
          end;
        end;
      end;
    finally
      SsidIterator.Free;
    end;
  finally
    if (Release) then begin
      C.Release;
      C := nil;
    end;
  end;
  Connection := C;
end;


procedure   TAx25Device.TerminateConnection (aConnectionObj: IConnection);
var
  L: TDisconnectLevel;
  H: Integer;
  G: Boolean;
begin
  assert (assigned (aConnectionObj));
  L := aConnectionObj.DiscLevel;
  H := aConnectionObj.Handle;
  FEngine.Lock;
  try
    G := (FRunning) and (assigned (FindConnection (H)));
    if (G) then begin
      case L of
        dl_end: FEngine.Disconnect (H);
        dl_cancel: FEngine.Disconnect (H, true);
        dl_kill: FEngine.Kill (H);
      end;
    end;
  finally
    FEngine.Unlock;
  end;
  SetEvent (FWake);
  if (G) and (L in [dl_end, dl_cancel, dl_kill]) then aConnectionObj.DiscLevelDone;
end;


function    TAx25Device.SendUI (aRadioChannel: IRadioChannel; aDestination, aMyCall, aText: String): Boolean;
begin
  FEngine.Lock;
  try
    Result := (FRunning) and (FEngine.SendUI (aMyCall, aDestination, aText));
  finally
    FEngine.Unlock;
  end;
  SetEvent (FWake);
end;


end.

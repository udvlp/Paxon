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


unit AxudpDeviceU;

// AXUDP device: AX.25 frames in UDP datagrams to one other station (a node or another
// terminal). Paxon runs layer 2 itself (Ax25DeviceU, Ax25U); this unit adds the UDP socket
// and the settings.


interface


uses
  Classes, Windows, SysUtils, Controls,
  GlobalU, InterfacesU, DeviceU, Ax25DeviceU, AxudpSocketU;


type

  TAxudpParams = record
    Host: String;
    RemotePort: Integer;
    LocalPort: Integer;
    Keepalive: Integer;   // s without a sent datagram until an empty one goes out; 0: never
    Ax25: String;         // layer 2 parameters as in TheFirmware, one per line ("O 7")
  end;


  TAxudpDevice = class (TAx25Device)
  private

    FParams: TAxudpParams;        // changed in the main thread under CriticalSection
    FNewParams: TAxudpParams;
    FHasNewParams: Boolean;

    FSocket: TAxudpSocket;
    FLastHeard: Cardinal;         // device thread
    FLastResolve: Cardinal;
    FLastSent: Cardinal;          // device thread
    FReadyText: String;           // device thread: status text once the remote host is resolved
    FUnresolvedShown: Boolean;    // device thread: the status says that it is not resolved

  protected

    function    TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean; override;
    procedure   TransportClose; override;
    function    TransportReceive (var aFrame: String): Boolean; override;
    procedure   TransportSend (aOutbox: TStrings); override;
    function    TransportEvent: THandle; override;
    function    TransportService (aNow: Cardinal; var aError: String): Cardinal; override;
    function    Ax25ParamsText: String; override;

  public

    class function Name: String; override;
    constructor Create; override;
    destructor  Destroy; override;
    function    SettingsDialog (AOwner: TComponent): Integer; override;
    procedure   CancelSettings; override;
    procedure   ApplySettings; override;
    procedure   Init; override;
    procedure   Save; override;

  end;


const
  AxudpDefaultPort = 10093;
  // NAT routers often forget a UDP port mapping after 30 s without traffic
  AxudpDefaultKeepalive = 25;
  AxudpMaxKeepalive = 3600;


implementation


uses
  Registry, Forms,
  Ax25ParamsU, AxudpDeviceSettingsU;


const
  // the name of the remote station is looked up again at most this often (ms)
  ResolveInterval = 30000;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


class function TAxudpDevice.Name: String;
begin
  Result := 'AXUDP';
end;


constructor TAxudpDevice.Create;
begin
  inherited;
  FParams.Host := '';
  FParams.RemotePort := AxudpDefaultPort;
  FParams.LocalPort := AxudpDefaultPort;
  FParams.Keepalive := AxudpDefaultKeepalive;
  FParams.Ax25 := DefaultAx25ParamsText;
  FHasNewParams := false;
  FSocket := TAxudpSocket.Create;
end;


destructor  TAxudpDevice.Destroy;
begin
  // the device thread has ended (DeInit)
  FSocket.Free;
  inherited;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Settings


function    TAxudpDevice.SettingsDialog (AOwner: TComponent): Integer;
var
  P: TAxudpParams;
begin
  if (FHasNewParams) then P := FNewParams else P := FParams;
  with TAxudpDeviceSettingsForm.Create (AOwner) do begin
    try
      StatusLabel.Caption := StatusText;
      HostEdit.Text := P.Host;
      RemotePortEdit.Text := IntToStr (P.RemotePort);
      LocalPortEdit.Text := IntToStr (P.LocalPort);
      KeepaliveEdit.Text := IntToStr (P.Keepalive);
      ShowAx25Params (P.Ax25, Ax25Controls);
      Result := ShowModal;
      if (Result = mrOk) then begin
        P.Host := Trim (HostEdit.Text);
        // empty or invalid: the old value stays; otherwise limited to 1..65535
        P.RemotePort := StrToIntDef (Trim (RemotePortEdit.Text), P.RemotePort);
        if (P.RemotePort < 1) then P.RemotePort := 1;
        if (P.RemotePort > 65535) then P.RemotePort := 65535;
        P.LocalPort := StrToIntDef (Trim (LocalPortEdit.Text), P.LocalPort);
        if (P.LocalPort < 1) then P.LocalPort := 1;
        if (P.LocalPort > 65535) then P.LocalPort := 65535;
        P.Keepalive := StrToIntDef (Trim (KeepaliveEdit.Text), P.Keepalive);
        if (P.Keepalive < 0) then P.Keepalive := 0;
        if (P.Keepalive > AxudpMaxKeepalive) then P.Keepalive := AxudpMaxKeepalive;
        P.Ax25 := ReadAx25Params (Ax25Controls, P.Ax25);
        FNewParams := P;
        FHasNewParams := true;
      end;
    finally
      Release;
    end;
  end;
end;


procedure   TAxudpDevice.CancelSettings;
begin
  FHasNewParams := false;
end;


procedure   TAxudpDevice.ApplySettings;
var
  Restart: Boolean;
begin
  Restart := (Status <> gs_ready);
  if (FHasNewParams) then begin
    if (FNewParams.Host <> FParams.Host) or (FNewParams.RemotePort <> FParams.RemotePort) or
       (FNewParams.LocalPort <> FParams.LocalPort) then Restart := true;
    CriticalSection.Enter;
    try
      FParams := FNewParams;
    finally
      CriticalSection.Leave;
    end;
    FHasNewParams := false;
    // new links use the new parameters; the connections remain
    if (not Restart) then UpdateAx25Params (FParams.Ax25);
  end;
  if (Restart) then begin
    // Init would otherwise read the parameters saved before
    FRegKey := '';
    Init;
  end;
end;


procedure   TAxudpDevice.Init;
var
  Registry: TRegistry;
  P: TAxudpParams;
begin
  if (FRegKey <> '') then begin
    P := FParams;
    Registry := TRegistry.Create (KEY_READ);
    try
      Registry.RootKey := HKEY_CURRENT_USER;
      if (Registry.OpenKey (FRegKey, false)) then begin
        try
          if (Registry.ValueExists ('Host')) then P.Host := Registry.ReadString ('Host');
          if (Registry.ValueExists ('RemotePort')) then P.RemotePort := Registry.ReadInteger ('RemotePort');
          if (Registry.ValueExists ('LocalPort')) then P.LocalPort := Registry.ReadInteger ('LocalPort');
          if (Registry.ValueExists ('Keepalive')) then P.Keepalive := Registry.ReadInteger ('Keepalive');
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
  // ends a device thread that still runs
  inherited;
end;


procedure   TAxudpDevice.Save;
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
        Registry.WriteString ('Host', FParams.Host);
        Registry.WriteInteger ('RemotePort', FParams.RemotePort);
        Registry.WriteInteger ('LocalPort', FParams.LocalPort);
        Registry.WriteInteger ('Keepalive', FParams.Keepalive);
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


function    TAxudpDevice.Ax25ParamsText: String;
begin
  CriticalSection.Enter;
  try
    Result := FParams.Ax25;
  finally
    CriticalSection.Leave;
  end;
end;


function    TAxudpDevice.TransportOpen (var aRadioName, aRadioID, aReadyText: String): Boolean;
var
  P: TAxudpParams;
begin
  Result := false;

  CriticalSection.Enter;
  try
    P := FParams;
  finally
    CriticalSection.Leave;
  end;

  if (P.Host = '') then begin
    SetStatus (gs_error, 'Keine Gegenstation eingetragen');
    exit;
  end;

  SetStatus (gs_init, Format ('UDP-Port %d', [P.LocalPort]));

  if (not FSocket.Open (P.Host, P.RemotePort, P.LocalPort)) then begin
    SetStatus (gs_error, FSocket.LastError);
    exit;
  end;

  aRadioName := Format ('AXUDP %s:%d', [P.Host, P.RemotePort]);
  // the local port, which only one device can have
  aRadioID := Format ('AXUDP%d', [P.LocalPort]);
  aReadyText := Format ('%s:%d', [P.Host, P.RemotePort]);
  FReadyText := aReadyText;
  FUnresolvedShown := false;
  FLastHeard := GetTickCount;
  FLastResolve := FLastHeard;
  FLastSent := FLastHeard;
  // opens the port mapping of a router at once, so that connects can come in (not before the
  // host name is resolved: TransportService)
  if (P.Keepalive > 0) then FSocket.SendKeepalive;
  Result := true;
end;


procedure   TAxudpDevice.TransportClose;
begin
  FSocket.Close;
end;


function    TAxudpDevice.TransportReceive (var aFrame: String): Boolean;
var
  Bad: Boolean;
begin
  Result := FSocket.Receive (aFrame, Bad);
  if (Result) and (aFrame <> '') then FLastHeard := GetTickCount;
end;


procedure   TAxudpDevice.TransportSend (aOutbox: TStrings);
var
  N: Integer;
  Now: Cardinal;
begin
  // A remote station with a changing address: look its name up again when datagrams come
  // from elsewhere or when it does not answer. Outside the engine lock: the lookup can take
  // a while.
  Now := GetTickCount;
  if (FSocket.RemoteIsName) and (Now - FLastResolve >= ResolveInterval) then begin
    if (FSocket.TakeForeign) or ((aOutbox.Count > 0) and (Now - FLastHeard >= ResolveInterval)) then begin
      FLastResolve := Now;
      FSocket.Reresolve;
    end;
  end;
  for N := 0 to aOutbox.Count - 1 do FSocket.Send (aOutbox[N]);
  if (aOutbox.Count > 0) then FLastSent := Now;
  aOutbox.Clear;
end;


// Keepalive: an empty datagram after Keepalive seconds without any sent datagram. A NAT
// router keeps the port mapping open with it, so that frames of the remote station still
// reach Paxon while no link is up or a link is quiet.
// A host name that could not be resolved when opening: the status shows Init with the reason,
// and the name is looked up again every ResolveInterval; then the device is ready.
function    TAxudpDevice.TransportService (aNow: Cardinal; var aError: String): Cardinal;
var
  K, T: Cardinal;
begin
  CriticalSection.Enter;
  try
    K := FParams.Keepalive * 1000;
  finally
    CriticalSection.Leave;
  end;
  Result := INFINITE;
  if (not FSocket.Resolved) then begin
    if (not FUnresolvedShown) then begin
      SetStatus (gs_init, FSocket.LastError);
      FUnresolvedShown := true;
    end;
    if (aNow - FLastResolve >= ResolveInterval) then begin
      FLastResolve := aNow;
      if (not FSocket.Reresolve) then SetStatus (gs_init, FSocket.LastError);
    end;
    if (not FSocket.Resolved) then Result := ResolveInterval - (aNow - FLastResolve);
  end;
  // resolved here or in TransportSend: ready, and the keepalive goes out at once
  if (FSocket.Resolved) and (FUnresolvedShown) then begin
    FUnresolvedShown := false;
    SetStatus (gs_ready, FReadyText);
    FLastSent := aNow - K;
  end;
  if (K = 0) or (not FSocket.Resolved) then exit;
  if (aNow - FLastSent >= K) then begin
    FSocket.SendKeepalive;
    FLastSent := aNow;
  end;
  T := K - (aNow - FLastSent);
  if (T < Result) then Result := T;
end;


function    TAxudpDevice.TransportEvent: THandle;
begin
  Result := FSocket.Event;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


initialization

  RegisterDevice (TAxudpDevice);

end.

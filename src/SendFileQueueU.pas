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


unit SendFileQueueU;


interface


uses
  Windows, SysUtils, Classes, InterfacesU, GlobalU, SyncObjs, PublisherU,
  SendFileU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  TSendFileQueue = class (TInterfacedObject, ISendFileQueue, IPublisher)

  private

    FList: TInterfaceList;
    FEvent: TEvent;
    FCriticalSection: TCriticalSection;
    FPublisher: TPublisher;
    FCurrent: ISendFile;     // the file being sent (returned by Current), under FCriticalSection

    function    GetCount: Integer; virtual;
    function    GetItems(Index: Integer): ISendFile; virtual;
    function    GetEvent: TEvent; virtual;
    procedure   NotifySubscribers (P: Pointer); overload; virtual;
    procedure   NotifySubscribers; overload; virtual;

  public

    constructor create; virtual;
    destructor  Destroy; override;
    procedure   Release;

    property    Count: Integer read GetCount;
    property    Items [Index: Integer]: ISendFile read GetItems; default;
    procedure   Enqueue (FileSender: ISendFile); virtual;
    function    Dequeue: ISendFile; virtual;
    function    Current: ISendFile; virtual;
    property    Event: TEvent read GetEvent;
    function    Remove (FileSender: ISendFile): Integer; virtual;
    function    RemoveWaiting: Integer; virtual;
    function    WaitingCount: Integer; virtual;
    procedure   Lock; virtual;
    procedure   UnLock; virtual;
    procedure   Subscribe (Subscriber: ISubscriber); virtual;
    procedure   Unsubscribe (Subscriber: ISubscriber); virtual;

  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation


uses
  DebOutU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TSendFileQueue.create;
const
  MethodName = 'create';
begin
  inherited;
  FCriticalSection := TCriticalSection.create;
  FList := TInterfaceList.create;
  FEvent := TEvent.Create (nil, true, false, '');
  FPublisher := TPublisher.create;
end;


destructor  TSendFileQueue.destroy;
const
  MethodName = 'destroy';

begin
  DebOut (self, MethodName, 'begin...');
  Release;
  FPublisher.free;
  FEvent.free;
  FCriticalSection.free;
  inherited;
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.Release;
const
  MethodName = 'Release';

var
  I: Integer;
  D: ISendFile;

begin

  DebOut (self, MethodName, 'begin...');

  FPublisher.Clear;

  FCriticalSection.Enter;
  try
    FEvent.ResetEvent;
    FCurrent := nil;
    if (assigned (FList)) then begin
      for I := FList.Count - 1 downto 0 do begin
        D := FList.Items[I] as ISendFile;
        D.Release;
        D := nil;
        FList.delete (I);
      end;
      FList.free;
      FList := nil;
    end;
  finally
    FCriticalSection.Leave;
  end;

  DebOut (self, MethodName, 'end.');

end;


procedure   TSendFileQueue.Lock;
const
  MethodName = 'Lock';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.UnLock;
const
  MethodName = 'UnLock';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Leave;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.GetCount: Integer;
const
  MethodName = 'GetCount';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  try
    // After Release the list is gone: the queue is empty.
    if (assigned (FList)) then begin
      result := FList.count;
    end else begin
      result := 0;
    end;
  finally
    FCriticalSection.Leave;
  end;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.GetItems (Index: Integer): ISendFile;
const
  MethodName = 'GetItems';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  try
    if (assigned (FList)) then begin
      result := FList.items[Index] as ISendFile;
    end else begin
      result := nil;
    end;
  finally
    FCriticalSection.Leave;
  end;
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.EnQueue (FileSender: ISendFile);
const
  MethodName = 'EnQueue';
var
  Added: Boolean;
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  try
    Added := assigned (FList);
    if (Added) then begin
      assert (FList.IndexOf (FileSender) < 0);
      FList.Add (FileSender);
      FEvent.SetEvent;
    end;
  finally
    FCriticalSection.Leave;
  end;
  if (Added) then begin
    NotifySubscribers;
  end else begin
    // Queue already released (connection closed): discard the file sender.
    DebOut (self, MethodName, 'Warteschlange freigegeben: verworfen.');
    if (assigned (FileSender)) then FileSender.Release;
  end;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.DeQueue: ISendFile;
const
  MethodName = 'DeQueue';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  try
    if (assigned (FList)) then begin
      assert (FList.Count >= 1);
      result := FList.Items[0] as ISendFile;
      FList.delete (0);
      if FList.Count <= 0 then FEvent.ResetEvent;
    end else begin
      result := nil;
    end;
  finally
    FCriticalSection.Leave;
  end;
  if (assigned (result)) then NotifySubscribers;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.Current: ISendFile;
// Returns the first file and marks it as being sent: RemoveWaiting keeps it.
const
  MethodName = 'Current';
var
  Started: Boolean;
begin
  DebOut (self, MethodName, 'begin...');
  Started := false;
  FCriticalSection.Enter;
  try
    if (assigned (FList)) then begin
      assert (FList.Count >= 1);
      result := FList.Items[0] as ISendFile;
      Started := (result <> FCurrent);
      FCurrent := result;
    end else begin
      result := nil;
    end;
  finally
    FCriticalSection.Leave;
  end;
  if (Started) then NotifySubscribers;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.Remove (FileSender: ISendFile): Integer;
const
  MethodName = 'Remove';
begin
  DebOut (self, MethodName, 'begin...');
  FCriticalSection.Enter;
  try
    if (assigned (FList)) then begin
      Result := FList.remove (FileSender);
      if (FileSender = FCurrent) then FCurrent := nil;
      if (FList.Count <= 0) then FEvent.ResetEvent;
    end else begin
      Result := -1;
    end;
  finally
    FCriticalSection.Leave;
  end;
  if (Result >= 0) then NotifySubscribers;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.RemoveWaiting: Integer;
// Removes and releases every file except the one being sent; returns how many.
const
  MethodName = 'RemoveWaiting';
var
  I: Integer;
  D: ISendFile;
  Removed: TInterfaceList;
begin
  DebOut (self, MethodName, 'begin...');
  Removed := TInterfaceList.create;
  try
    FCriticalSection.Enter;
    try
      if (assigned (FList)) then begin
        for I := FList.Count - 1 downto 0 do begin
          D := FList.Items[I] as ISendFile;
          if (D <> FCurrent) then begin
            Removed.Add (D);
            FList.delete (I);
          end;
        end;
        D := nil;
        if (FList.Count <= 0) then FEvent.ResetEvent;
      end;
    finally
      FCriticalSection.Leave;
    end;
    // Released outside the lock, as Release in TConnectionStandard.SendFile.
    result := Removed.Count;
    for I := 0 to Removed.Count - 1 do (Removed.Items[I] as ISendFile).Release;
  finally
    Removed.free;
  end;
  if (result > 0) then NotifySubscribers;
  DebOut (self, MethodName, 'end.');
end;


function    TSendFileQueue.WaitingCount: Integer;
// Number of files that are not being sent.
begin
  FCriticalSection.Enter;
  try
    if (assigned (FList)) then begin
      result := FList.Count;
      if (assigned (FCurrent)) and (FList.IndexOf (FCurrent) >= 0) then dec (result);
    end else begin
      result := 0;
    end;
  finally
    FCriticalSection.Leave;
  end;
end;


function    TSendFileQueue.GetEvent: TEvent;
begin
  result := FEvent;
end;


procedure   TSendFileQueue.Subscribe (Subscriber: ISubscriber);
const
  MethodName = 'Subscribe';
begin
  DebOut (self, MethodName, 'begin...');
  FPublisher.Subscribe (Subscriber);
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.Unsubscribe (Subscriber: ISubscriber);
const
  MethodName = 'Unsubscribe';
begin
  DebOut (self, MethodName, 'begin...');
  FPublisher.Unsubscribe (Subscriber);
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.NotifySubscribers (P: Pointer);
const
  MethodName = 'NotifySubscribers';
begin
  DebOut (self, MethodName, 'begin...');
  FPublisher.NotifySubscribers (P);
  DebOut (self, MethodName, 'end.');
end;


procedure   TSendFileQueue.NotifySubscribers;
begin
  NotifySubscribers (Pointer (self as ISendFileQueue));
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.


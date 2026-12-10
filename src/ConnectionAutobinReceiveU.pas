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


unit ConnectionAutobinReceiveU;


interface


uses
  Classes, Windows, SysUtils, Messages,
  GlobalU, FileStreamUlfU, InterfacesU, SendFileU, ConnectionAbstractU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

type

  TState = (state_unknown, state_ok, state_start, state_data, state_req);

////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  TConnectionAutobinReceive = class (TConnectionAbstract)
  private
    Abort: Boolean;
    SenderActive: Boolean;        // sender got #OK# and has not aborted itself
    CRC: Boolean;
    MyCRC, OtherCRC: Word;
    FileLen, BytesRemaining: Integer;
    FileDate: Integer;
    FileSender: ISendFile;
    LastPacket: Cardinal;         // GetTickCount of the last packet (or of the start)
  protected
    procedure   Idle; override;
  public
    procedure   Init; override;
    procedure   ReceiveData; override;
    procedure   SendData; override;
    procedure   Terminated (Why: TWhyTerminated); override;
  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation


uses
  DebOutU, FolderU, ReceiveFilePostprocessorU, CrcU,
  SoundsU, SoundsConstsU, UnhandledExceptionU;


{$I+}


const
  // ms without a packet until the reception is aborted
  IdleLimit = 10 * 60 * 1000;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


procedure   TConnectionAutobinReceive.Init;
resourcestring
  SInvalidHeader = 'Ungültiger Header.';
  SCannotOpenFile = 'Datei kann nicht geöffnet werden.';

const
  MethodName = 'Init';

var
  L, N, I: Integer;
  S: string;
  Header: string;
  FileName: string;

begin

  UseEvent[e_receivedata] := true;
  UseEvent[e_senddata] := true;

  CanCancel := true;

  LastPacket := GetTickCount;
  IdleInterval := 1000;

  Header := PacketConnection.ReceiveQueue.dequeueLine;

  L := Length (Header);
  if (L > 0) and (Header[L] = #13) then Delete (Header, L, 1);

  DebOut (self, MethodName, 'Header: ' + Header);

  delete (Header, 1, 5); // remove #BIN# at the start

  S := Header;
  I := Pos ('#', Header);
  if (I > 0) then begin
    delete (S, I, MaxInt);
    delete (Header, 1, I - 1);
  end else begin
    Header := '';
  end;
  FileLen := StrToIntDef (S, -1);

  DebOut (self, MethodName, 'Länge: ' + IntToStr(FileLen));

  CRC := false;
  OtherCRC := 0;
  if (copy (Header, 1, 2) = '#|') then begin
    Delete (Header, 1, 2);
    I := Pos ('#', Header);
    if (I > 0) then begin
      S := Copy (Header, 1, I - 1);
      Delete (Header, 1, I - 1);
    end else begin
      S := Header;
      Header := '';
    end;
    try
      OtherCRC := StrToInt (S);
      CRC := true;
    except
      OtherCRC := 0;
    end;
  end;

  if (CRC) then begin
    DebOut (self, MethodName, 'CRC: ' + IntToStr(OtherCRC));
  end else begin
    DebOut (self, MethodName, 'CRC: (keiner)');
  end;

  MyCRC := 0;

  FileDate := -1;

  if (copy (Header, 1, 2) = '#$') then begin
    Delete (Header, 1, 2);
    I := Pos ('#', Header);
    if (I > 0) then begin
      S := Copy (Header, 1, I - 1);
      Delete (Header, 1, I);
    end else begin
      S := Header;
      Header := '';
    end;
    FileDate := StrToIntDef ('$' + S, -1);
  end else if (Copy (Header, 1, 1) = '#') then begin
    Delete (Header, 1, 1);
  end;

  BytesRemaining := FileLen;

  if (Length (Header) > 0) then begin
    FileName := Header;
    N := LastDelimiter ('/\:', FileName);
    if (N > 0) then Delete (FileName, 1, N);
  end else begin
    FileName := '';
  end;

  if (Length (FileName) = 0) then begin
    FileName := PacketConnection.Call + '.dat';
  end;

  assert (Length (FileName) > 0);

  FileSender := TSendFile.create (PacketConnection);

  // old partial files go first
  TidyIncompleteFiles;
  S := CreateIncompleteFile;

  FileSender.Stream := TFileStreamUlf.create;
  (FileSender.Stream as TFileStreamUlf).FileName := S;
  FileSender.SourceFilename := S;

  FileSender.TargetFilename := FileName;

  DebOut (self, MethodName, 'Zieldatei: ' + FileSender.TargetFilename);
  DebOut (self, MethodName, 'Quelldatei: ' + FileSender.SourceFilename);

  Abort := false;

  if (FileLen < 0) then begin

    Abort := true;

  end else begin

    (FileSender.Stream as TFileStreamUlf).Mode := fmCreate or fmShareExclusive;

    // The sender's date goes to the file in the reception folder only (Execute): a BinSplit
    // part waiting for the others keeps the time it was received, else TidyIncompleteFiles
    // could delete it for its old date.
    try
      (FileSender.Stream as TFileStreamUlf).Open;
    except
      Abort := true;
    end;

  end;

  if (Abort) then begin

    // the error sound comes with the end of the transfer (Terminated)
    PacketConnection.SendTextData ('#NO#'#13, true);
    AbortTransfer;

  end else begin

    Sounds.PlayEvent (se_transfer_start, PacketConnection);

    PacketConnection.SendTextData ('#OK#'#13, true);
    SenderActive := true;

    FileSender.SourceFilename := (FileSender.Stream as TFileStreamUlf).FileName;
    FileSender.TransferProtocol := prot_Autobin;
    FileSender.Absolute := FileLen;

    PacketConnection.FileSender := FileSender;

    FileSender.TransferBegin;

    // #BIN#0: no data packet follows, so the transfer is complete right away.
    if (FileLen = 0) then Finish;

  end;

end;


procedure   TConnectionAutobinReceive.ReceiveData;
var
  L: Integer;
  B: Boolean;
  S: string;

begin

  if (PacketConnection.ReceiveQueue.isEmpty) then exit;

  LastPacket := GetTickCount;

  // Steuerpakete (Abbruch, Text des Senders) am ganzen Paket erkennen. Erst
  // danach wird auf die Restlänge gekürzt; sonst landete ein Textpaket am
  // Dateiende zerteilt in der Datei, und ein #ABORT# würde übersehen.
  S := PacketConnection.ReceiveQueue.current;
  L := Length (S);
  B := (L >= 1) and (S[L] = #13) and ((S = '#ABORT#'#13) or (copy (S, 1, 4) = 'SP\-'));

  if (B) then begin

    PacketConnection.ReceiveQueue.dequeue;
    if (S = '#ABORT#'#13) then begin
      Abort := true;
      SenderActive := false;
    end else begin
      if (assigned (PacketConnection.ChannelRef)) then PacketConnection.ChannelReceiveText (copy (S, 5, MaxInt));
    end;

  end else begin

    L := PacketConnection.ReceiveQueue.dequeuePacket (S, BytesRemaining);

    if (L >= 1) then begin
      CalcCRC16OfStringLen (S, L, MyCRC);
      // Schreibfehler (z. B. Datenträger voll) brechen ab. Der CRC läuft über die
      // empfangenen Bytes und würde eine unvollständige Datei sonst als gut melden.
      if (FileSender.Stream.write (S[1], L) <> L) then begin
        Abort := true;
      end else begin
        FileSender.Transfer (L);
        Dec (BytesRemaining, L);
        FileSender.Progress := FileLen - BytesRemaining;
      end;
    end;

  end;

  if (Abort) then begin
    AbortTransfer;
  end else if (BytesRemaining <= 0) then begin
    Finish;
  end;

end;


// A sender that sends nothing for IdleLimit has given up (or the link hangs): the reception is
// aborted, the sender is told with #ABORT# (Terminated).
procedure   TConnectionAutobinReceive.Idle;
begin
  if (GetTickCount - LastPacket >= IdleLimit) then begin
    DebOut (self, 'Idle', 'Kein Paket seit %d s: Empfang abgebrochen.', [IdleLimit div 1000]);
    IdleInterval := INFINITE;
    AbortTransfer;
  end;
end;


procedure   TConnectionAutobinReceive.SendData;
begin
  PacketConnection.DeviceQueue.enqueue (PacketConnection.SendQueue.dequeueLine);
end;


procedure   TConnectionAutobinReceive.Terminated (Why: TWhyTerminated);
resourcestring
  SAutobinOk = 'Autobin-Empfang ok.';
  SAutobinOkWithoutCRC = 'Autobin-Empfang ok. (ohne CRC-Prüfung.)';
  SAutobinCanceled = 'Autobin-Empfang abgebrochen.';
  SAutobinCRCErr = 'Autobin-Empfang CRC-Fehler.';

const
  MethodName = 'Terminated';

var
  S: string;
  ReceiveFilePostprocessor: TReceiveFilePostprocessor;

begin

  // e_finish: after the CRC check below
  case Why of
    e_cancel: Sounds.PlayEvent (se_transfer_cancel, PacketConnection);
    e_abort: Sounds.PlayEvent (se_transfer_error, PacketConnection);
  end;

  if (assigned (PacketConnection)) then begin

    if (Why in [e_cancel, e_abort]) then begin

      // Also on an own abort (write error, exception): otherwise the sender sends
      // the rest of the file, which arrives as text (a #BIN# line even starts a
      // new reception).
      if (SenderActive) then PacketConnection.DeviceQueue.enqueue ('#ABORT#'#13);

    end else if (Why = e_finish) then begin

      if (CRC) then begin
        if (MyCRC = OtherCRC) then begin
          S := SAutobinOk;
        end else begin
          S := SAutobinCRCErr;
          Abort := true;
        end;
      end else begin
        S := SAutobinOkWithoutCRC;
      end;

      if (Abort) then begin
        Sounds.PlayEvent (se_transfer_error, PacketConnection);
      end else begin
        Sounds.PlayEvent (se_transfer_success, PacketConnection);
      end;

      if (PacketConnection.StationType in [st_unknown, st_terminal]) then begin
        PacketConnection.SendTextData (RemotePrompt + S + #13, true);
      end else begin
        if (Abort) then PacketConnection.ChannelPrompt (S + #13, dt_pgp);
      end;

      if (not Abort) then begin
        ReceiveFilePostprocessor := TReceiveFilePostprocessor.create (PacketConnection);
        try
          // report an error, but finish cleaning up below (stream, TransferEnd)
          try
            ReceiveFilePostprocessor.Execute (FileSender, FileDate);
          except
            on E: Exception do ShowUnhandledException (E, ClassName, 'ReceiveFilePostprocessor');
          end;
        finally
          ReceiveFilePostprocessor.free;
        end;
      end;

    end;

    if (Why in [e_cancel, e_abort]) then begin
      if (PacketConnection.StationType in [st_unknown, st_terminal]) then begin
        PacketConnection.SendTextData (#13 + RemotePrompt + SAutobinCanceled + #13, true);
      end else begin
        PacketConnection.ChannelPrompt (SAutobinCanceled + #13, dt_pgp);
      end;
    end;

    if (assigned (PacketConnection.FileSender)) then PacketConnection.FileSender := nil;

  end;

  // FileSender is missing if Init failed early.
  if (assigned (FileSender)) then begin

    FileSender.TransferEnd;

    if (FileSender.Stream is TFileStreamUlf) then begin
      (FileSender.Stream as TFileStreamUlf).Close;
      if (Why <> e_finish) or (Abort) then begin
        // Recycle wirft, wenn der Papierkorb die Datei nicht nimmt (z. B. gesperrt).
        // Das darf das Aufräumen unten nicht überspringen.
        try
          (FileSender.Stream as TFileStreamUlf).Recycle;
        except
          on E: Exception do DebOut (self, MethodName, 'Recycle: ' + E.Message);
        end;
      end;
    end;

    FileSender.release;
    FileSender := nil;

  end;

  inherited;

end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.


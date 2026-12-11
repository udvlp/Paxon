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


unit ConnectionTextSendU;


interface


uses
  Classes, Windows, SysUtils, Messages,
  GlobalU, InterfacesU, SendFileU, ConnectionAbstractU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  TConnectionTextSend = class (TConnectionAbstract)
  private
    Stream: TStream;
    OwnStream: TStream;           // the converted text of a UTF-8 file, freed here
    LastCR: Boolean;
    procedure   ConvertUtf8;
  public
    procedure   Init; override;
    procedure   ReceiveData; override;
    procedure   SendingPossible; override;
    procedure   Terminated (Why: TWhyTerminated); override;
  end;


const
  // A larger text file goes as it is (the largest text file Paxon receives).
  MaxConvertSize = 16 * 1024 * 1024;


// The text S of a file as it goes on the air: a UTF-8 file as Windows-1252, one with a BOM
// (removed) or one that is valid UTF-8 and not plain ASCII; characters without an ANSI form
// become "?". false: S goes as it is. Text in memory (typed) is ANSI already.
function    TextFileToAnsi (const S: String; var T: String): Boolean;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation

{$I+}

uses
  SoundsU, SoundsConstsU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


const
  MB_ERR_INVALID_CHARS = 8;


// S as ANSI text if it is valid UTF-8 (strict, unlike Utf8ToAnsi of Delphi 7); characters
// without an ANSI form become "?".
function    Utf8TextToAnsi (const S: String; var T: String): Boolean;
var
  W: WideString;
  L, N: Integer;
begin
  Result := false;
  T := '';
  if (S = '') then begin
    Result := true;
    exit;
  end;
  L := MultiByteToWideChar (CP_UTF8, MB_ERR_INVALID_CHARS, PChar (S), Length (S), nil, 0);
  if (L <= 0) then exit;
  SetLength (W, L);
  if (MultiByteToWideChar (CP_UTF8, MB_ERR_INVALID_CHARS, PChar (S), Length (S), PWideChar (W), L) <> L) then exit;
  N := WideCharToMultiByte (CP_ACP, 0, PWideChar (W), L, nil, 0, nil, nil);
  if (N <= 0) then exit;
  SetLength (T, N);
  if (WideCharToMultiByte (CP_ACP, 0, PWideChar (W), L, PChar (T), N, nil, nil) <> N) then exit;
  Result := true;
end;


function    TextFileToAnsi (const S: String; var T: String): Boolean;
var
  U: String;
  I: Integer;
  Bom, Ascii: Boolean;
begin
  Result := false;
  T := '';
  U := S;
  Bom := (Copy (U, 1, 3) = #$EF#$BB#$BF);
  if (Bom) then Delete (U, 1, 3);
  Ascii := true;
  for I := 1 to Length (U) do begin
    if (Ord (U[I]) >= $80) then begin
      Ascii := false;
      break;
    end;
  end;
  if (Ascii) then begin
    if (not Bom) then exit;
    T := U;
  end else if (not Utf8TextToAnsi (U, T)) then begin
    // not UTF-8: as it is (without a BOM)
    if (not Bom) then exit;
    T := U;
  end;
  Result := true;
end;


// A UTF-8 file goes as Windows-1252 (the text of packet radio), see TextFileToAnsi. A signed
// file was converted before signing (TSendFilePreprocessor.PGPSign).
procedure   TConnectionTextSend.ConvertUtf8;
var
  S, T: String;
begin
  if (not (Stream is TFileStream)) or (Stream.Size <= 0) or (Stream.Size > MaxConvertSize) then exit;
  SetLength (S, Stream.Size);
  Stream.Position := 0;
  Stream.ReadBuffer (S[1], Length (S));
  if (not TextFileToAnsi (S, T)) then exit;
  OwnStream := TStringStream.Create (T);
  Stream := OwnStream;
end;


procedure   TConnectionTextSend.Init;
begin
  UseEvent [e_receivedata] := true;
  UseEvent [e_sendingpossible] := true;
  CanCancel := true;
  Stream := PacketConnection.FileSender.Stream;
  ConvertUtf8;
  Stream.Position := 0;
  LastCR := false;
  PacketConnection.SendTextData (PacketConnection.FileSender.TextBefore, true, true, false, false);
  Sounds.PlayEvent (se_transfer_start, PacketConnection);
  PacketConnection.FileSender.Absolute := Stream.Size;
  PacketConnection.FileSender.TransferBegin;
end;


procedure   TConnectionTextSend.ReceiveData;
resourcestring
  STextFileSendCanceled = 'Textdatei-Senden abgebrochen.';

var
  S, T: String;
  M: Integer;

begin
  while (not PacketConnection.ReceiveQueue.isEmpty) do begin
    S := PacketConnection.ReceiveQueue.dequeueLine;
    M := Length (S);
    if (M >= 1) then begin
      if (S[1] = '#') or (S[1] = '/') then begin
        if (S[M] = #13) then Delete (S, M, 1);
        T := UpperCase (S);
        if (T = '#ABORT#') or (T = '//ABORT') or (T = '//CUT') then begin
          if (PacketConnection.StationType in [st_unknown, st_terminal]) then
            PacketConnection.SendTextData (RemotePrompt + STextFileSendCanceled + #13, true, false, false, false);
          AbortTransfer;
          break;
        end;
      end;
      PacketConnection.ChannelReceiveText (S);
    end;
  end;
end;


procedure   TConnectionTextSend.SendingPossible;
var
  S: String;
  I, J, N: Integer;
  C: Char;

begin

  SetLength (S, PackLen);
  N := Stream.Read (S[1], PackLen);
  if (N < 0) then N := 0;
  SetLength (S, N);

  if (N <= 0) then begin

    // The end only where the file ends: a read error (e.g. network drive gone;
    // THandleStream.Read then returns 0) is no success, and no text after it follows.
    if (Stream.Position < Stream.Size) then begin
      AbortTransfer;
    end else begin
      Finish;
    end;

  end else begin

    // Line endings for packet radio: CR LF -> CR, LF alone -> CR.
    // A CR LF can be split across two packets, hence LastCR across packets.
    J := 0;
    for I := 1 to N do begin
      C := S[I];
      if (C = #10) then begin
        if (not LastCR) then begin
          Inc (J);
          S[J] := #13;
        end;
      end else begin
        Inc (J);
        S[J] := C;
      end;
      LastCR := (C = #13);
    end;
    SetLength (S, J);

    PacketConnection.FileSender.Progress := PacketConnection.FileSender.Progress + N;

    if (J > 0) then begin
      PacketConnection.FileSender.Transfer (J);
      PacketConnection.DeviceQueue.enqueue (S);
      PacketConnection.ChannelSendText (S);
    end;

  end;

end;


procedure   TConnectionTextSend.Terminated (Why: TWhyTerminated);
begin
  case Why of
    e_finish: Sounds.PlayEvent (se_transfer_success, PacketConnection);
    e_cancel: Sounds.PlayEvent (se_transfer_cancel, PacketConnection);
    e_abort: Sounds.PlayEvent (se_transfer_error, PacketConnection);
  end;
  // the closing text (e.g. /EX for a box) only after a complete file: otherwise
  // the box would file the cut-off text as a complete message
  if (Why = e_finish) then begin
    PacketConnection.SendTextData (PacketConnection.FileSender.TextAfter, true, true, false, false);
  end;
  PacketConnection.FileSender.TransferEnd;
  PacketConnection.FileSender.Release;
  PacketConnection.FileSender := nil;
  Stream := nil;
  OwnStream.Free;
  OwnStream := nil;
  inherited;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.


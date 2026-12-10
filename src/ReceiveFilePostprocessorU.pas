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


unit ReceiveFilePostprocessorU;


interface


uses
  Windows, SysUtils, Classes, InterfacesU, GlobalU, SyncObjs, PublisherU,
  BinSplitPartU, FileStreamUlfU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  TReceiveFilePostprocessor = class
  private

    FSendFile: ISendFile;
    FPacketConnection: IConnectionForModule;

    function    BinSplitCombine: Boolean;

  public

    constructor Create (aConnectionObj: IConnectionForModule);
    destructor  Destroy; override;
    // aFileDate: the sender's date of the file (DOS date and time), -1 if none
    procedure   Execute (aSendFile: ISendFile; aFileDate: Integer = -1);
    procedure   ChannelPrompt (aText: String; aType: TDisplayType);
    class function PartsAsString (const Parts: array of TBinSplitPart; Hex: Boolean): string;

  end;


function    ReceiveFilename (const Name, ReplacementName: String): String;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation

uses
  DebOutU, FolderU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


function    ReceiveFilename (const Name, ReplacementName: String): String;
// Turns a filename supplied by the remote station into a plain filename without a path,
// so that the file can only be created in the receive folder. Like
// TSendFile.SetTargetFilename, it replaces invalid characters and additionally catches empty names, '.', '..'
// and device names (CON, NUL, COM1 ...). ReplacementName is used for an empty name.
var
  I, L, MaxLen: Integer;
  S: String;
begin
  result := ExtractFileName (Name);
  for I := 1 to Length (result) do begin
    if (result[I] in [#$00..#$1F, #$7F, #$81..#$A0, #$FF, '<', '>', ':', '"', '/', '\', '|', '?', '*']) then begin
      result[I] := '_';
    end;
  end;
  // Windows strips trailing dots and spaces anyway ('..' would otherwise be the folder itself).
  L := Length (result);
  while (L > 0) and (result[L] in ['.', ' ']) do Dec (L);
  SetLength (result, L);
  if (result = '') then result := ReplacementName;
  // Keep the full path below MAX_PATH, with room for a ' (n)' suffix of UniqueFilename
  // and a '_' prefix below: shorten the name, keep a sensible extension.
  MaxLen := MAX_PATH - 1 - Length (Folders.Reception) - 12;
  if (MaxLen > 200) then MaxLen := 200;
  if (MaxLen < 16) then MaxLen := 16;
  if (Length (result) > MaxLen) then begin
    S := ExtractFileExt (result);
    if (Length (S) > 16) then S := '';
    result := Copy (result, 1, MaxLen - Length (S));
    L := Length (result);
    while (L > 0) and (result[L] in ['.', ' ']) do Dec (L);
    SetLength (result, L);
    result := result + S;
  end;
  // Device names apply with an extension too ('COM1.txt' writes to the port).
  I := Pos ('.', result);
  if (I > 0) then S := Copy (result, 1, I - 1) else S := result;
  S := AnsiUpperCase (TrimRight (S));
  if (S = 'CON') or (S = 'PRN') or (S = 'AUX') or (S = 'NUL') or (S = 'CONIN$') or (S = 'CONOUT$')
    or ((Length (S) = 4) and ((Copy (S, 1, 3) = 'COM') or (Copy (S, 1, 3) = 'LPT')) and
        (S[4] in ['0'..'9', #$B2, #$B3, #$B9])) then begin
    result := '_' + result;
  end;
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor TReceiveFilePostprocessor.create (aConnectionObj: IConnectionForModule);
begin
  inherited create;
  FPacketConnection := aConnectionObj;
end;


destructor  TReceiveFilePostprocessor.destroy;
begin
  FPacketConnection := nil;
  inherited;
end;


procedure   TReceiveFilePostprocessor.Execute (aSendFile: ISendFile; aFileDate: Integer);
const
  MethodName = 'Execute';

resourcestring
  SFileSaved = 'Empfangene Datei gespeichert:'#13'%s';
  SErrorSavingFile = 'Fehler beim Speichern der Datei:'#13'%s'#13'Die empfangene Datei liegt noch unter:'#13'%s';
  SFileNotSaved = 'Empfangene Datei NICHT gespeichert.';
  SErrorCreatingFolder = 'Empfangene Datei NICHT gespeichert.'#13'Empfangs-Ordner konnte nicht angelegt werden:'#13'%s';

var
  Q, S: string;
  B: Boolean;
  DontCombine: Boolean;
  H: Integer;

begin

  DebOut (self, MethodName, 'begin...');

  DontCombine := false;

  FSendFile := aSendFile;

  FSendFile.Stream.Seek (0, soFromBeginning);

  if (not DontCombine) then begin
    SetLength (S, 5);
    SetLength (S, FSendFile.Stream.read (S[1], 5));
  end;

  // Eine Datei, die nur wie ein BinSplit-Teil beginnt, aber keinen gültigen
  // Header hat, wird wie jede andere Datei gespeichert. Vorher blieb sie
  // unbemerkt im Ordner für unvollständige Dateien liegen.
  B := (not DontCombine) and (S = '>BS<'#10);

  if (B) then begin
    DebOut (self, MethodName, 'ist BINSPLIT-Datei');
    B := BinSplitCombine;
  end;

  if (not B) then begin

    DebOut (self, MethodName, 'ist keine BINSPLIT-Datei');

    try
      B := ForceDirectories (Folders.Reception);
    except
      B := false;
    end;

    if (B) then begin
      S := Folders.Reception + ReceiveFilename (FSendFile.TargetFilename, 'empfang.bin');
      if (FSendFile.Stream is TFileStreamUlf) then begin
        (FSendFile.Stream as TFileStreamUlf).Close;
        Q := (FSendFile.Stream as TFileStreamUlf).FileName;
        if (MoveFileUlf (Q, S, true)) then begin
          if (aFileDate <> -1) then begin
            H := FileOpen (S, fmOpenWrite or fmShareDenyWrite);
            if (H <> -1) then begin
              FileSetDate (H, aFileDate);
              FileClose (H);
            end;
          end;
          ChannelPrompt (Format (SFileSaved, [S]), dt_pgp);
        end else begin
          // Name the kept file: otherwise it stays unnoticed under a hash name in
          // the folder for incomplete files.
          ChannelPrompt (Format (SErrorSavingFile, [S, Q]), dt_pgp);
        end;
      end else begin
        ChannelPrompt (SFileNotSaved, dt_pgp);
      end;
    end else begin
      ChannelPrompt (Format (SErrorCreatingFolder, [Folders.Reception]), dt_pgp);
    end;

  end;

  DebOut (self, MethodName, 'end.');

end;


const
  // Files of one part number that are looked at; more of them are left alone (each candidate
  // can cost a pass over its data for every candidate of the part before).
  MaxCandidates = 16;


// One candidate per part number (Chosen[part index] = index in Candidates[part index]) such
// that each accumulated CRC continues that of the part before: these parts were split from one
// file. false if there is no such choice; aFurthest is then the number of the furthest part no
// candidate fitted for. A search with stepping back, without recursion (a set has up to $FFFF
// parts); a part with the CRC before it from which there is no way to the end is not tried
// again.
function    ChooseParts (const Candidates: array of TList; var Chosen: array of Integer; var aFurthest: Integer): Boolean;
var
  Count, I, K, Furthest: Integer;
  Accs: array of Cardinal;        // Accs[I]: the CRC over the chosen parts before part I
  Next: array of Integer;         // Next[I]: the candidate of part I to try next
  Dead: TStringList;
  A: Cardinal;
  Found: Boolean;
  Key: String;
begin
  Result := false;
  Count := Length (Candidates);
  SetLength (Accs, Count + 1);
  SetLength (Next, Count + 1);
  Dead := TStringList.Create;
  try
    Dead.Sorted := true;
    Dead.Duplicates := dupIgnore;
    I := 0;
    Accs[0] := $FFFFFFFF;
    Next[0] := 0;
    Furthest := 0;
    A := 0;
    while (true) do begin
      if (I = Count) then begin
        Result := true;
        break;
      end;
      Key := IntToHex (I, 4) + IntToHex (Accs[I], 8);
      Found := false;
      K := Next[I];
      if (Dead.IndexOf (Key) < 0) then begin
        while (K < Candidates[I].Count) do begin
          A := Accs[I];
          if (TBinSplitPart (Candidates[I][K]).CheckAccumulatedCRC (A)) then begin
            Found := true;
            break;
          end;
          Inc (K);
        end;
      end;
      if (Found) then begin
        Next[I] := K + 1;
        Chosen[I] := K;
        Accs[I + 1] := A;
        Next[I + 1] := 0;
        Inc (I);
      end else begin
        if (I > Furthest) then Furthest := I;
        Dead.Add (Key);
        if (I = 0) then break;
        Dec (I);
      end;
    end;
  finally
    Dead.Free;
  end;
  aFurthest := Furthest + 1;
end;


function    TReceiveFilePostprocessor.BinSplitCombine: Boolean;
// false: kein gültiger BinSplit-Header oder CRC-Fehler im Teil; die Datei ist dann nicht angefasst.
const
  MethodName = 'BinSplitCombine';

resourcestring
  SPartReceived = 'Teil %d von %s empfangen.';
  SAllPartsAvailable = 'Alle Teile verfügbar. Kombiniere...';
  SPartsMissing = 'Folgende Teile fehlen noch:';
  SDec = 'dez:';
  SHex = 'hex:';
  SCRCError = 'CRC-Fehler:'#13'%s, Teil %d von %d';
  SWrongDataInHeader = 'FEHLER: Falsche Daten im Header.';
  SHeaderInvalidOrTooShort = 'FEHLER: Header ungültig oder zu kurz.';
  SErrorInAccumulatedCRC = 'Fehler im akkumulierten CRC von Teil %d.';
  SReceivedFileNotSavedFolderCouldNotCreateFolder = 'Empfangene Datei NICHT gespeichert.'#13'Empfangs-Ordner konnte nicht angelegt werden:'#13'%s'#13;
  SCannotOpenDestinationFile = 'Kann Zieldatei nicht öffnen:'#13'%s'#13;
  SErrorWritingDestinationFile = 'Fehler beim Schreiben der Zieldatei:'#13'%s'#13;
  SCannotDeleteFile = 'Kann Datei nicht löschen: '#13'%s'#13'%s'#13#13;
  SCannotDeletePart = 'Kann Teil nicht löschen: '#13'%s'#13#13;
  SReceivedFileSaved = 'Empfangene Datei gespeichert:'#13'%s'#13;

var
  ActualPart, AnotherPart: TBinSplitPart;
  Parts: array of TBinSplitPart;
  SR: TSearchRec;
  U, S, T: string;
  I: Integer;
  B, C: Boolean;
  FS: TFileStreamUlf;
  HasError: Boolean;
  Prompt: string;
  DontDelete: Boolean;
  FileWasOpened: Boolean;
  Candidates: array of TList;
  Chosen: array of Integer;
  N: Integer;

begin

  DebOut (self, MethodName, 'begin...');

  Result := true;

  DontDelete := false;

  ActualPart := TBinSplitPart.CreateFromStream (FSendFile.Stream as TFileStreamUlf);
  AnotherPart := nil;

  try

    if (ActualPart.ReadHeader) then begin

      if (ActualPart.Parse) then begin

        if (ActualPart.CheckPartCRC) then begin

          // All parts of the set in the folder, by part number; the one just received first.
          // A part number can be there more than once: a part sent again, or one somebody
          // else made up (the header of a set is on the air, and a set is not bound to a
          // station). Which of them belong together, the accumulated CRCs tell (ChooseParts).
          SetLength (Candidates, ActualPart.PartCount);
          for I := Low(Candidates) to High (Candidates) do Candidates[I] := TList.Create;
          SetLength (Parts, ActualPart.PartCount);
          for I := Low(Parts) to High (Parts) do Parts[I] := nil;

          try

            U := (FSendFile.Stream as TFileStreamUlf).FileName;
            S := ExtractFilePath (U);
            T := ExtractFileName (U);

            Prompt := Format (SPartReceived + #13, [ActualPart.PartNumber, ActualPart.FileName]);

            I := FindFirst (S + '*', faReadOnly or faHidden or faSysFile or faArchive, SR);
            while (I = 0) do begin
              if (CompareText (SR.Name, T) <> 0) then begin
                DebOut (self, MethodName, 'Öffnen: ' + SR.Name + '...');
                try
                  AnotherPart := TBinSplitPart.CreateFromFile (S + SR.Name);
                except
                  AnotherPart := nil;
                end;
                if (assigned (AnotherPart)) then begin
                  try
                    if (AnotherPart.ReadHeader) then begin
                      if (AnotherPart.Parse) then begin
                        if (AnotherPart.PartCount = ActualPart.PartCount)
                          and (AnotherPart.Splitsize = ActualPart.SplitSize)
                          and (AnotherPart.Originalsize = ActualPart.Originalsize)
                          and (AnotherPart.FileName = ActualPart.FileName)
                          and (AnotherPart.Date = ActualPart.Date) then begin
                          DebOut (self, MethodName,
                                  Format ('Ist Teil %3.3d von %3.3d', [AnotherPart.PartNumber, AnotherPart.PartCount]));
                          // Parse has checked part number and part count for valid ranges.
                          // A defective copy is no candidate.
                          if (Candidates [AnotherPart.PartNumber - 1].Count < MaxCandidates - 1)
                            and (AnotherPart.CheckPartCRC) then begin
                            Candidates [AnotherPart.PartNumber - 1].Add (AnotherPart);
                            AnotherPart := nil;
                          end else begin
                            DebOut (self, MethodName, 'CRC-Fehler oder zu viele Kandidaten: übergangen.');
                          end;
                        end else begin
                          DebOut (self, MethodName, 'Passt nicht zu diesem Set.');
                        end;
                      end else begin
                        DebOut (self, MethodName, 'Fehler: Parse');
                      end;
                    end else begin
                      DebOut (self, MethodName, 'Fehler: ReadHeader');
                    end;
                  finally
                    if (assigned (AnotherPart)) then begin
                      AnotherPart.free;
                      AnotherPart := nil;
                    end;
                  end;
                end;
              end;
              I := FindNext (SR);
            end;
            FindClose (SR);

            Candidates [ActualPart.PartNumber - 1].Insert (0, ActualPart);
            // the candidates own it now
            ActualPart := nil;

            B := true;
            for I := Low(Candidates) to High (Candidates) do begin
              if (Candidates[I].Count = 0) then begin
                B := false;
              end else begin
                Parts[I] := TBinSplitPart (Candidates[I][0]);
              end;
            end;

            if (B) then begin

              // all parts present

              Prompt := Prompt + SAllPartsAvailable + #13#13;

              HasError := false;

              DebOut (self, MethodName, 'Überprüfe akkumulierten CRC...');
              SetLength (Chosen, Length (Candidates));
              if (ChooseParts (Candidates, Chosen, I)) then begin
                for I := Low(Parts) to High (Parts) do begin
                  Parts[I] := TBinSplitPart (Candidates[I][Chosen[I]]);
                end;
              end else begin
                Prompt := Prompt + Format (SErrorInAccumulatedCRC, [I]);
                HasError := true;
              end;

              if (not HasError) then begin

                try
                  C := ForceDirectories (Folders.Reception);
                except
                  C := false;
                end;

                if (not C) then begin
                  Prompt := Prompt + Format (SReceivedFileNotSavedFolderCouldNotCreateFolder, [Folders.Reception]);
                  HasError := true;
                end;

              end;

              if not HasError then begin

                FS := TFileStreamUlf.create;

                try

                  FS.FileName := CreateUniqueFile (Folders.Reception + ReceiveFilename (Parts[0].FileName, 'binsplit.bin'));
                  FS.Mode := fmCreate or fmShareDenyWrite;
                  FileWasOpened := false;
                  try
                    FS.Open;
                    FileWasOpened := true;
                  except
                    Prompt := Prompt + Format (SCannotOpenDestinationFile, [FS.FileName]);
                    HasError := true;
                  end;

                  // Only write to an opened target file, otherwise only further error messages follow.
                  if (FileWasOpened) then begin
                    for I := Low(Parts) to High (Parts) do begin
                      try
                        Parts[I].WriteToStream (FS);
                      except
                        Prompt := Prompt + Format (SErrorWritingDestinationFile, [FS.FileName]);
                        HasError := true;
                        break;
                      end;
                    end;
                  end;

                  if (HasError) then begin
                    try
                      // Only delete a target file we created ourselves.
                      if (FileWasOpened) and (not DontDelete) then FS.Delete;
                    except
                      on E: Exception do begin
                        Prompt := Prompt + Format (SCannotDeleteFile, [FS.FileName, E.Message]);
                      end;
                    end;
                  end else begin
                    // The set is combined: its parts go, and with them the candidates that
                    // were not taken. They would never be combined, and would count as parts
                    // of the set should it come again.
                    for I := Low(Candidates) to High (Candidates) do begin
                      for N := 0 to Candidates[I].Count - 1 do begin
                        try
                          if (not DontDelete) then TBinSplitPart (Candidates[I][N]).Stream.Delete;
                        except
                          Prompt := Prompt + Format (SCannotDeletePart, [TBinSplitPart (Candidates[I][N]).Stream.FileName]);
                        end;
                      end;
                    end;
                  end;

                  if not HasError then begin

                    Prompt := Prompt + Format (SReceivedFileSaved, [FS.FileName]);

                  end;

                finally

                  FS.Close;
                  FS.free;

                end;

              end;

              ChannelPrompt (Prompt, dt_pgp);

            end else begin

              // not all parts present

              Prompt := Prompt + SPartsMissing + #13;
              Prompt := Prompt + SDec + ' ' + PartsAsString (Parts, false) + #13;
              Prompt := Prompt + SHex + ' ' + PartsAsString (Parts, true) + #13;
              ChannelPrompt (Prompt, dt_pgp);

            end;

          finally

            for I := Low(Candidates) to High (Candidates) do begin
              for N := 0 to Candidates[I].Count - 1 do TBinSplitPart (Candidates[I][N]).Free;
              Candidates[I].Free;
            end;

          end;

        end else begin

          ChannelPrompt (Format (SCRCError + #13, [ActualPart.FileName, ActualPart.PartNumber, ActualPart.PartCount]), dt_pgp);
          // Not combined: Execute stores the file like any other instead of leaving
          // it in the folder for incomplete files.
          Result := false;

        end;

      end else begin

        ChannelPrompt (SWrongDataInHeader + #13, dt_pgp);
        Result := false;

      end;

    end else begin

      ChannelPrompt (SHeaderInvalidOrTooShort + #13, dt_pgp);
      Result := false;

    end;

    assert (not assigned (AnotherPart));

  finally

    if (assigned (ActualPart)) then ActualPart.Free;

  end;

  DebOut (self, MethodName, 'end.');

end;


class function TReceiveFilePostprocessor.PartsAsString (const Parts: array of TBinSplitPart; Hex: Boolean): string;

  function Test (I: Integer): Boolean;
  begin
    result := not assigned (Parts[I])
  end;

  function AsString (I: Integer): string;
  begin
    if (Hex) then begin
      result := IntToHex (I + 1, 2);
    end else begin
      result := IntToStr (I + 1);
    end;
  end;

var
  B: Boolean;
  S: string;
  N: Integer;
  H: Integer;
begin
  result := '';
  B := false;
  S := '';
  H := -1;
  for N := High (Parts) downto Low(Parts) do begin
    if (Test(N)) then begin
      H := N;
      break;
    end;
  end;
  if H < 0 then Exit;
  for N := Low(Parts) to H do begin
    if (Test (N)) then begin
      if (N < H) and (test(N+1)) then begin
        if not B then begin
          B := true;
          S := S + AsString (N) + '..';
        end;
      end else begin
        B := false;
        S := S + AsString (N);
        if N < H then S := S + ', ';
      end;
    end;
  end;
  result := S;
end;


procedure   TReceiveFilePostprocessor.ChannelPrompt (aText: String; aType: TDisplayType);
const
  MethodName = 'ChannelPrompt';
begin
  DebOut (self, MethodName, aText);
  if assigned (FPacketConnection) then FPacketConnection.ChannelPrompt (aText, aType);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.


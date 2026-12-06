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


unit Ax25ParamsU;

// The layer 2 parameters of the devices with Paxon's own AX.25 (AXUDP, KISS, 6PACK). They are
// stored as text in the notation of TheFirmware (one per line, times in 10 ms, e.g. "O 7"),
// so settings of earlier versions stay valid; the settings dialogs show them in fields of
// their own.


interface


uses
  SysUtils, Classes, StdCtrls, Ax25U;


type

  // the fields of the "AX.25" page of a settings dialog
  TAx25ParamControls = record
    MaxFrame: TEdit;        // 1..7
    Rtt: TEdit;             // initial round trip time, ms
    Tries: TEdit;           // 0 = unlimited
    T2: TEdit;              // delay of the acknowledgement, ms
    T3: TEdit;              // link check, s, 0 = off
    IPoll: TEdit;           // poll with an I frame shorter than this, bytes
    MaxLinks: TEdit;
    Digipeat: TCheckBox;
    UIPoll: TCheckBox;
  end;


const
  DefaultAx25ParamsText = 'O 7'#13#10'F 300'#13#10'N 10'#13#10'@T2 10'#13#10'@T3 18000'#13#10'@I 60'#13#10'R 0'#13#10'Y 10'#13#10'@U 0';


// Reads the layer 2 parameters in the notation of TheFirmware (times in 10 ms):
// O maxframe, F initial round trip time (below 16: x 50), N tries (0 = unlimited),
// @T2 delay of the acknowledgement, @T3 link check (0 = off), @I poll with an I frame
// shorter than this, R digipeater (0/1), Y links at most, @U UI frames with poll (0/1).
// Lines that cannot be read are ignored.
function    ParseAx25Params (const aText: String): TAx25Params;
// The other way round
function    FormatAx25Params (const aParams: TAx25Params): String;

// Fills the fields from the stored text
procedure   ShowAx25Params (const aText: String; const aControls: TAx25ParamControls);
// The text for the values in the fields; a field that cannot be read keeps the value of aOld
function    ReadAx25Params (const aControls: TAx25ParamControls; const aOld: String): String;


implementation


const
  MinRtt = 200;             // ms; F below 16 would mean x 50
  MaxRtt = 300000;
  MaxT2 = 300000;
  MaxT3 = 30000;            // s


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


function    FormatAx25Params (const aParams: TAx25Params): String;
begin
  with aParams do begin
    Result := Format ('O %d'#13#10'F %d'#13#10'N %d'#13#10'@T2 %d'#13#10'@T3 %d'#13#10'@I %d'#13#10'R %d'#13#10'Y %d'#13#10'@U %d',
                      [MaxFrame, Irtt div 10, N2, T2 div 10, T3 div 10, IPoll, Ord (Digipeat), MaxLinks, Ord (UIPoll)]);
  end;
end;


procedure   ShowAx25Params (const aText: String; const aControls: TAx25ParamControls);
var
  P: TAx25Params;
begin
  P := ParseAx25Params (aText);
  with aControls do begin
    MaxFrame.Text := IntToStr (P.MaxFrame);
    Rtt.Text := IntToStr (P.Irtt);
    Tries.Text := IntToStr (P.N2);
    T2.Text := IntToStr (P.T2);
    T3.Text := IntToStr (P.T3 div 1000);
    IPoll.Text := IntToStr (P.IPoll);
    MaxLinks.Text := IntToStr (P.MaxLinks);
    Digipeat.Checked := P.Digipeat;
    UIPoll.Checked := P.UIPoll;
  end;
end;


function    ReadField (aEdit: TEdit; aOld, aMin, aMax: Integer): Integer;
begin
  Result := StrToIntDef (Trim (aEdit.Text), aOld);
  if (Result < aMin) then Result := aMin else if (Result > aMax) then Result := aMax;
end;


function    ReadAx25Params (const aControls: TAx25ParamControls; const aOld: String): String;
var
  P: TAx25Params;
begin
  P := ParseAx25Params (aOld);
  with aControls do begin
    P.MaxFrame := ReadField (MaxFrame, P.MaxFrame, 1, 7);
    P.Irtt := ReadField (Rtt, P.Irtt, MinRtt, MaxRtt);
    P.N2 := ReadField (Tries, P.N2, 0, 127);
    P.T2 := ReadField (T2, P.T2, 10, MaxT2);
    P.T3 := ReadField (T3, P.T3 div 1000, 0, MaxT3) * 1000;
    P.IPoll := ReadField (IPoll, P.IPoll, 0, AxMaxInfo + 1);
    P.MaxLinks := ReadField (MaxLinks, P.MaxLinks, 1, 100);
    P.Digipeat := Digipeat.Checked;
    P.UIPoll := UIPoll.Checked;
  end;
  Result := FormatAx25Params (P);
end;


end.

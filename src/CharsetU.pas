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


unit CharsetU;


// Text on the air: Paxon works in the Windows ANSI code page 1252; newer stations write
// UTF-8. Received text is read character by character: a valid UTF-8 sequence becomes its
// character in 1252 ('?' where 1252 has none), any other byte stays as it is. A sequence cut
// by the end of a packet waits for the rest. Sent text goes out in 1252 or, for a station
// that writes UTF-8 (or set so in the menu Connection > Character set), in UTF-8.


interface


type

  // What a connection sends text in (menu Connection > Character set; Latin-1 unless set
  // otherwise); received text is always recognised. cs_auto: UTF-8 once the other station
  // has written UTF-8.
  TCharset = (cs_auto, cs_latin1, cs_utf8);


// aText received, as 1252. Carry holds the start of a UTF-8 sequence from the end of the
// last piece and gets the one at the end of this piece; SawUtf8 becomes true when the piece
// held a UTF-8 character.
function    DecodeText (const aText: String; var Carry: String; var SawUtf8: Boolean): String;

// aText (1252) in UTF-8.
function    EncodeUtf8 (const aText: String): String;

// How many bytes of aText from aStart on go into one packet of at most aMax bytes without
// cutting a UTF-8 sequence.
function    Utf8ChunkLength (const aText: String; aStart, aMax: Integer): Integer;


implementation


const
  // the characters of 0x80..0x9F in code page 1252; the five undefined ones stay C1 controls
  CP1252_80: array [$80..$9F] of Word = (
    $20AC, $0081, $201A, $0192, $201E, $2026, $2020, $2021,
    $02C6, $2030, $0160, $2039, $0152, $008D, $017D, $008F,
    $0090, $2018, $2019, $201C, $201D, $2022, $2013, $2014,
    $02DC, $2122, $0161, $203A, $0153, $009D, $017E, $0178);


// The length of the UTF-8 sequence that begins with B (2..4); 0 for ASCII, a continuation
// byte or a byte no sequence begins with.
function    Utf8Len (B: Byte): Integer;
begin
  case B of
    $C2..$DF: result := 2;
    $E0..$EF: result := 3;
    $F0..$F4: result := 4;
    else      result := 0;
  end;
end;


// Whether the K-th byte (K >= 2) of a sequence that begins with Lead may be B.
function    Utf8Follows (Lead, B: Byte; K: Integer): Boolean;
begin
  if (K = 2) then begin
    case Lead of
      $E0: result := (B >= $A0) and (B <= $BF);   // no overlong form
      $ED: result := (B >= $80) and (B <= $9F);   // no surrogate
      $F0: result := (B >= $90) and (B <= $BF);   // no overlong form
      $F4: result := (B >= $80) and (B <= $8F);   // not above U+10FFFF
      else result := (B >= $80) and (B <= $BF);
    end;
  end else begin
    result := (B >= $80) and (B <= $BF);
  end;
end;


// The code point of the whole, valid sequence of N bytes at S[I]; -1 if there is none.
function    Utf8Char (const S: String; I, N: Integer): Integer;
var
  K, CP: Integer;
  Lead: Byte;
begin
  result := -1;
  if (N < 2) or (I + N - 1 > Length (S)) then exit;
  Lead := Ord (S[I]);
  for K := 2 to N do begin
    if (not Utf8Follows (Lead, Ord (S[I + K - 1]), K)) then exit;
  end;
  case N of
    2:   CP := Lead and $1F;
    3:   CP := Lead and $0F;
    else CP := Lead and $07;
  end;
  for K := 2 to N do begin
    CP := (CP shl 6) or (Ord (S[I + K - 1]) and $3F);
  end;
  result := CP;
end;


// How many bytes at the end of S begin a UTF-8 sequence that is not complete yet.
function    OpenTail (const S: String): Integer;
var
  L, I, N, K: Integer;
  B: Byte;
begin
  result := 0;
  L := Length (S);
  I := L;
  while (I >= 1) and (I > L - 3) do begin
    B := Ord (S[I]);
    N := Utf8Len (B);
    if (N > 0) then begin
      if (L - I + 1 < N) then begin
        for K := 2 to L - I + 1 do begin
          if (not Utf8Follows (B, Ord (S[I + K - 1]), K)) then exit;
        end;
        result := L - I + 1;
      end;
      exit;
    end;
    if (B < $80) or (B > $BF) then exit;
    dec (I);
  end;
end;


// A code point as a character of code page 1252; '?' where it has none.
function    CharOf (CP: Integer): Char;
var
  B: Integer;
begin
  if (CP < $80) or ((CP >= $A0) and (CP <= $FF)) then begin
    result := Chr (CP);
    exit;
  end;
  for B := $80 to $9F do begin
    if (CP1252_80[B] = CP) then begin
      result := Chr (B);
      exit;
    end;
  end;
  result := '?';
end;


function    DecodeText (const aText: String; var Carry: String; var SawUtf8: Boolean): String;
var
  S: String;
  L, I, N, K, CP: Integer;
begin
  S := Carry + aText;
  L := Length (S);
  K := OpenTail (S);
  Carry := copy (S, L - K + 1, K);
  dec (L, K);
  SetLength (result, L);
  N := 0;
  I := 1;
  while (I <= L) do begin
    K := Utf8Len (Ord (S[I]));
    if (K > 0) and (I + K - 1 <= L) then CP := Utf8Char (S, I, K) else CP := -1;
    inc (N);
    if (CP >= 0) then begin
      result[N] := CharOf (CP);
      SawUtf8 := true;
      inc (I, K);
    end else begin
      result[N] := S[I];
      inc (I);
    end;
  end;
  SetLength (result, N);
end;


function    EncodeUtf8 (const aText: String): String;
var
  I, N, CP: Integer;
  B: Byte;
begin
  SetLength (result, Length (aText) * 3);
  N := 0;
  for I := 1 to Length (aText) do begin
    B := Ord (aText[I]);
    if (B < $80) then begin
      inc (N);
      result[N] := aText[I];
    end else begin
      if (B <= $9F) then CP := CP1252_80[B] else CP := B;
      if (CP < $800) then begin
        result[N + 1] := Chr ($C0 or (CP shr 6));
        result[N + 2] := Chr ($80 or (CP and $3F));
        inc (N, 2);
      end else begin
        result[N + 1] := Chr ($E0 or (CP shr 12));
        result[N + 2] := Chr ($80 or ((CP shr 6) and $3F));
        result[N + 3] := Chr ($80 or (CP and $3F));
        inc (N, 3);
      end;
    end;
  end;
  SetLength (result, N);
end;


function    Utf8ChunkLength (const aText: String; aStart, aMax: Integer): Integer;
var
  Rest, N: Integer;
begin
  Rest := Length (aText) - aStart + 1;
  if (aMax < 4) then aMax := 4;
  N := Rest;
  if (N > aMax) then begin
    N := aMax;
    // the byte after the packet must not continue a sequence: the sequence, lead byte
    // included, goes into the next packet
    while (N > 0) and (Ord (aText[aStart + N]) >= $80) and (Ord (aText[aStart + N]) <= $BF) do dec (N);
    if (N <= 0) then N := aMax;
  end;
  result := N;
end;


end.

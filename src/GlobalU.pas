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


unit GlobalU;


interface


uses
  Windows, Classes, SysUtils, Messages, SyncObjs, Forms, Graphics, ShellAPI, ActiveX;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


const
  ApplicationName = 'Paxon';
  WindowCaptionName = 'Paxon';

  ConsoleFontName = 'Paxon';             // Paxon.ttf next to Paxon.exe, see SetConsoleFont
  ConsoleFontNameSmall = 'Paxon Small';  // for 75 %
  // The modern console font: IBM Plex Mono Medium (SIL Open Font License 1.1) with the
  // alternate g, sharp s, # and l of its stylistic sets ss02, ss05, ss06 and ss08 as the usual
  // glyphs, renamed (Tools\MakeModernTtf.py); the file ModernFontFile next to Paxon.exe; GDI
  // knows it by this family name. As in Paxon NT.
  ConsoleFontNameModern = 'Paxon Modern';
  ModernFontFile = 'PaxonModern.ttf';
  ConsoleFontPercents: array[0..6] of Integer = (75, 100, 125, 150, 200, 250, 300);

  RootRegKey = '\Software\Ulf Haueisen\' + ApplicationName;

  RemotePrompt: String = '<' + ApplicationName + '>: ';

  crAppstarting = 1;

  PackLen = 256;

  IncompleteFiles = 'Incomplete Files\';

  faReadOnly  = $00000001;
  faHidden    = $00000002;
  faSysFile   = $00000004;
  faVolumeID  = $00000008;
  faDirectory = $00000010;
  faArchive   = $00000020;
  faAnyFile   = $0000003F;


var
  Version: String;
  VersionIsPrivate: Boolean;
  WindowCaption: String;   // "Paxon 3.8.3034": title of the main window
  DesktopWindow: HWnd;
  ApplicationDataPath: String;
  IncompleteFilesPath: string;
  HighColor: Boolean;   // at least 16-bit color depth
  ModernFontLoaded: Boolean = false;   // ModernFontFile is loaded (TMainWindow.FontInit)
  QuitEvent: TSimpleEvent;


type
  TStationType = (
    st_first,
    st_unknown,
    st_digi,
    st_box,
    st_convers,
    st_terminal,
    st_cluster,
    st_last
  );


type
  TCTextRec = record
    Key: String;
    StationType: TStationType;
  end;


const
  CTextKey: Array[0..38] of TCTextRec = (
    (Key: 'DieBox'; StationType: st_box),
    (Key: 'BayBox'; StationType: st_box),
    (Key: 'OpenBCM'; StationType: st_box),
    (Key: 'BayCom-Mailbox'; StationType: st_box),
    (Key: 'TheBox'; StationType: st_box),
    (Key: 'BBS'; StationType: st_box),
    (Key: 'DVMS '; StationType: st_box),
    (Key: '[FBB'; StationType: st_box),
    (Key: '[DP-'; StationType: st_box),
    (Key: '3NET '; StationType: st_digi),
    (Key: '(3)NET '; StationType: st_digi),
    (Key: 'XNet'; StationType: st_digi),
    (Key: '(X)Net'; StationType: st_digi),
    (Key: 'X-Net'; StationType: st_digi),
    (Key: 'DAMA'; StationType: st_digi),
    (Key: 'DosNET'; StationType: st_digi),
    (Key: 'LinuxNet'; StationType: st_digi),
    (Key: 'PCNet'; StationType: st_digi),
    (Key: '(PC)Net'; StationType: st_digi),
    (Key: 'Digi '; StationType: st_digi),
    (Key: 'TNN '; StationType: st_digi),
    (Key: 'RMNC/FlexNet'; StationType: st_digi),
    (Key: 'PC/FlexNet'; StationType: st_digi),
    (Key: 'TheNetNode'; StationType: st_digi),
    (Key: 'SNET'; StationType: st_digi),
    (Key: 'Digiware'; StationType: st_digi),
    (Key: 'NetCHL'; StationType: st_digi),
    (Key: 'BPQ'; StationType: st_digi),
    (Key: 'TheNet'; StationType: st_digi),
    (Key: 'SuperVozelj'; StationType: st_digi),
    (Key: 'ItaNet'; StationType: st_digi),
    (Key: '[TNOS'; StationType: st_digi),
    (Key: 'Node'; StationType: st_digi),
    (Key: 'network'; StationType: st_digi),
    (Key: 'Interlink'; StationType: st_digi),
    (Key: 'FALCon/DigiWare'; StationType: st_digi),
    (Key: 'Logins:'; StationType: st_box),
    (Key: 'Convers'; StationType: st_convers),
    (Key: 'Mailbox'; StationType: st_box)
  );


type
  PaxonException = class (Exception)
    constructor Create (Obj: TObject; const Method: string; const Text: string); overload;
    constructor Create (Obj: TObject; Method: string; Text: string; const Args: array of const); overload;
  end;


function    WaitForMultipleObjects (const Objects: Array of Integer; Timeout: Cardinal): Integer;
function    Recycle (FileName: String): Boolean;
function    UniqueFilename (Filename: String): String;
// UniqueFilename, and the file created there empty (exclusively)
function    CreateUniqueFile (Filename: String): String;
procedure   ProcessPaintMessages;
function    GetLastErrorText: String; overload;
function    GetLastErrorText (F: DWord): String; overload;
function    DateTimeToUnixTime (DT: TDateTime): Integer;
function    UnixTimeToDateTime (UT: Integer): TDateTime;
function    SetScrollLock (aValue: Boolean): boolean;
function    ExtractSSID (Call: string): Integer;
function    StripSSID (Call: string): string;
function    MoveFileUlf (ExistingFileName: string; var NewFileName: string; RenameUnique: Boolean): Boolean;
function    WrapTextUlf (const Line, BreakStr: string; BreakChars: TSysCharSet; MaxCol: Integer): string;
procedure   SetConsoleFont (F: TFont; Percent: Integer; Modern: Boolean = false);
function    ConsoleFontLeading (F: TFont): Integer;
function    CreateIncompleteFile: String; overload;
function    CreateIncompleteFile (MD5: String): String; overload;

// Deletes the partial files of the folder for incomplete files (*.pxf, also BinSplit parts
// waiting for the others) not changed for IncompleteMaxAge days with their DIDADIT resume
// data (*.pxi), and resume data without its file. Returns the size of all files left in the
// folder. Other files stay, and so does one that cannot be deleted (a reception writes it).
// Called at the start of the program (TidyIncompleteFilesInBackground) and before each
// reception into the folder.
function    TidyIncompleteFiles: Int64;
procedure   TidyIncompleteFilesInBackground;
// What the folder for incomplete files may hold with aFree bytes free on its drive (< 0:
// unknown): min(IncompleteMax, aFree / 2).
function    IncompleteFilesQuota (aFree: Int64): Int64;

const
  IncompleteMaxAge = 30;                       // days
  IncompleteMax = Int64 (8) * 1024 * 1024 * 1024;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation


uses
  Registry, ComCtrls, DebOutU, MD5U, ShlObj;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


procedure   InitVersion;
var
  B, P: PChar;
  L: integer;
  S: String;

begin

  Version := '?.?.?';
  WindowCaption := WindowCaptionName;

  VersionIsPrivate := true;
  GetMem (B, 4096);
  try

    if GetFileVersionInfo (PChar(Forms.Application.ExeName), 0, 4096, B) then begin

      P := nil;
      if (VerQueryValue (B, '\', Pointer(P), Cardinal(L))) and (assigned (P)) then begin
        with PVSFixedFileInfo(P)^ do begin
          Version := Format ('%d.%d.%d', [dwFileVersionMS shr 16 and $FFFF, dwFileVersionMS and $FFFF, dwFileVersionLS and $FFFF]);
          WindowCaption := Format ('%s %d.%d.%d', [WindowCaptionName, dwFileVersionMS shr 16 and $FFFF, dwFileVersionMS and $FFFF, dwFileVersionLS and $FFFF]);
          VersionIsPrivate := (dwFileFlags and VS_FF_PRIVATEBUILD) <> 0;
        end;
      end;

      if (VerQueryValue (B, '\StringFileInfo\040704E4\SpecialBuild', Pointer(P), Cardinal(L))) then begin
        if (assigned (P)) and (L > 0) then begin
          if (P[L-1] = #0) then dec (L);
          SetString (S, P, L);
          if (L > 0) then begin
            SetLength (S, StrLen(PChar(S)));
            if (not (S[1] in ['-', '/'])) then Version := Version + ' ';
            Version := Version + S;
          end;
        end;
      end;

    end;

  finally
    FreeMem (B);
  end;

end;


function    WaitForMultipleObjects (const Objects: Array of Integer; Timeout: Cardinal): Integer;
begin
  Result := Windows.WaitForMultipleObjects (High (Objects) - Low (Objects) + 1, PWOHandleArray(@Objects), false, Timeout);
end;


function    Recycle (FileName: String): Boolean;
var
  FileOp: TSHFileOpStruct;
begin
  FillChar (FileOp, SizeOf (FileOp), 0 );
  with FileOp do begin
    wFunc  := FO_DELETE;
    pFrom  := PChar(FileName + #0 + #0);
    pTo    := nil;
    fFlags := FOF_ALLOWUNDO or FOF_NOCONFIRMATION or FOF_SILENT;
  end;
  Result := (ShFileOperation (FileOp) = 0);
end;


function    UniqueFilename (Filename: String): String;
// A free name: also a folder of that name counts as taken (FileExists is false for folders,
// MoveFile fails on them all the same).

  function NameTaken (const Name: String): Boolean;
  begin
    Result := (GetFileAttributes (PChar (Name)) <> $FFFFFFFF);
  end;

var
  I: Integer;
  S, T, U: String;
begin
  if (NameTaken (FileName)) then begin
    I := 1;
    while (true) do begin
      T := ExtractFileName (FileName);
      U := ExtractFileExt (FileName);
      T := Copy (T, 1, Length (T) - Length (U));
      S := ExtractFilePath (FileName) + T + ' (' + IntToStr (I) + ')' + U;
      if (not NameTaken (S)) then break;
      Inc (I);
    end;
    result := S;
  end else begin
    result := Filename;
  end;
end;


function    CreateUniqueFile (Filename: String): String;
// Two transfers of the same file name at the same time must not get the same name: the name
// is taken by creating the file, which fails if another one has just created it. On another
// error the name is returned all the same; opening it reports the error.
var
  H: THandle;
  E: DWord;
  Tries: Integer;
begin
  Tries := 0;
  while (true) do begin
    Inc (Tries);
    Result := UniqueFilename (Filename);
    H := CreateFile (PChar (Result), GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
    if (H <> INVALID_HANDLE_VALUE) then begin
      CloseHandle (H);
      break;
    end;
    E := GetLastError;
    if ((E <> ERROR_FILE_EXISTS) and (E <> ERROR_ALREADY_EXISTS)) or (Tries >= 100) then break;
  end;
end;


procedure   ProcessPaintMessages;
var
  Msg: TMsg;
begin
  while PeekMessage (Msg, 0, wm_Paint, wm_Paint, pm_NoRemove) do begin
    case Integer(GetMessage(Msg, 0, wm_Paint, wm_Paint)) of
      -1: Exit;
      0: begin PostQuitMessage(Msg.WParam); Exit; end;
    end;
    DispatchMessage(Msg);
  end;
end;


function    GetLastErrorText: String; overload;
begin
  result := GetLastErrorText (GetLastError);
end;


function    GetLastErrorText (F: DWord): String; overload;
var
  S: Array[0..250] of Char;
begin
  if FormatMessage (FORMAT_MESSAGE_FROM_SYSTEM or FORMAT_MESSAGE_MAX_WIDTH_MASK, nil, F, 0, S, 100, nil) = 0 then begin
    StrPCopy (S, 'Nr. ' + IntToStr (F));
  end;
  result := String (S);
end;


const
  UnixStartDate: TDateTime = 25569.0;

function    DateTimeToUnixTime (DT: TDateTime): Integer;
begin
  result := Round ((DT - UnixStartDate) * 86400);
end;


function    UnixTimeToDateTime (UT: Integer): TDateTime;
begin
  result := (UT / 86400) + UnixStartDate;
end;


function    SetScrollLock (aValue: Boolean): boolean;
var
  A: TKeyBoardState;
begin
  GetKeyBoardState (A);
  Result := A[vk_scroll] <> 0;
  if (aValue) then A[vk_scroll] := 255 else A[vk_scroll] := 0;
  SetKeyBoardState (A);
end;


function    ExtractSSID (Call: String): Integer;
var
  I: Integer;
begin
  I := Pos ('-', Call);
  if I > 0 then begin
    result := StrToIntDef (copy (Call, i+1, MaxInt), 0)
  end else begin
    result := 0;
  end;
end;


function    StripSSID (Call: string): string;
var
  I: Integer;
begin
  I := Pos ('-', Call);
  if (I > 0) then begin
    result := Copy (Call, 1, I - 1);
  end else begin
    result := Call;
  end;
end;


procedure   InitApplicationDataPath;
// The roaming application data folder of the user, from the shell (not from the registry key
// "Shell Folders", which only mirrors it for old programs and may lack the value; Paxon
// used to write a guessed path into it).
resourcestring
  SApplicationDataPathError = 'Fehler beim Erstellen des Ordners Anwendungsdaten.';

var
  P: array[0..MAX_PATH] of Char;

begin

  ApplicationDataPath := '';

  if (SHGetSpecialFolderPath (0, P, CSIDL_APPDATA, true)) then begin
    ApplicationDataPath := IncludeTrailingPathDelimiter (String (P)) + 'Ulf Haueisen\' + ApplicationName + '\';
  end;

  if (ApplicationDataPath = '') or (not (ForceDirectories (ApplicationDataPath))) then begin
    MessageBox (GetDesktopWindow, PChar(SApplicationDataPathError), ApplicationName, MB_OK or MB_ICONSTOP);
    Halt (4);
  end;

end;


function    MoveFileUlf (ExistingFileName: string; var NewFileName: string; RenameUnique: Boolean): Boolean;
// If RenameUnique = false, the function fails if the target file already exists
const
  DebPrefix = 'MoveFileUlf: ';
var
  B: Boolean;
  E: DWord;
  S: string;
  Tries: Integer;
begin
  result := false;
  DebOut (DebPrefix + 'begin...');
  DebOut (DebPrefix + 'Quelle: ' + ExistingFileName);
  DebOut (DebPrefix + 'Ziel (ursprünglich): ' + NewFileName);
  Tries := 0;
  if (Length (ExistingFileName) > 0) and (Length (NewFileName) > 0) then begin
    while true do begin
      inc (Tries);
      if RenameUnique then begin
        S := UniqueFileName (NewFileName);
      end else begin
        S := NewFileName;
      end;
      B := MoveFile (PChar(ExistingFileName), PChar(S));
      if (B) then begin
        NewFileName := S;
        DebOut (DebPrefix + 'Ziel (endgültig): ' + NewFileName);
        result := true;
        break;
      end else begin
        E := GetLastError;
        DebOut (DebPrefix + 'Fehler: ' + IntToStr(E) + ', ' + GetLastErrorText (E));
        if (E = ERROR_ALREADY_EXISTS) or (E = ERROR_FILE_EXISTS) then begin
          // With RenameUnique another attempt with a new name (the name may have been
          // taken in the meantime), but not endlessly
          if (not RenameUnique) or (Tries >= 10) then begin
            break;
          end;
        end else begin
          DebOut (DebPrefix + 'Unbekannter Fehler, Exit...');
          break;
        end;
      end;
    end;
  end else begin
    DebOut (DebPrefix + 'Quell- oder Zieldateiname leer...');
  end;
  DebOut (DebPrefix + 'end.');
end;


procedure   SetConsoleFont (F: TFont; Percent: Integer; Modern: Boolean);
// Paxon.ttf (Tools\MakeTtf.py) holds the bitmap fonts of earlier versions as outlines with
// embedded bitmaps: "Paxon", 8x12, at 12 pixels per em for 100 %, larger sizes scale it; and
// "Paxon Small", 8x9, for 75 %, where scaling would lose rows. Both add a pixel above and below
// the cell to the line height. Without antialiasing: ClearType or grey smoothing would give the
// pixel edges coloured or grey fringes (the embedded bitmaps avoid them where a control ignores
// the quality). TFont has no quality setting in Delphi 7, hence the handle; TFont.Assign shares
// it, but changing Name, Size or Style creates a new one with default quality: always set the
// console font here.
//
// Modern (if its file could be loaded): IBM Plex Mono, as in Paxon NT. It is 0.6 em wide: 10/9
// of the height in pixels per em gives the cells of Paxon's font, 8 pixels wide at 12 pixels
// (13 per em). Smoothed as the system smooths text (ClearType unless switched off, as in
// Paxon NT); its line is trimmed by the console (ConsoleFontLeading).
var
  LF: TLogFont;
  H: Integer;
  Quality: Byte;
begin
  if (Percent < 50) or (Percent > 400) then Percent := 100;
  F.Charset := ANSI_CHARSET;
  F.Pitch := fpFixed;
  F.Style := [];
  H := (12 * Percent + 50) div 100;
  Quality := NONANTIALIASED_QUALITY;
  if (Modern) and (ModernFontLoaded) then begin
    F.Name := ConsoleFontNameModern;
    F.Height := - ((H * 10 + 4) div 9);
    Quality := DEFAULT_QUALITY;
  end else if (Percent = 75) then begin
    F.Name := ConsoleFontNameSmall;
    F.Height := -9;
  end else begin
    F.Name := ConsoleFontName;
    F.Height := -H;
  end;
  if (GetObject (F.Handle, SizeOf (LF), @LF) = SizeOf (LF)) then begin
    LF.lfQuality := Quality;
    F.Handle := CreateFontIndirect (LF);
  end;
end;


// Pixels a console adds above and below the cell of the font F (TConsole.Leading): the line of
// the modern font (1.3 em) is a pixel shorter at top and bottom per 13 pixels per em, which
// accents and descenders leave free, as in Paxon NT. 0 for Paxon's fonts.
function    ConsoleFontLeading (F: TFont): Integer;
begin
  if (CompareText (F.Name, ConsoleFontNameModern) = 0) then Result := - (Abs (F.Height) div 13)
  else Result := 0;
end;


function    WrapTextUlf (const Line, BreakStr: string; BreakChars: TSysCharSet; MaxCol: Integer): string;
var
  Col, Pos: Integer;
  LinePos, LineLen: Integer;
  BreakPos: Integer;
  QuoteChar, CurChar: Char;
begin
  Col := 1;
  Pos := 1;
  LinePos := 1;
  BreakPos := 0;
  QuoteChar := ' ';
  LineLen := Length (Line);
  if (BreakChars = []) then BreakChars := [#13, #10, ' ', '.', ',', '-'];
  Result := '';
  while (Pos <= LineLen) do begin
    CurChar := Line[Pos];
    if CurChar in LeadBytes then begin
      Inc (Pos);
      Inc (Col);
    end else
      if (CurChar in BreakChars) then begin
        if QuoteChar = ' ' then BreakPos := Pos
      end;
    Inc (Pos);
    Inc (Col);
    if ((Col > MaxCol) and (BreakPos > LinePos)) then begin
      Col := Pos - BreakPos;
      Result := Result + Copy (Line, LinePos, BreakPos - LinePos + 1);
      while (Pos <= LineLen) and (Line[Pos] in BreakChars) do Inc (Pos);
      if (Pos < LineLen) then begin
        Result := Result + BreakStr;
      end;
      Inc (BreakPos);
      LinePos := BreakPos;
    end;
  end;
  Result := Result + Copy (Line, LinePos, MaxInt);
end;


function    CreateIncompleteFile (MD5: String): String;
const
  DebPrefix = 'CreateIncompleteFile: ';

var
  Path, S: String;
  H: THandle;

begin

  DebOut (DebPrefix + 'begin...');

  Path := ApplicationDataPath + IncompleteFiles;
  ForceDirectories (Path);

  result := '';

  S := Path + MD5 + '.pxf';

  DebOut (DebPrefix + S);

  H := CreateFile (PChar(S), GENERIC_READ or GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if (H <> INVALID_HANDLE_VALUE) then begin
    CloseHandle (H);
    result := S;
  end;

  DebOut (DebPrefix + 'end.');

end;


type
  TIncompleteEntry = record
    Name: String;
    Size: Int64;
    Old: Boolean;
  end;


function    TidyIncompleteFiles: Int64;
const
  DebPrefix = 'TidyIncompleteFiles: ';
var
  Path, Ext, F: String;
  SR: TSearchRec;
  Files: array of TIncompleteEntry;
  N, M, I: Integer;
  Now64, T: Int64;
  FT: TFileTime;
  Gone: Boolean;
begin
  Result := 0;
  Path := ApplicationDataPath + IncompleteFiles;
  GetSystemTimeAsFileTime (FT);
  Now64 := Int64 (FT.dwHighDateTime) shl 32 + FT.dwLowDateTime;
  N := 0;
  if (FindFirst (Path + '*', faReadOnly or faHidden or faSysFile or faArchive, SR) = 0) then begin
    try
      repeat
        if (SR.Attr and faDirectory = 0) then begin
          if (N >= Length (Files)) then SetLength (Files, 2 * N + 16);
          Files[N].Name := SR.Name;
          Files[N].Size := Int64 (SR.FindData.nFileSizeHigh) shl 32 + SR.FindData.nFileSizeLow;
          T := Int64 (SR.FindData.ftLastWriteTime.dwHighDateTime) shl 32 + SR.FindData.ftLastWriteTime.dwLowDateTime;
          // 100 ns units
          Files[N].Old := (Now64 - T > Int64 (IncompleteMaxAge) * 86400 * 10000000);
          Inc (N);
        end;
      until (FindNext (SR) <> 0);
    finally
      FindClose (SR);
    end;
  end;
  for M := 0 to N - 1 do begin
    Ext := LowerCase (ExtractFileExt (Files[M].Name));
    Gone := false;
    if (Ext = '.pxi') then begin
      // resume data goes with its file, or when the file has gone
      F := ChangeFileExt (Files[M].Name, '.pxf');
      Gone := true;
      for I := 0 to N - 1 do begin
        if (CompareText (Files[I].Name, F) = 0) then begin
          Gone := Files[I].Old;
          break;
        end;
      end;
    end else if (Ext = '.pxf') then begin
      Gone := Files[M].Old;
    end;
    if (Gone) and (DeleteFile (Path + Files[M].Name)) then begin
      DebOut (DebPrefix + 'gelöscht: ' + Files[M].Name);
    end else begin
      Inc (Result, Files[M].Size);
    end;
  end;
end;


type
  TTidyThread = class (TThread)
  protected
    procedure   Execute; override;
  end;


procedure   TTidyThread.Execute;
begin
  try
    TidyIncompleteFiles;
  except
  end;
end;


procedure   TidyIncompleteFilesInBackground;
var
  T: TTidyThread;
begin
  T := TTidyThread.Create (true);
  T.FreeOnTerminate := true;
  T.Priority := tpLower;
  T.Resume;
end;


function    IncompleteFilesQuota (aFree: Int64): Int64;
begin
  Result := IncompleteMax;
  if (aFree >= 0) and (aFree div 2 < Result) then Result := aFree div 2;
end;


function    CreateIncompleteFile: String;
const
  DebPrefix = 'CreateIncompleteFile: ';

var
  GUID: TGUID;
  Path, S: String;
  H: THandle;
  N: Integer;

begin

  DebOut (DebPrefix + 'begin...');

  Path := ApplicationDataPath + IncompleteFiles;
  ForceDirectories (Path);

  result := '';

  for N := 1 to 10 do begin

    CoCreateGuid (GUID);
    S := Path + GetMD5 (@GUID, sizeof (GUID)) + '.pxf';

    DebOut (DebPrefix + S);

    H := CreateFile (PChar(S), GENERIC_READ or GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
    if (H <> INVALID_HANDLE_VALUE) then begin
      CloseHandle (H);
      result := S;
      break;
    end;

  end;

  DebOut (DebPrefix + 'end.');

end;


procedure   InitHighColor;
var
  DC: HDC;
  I: Integer;
begin
  DC := GetDC (0);
  try
    I := GetDeviceCaps (DC, BITSPIXEL);
  finally
    ReleaseDC (0, DC);
  end;
  HighColor := (I >= 16);
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


constructor PaxonException.Create (Obj: TObject; const Method, Text: string);
var
  S: String;
begin
  S := Obj.ClassName + '.' + Method;
  if (Text <> '') then S := S + ': ' + Text;
  DebOut ('EXCEPTION: ' + S);
  inherited Create (S);
end;


constructor PaxonException.Create (Obj: TObject; Method, Text: string; const Args: array of const);
begin
  Create (Obj, Method, Format (Text, Args));
end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


initialization

  SetErrorMode (SEM_FAILCRITICALERRORS or SEM_NOOPENFILEERRORBOX);
  Set8087CW ($133F);
  DecimalSeparator := '.';
  QuitEvent := TSimpleEvent.create;
  InitVersion;
  InitApplicationDataPath;
  InitHighColor;
  DesktopWindow := GetDesktopWindow;
  Screen.Cursors[crAppstarting] := LoadCursor (0, IDC_APPSTARTING);

finalization

  // QuitEvent stays until the process ends: if Paxon ends via Halt before Sounds has been freed,
  // the sound thread is still waiting for it.

end.


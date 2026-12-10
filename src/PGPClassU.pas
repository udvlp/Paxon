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


unit PGPClassU;

// OpenPGP signatures with GnuPG. Paxon starts gpg.exe for every operation and reads its
// status lines (--status-file); it does not load a GnuPG library, so a 64-bit GnuPG
// works with the 32-bit Paxon. Passphrases are never handled here: gpg-agent asks for
// them with its pinentry window and may keep them for a while.
//
// Public keys received from other stations go into a key ring of Paxon's own
// ("Station Keys" in the data folder, passed to gpg with --homedir), not into the user's,
// which signs and holds the keys the user trusts. A signature is checked with the user's key
// ring first, then with that one if the key is unknown there.


interface


uses
  Windows, Classes, SysUtils;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


type

  EPGP = class (Exception);

  TPGP = class
  private

    FGpgPath: string;
    FKeyFingerprints: TStringList;

    function    GetVersion: string;
    function    RunGpg (const Args: string; Interactive: Boolean; out StdOut, StdErr: string): Cardinal;

  public

    constructor create;
    destructor  Destroy; override;

    // Version line of gpg.exe and its path, for display
    property    Version: string read GetVersion;
    property    GpgPath: string read FGpgPath;

    // Fills SL with the secret keys that can sign. Result: index of the key with the fingerprint
    // Preferred, otherwise 0; -1 if there is no such key.
    function    GetPrivateKeys (SL: TStrings; const Preferred: string): Integer;
    // Fingerprint of the key with this index in the last result of GetPrivateKeys
    function    KeyFingerprint (Index: Integer): string;

    // Clear-signs Source (CR, LF or CRLF line ends) with the key aKey (fingerprint). The result
    // has CR line ends. Raises EPGP with the message of gpg if signing fails or is cancelled.
    function    Sign (const aKey, aComment, Source: string): string;
    // Checks a clear-signed message and returns the text for the channel window (a key unknown
    // in the user's key ring is looked up in the one of the station keys)
    function    CheckSignature (Data: PChar; Len: Integer): string;
    // Adds the keys of a public key block to the key ring of the station keys and returns the
    // text for the channel window
    function    ImportKeys (Data: PChar; Len: Integer): string;

  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


implementation


uses
  DebOutU, Forms, GlobalU, ConfigU, SoundsU, SoundsConstsU;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


resourcestring
  SGpgNotFound = 'GnuPG (gpg.exe) wurde nicht gefunden.';
  SGpgNotStarted = 'gpg.exe kann nicht gestartet werden: %s';
  SGpgTimeout = 'gpg.exe antwortet nicht und wurde beendet.';
  SGpgExitCode = 'gpg.exe wurde mit dem Code %d beendet.';


const
  // Not declared in the Windows unit of Delphi 7
  KEY_WOW64_64KEY = $0100;
  KEY_WOW64_32KEY = $0200;
  CREATE_NO_WINDOW = $08000000;
  EXTENDED_STARTUPINFO_PRESENT = $00080000;
  PROC_THREAD_ATTRIBUTE_HANDLE_LIST = $00020002;
  ASFW_ANY = Cardinal (-1);

  TimeoutBatch = 60000;            // checking, listing
  TimeoutInteractive = 600000;     // signing: the pinentry window waits for the user


type
  TStartupInfoEx = record
    StartupInfo: TStartupInfo;
    lpAttributeList: Pointer;
  end;

  TInitializeProcThreadAttributeList = function (lpAttributeList: Pointer; dwAttributeCount, dwFlags: DWORD;
                                                 var lpSize: DWORD): BOOL; stdcall;
  TUpdateProcThreadAttribute = function (lpAttributeList: Pointer; dwFlags, Attribute: DWORD; lpValue: Pointer;
                                         cbSize: DWORD; lpPreviousValue, lpReturnSize: Pointer): BOOL; stdcall;
  TDeleteProcThreadAttributeList = procedure (lpAttributeList: Pointer); stdcall;
  TAllowSetForegroundWindow = function (dwProcessId: DWORD): BOOL; stdcall;

  // What gpg reports about the (last) signature of a message
  TSigInfo = record
    Found: Boolean;            // there was a signature
    Checked: Boolean;          // gpg had the key and checked the signature
    Verified: Boolean;         // the signature is correct
    KeyRevoked: Boolean;
    KeyExpired: Boolean;
    SigExpired: Boolean;       // the signature itself has expired (EXPSIG)
    Validity: Integer;         // 0 unknown, 1 invalid, 2 marginal, 3 complete
    KeyID: string;
    Signer: string;
    Created: Integer;          // Unix time, 0 = unknown
  end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// Helpers


function    SafeUtf8ToAnsi (const S: string): string;
begin
  // gpg writes user IDs and messages in UTF-8. Old keys may have Latin-1 user IDs, which
  // Utf8ToAnsi rejects with an empty string: keep those unchanged.
  Result := Utf8ToAnsi (S);
  if (Result = '') and (S <> '') then Result := S;
end;


function    Quote (const S: string): string;
var
  T: string;
  I: Integer;
begin
  // Windows command line: no quotes inside, and the backslashes before the closing quote
  // doubled (all of them: "a\\" must become "a\\\\", not "a\\\")
  T := StringReplace (S, '"', '''', [rfReplaceAll]);
  I := Length (T);
  while (I > 0) and (T[I] = '\') do dec (I);
  T := T + StringOfChar ('\', Length (T) - I);
  Result := '"' + T + '"';
end;


function    NewTempFile: string;
var
  P, F: array[0..MAX_PATH] of Char;
begin
  if (GetTempPath (MAX_PATH, P) = 0) or (GetTempFileName (P, 'pxg', 0, F) = 0) then begin
    raise EPGP.Create (SysErrorMessage (GetLastError));
  end;
  Result := F;
end;


procedure   DeleteTempFile (const FileName: string);
begin
  if (FileName <> '') then DeleteFile (FileName);
end;


function    ReadFileStr (const FileName: string): string;
var
  FS: TFileStream;
begin
  Result := '';
  if (not FileExists (FileName)) then exit;
  FS := TFileStream.Create (FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength (Result, FS.Size);
    if (FS.Size > 0) then FS.ReadBuffer (Result[1], FS.Size);
  finally
    FS.Free;
  end;
end;


procedure   WriteFileStr (const FileName, S: string);
var
  FS: TFileStream;
begin
  FS := TFileStream.Create (FileName, fmCreate);
  try
    if (Length (S) > 0) then FS.WriteBuffer (S[1], Length (S));
  finally
    FS.Free;
  end;
end;


function    BufferToString (Data: PChar; Len: Integer): string;
begin
  // The received message ends with #0 (see PGPCheckU)
  if (Len > 0) then SetString (Result, Data, Len) else Result := '';
  while (Length (Result) > 0) and (Result[Length (Result)] = #0) do SetLength (Result, Length (Result) - 1);
end;


function    ToCRLF (const S: string): string;
begin
  // CR (packet radio), LF and CRLF to CRLF: gpg splits lines at LF only
  Result := AdjustLineBreaks (S);
end;


function    ToCR (const S: string): string;
begin
  Result := StringReplace (AdjustLineBreaks (S), #13#10, #13, [rfReplaceAll]);
end;


// gpg writes the comment header in UTF-8. Packet radio stations show Windows-1252, as the old PGP
// wrote it; the armor headers are not part of the signature, so this does not change it.
function    AnsiArmorHeaders (const S: string): string;
const
  // In the signed text, such a line would be dash-escaped ("- -----BEGIN ...")
  Marker = #13'-----BEGIN PGP SIGNATURE-----'#13;
var
  I, J: Integer;
  Head: string;
begin
  Result := S;
  I := Pos (Marker, Result);
  if (I = 0) then exit;
  I := I + Length (Marker);
  // The header lines end with an empty line
  J := Pos (#13#13, Copy (Result, I - 1, MaxInt));
  if (J <= 1) then exit;
  Head := Copy (Result, I, J - 1);
  Result := Copy (Result, 1, I - 1) + SafeUtf8ToAnsi (Head) + Copy (Result, I + Length (Head), MaxInt);
end;


// Splits a line at blanks; the last part (Count) keeps the rest of the line
function    SplitWords (const S: string; Count: Integer): TStringList;
var
  I: Integer;
  T: string;
begin
  Result := TStringList.Create;
  T := S;
  while (T <> '') do begin
    if (Result.Count = Count - 1) then begin
      Result.Add (T);
      break;
    end;
    I := Pos (' ', T);
    if (I = 0) then begin
      Result.Add (T);
      break;
    end;
    Result.Add (Copy (T, 1, I - 1));
    T := Copy (T, I + 1, MaxInt);
  end;
end;


// The key ring of the public keys collected from other stations (TR-7 of Paxon NT): not the
// user's own one, which signs and holds the keys the user trusts. '' without a data folder.
function    StationKeysHome: string;
begin
  if (ApplicationDataPath = '') then Result := '' else Result := ApplicationDataPath + 'Station Keys';
end;


// Whether the key ring folder has keys: pubring.kbx (gpg 2.1 to 2.4.0), pubring.gpg (older),
// public-keys.d\pubring.db (keyboxd, written by gpg 2.4.1 and later into a new folder).
function    HasKeyRing (const Home: string): Boolean;
begin
  Result := (Home <> '') and ((FileExists (Home + '\pubring.kbx')) or (FileExists (Home + '\pubring.gpg')) or
            (FileExists (Home + '\public-keys.d\pubring.db')));
end;


// The lines of the gpg status file without the prefix "[GNUPG:] "
function    StatusLines (const Status: string): TStringList;
const
  Prefix = '[GNUPG:] ';
var
  SL: TStringList;
  I: Integer;
begin
  Result := TStringList.Create;
  SL := TStringList.Create;
  try
    SL.Text := Status;
    for I := 0 to SL.Count - 1 do begin
      if (Copy (SL[I], 1, Length (Prefix)) = Prefix) then Result.Add (Copy (SL[I], Length (Prefix) + 1, MaxInt));
    end;
  finally
    SL.Free;
  end;
end;


// The last lines that gpg wrote to stderr, for an error message. Lines naming Paxon's temporary
// files ("gpg: C:\\...\\pxgB662.tmp: clear-sign failed") repeat the line before them; they are left
// out unless nothing else is there. gpg doubles the backslashes in file names.
function    ErrorText (const StdErr: string; ExitCode: Cardinal): string;
var
  SL: TStringList;
  I, N: Integer;
  S: string;
  Pass: Integer;

  function  NamesTempFile (const Line: string): Boolean;
  begin
    Result := (Pos ('\pxg', LowerCase (Line)) > 0) and (Pos ('.tmp', LowerCase (Line)) > 0);
  end;

begin
  Result := '';
  SL := TStringList.Create;
  try
    SL.Text := StringReplace (SafeUtf8ToAnsi (StdErr), '\\', '\', [rfReplaceAll]);
    for Pass := 1 to 2 do begin
      N := 0;
      for I := SL.Count - 1 downto 0 do begin
        S := Trim (SL[I]);
        if (S = '') or ((Pass = 1) and NamesTempFile (S)) then continue;
        if (Result = '') then Result := S else Result := S + #13 + Result;
        Inc (N);
        if (N >= 4) then break;
      end;
      if (Result <> '') then break;
    end;
  finally
    SL.Free;
  end;
  if (Result = '') then Result := Format (SGpgExitCode, [ExitCode]);
end;


function    RegistryString (Root: HKEY; Access: REGSAM; const Key, Name: string): string;
var
  H: HKEY;
  T, L: DWORD;
  Buf: array[0..MAX_PATH] of Char;
begin
  Result := '';
  if (RegOpenKeyEx (Root, PChar (Key), 0, KEY_READ or Access, H) = ERROR_SUCCESS) then begin
    try
      L := SizeOf (Buf) - 1;
      FillChar (Buf, SizeOf (Buf), 0);
      if (RegQueryValueEx (H, PChar (Name), nil, @T, @Buf, @L) = ERROR_SUCCESS) and
         ((T = REG_SZ) or (T = REG_EXPAND_SZ)) then begin
        Result := Buf;
      end;
    finally
      RegCloseKey (H);
    end;
  end;
end;


function    FindGpg: string;
const
  Views: array[0..1] of REGSAM = (KEY_WOW64_64KEY, KEY_WOW64_32KEY);
  Roots: array[0..1] of HKEY = (HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER);
var
  I, J: Integer;
  D, Found: string;
  Buf: array[0..MAX_PATH] of Char;
  P: PChar;

  function  TryFile (const FileName: string): Boolean;
  begin
    Result := (FileName <> '') and FileExists (FileName);
    // ExpandFileName resolves "Gpg4win\..\GnuPG" from the registry entry of Gpg4win
    if (Result) then Found := ExpandFileName (FileName);
  end;

  function  ProgramFolder (const EnvName: string): string;
  var
    E: array[0..MAX_PATH] of Char;
  begin
    Result := '';
    if (GetEnvironmentVariable (PChar (EnvName), E, MAX_PATH) > 0) then begin
      Result := IncludeTrailingPathDelimiter (E) + 'GnuPG\bin\gpg.exe';
    end;
  end;

begin

  Found := '';

  // Gpg4win and the GnuPG installer write their folder to the registry (64-bit view for 64-bit GnuPG)
  for I := Low (Roots) to High (Roots) do begin
    for J := Low (Views) to High (Views) do begin
      if (Found = '') then begin
        D := RegistryString (Roots[I], Views[J], 'Software\GnuPG', 'Install Directory');
        if (D <> '') then begin
          D := IncludeTrailingPathDelimiter (D);
          if (not TryFile (D + 'bin\gpg.exe')) then TryFile (D + 'gpg.exe');
        end;
      end;
    end;
  end;

  // Paxon is a 32-bit program: %ProgramFiles% is the x86 folder, %ProgramW6432% the 64-bit one
  if (Found = '') then begin
    if (not TryFile (ProgramFolder ('ProgramW6432'))) and (not TryFile (ProgramFolder ('ProgramFiles'))) then begin
      TryFile (ProgramFolder ('ProgramFiles(x86)'));
    end;
  end;

  // Finally any gpg.exe on the path
  if (Found = '') and (SearchPath (nil, 'gpg.exe', nil, MAX_PATH, Buf, P) > 0) then TryFile (Buf);

  Result := Found;

end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// TPGP


constructor TPGP.create;
const
  MethodName = 'create';
begin
  inherited create;
  FKeyFingerprints := TStringList.Create;
  FGpgPath := FindGpg;
  DebOut (self, MethodName, 'gpg.exe: ' + FGpgPath);
  if (FGpgPath = '') then raise EPGP.Create (SGpgNotFound);
end;


destructor  TPGP.destroy;
begin
  FKeyFingerprints.Free;
  inherited;
end;


// Starts gpg.exe with Args and waits for it. stdout and stderr go to temporary files, which are the
// only handles gpg inherits: Paxon's sockets must not end up in gpg or in a gpg-agent it starts.
// Interactive: gpg may show the pinentry window; the windows of Paxon are disabled meanwhile, but
// messages are still processed.
function    TPGP.RunGpg (const Args: string; Interactive: Boolean; out StdOut, StdErr: string): Cardinal;
const
  MethodName = 'RunGpg';
var
  SA: TSecurityAttributes;
  SIX: TStartupInfoEx;
  PI: TProcessInformation;
  OutName, ErrName, CmdLine: string;
  Handles: array[0..2] of THandle;
  InitList: TInitializeProcThreadAttributeList;
  UpdateAttr: TUpdateProcThreadAttribute;
  DeleteList: TDeleteProcThreadAttributeList;
  AllowForeground: TAllowSetForegroundWindow;
  AttrList: Pointer;
  AttrSize, Flags, Start, R, Timeout: DWORD;
  I: Integer;
  Ok, Finished: Boolean;
  WindowList: Pointer;
  ActiveWnd: HWND;

begin

  StdOut := '';
  StdErr := '';
  Result := Cardinal (-1);

  for I := Low (Handles) to High (Handles) do Handles[I] := INVALID_HANDLE_VALUE;
  AttrList := nil;
  OutName := '';
  ErrName := '';

  try

    OutName := NewTempFile;
    ErrName := NewTempFile;

    FillChar (SA, SizeOf (SA), 0);
    SA.nLength := SizeOf (SA);
    SA.bInheritHandle := true;

    Handles[0] := CreateFile ('NUL', GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE, @SA, OPEN_EXISTING, 0, 0);
    Handles[1] := CreateFile (PChar (OutName), GENERIC_WRITE, FILE_SHARE_READ, @SA, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY, 0);
    Handles[2] := CreateFile (PChar (ErrName), GENERIC_WRITE, FILE_SHARE_READ, @SA, CREATE_ALWAYS, FILE_ATTRIBUTE_TEMPORARY, 0);
    for I := Low (Handles) to High (Handles) do begin
      if (Handles[I] = INVALID_HANDLE_VALUE) then raise EPGP.CreateFmt (SGpgNotStarted, [SysErrorMessage (GetLastError)]);
    end;

    FillChar (SIX, SizeOf (SIX), 0);
    SIX.StartupInfo.cb := SizeOf (TStartupInfo);
    SIX.StartupInfo.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
    SIX.StartupInfo.wShowWindow := SW_HIDE;
    SIX.StartupInfo.hStdInput := Handles[0];
    SIX.StartupInfo.hStdOutput := Handles[1];
    SIX.StartupInfo.hStdError := Handles[2];
    Flags := CREATE_NO_WINDOW;

    // Windows Vista and later: let gpg inherit only these three handles
    @InitList := GetProcAddress (GetModuleHandle (kernel32), 'InitializeProcThreadAttributeList');
    @UpdateAttr := GetProcAddress (GetModuleHandle (kernel32), 'UpdateProcThreadAttribute');
    @DeleteList := GetProcAddress (GetModuleHandle (kernel32), 'DeleteProcThreadAttributeList');
    if (assigned (InitList)) and (assigned (UpdateAttr)) and (assigned (DeleteList)) then begin
      AttrSize := 0;
      InitList (nil, 1, 0, AttrSize);
      GetMem (AttrList, AttrSize);
      if (InitList (AttrList, 1, 0, AttrSize)) then begin
        if (UpdateAttr (AttrList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, @Handles, SizeOf (Handles), nil, nil)) then begin
          SIX.StartupInfo.cb := SizeOf (TStartupInfoEx);
          SIX.lpAttributeList := AttrList;
          Flags := Flags or EXTENDED_STARTUPINFO_PRESENT;
        end else begin
          DeleteList (AttrList);
          FreeMem (AttrList);
          AttrList := nil;
        end;
      end else begin
        FreeMem (AttrList);
        AttrList := nil;
      end;
    end;

    CmdLine := Quote (FGpgPath) + ' ' + Args;
    UniqueString (CmdLine);
    DebOut (self, MethodName, CmdLine);

    if (Interactive) then begin
      // pinentry is started by gpg-agent: allow it to come to the front
      @AllowForeground := GetProcAddress (GetModuleHandle (user32), 'AllowSetForegroundWindow');
      if (assigned (AllowForeground)) then AllowForeground (ASFW_ANY);
    end;

    Ok := CreateProcess (nil, PChar (CmdLine), nil, nil, true, Flags, nil, nil, SIX.StartupInfo, PI);
    if (not Ok) then raise EPGP.CreateFmt (SGpgNotStarted, [SysErrorMessage (GetLastError)]);

    // gpg has its own copies now; close ours so that the files can be read
    for I := Low (Handles) to High (Handles) do begin
      CloseHandle (Handles[I]);
      Handles[I] := INVALID_HANDLE_VALUE;
    end;

    try

      if (Interactive) then Timeout := TimeoutInteractive else Timeout := TimeoutBatch;
      Start := GetTickCount;

      if (Interactive) and (GetCurrentThreadID = MainThreadID) then begin
        ActiveWnd := GetActiveWindow;
        WindowList := DisableTaskWindows (0);
        try
          repeat
            R := MsgWaitForMultipleObjects (1, PI.hProcess, false, 100, QS_ALLINPUT);
            Finished := (R = WAIT_OBJECT_0);
            if (not Finished) then Application.ProcessMessages;
          until (Finished) or (GetTickCount - Start > Timeout);
        finally
          EnableTaskWindows (WindowList);
          if (ActiveWnd <> 0) and (IsWindow (ActiveWnd)) then SetForegroundWindow (ActiveWnd);
        end;
      end else begin
        Finished := (WaitForSingleObject (PI.hProcess, Timeout) = WAIT_OBJECT_0);
      end;

      if (not Finished) then begin
        TerminateProcess (PI.hProcess, 1);
        WaitForSingleObject (PI.hProcess, 5000);
        raise EPGP.Create (SGpgTimeout);
      end;

      GetExitCodeProcess (PI.hProcess, Result);

    finally
      CloseHandle (PI.hThread);
      CloseHandle (PI.hProcess);
    end;

    StdOut := ReadFileStr (OutName);
    StdErr := ReadFileStr (ErrName);
    DebOut (self, MethodName, 'exit code %d', [Result]);

  finally

    for I := Low (Handles) to High (Handles) do begin
      if (Handles[I] <> INVALID_HANDLE_VALUE) then CloseHandle (Handles[I]);
    end;
    if (assigned (AttrList)) then begin
      DeleteList (AttrList);
      FreeMem (AttrList);
    end;
    DeleteTempFile (OutName);
    DeleteTempFile (ErrName);

  end;

end;


function    TPGP.GetVersion: string;
var
  StdOut, StdErr: string;
  SL: TStringList;
  S: string;
begin
  Result := '';
  try
    if (RunGpg ('--version', false, StdOut, StdErr) = 0) then begin
      SL := TStringList.Create;
      try
        SL.Text := StdOut;
        if (SL.Count > 0) then begin
          // "gpg (GnuPG) 2.4.9" -> "GnuPG 2.4.9"
          S := Trim (SL[0]);
          while (Pos (' ', S) > 0) do S := Copy (S, Pos (' ', S) + 1, MaxInt);
          if (S <> '') then Result := 'GnuPG ' + S;
        end;
      finally
        SL.Free;
      end;
    end;
  except
  end;
  if (Result = '') then Result := 'GnuPG';
  Result := Result + #13 + FGpgPath;
end;


function    TPGP.GetPrivateKeys (SL: TStrings; const Preferred: string): Integer;
const
  MethodName = 'GetPrivateKeys';

var
  StdOut, StdErr: string;
  Lines, F: TStringList;
  I: Integer;
  Code: Cardinal;
  InKey, CanSign: Boolean;
  Algo, KeyID, Fpr, Name: string;

  procedure AddKey;
  begin
    if (InKey) and (CanSign) and (Fpr <> '') then begin
      SL.Add (Format ('%s [%s, %s]', [Name, Algo, KeyID]));
      FKeyFingerprints.Add (Fpr);
    end;
    InKey := false;
  end;

  function  AlgoName (const Number, Bits, Curve: string): string;
  begin
    if (Curve <> '') then begin
      Result := Curve;
    end else begin
      case StrToIntDef (Number, 0) of
        1, 2, 3: Result := 'RSA';
        16, 20:  Result := 'ElGamal';
        17:      Result := 'DSA';
        18:      Result := 'ECDH';
        19:      Result := 'ECDSA';
        22:      Result := 'EdDSA';
        else     Result := Number + '?';
      end;
      if (Bits <> '') then Result := Result + ' ' + Bits;
    end;
  end;

  function  Unescape (const S: string): string;
  var
    K: Integer;
  begin
    // --with-colons escapes ':' and control characters as \xHH
    Result := '';
    K := 1;
    while (K <= Length (S)) do begin
      if (S[K] = '\') and (K + 3 <= Length (S)) and (S[K + 1] = 'x') and (StrToIntDef ('$' + Copy (S, K + 2, 2), -1) >= 0) then begin
        Result := Result + Chr (StrToInt ('$' + Copy (S, K + 2, 2)));
        Inc (K, 4);
      end else begin
        Result := Result + S[K];
        Inc (K);
      end;
    end;
  end;

begin

  Result := -1;
  SL.Clear;
  FKeyFingerprints.Clear;

  Code := RunGpg ('--batch --with-colons --fixed-list-mode --list-secret-keys', false, StdOut, StdErr);
  if (Code <> 0) then raise EPGP.Create (ErrorText (StdErr, Code));

  Lines := TStringList.Create;
  F := TStringList.Create;
  try

    Lines.Text := StdOut;
    InKey := false;
    CanSign := false;

    for I := 0 to Lines.Count - 1 do begin

      // Fields are 1-based in the GnuPG documentation (doc/DETAILS), 0-based here
      F.Text := StringReplace (Lines[I], ':', #13#10, [rfReplaceAll]);
      while (F.Count < 20) do F.Add ('');

      if (F[0] = 'sec') then begin
        AddKey;
        InKey := true;
        // Capital S: the key as a whole can sign (not revoked, not expired)
        CanSign := (Pos ('S', F[11]) > 0);
        Algo := AlgoName (F[3], F[2], F[16]);
        KeyID := F[4];
        Fpr := '';
        Name := '';
      end else if (InKey) and (F[0] = 'fpr') and (Fpr = '') then begin
        Fpr := F[9];
      end else if (InKey) and (F[0] = 'uid') and (Name = '') then begin
        Name := SafeUtf8ToAnsi (Unescape (F[9]));
      end;

    end;
    AddKey;

  finally
    F.Free;
    Lines.Free;
  end;

  DebOut (self, MethodName, '%d keys', [SL.Count]);

  if (SL.Count > 0) then begin
    Result := FKeyFingerprints.IndexOf (Preferred);
    if (Result < 0) then Result := 0;
  end;

end;


function    TPGP.KeyFingerprint (Index: Integer): string;
begin
  if (Index >= 0) and (Index < FKeyFingerprints.Count) then Result := FKeyFingerprints[Index] else Result := '';
end;


function    TPGP.Sign (const aKey, aComment, Source: string): string;
var
  InName, OutName, StatusName, Args, StdOut, StdErr, Status: string;
  Code: Cardinal;
begin

  Result := '';
  InName := '';
  OutName := '';
  StatusName := '';

  try

    InName := NewTempFile;
    OutName := NewTempFile;
    StatusName := NewTempFile;

    WriteFileStr (InName, ToCRLF (Source));

    Args := '--batch --yes --status-file ' + Quote (StatusName) + ' --output ' + Quote (OutName) +
            ' --local-user ' + Quote (aKey);
    if (Trim (aComment) <> '') then Args := Args + ' --comment ' + Quote (Trim (aComment));
    Args := Args + ' --clearsign ' + Quote (InName);

    Code := RunGpg (Args, true, StdOut, StdErr);
    Status := ReadFileStr (StatusName);

    if (Code <> 0) or (Pos ('[GNUPG:] SIG_CREATED', Status) = 0) then begin
      raise EPGP.Create (ErrorText (StdErr, Code));
    end;

    Result := AnsiArmorHeaders (ToCR (ReadFileStr (OutName)));

  finally

    DeleteTempFile (InName);
    DeleteTempFile (OutName);
    DeleteTempFile (StatusName);

  end;

end;


function    TPGP.CheckSignature (Data: PChar; Len: Integer): string;
const
  MethodName = 'CheckSignature';

resourcestring
  SSignatureNotChecked = 'Die Unterschrift wurde nicht überprüft.';
  SUnknownKey = 'Unbekannt (ID=%s)';
  SValidityUnknown = 'Die Echtheit des Unterzeichnerschlüssels ist unbekannt.';
  SSignatureVerified = 'Die Unterschrift ist gültig.';
  SSignatureNotVerified = 'Die Unterschrift ist ungültig, die Nachricht wurde verändert.';
  SCreationTime = '"Unterzeichnet am" dd.mm.yyyy "um" hh:nn:ss "utc."';
  SKeyRevoked = 'Der Schlüssel wurde zurückgezogen.';
  SKeyExpired = 'Der Schlüssel ist abgelaufen.';
  SSignatureExpired = 'Die Unterschrift ist abgelaufen.';
  SSigner = 'Unterzeichner:';

var
  InName, StatusName, StdOut, StdErr, S, T, Home: string;
  Code: Cardinal;
  Lines, W: TStringList;
  AnyBad, AnyUnchecked: Boolean;
  Info, First: TSigInfo;
  Bad, Unchecked, Last: TSigInfo;   // the first wrong, the first unchecked, the last signature
  DT: TDateTime;
  Details: Boolean;

  procedure ResetInfo;
  begin
    Info.Found := false;
    Info.Checked := false;
    Info.Verified := false;
    Info.KeyRevoked := false;
    Info.KeyExpired := false;
    Info.SigExpired := false;
    Info.Validity := 0;
    Info.KeyID := '';
    Info.Signer := '';
    Info.Created := 0;
  end;

  function  YesNo (B: Boolean): string;
  begin
    if (B) then Result := 'true' else Result := 'false';
  end;

  // Several signatures: a wrong or unchecked one decides the result and is the one reported
  // (with its own key and signer), the first of them.
  procedure Collect;
  begin
    if (not Info.Found) then exit;
    Last := Info;
    if (Info.Checked) and (not Info.Verified) and (not AnyBad) then begin
      Bad := Info;
      AnyBad := true;
    end;
    if (not Info.Checked) and (not AnyUnchecked) then begin
      Unchecked := Info;
      AnyUnchecked := true;
    end;
  end;

  procedure PlaySound (Event: TSoundEvent);
  begin
    // Sounds is nil while Paxon shuts down
    if (assigned (Sounds)) then Sounds.PlayEvent (Event, nil);
  end;

  // Reads the status lines of --verify into Info.
  procedure Evaluate (const Status: string);
  var
    I: Integer;
  begin
    ResetInfo;
    AnyBad := false;
    AnyUnchecked := false;
    Last.Found := false;
    Lines := StatusLines (Status);
    try
      for I := 0 to Lines.Count - 1 do begin
        W := SplitWords (Lines[I], 3);
        try
          if (W.Count = 0) then continue;
          if (W[0] = 'NEWSIG') then begin
            // Several signatures: report the last one, unless a wrong or unchecked one
            // is among them (Collect)
            Collect;
            ResetInfo;
          end else if (W[0] = 'GOODSIG') or (W[0] = 'EXPSIG') or (W[0] = 'EXPKEYSIG') or (W[0] = 'REVKEYSIG') or
                      (W[0] = 'BADSIG') then begin
            Info.Found := true;
            Info.Checked := true;
            Info.Verified := (W[0] <> 'BADSIG');
            Info.KeyExpired := (W[0] = 'EXPKEYSIG');
            Info.KeyRevoked := (W[0] = 'REVKEYSIG');
            Info.SigExpired := (W[0] = 'EXPSIG');
            if (W.Count > 1) then Info.KeyID := W[1];
            if (W.Count > 2) then Info.Signer := SafeUtf8ToAnsi (W[2]);
          end else if (W[0] = 'ERRSIG') then begin
            // ERRSIG <keyid> <pkalgo> <hashalgo> <class> <time> <rc> [<fpr>]
            Info.Found := true;
            Info.Checked := false;
            if (W.Count > 1) then Info.KeyID := W[1];
            W.Free;
            W := SplitWords (Lines[I], 8);
            if (W.Count > 5) then Info.Created := StrToIntDef (W[5], 0);
          end else if (W[0] = 'VALIDSIG') then begin
            // VALIDSIG <fpr> <date> <timestamp> ...
            W.Free;
            W := SplitWords (Lines[I], 5);
            if (W.Count > 3) then Info.Created := StrToIntDef (W[3], 0);
          end else if (W[0] = 'TRUST_UNDEFINED') then begin
            Info.Validity := 0;
          end else if (W[0] = 'TRUST_NEVER') then begin
            Info.Validity := 1;
          end else if (W[0] = 'TRUST_MARGINAL') then begin
            Info.Validity := 2;
          end else if (W[0] = 'TRUST_FULLY') or (W[0] = 'TRUST_ULTIMATE') then begin
            Info.Validity := 3;
          end;
        finally
          W.Free;
        end;
      end;
    finally
      Lines.Free;
    end;
    // A message with a wrong signature is wrong, even if another one is correct;
    // one with a signature that could not be checked is not valid as a whole.
    Collect;
    if (AnyBad) then begin
      Info := Bad;
    end else if (AnyUnchecked) then begin
      Info := Unchecked;
    end else if (Last.Found) then begin
      Info := Last;
    end;
  end;

begin

  Result := '';
  if (Len <= 0) then exit;

  InName := '';
  StatusName := '';
  ResetInfo;

  try

    InName := NewTempFile;
    StatusName := NewTempFile;

    WriteFileStr (InName, ToCRLF (BufferToString (Data, Len)));

    // No key server: checking must not wait for the network
    Code := RunGpg ('--batch --no-auto-key-retrieve --status-file ' + Quote (StatusName) + ' --verify ' + Quote (InName),
                    false, StdOut, StdErr);
    Evaluate (ReadFileStr (StatusName));

    // A key the user's key ring lacks may be one collected from another station.
    Home := StationKeysHome;
    if (Info.Found) and (not Info.Checked) and (HasKeyRing (Home)) then begin
      First := Info;
      DeleteTempFile (StatusName);
      StatusName := '';
      StatusName := NewTempFile;
      RunGpg ('--homedir ' + Quote (Home) + ' --batch --no-auto-key-retrieve --status-file ' + Quote (StatusName) +
              ' --verify ' + Quote (InName), false, S, T);
      Evaluate (ReadFileStr (StatusName));
      if (not Info.Checked) then Info := First;
    end;

  finally

    DeleteTempFile (InName);
    DeleteTempFile (StatusName);

  end;

  if (not Info.Found) then begin
    DebOut (self, MethodName, 'no signature, exit code %d', [Code]);
    raise EPGP.Create (ErrorText (StdErr, Code));
  end;

  Details := Config.PGPDetailedOutput;

  if (Details) then T := 'Signer: ' else T := SSigner + ' ';

  Result := T;
  if (not Info.Checked) then begin
    if (Details) then S := Format ('Unknown, ID=%s', [Info.KeyID]) else S := Format (SUnknownKey, ['0x' + Info.KeyID]);
  end else begin
    S := '"' + Info.Signer + '"';
  end;
  FillChar (T[1], Length (T), ' ');
  T := T + ' ';
  Result := Result + WrapTextUlf (S, #13 + T, ['.', ' ', #9, '-', '@', ','], 72 - Length (RemotePrompt) - Length (T)) + #13;

  if (Details) or (Info.Checked) then begin

    if (Details) then begin
      Result := Result + 'Checked: ' + YesNo (Info.Checked) + '.'#13;
      Result := Result + 'Verified: ' + YesNo (Info.Verified) + '.'#13;
      Result := Result + 'KeyValidity: ';
      case Info.Validity of
        1: Result := Result + 'invalid';
        2: Result := Result + 'marginal';
        3: Result := Result + 'complete';
        else Result := Result + 'unknown';
      end;
      Result := Result + '.'#13;
    end else begin
      // gpg reports the validity of the key only for a correct signature
      if (Info.Verified) and (Info.Validity < 2) then Result := Result + SValidityUnknown + #13;
      if (Info.Verified) then Result := Result + SSignatureVerified + #13 else Result := Result + SSignatureNotVerified + #13;
    end;

    if (Info.Created > 0) then begin
      try
        DT := UnixTimeToDateTime (Info.Created);
        if (Details) then begin
          S := FormatDateTime ('"Date/Time: "yyyy-mm-dd hh:nn:ss" utc."', DT);
        end else begin
          S := FormatDateTime (SCreationTime, DT);
        end;
        Result := Result + S + #13;
      except
      end;
    end;

    if (Details) then begin
      Result := Result + 'KeyRevoked: ' + YesNo (Info.KeyRevoked) + '.'#13;
      Result := Result + 'KeyExpired: ' + YesNo (Info.KeyExpired) + '.'#13;
      Result := Result + 'SignatureExpired: ' + YesNo (Info.SigExpired) + '.'#13;
    end else begin
      if (Info.KeyRevoked) then Result := Result + SKeyRevoked + #13;
      if (Info.KeyExpired) then Result := Result + SKeyExpired + #13;
      if (Info.SigExpired) then Result := Result + SSignatureExpired + #13;
    end;

  end else begin

    Result := Result + SSignatureNotChecked + #13;

  end;

  // Not checked (key unknown) is not "wrong": the text says "not checked", the sound must not
  // say "invalid". A revoked or expired key or an unknown validity does not make it valid either.
  if (not Info.Checked) then begin
    PlaySound (se_pgp_unknown);
  end else if (Info.Verified) then begin
    if (Info.Validity >= 2) and (not Info.KeyRevoked) and (not Info.KeyExpired) and (not Info.SigExpired) then begin
      PlaySound (se_pgp_valid);
    end else begin
      PlaySound (se_pgp_unknown);
    end;
  end else begin
    PlaySound (se_pgp_wrong);
  end;

end;


function    TPGP.ImportKeys (Data: PChar; Len: Integer): string;
resourcestring
  SKeysAdded = 'Folgende Schlüssel wurden dem Schlüsselring hinzugefügt:';
  SKeysKnown = 'Die Schlüssel sind bereits im Schlüsselbund.';
  SSecretKeyRefused = 'Der Block enthält einen geheimen Schlüssel und wurde nicht übernommen.';

var
  InName, StatusName, StdOut, StdErr, Home, Args: string;
  Code: Cardinal;
  Lines, W: TStringList;
  I, Processed: Integer;
  Names: string;

begin

  Result := '';
  if (Len <= 0) then exit;

  InName := '';
  StatusName := '';
  Names := '';
  Processed := 0;

  try

    InName := NewTempFile;
    StatusName := NewTempFile;

    WriteFileStr (InName, ToCRLF (BufferToString (Data, Len)));

    // Only public keys: a block from the remote station may carry secret key packets under a
    // PUBLIC KEY BLOCK header, which --import would add as signing keys. Look first, import nothing.
    Code := RunGpg ('--batch --with-colons --import-options show-only --import ' + Quote (InName), false, StdOut, StdErr);
    if (Code <> 0) then raise EPGP.Create (ErrorText (StdErr, Code));
    Lines := TStringList.Create;
    Lines.Text := StdOut;
    try
      for I := 0 to Lines.Count - 1 do begin
        if (Copy (Lines[I], 1, 4) = 'sec:') or (Copy (Lines[I], 1, 4) = 'ssb:') then begin
          raise EPGP.Create (SSecretKeyRefused);
        end;
      end;
    finally
      Lines.Free;
    end;

    // Into the key ring of the keys of other stations (TR-7 of Paxon NT), if there is a data
    // folder; created with the first key. Only the key material and the self-signatures: no
    // third-party signatures, no unusable parts.
    Home := StationKeysHome;
    Args := '--batch --import-options import-clean,import-minimal --status-file ' + Quote (StatusName) +
            ' --import ' + Quote (InName);
    if (Home <> '') then begin
      if (not ForceDirectories (Home)) then raise EPGP.Create (Home + ': ' + SysErrorMessage (GetLastError));
      Args := '--homedir ' + Quote (Home) + ' ' + Args;
    end;
    Code := RunGpg (Args, false, StdOut, StdErr);

    Lines := StatusLines (ReadFileStr (StatusName));
    try
      for I := 0 to Lines.Count - 1 do begin
        W := SplitWords (Lines[I], 3);
        try
          if (W.Count >= 3) and (W[0] = 'IMPORTED') then begin
            // IMPORTED <keyid> <user id>: a new key
            Names := Names + '"' + SafeUtf8ToAnsi (W[2]) + '"'#13;
          end else if (W.Count >= 2) and (W[0] = 'IMPORT_RES') then begin
            // IMPORT_RES <count> ...
            Processed := StrToIntDef (W[1], 0);
          end;
        finally
          W.Free;
        end;
      end;
    finally
      Lines.Free;
    end;

  finally

    DeleteTempFile (InName);
    DeleteTempFile (StatusName);

  end;

  if (Names <> '') then begin
    Result := SKeysAdded + #13 + Names;
  end else if (Code = 0) and (Processed > 0) then begin
    Result := SKeysKnown + #13;
  end else begin
    raise EPGP.Create (ErrorText (StdErr, Code));
  end;

end;


////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////


end.

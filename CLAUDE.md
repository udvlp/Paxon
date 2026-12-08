# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Paxon is a packet radio terminal in Object Pascal for **Delphi 7** (VCL, 32-bit Windows, MIT).
`README.md` describes features, directories, building and the translation workflow in full;
this file covers what is needed to work on the code. The Rust reimplementation "Paxon NT"
lives in a separate repository (`D:\Paxon-NT`) and uses this one as its reference.

## Encoding and line endings

- `.pas`, `.dpr`, `.dpk`, `.inc`, `.dfn`, `.rc`, `Setup/*.nsh`, `Setup/*.nsi` are
  **Windows-1252**, not UTF-8. Read them with `iconv -f latin1 -t utf-8 <file>`. Edit them so
  that the bytes stay Latin-1: open with `encoding='latin-1'` in Python, or use the Edit tool
  only on lines that are pure ASCII.
- `.dfm` files are ASCII: non-ASCII characters appear as `#246` etc. between quoted parts
  (`'k'#246'nnen'`), and long captions are split into `'...' +` lines.
- LF everywhere (`.gitattributes`), except `*.cmd`/`*.bat` (CRLF).

## Build

Needs `dcc32` from Delphi 7 on the path or `DCC32` set (here:
`C:\Program Files (x86)\Borland\Delphi7\Bin\DCC32.EXE`). Build after every change.

```bat
Build.cmd
```

- Builds `Bin/Paxon.exe`, both language DLLs (`Bin/Paxon-EN.pxl`, `Bin/Paxon-FR.pxl`), the
  component package and `DebugMonitor.exe`. It runs `src/MakeRes.cmd` (brcc32) first and
  stops if `src/ENU|FRA/Paxon_DRC.rc` do not match the resourcestring IDs in `src/Paxon.drc`.
- Program only: create `Bin/` and `Temp/`, then `dcc32 -B -Q -GD Paxon.dpr` in `src/`.
  `Paxon.ttf` must be next to the exe, or Paxon does not start.
- Installer: `makensis Setup\Paxon.nsi` writes `Bin\SetupPaxon<build>.exe` (`/DSign` also
  signs; needs the Certum certificate).
- The build is with assertions on (`-$C+` in `src/Paxon.cfg`). Delphi stores the full source
  path of every `Assert` in the exe, so code size depends on the length of the build path.
  Compare sizes or binaries only between builds from folders with paths of the same length.
- `-DPAXON_DEBUG` enables `DebOut` (shown by `DebugMonitor`).

## Tests

There is no unit test framework. The AX.25 layer has a test program:

```bat
cd Tools\Ax25Test
dcc32 -Q Ax25Test.dpr
Ax25Test.exe
```

The exit code is 0 if all tests pass. They cover two engines on a simulated channel with a
virtual clock, delay and loss, then AXUDP over loopback on ports 10193/10194.
`AxudpPeer.dpr` is a scriptable AXUDP station (`connect` / `listen`) for testing Paxon's AXUDP
device against 127.0.0.1 without a TNC.

## Architecture

**Threads.** Three kinds run at once:
- the VCL main thread;
- one thread per device (`TDeviceThread`, `DeviceU`);
- one thread per connection (`TConnectionThread`, `ConnectionU`).

Worker threads reach the UI through `SynchronizeU.Synchronize`. It does a *blocking*
`SendMessage` to a hidden window (`PaxonSyncWindow`), so a worker that holds a lock the main
thread needs can deadlock. Fields shared between threads are documented at their declaration
(e.g. `TDevice`, `TChannel.FileSender`). Keep to the documented access pattern: copy under
the lock, or use a local copy. Change notification uses `IPublisher`/`ISubscriber`
(`PublisherU`; e.g. the device list notifies the device status window).

**Devices** (`DeviceU`, `DevicesU`; `TDevice` subclasses):
- `FlexnetDeviceU`: FlexNet through `flxapi32.dll` (`FlexnetApiU`).
- `HostmodeDeviceU`, `HostmodeSerialDeviceU`: WA8DED/TheFirmware hostmode over a serial
  port.
- `Ax25DeviceU`: devices that run AX.25 layer 2 themselves. They share connections, the
  monitor and the event loop. Subclasses:
  - `AxudpDeviceU` (with `AxudpSocketU`): AX.25 over UDP;
  - `TncDeviceU`: KISS/6PACK over `SerialPortU`.

The thread of an AX.25 device waits on events and does not poll.

**AX.25 engine** (`Ax25U`) reproduces the behaviour of TheFirmware 2.7b, reimplemented from
its description. It is pure logic:
- it neither reads the clock nor sends;
- `Advance` passes the elapsed time and `Input` passes a received frame;
- frames to send and events for the host are collected with `TakeOutbox`/`TakeEvents`;
- callers serialise every call (`Lock`/`Unlock`).

Parameters are in `Ax25ParamsU`.

**Channels and connections.**
- The main window (`MainU`) is SDI, not MDI.
- A channel (`ChannelU`, `ChannelsU`) is a console/input pair that the channel bar switches
  between. Channel 0 is the monitor.
- A `TConnection` runs one *module* at a time, each a `TConnectionAbstract` subclass:
  - `ConnectionStandardU`: plain text;
  - AutoBin send/receive;
  - Didadit send/receive (common base `ConnectionDidaditU`);
  - 7Plus and GoText receive;
  - text send.
- A file transfer swaps the module and swaps it back when it ends. An exception in a module
  ends only the transfer, not the connection thread.
- `SendFile*` units hold the send wizard, its queue and templates, and BinSplit. Received
  files are post-processed in `ReceiveFilePostprocessorU`.

**Settings** live in the registry under `HKEY_CURRENT_USER\Software\Ulf Haueisen\Paxon`
(`ConfigU`, `RootRegKey`). All registry access goes through the basic functions in `ConfigU`.
They share one `TRegistry` and lock themselves, because the connection thread and the main
thread read at the same time. Station database: `StationDatabase*U`. Remote commands:
`RemoteCommandsU`. PGP calls `gpg.exe` as a separate process: `PGPClassU`, `PGPCheckU`.

**Own components** are in `src/VCL/paxon/src`, package `PaxonComponents.dpk`, which must be
installed to open forms in the IDE designer:
- the terminal console `ConsoleU`, drawn by Paxon itself;
- Office-XP-style menus and toolbars `ToolbarU`/`ToolbarPaintU` (own code that replaced TBX;
  do not bring TBX back);
- `StatusbarU`, `HintU`, colour and combo controls.

## Translations

The German forms and resourcestrings are the source. `src/ENU` and `src/FRA` are Delphi ITE
resource DLL projects:
- translated `.dfm` files;
- translation repositories `.dfn` (they contain the German original as `Orig:`);
- `Paxon_DRC.rc` with the translated resourcestrings, keyed by IDs that change whenever
  resourcestrings are added or removed.

A language DLL loads only if its version matches `Paxon.exe` exactly. The IDE workflow is in
`README.md`. The local script `Tools/Language/erzeuge_und_baue.sh` is outdated and aborts.
For small changes, do this instead:

1. Build with `-GD`.
2. Regenerate `src/ENU|FRA/Paxon_DRC.rc` from the new `src/Paxon.drc`, keeping the existing
   translations for unchanged German text.
3. Run `brcc32 -fo Paxon_DRC.res Paxon_DRC.rc` in each language folder (the `.res` files
   are checked in).
4. Edit the language DLL's DFMs by hand.

When you change a German text, also change it in the `Orig:` fields of the `.dfn`/`.rc`
files. The UI addresses the user with "du".

## Decided behaviour (do not reopen)

- `//del` (remote command) only after a `//sys` sysop login.
- Collecting PGP keys from received text is off by default; blocks with secret keys are
  refused.
- Station database passwords stay in plain text.

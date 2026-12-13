**English** | [Deutsch](README.de.md)

# Paxon – Packet Radio Terminal

Paxon is a terminal program for amateur radio **packet radio**, written in Object Pascal
(Delphi 7) for Windows. Development started in 1996, and it was widely used in the
German-speaking packet radio network.

* **Version:** 3.18 (build 3044)
* **Platform:** Windows, 32-bit; runs without administrator rights, tested on Windows 11
* **Language:** Object Pascal / Delphi 7, VCL
* **License:** [MIT](LICENSE.md)

Version 3 is a revision for the release as free software: bugs fixed, third-party components
with unclear licenses replaced, source code cleaned up.

The user interface is available in German, English and French.

---

## Features

**Connections**

* Several simultaneous channels with channel switching, monitor and status line
* Station database with callsigns, notes, passwords (user/sysop) and automatic password
  response; the password window opens after the login and after your own commands such as
  `SYS`, `SYSOP`, `PRIV` or `PW`
* Remote commands: control your own station over the radio link; `//del` only after a sysop
  login with `//sys` (MD5 over a random number and the sysop password from the station
  database)
* Several own callsigns with SSIDs
* Umlauts in Latin-1 (Windows-1252) and UTF-8: received text is read character by character,
  UTF-8 where the bytes form a UTF-8 character (shown in Windows-1252, `?` where it has none),
  else Windows-1252. Connection › Character set fixes what a connection sends: Latin-1
  (Windows-1252, the default), UTF-8 or Automatic (UTF-8 once the other station has written
  UTF-8)

**File transfer**

* Send: AutoBIN, DIDADIT, text
* Receive: AutoBIN, DIDADIT, 7Plus, GoText
* Send queue, templates, splitting of large files (BinSplit), pre- and post-processing,
  CRC and MD5 checks
* Send files by drag and drop from Explorer

**PGP**

* Clear-signing of outgoing text with GnuPG (`gpg.exe`); the passphrase is asked by
  GnuPG's own pinentry window
* Verification of incoming signed messages, optional import of received public key blocks
  (off by default) into a key ring of Paxon's own (`Station Keys` in the data folder), not
  into the user's; signatures are checked with the user's key ring first, then with that one;
  blocks containing secret keys are refused

**TNC or modem connection**

* **FlexNet** via `flxapi32.dll`; TNCs in KISS mode are connected through it as well
* **Hostmode** over a serial port: TNCs with TheFirmware (TF) and other WA8DED-compatible TNCs
* **AXUDP**: AX.25 over UDP to a node or another station, without a TNC. Paxon handles
  AX.25 layer 2 itself, with the scope and timing of TheFirmware 2.7b.

**User interface**

* German, English and French
* Configurable sounds, colors and fonts; terminal fonts included, besides Paxon's own the
  modern Paxon Modern, based on IBM Plex Mono (on by default, can be switched off under
  Settings > Display)

---

## Runtime requirements

* Windows (settings are stored under `HKEY_CURRENT_USER\Software\Ulf Haueisen\Paxon`)
* Depending on the configured device: FlexNet (`flxapi32.dll`), a serial TNC in hostmode,
  or an AXUDP remote station
* For PGP: GnuPG 2, e.g. from [Gpg4win](https://www.gpg4win.org/). Paxon finds `gpg.exe`
  through the registry entry of the GnuPG installation, in `Program Files\GnuPG\bin` or on the
  path. It starts `gpg.exe` as a program, so the 64-bit GnuPG works with the 32-bit Paxon.

FlexNet and GnuPG are separate programs by their respective authors. They are not part of this
repository.

---

## Directories

| Path                         | Contents                                                          |
| ---------------------------- | ----------------------------------------------------------------- |
| `Build.cmd`                  | Builds everything from a fresh clone (see below)                  |
| `src/*.pas`, `src/*.dfm`     | Source code and forms of the main program                         |
| `src/Paxon.dpr`              | Project file (Delphi 7), with `Paxon.dof` and `Paxon.cfg`         |
| `src/Paxon.bpg`              | Project group: program and both language DLLs                     |
| `src/VCL/paxon/`             | Own components (`src/`) and the package `PaxonComponents.dpk`     |
| `src/ENU/`, `src/FRA/`       | Sources of the language DLLs (English, French)                    |
| `src/Resources/`             | Bitmaps, icons, images, RTF texts and the application manifest    |
| `src/*.rc`, `src/MakeRes.cmd`| Resource scripts and the script that builds the `.res` from them  |
| `src/Font/`                  | Terminal font `Paxon.ttf`, made by `Tools/MakeTtf.py` from `Paxon.fon`; the modern terminal font `PaxonModern.ttf`, made by `Tools/MakeModernTtf.py` from `IBMPlexMono-Medium.ttf`, with its license |
| `src/Sound/`                 | Bundled sound schemes (`*.pxs`) and sounds                        |
| `Setup/`                     | Installer (NSIS script, license texts)                            |
| `DebugMonitor/`              | Shows Paxon's debug output (only with `PAXON_DEBUG`)              |
| `Tools/MakeSounds.py`        | Generates the default sounds in `src/Sound/Default/` (Python 3)   |
| `Tools/Ax25Test/`            | Tests of the AX.25 layer (`Ax25Test`) and an AXUDP test station   |

`Bin/` and `Temp/` are created by the build and are not part of the repository.

All source files are encoded in **Windows-1252**, not UTF-8. German umlauts may therefore
look garbled in the GitHub preview.

---

## Building

You need **Delphi 7**. The code requires a compiler older than Delphi 2009 (`String` is an
ANSI string). All required components are in the repository and are found through the search
paths in `src/Paxon.dof` and `src/Paxon.cfg`; the remaining units are part of Delphi 7.

`Build.cmd` builds everything from a fresh clone (`dcc32` from Delphi 7 must be on the path,
or set `DCC32` to its full path):

```bat
Build.cmd
```

It creates `Bin/` and `Temp/`, compiles `Paxon.exe`, the two language DLLs, the component
package and `DebugMonitor.exe`, and puts everything Paxon needs to run into `Bin/`: `Paxon.exe`, `Paxon.ttf`, `PaxonModern.ttf` with its license, `Paxon-EN.pxl` and `Paxon-FR.pxl`. No installer
is needed; without one, Paxon simply starts without a sound scheme.

To build only the program by hand, create `Bin/` and `Temp/` first (dcc32 does not create
them), run `dcc32 -B -Q Paxon.dpr` in `src/` and copy `src/Font/Paxon.ttf` next to
`Paxon.exe`; Paxon does not start without it. Without `src/Font/PaxonModern.ttf` next to
it, the consoles keep Paxon's own font.

For the Delphi IDE, `src/VCL/paxon/PaxonComponents.dpk` contains the own components. The
package must be installed to open the forms in the designer.

**Resources:** The `.res` files are in the repository. After changing `src/*.rc` or files
under `src/Resources/`, `src/MakeRes.cmd` rebuilds them (`brcc32` from Delphi 7 must be on the
path); `Build.cmd` runs it first.

**Language DLLs:** Run `dcc32 -B -Q Paxon.dpr` in `src/ENU/` and `src/FRA/`. This produces
`Bin/Paxon.ENU` and `Bin/Paxon.FRA`; they are shipped as `Paxon-EN.pxl` and `Paxon-FR.pxl`
next to `Paxon.exe`. Paxon loads a language DLL only if its version matches the version of
`Paxon.exe` exactly.

**Installer:** Needs NSIS 3. After `Build.cmd`, `makensis Setup\Paxon.nsi` writes
`Bin\SetupPaxon<build>.exe`. The script reads the version from `Bin\Paxon.exe` and gives the
installer the same version information.

**Signing:** `makensis /DSign Setup\Paxon.nsi` (NSIS 3.08 or later) also signs `Paxon.exe`, the
language DLLs, the uninstaller and the installer with the Certum code-signing certificate, using
`Tools\Sign.ps1` and `signtool` from the Windows SDK. SimplySign Desktop must be running and
logged in. Both commands work from any folder, with a relative or an absolute path to
`Paxon.nsi`; makensis changes to `Setup\` itself (so do not pass `/NOCD`).

### Maintaining the translations

The language DLLs are resource DLLs of Delphi's Integrated Translation Environment (ITE).
`src/ENU/` and `src/FRA/` hold the translated forms (`*.dfm`), the translation repositories
(`*.dfn`) and the translated `resourcestring`s (`Paxon_DRC.rc`). After changing forms or
`resourcestring`s of the main program:

1. Open `src/Paxon.bpg` in Delphi 7 and build `Paxon.exe`. Its linker setting "detailed map
   file" also writes `Paxon.drc`, which the ITE needs for the `resourcestring`s.
2. *Project | Languages | Update Resource DLLs* takes over the changes into `src/ENU/` and
   `src/FRA/`.
3. *View | Translation Manager* lists new and changed entries; translate them there.
4. Build `Paxon.ENU` and `Paxon.FRA` and copy them as `Paxon-EN.pxl` and `Paxon-FR.pxl`
   next to `Paxon.exe`.

The IDs in `Paxon_DRC.rc` change with every build that adds or removes `resourcestring`s, so
the language DLLs must always be updated together with `Paxon.exe`. The version number is set
in the project options (*Project | Options | Version Info*) of `Paxon`, `Paxon.ENU` and
`Paxon.FRA`; the IDE writes it into each project's `Paxon.res`. All three must be the same.

---

## License

Paxon is licensed under the **MIT License**, see [LICENSE.md](LICENSE.md).

The modern terminal font Paxon Modern is IBM Plex Mono Medium (© IBM Corp.) with the
alternate g, ß, # and l of its stylistic sets as the usual glyphs, renamed because the license
reserves the name "Plex". It is licensed under the SIL Open Font License 1.1, see
[src/Font/IBMPlexMono-LICENSE.txt](src/Font/IBMPlexMono-LICENSE.txt); the license is installed
next to the font.

The interface unit `FlexnetApiU.pas` follows the C headers of FlexNet (DK7WJ).
`Ax25U.pas` reproduces the layer 2 behavior of TheFirmware 2.7b
(NORD><LINK) without taking over its code.

## Author

Copyright 1996–2026 Ulf Haueisen, DG1FAZ, <ulf@paxon.app>

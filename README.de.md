[English](README.md) | **Deutsch**

# Paxon – Packet-Radio-Terminal

Paxon ist ein Terminalprogramm für **Packet Radio** im Amateurfunk, geschrieben in Object
Pascal (Delphi 7) für Windows. Es entstand ab 1996 und war im deutschsprachigen
Packet-Radio-Netz verbreitet.

* **Version:** 3.20 (Build 3046)
* **Plattform:** Windows, 32 Bit; läuft ohne Administratorrechte, geprüft unter Windows 11
* **Sprache:** Object Pascal / Delphi 7, VCL
* **Lizenz:** [MIT](LICENSE.md)

Version 3 ist eine Überarbeitung für die Veröffentlichung als freie Software: Fehler behoben,
Fremdkomponenten mit unklarer Lizenz ersetzt, Quelltext aufgeräumt.

---

## Funktionen

**Verbindungen**

* Mehrere gleichzeitige Kanäle mit Kanalumschaltung, Monitor und Statuszeile
* Stationsdatenbank mit Rufzeichen, Notizen, Passwörtern (Benutzer/Sysop) und
  automatischer Passwortantwort; das Passwortfenster öffnet sich nach dem Login und nach
  eigenen Befehlen wie `SYS`, `SYSOP`, `PRIV` oder `PW`
* Remote-Befehle: Fernsteuerung der eigenen Station über die Funkstrecke; `//del` erst nach
  Sysop-Anmeldung mit `//sys` (MD5 über Zufallszahl und Sysop-Passwort aus der
  Stationsdatenbank)
* Mehrere eigene Rufzeichen mit SSIDs
* Umlaute in Latin-1 (Windows-1252) und UTF-8: empfangener Text wird Zeichen für Zeichen
  gelesen, als UTF-8, wo die Bytes ein UTF-8-Zeichen bilden (angezeigt in Windows-1252, `?`,
  wo es keines hat), sonst als Windows-1252. Verbindung › Zeichensatz legt fest, was eine
  Verbindung sendet: Latin-1 (Windows-1252, die Vorgabe), UTF-8 oder Automatisch (UTF-8,
  sobald die Gegenstation UTF-8 geschrieben hat)

**Dateiübertragung**

* Senden: AutoBIN, DIDADIT, Text
* Empfangen: AutoBIN, DIDADIT, 7Plus, GoText
* Sendewarteschlange, Vorlagen, Aufteilen großer Dateien (BinSplit), Vor- und
  Nachbearbeitung, CRC- und MD5-Prüfung
* Dateien per Drag-and-Drop aus dem Explorer senden

**PGP**

* Klartext-Signatur ausgehender Texte mit GnuPG (`gpg.exe`); die Passphrase fragt GnuPG in
  seinem eigenen Pinentry-Fenster ab
* Prüfung eingehender signierter Nachrichten, auf Wunsch (standardmäßig aus) Übernahme
  empfangener öffentlicher Schlüssel in einen eigenen Schlüsselring von Paxon (`Station Keys`
  im Datenordner), nicht in den des Benutzers; Unterschriften werden zuerst mit dem
  Schlüsselring des Benutzers geprüft, dann mit diesem; Blöcke mit geheimen Schlüsseln werden
  abgelehnt

**Anbindung an TNC oder Modem**

* **FlexNet** über `flxapi32.dll`; darüber auch TNCs im KISS-Modus
* **Hostmode** seriell: TNCs mit TheFirmware (TF) und andere WA8DED-kompatible TNCs
* **AXUDP**: AX.25 über UDP zu einem Knoten oder einer anderen Station, ohne TNC. Paxon
  übernimmt AX.25-Schicht 2 selbst, mit Umfang und Zeitverhalten von TheFirmware 2.7b.

**Oberfläche**

* Deutsch, Englisch und Französisch
* Einstellbare Klänge, Farben und Schriften; mitgelieferte Terminalschriften, neben Paxons
  eigener die moderne Paxon Modern auf Grundlage von IBM Plex Mono (voreingestellt, abschaltbar
  unter Einstellungen > Anzeige)

---

## Voraussetzungen zur Laufzeit

* Windows (Einstellungen liegen unter `HKEY_CURRENT_USER\Software\Ulf Haueisen\Paxon`)
* Je nach eingerichtetem Gerät: FlexNet (`flxapi32.dll`), ein serieller TNC im Hostmode
  oder eine AXUDP-Gegenstation
* Für PGP: GnuPG 2, z. B. aus [Gpg4win](https://www.gpg4win.org/). Paxon findet `gpg.exe`
  über den Registry-Eintrag der GnuPG-Installation, in `Program Files\GnuPG\bin` oder im
  Suchpfad. Es startet `gpg.exe` als Programm, deshalb arbeitet das 64-Bit-GnuPG mit dem
  32-Bit-Paxon zusammen.

FlexNet und GnuPG sind eigenständige Programme ihrer jeweiligen Autoren. Sie sind nicht Teil
dieses Repositorys.

---

## Verzeichnisse

| Pfad                         | Inhalt                                                             |
| ---------------------------- | ------------------------------------------------------------------ |
| `Build.cmd`                  | Baut alles aus einem frischen Clone (siehe unten)                  |
| `src/*.pas`, `src/*.dfm`     | Quelltext und Formulare des Hauptprogramms                         |
| `src/Paxon.dpr`              | Projektdatei (Delphi 7), dazu `Paxon.dof` und `Paxon.cfg`          |
| `src/Paxon.bpg`              | Projektgruppe: Programm und beide Sprach-DLLs                      |
| `src/VCL/paxon/`             | Eigene Komponenten (`src/`) und das Paket `PaxonComponents.dpk`    |
| `src/ENU/`, `src/FRA/`       | Quellen der Sprach-DLLs (englisch, französisch)                    |
| `src/Resources/`             | Bitmaps, Icons, Bilder, RTF-Texte und das Anwendungsmanifest       |
| `src/*.rc`, `src/MakeRes.cmd`| Ressourcenskripte und das Skript, das daraus die `.res` erzeugt    |
| `src/Font/`                  | Terminalschrift `Paxon.ttf`, von `Tools/MakeTtf.py` aus `Paxon.fon` erzeugt; die moderne Terminalschrift `PaxonModern.ttf`, von `Tools/MakeModernTtf.py` aus `IBMPlexMono-Medium.ttf` erzeugt, mit ihrer Lizenz |
| `src/Sound/`                 | Mitgelieferte Klangschemata (`*.pxs`) und Klänge                   |
| `Setup/`                     | Installer (NSIS-Skript, Lizenztexte)                               |
| `DebugMonitor/`              | Zeigt die Debug-Ausgaben von Paxon (nur mit `PAXON_DEBUG`)         |
| `Tools/MakeSounds.py`        | Erzeugt die Standardklänge in `src/Sound/Default/` (Python 3)      |
| `Tools/Ax25Test/`            | Tests der AX.25-Schicht (`Ax25Test`) und eine AXUDP-Teststation    |

`Bin/` und `Temp/` entstehen beim Bauen und gehören nicht zum Repository.

Alle Quelldateien sind **Windows-1252**-kodiert, nicht UTF-8. Umlaute erscheinen in der
Vorschau von GitHub deshalb teilweise verstümmelt.

---

## Übersetzen

Benötigt wird **Delphi 7**. Der Code setzt einen Compiler vor Delphi 2009 voraus (`String` ist
ein ANSI-String). Alle benötigten Komponenten liegen im Repository und werden über die
Suchpfade in `src/Paxon.dof` und `src/Paxon.cfg` gefunden; die übrigen Units gehören zu
Delphi 7.

`Build.cmd` baut alles aus einem frischen Clone (`dcc32` aus Delphi 7 muss im Suchpfad
liegen, oder `DCC32` enthält den vollen Pfad):

```bat
Build.cmd
```

Das Skript legt `Bin/` und `Temp/` an, übersetzt `Paxon.exe`, die beiden Sprach-DLLs, das
Komponentenpaket und `DebugMonitor.exe` und legt alles, was Paxon zum Laufen braucht, nach
`Bin/`: `Paxon.exe`, `Paxon.ttf`, `PaxonModern.ttf` mit ihrer Lizenz, `Paxon-EN.pxl` und
`Paxon-FR.pxl`. Ein Installer ist nicht nötig; ohne ihn startet Paxon nur ohne Klangschema.

Wer nur das Programm von Hand übersetzt, legt vorher `Bin/` und `Temp/` an (dcc32 tut das
nicht), ruft in `src/` `dcc32 -B -Q Paxon.dpr` auf und kopiert `src/Font/Paxon.ttf` neben
`Paxon.exe`; ohne sie startet Paxon nicht. Ohne `src/Font/PaxonModern.ttf` daneben
behalten die Konsolen Paxons eigene Schrift.

Für die Delphi-IDE enthält `src/VCL/paxon/PaxonComponents.dpk` die eigenen Komponenten. Das
Paket muss installiert sein, damit sich die Formulare im Designer öffnen
lassen.

**Ressourcen:** Die `.res`-Dateien liegen im Repository. Nach Änderungen an `src/*.rc` oder
an Dateien unter `src/Resources/` erzeugt `src/MakeRes.cmd` sie neu (`brcc32` aus Delphi 7
muss im Suchpfad liegen); `Build.cmd` ruft es als Erstes auf.

**Sprach-DLLs:** In `src/ENU/` bzw. `src/FRA/` jeweils `dcc32 -B -Q Paxon.dpr` aufrufen. Das
ergibt `Bin/Paxon.ENU` bzw. `Bin/Paxon.FRA`; ausgeliefert werden sie als `Paxon-EN.pxl` und
`Paxon-FR.pxl` neben `Paxon.exe`. Paxon lädt eine Sprach-DLL nur, wenn ihre Version genau
zur `Paxon.exe` passt.

**Installer:** Braucht NSIS 3. Nach `Build.cmd` schreibt `makensis Setup\Paxon.nsi` den
Installer `Bin\SetupPaxon<Build>.exe`. Das Skript liest die Version aus `Bin\Paxon.exe` und
gibt dem Installer dieselbe Versionsinformation.

**Signieren:** `makensis /DSign Setup\Paxon.nsi` (NSIS 3.08 oder neuer) signiert zusätzlich
`Paxon.exe`, die Sprach-DLLs, den Uninstaller und den Installer mit dem Certum-Codesigning-
Zertifikat, über `Tools\Sign.ps1` und `signtool` aus dem Windows SDK. SimplySign Desktop muss
laufen und angemeldet sein. Beide Aufrufe funktionieren aus jedem Ordner, mit relativem oder
absolutem Pfad zu `Paxon.nsi`; makensis wechselt selbst nach `Setup\` (deshalb kein `/NOCD`).

### Übersetzungen pflegen

Die Sprach-DLLs sind Ressourcen-DLLs der Übersetzungsumgebung von Delphi (ITE). `src/ENU/`
und `src/FRA/` enthalten die übersetzten Formulare (`*.dfm`), die Übersetzungsspeicher
(`*.dfn`) und die übersetzten `resourcestring`s (`Paxon_DRC.rc`). Nach Änderungen an
Formularen oder `resourcestring`s des Hauptprogramms:

1. `src/Paxon.bpg` in Delphi 7 öffnen und `Paxon.exe` übersetzen. Durch die
   Linker-Einstellung „detaillierte Map-Datei“ entsteht dabei auch `Paxon.drc`, die die ITE
   für die `resourcestring`s braucht.
2. *Project | Languages | Update Resource DLLs* übernimmt die Änderungen nach `src/ENU/` und
   `src/FRA/`.
3. *View | Translation Manager* zeigt neue und geänderte Einträge; dort übersetzen.
4. `Paxon.ENU` und `Paxon.FRA` übersetzen und als `Paxon-EN.pxl` und `Paxon-FR.pxl` neben
   `Paxon.exe` legen.

Die IDs in `Paxon_DRC.rc` ändern sich, sobald `resourcestring`s hinzukommen oder wegfallen.
Die Sprach-DLLs müssen deshalb immer zusammen mit der `Paxon.exe` erneuert werden. Die
Versionsnummer steht in den Projektoptionen (*Project | Options | Version Info*) von `Paxon`,
`Paxon.ENU` und `Paxon.FRA`; die IDE schreibt sie in die `Paxon.res` des jeweiligen Projekts.
Alle drei müssen übereinstimmen.

---

## Lizenz

Paxon steht unter der **MIT-Lizenz**, siehe [LICENSE.md](LICENSE.md).

Die moderne Terminalschrift Paxon Modern ist IBM Plex Mono Medium (© IBM Corp.) mit dem
alternativen g, ß, # und l ihrer Stilsätze als üblichen Zeichen, umbenannt, weil die Lizenz den
Namen „Plex“ vorbehält. Sie steht unter der SIL Open Font License 1.1, siehe
[src/Font/IBMPlexMono-LICENSE.txt](src/Font/IBMPlexMono-LICENSE.txt); die Lizenz wird neben der
Schrift installiert.

Die Schnittstellen-Unit `FlexnetApiU.pas` folgt den C-Headern von FlexNet (DK7WJ).
`Ax25U.pas` bildet das Schicht-2-Verhalten von TheFirmware 2.7b
(NORD><LINK) nach, ohne deren Code zu übernehmen.

## Autor

Copyright 1996–2026 Ulf Haueisen, DG1FAZ, <ulf@paxon.app>

---
name: update-translations
description: Bring the English and French language DLLs (src/ENU, src/FRA) up to date after German resourcestrings or forms of Paxon were added, removed or changed.
---

# Updating the language DLLs

`src/ENU` and `src/FRA` are Delphi ITE resource DLL projects:

- translated `.dfm` files;
- translation repositories `.dfn` (they contain the German original as `Orig:`);
- `Paxon_DRC.rc` with the translated resourcestrings, keyed by IDs that change whenever
  resourcestrings are added or removed.

The IDE workflow is in `README.md`. The local script `Tools/Language/erzeuge_und_baue.sh` is
outdated and aborts. For small changes, do this instead:

1. Build with `-GD`.
2. Regenerate `src/ENU|FRA/Paxon_DRC.rc` from the new `src/Paxon.drc`, keeping the existing
   translations for unchanged German text.
3. Run `brcc32 -fo Paxon_DRC.res Paxon_DRC.rc` in each language folder (the `.res` files
   are checked in).
4. Edit the language DLL's DFMs by hand.

`Build.cmd` stops if `src/ENU|FRA/Paxon_DRC.rc` do not match the resourcestring IDs in
`src/Paxon.drc`.

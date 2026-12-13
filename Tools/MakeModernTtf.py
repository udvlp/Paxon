r"""Makes the modern console font src/Font/PaxonModern.ttf from IBM Plex Mono Medium.

Paxon NT draws IBM Plex Mono with the alternate glyphs of four of its stylistic sets: ss02 the
single-storey g, ss05 the sharp s whose usual form reads like a B, ss06 the # with upright strokes,
ss08 the l with a tail. GDI does not apply stylistic sets, so this script maps the characters
straight to those glyphs: every character whose glyph one of the single substitutions of these
sets (GSUB) replaces gets the replacement in the character map. Everything else stays as it is.

The SIL Open Font License does not allow a modified font to keep the Reserved Font Name "Plex":
the family becomes "Paxon Modern" (as Paxon NT calls the font), the copyright stays, and the
license (src/Font/IBMPlexMono-LICENSE.txt) is shipped with the font. The digital signature
(DSIG) no longer fits and is dropped. The timestamps of the source are kept, so the output is
the same on every run.

Requires fontTools (pip install fonttools). Run it from any directory:

    python Tools/MakeModernTtf.py

Reads src/Font/IBMPlexMono-Medium.ttf, which stays in the repository as the source, and writes
src/Font/PaxonModern.ttf, which Paxon loads at startup (ModernFontFile in GlobalU.pas).
"""
import os

from fontTools.ttLib import TTFont

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, '..', 'src', 'Font', 'IBMPlexMono-Medium.ttf')
TARGET = os.path.join(HERE, '..', 'src', 'Font', 'PaxonModern.ttf')

STYLISTIC_SETS = ('ss02', 'ss05', 'ss06', 'ss08')

FAMILY = 'Paxon Modern'
POSTSCRIPT = 'PaxonModern'
# name ID -> text; IDs set to None are removed: 7 (trademark of the name "IBM Plex") and the
# typographic family and subfamily 16/17 (the family is no longer one of several weights)
NAMES = {
    1: FAMILY,
    2: 'Regular',
    3: '2.005;Paxon;' + POSTSCRIPT,
    4: FAMILY,
    5: 'Version 2.005; Paxon Modern',
    6: POSTSCRIPT,
    7: None,
    10: ('IBM Plex Mono Medium with the alternate g, sharp s, # and l of its stylistic sets '
         'ss02, ss05, ss06 and ss08 as the usual glyphs, renamed as the SIL Open Font License '
         'requires (Reserved Font Name "Plex").'),
    16: None,
    17: None,
}


def alternates(font):
    """Returns glyph -> alternate glyph of the single substitutions of STYLISTIC_SETS."""
    gsub = font['GSUB'].table
    result = {}
    for record in gsub.FeatureList.FeatureRecord:
        if record.FeatureTag not in STYLISTIC_SETS:
            continue
        for index in record.Feature.LookupListIndex:
            lookup = gsub.LookupList.Lookup[index]
            assert lookup.LookupType == 1, (record.FeatureTag, lookup.LookupType)
            for subtable in lookup.SubTable:
                for glyph, alternate in subtable.mapping.items():
                    assert result.get(glyph, alternate) == alternate, glyph
                    result[glyph] = alternate
    return result


def remap(font, mapping):
    """Maps every character of every character map whose glyph is in mapping to its alternate.
    Returns the remapped Unicode code points."""
    remapped = set()
    for table in font['cmap'].tables:
        for code, glyph in list(table.cmap.items()):
            if glyph in mapping:
                table.cmap[code] = mapping[glyph]
                if table.isUnicode():
                    remapped.add(code)
    return remapped


def rename(font):
    name = font['name']
    for name_id, text in NAMES.items():
        records = [n for n in name.names if n.nameID == name_id]
        if text is None:
            name.removeNames(nameID=name_id)
            continue
        if records:
            for record in records:
                record.string = text
        else:
            name.setName(text, name_id, 1, 0, 0)
            name.setName(text, name_id, 3, 1, 0x409)
    for record in name.names:
        assert 'Plex' not in record.toUnicode() or record.nameID in (0, 10, 13), record


def main():
    font = TTFont(SOURCE)
    mapping = alternates(font)
    glyphs = set(font.getGlyphOrder())
    assert all(g in glyphs and a in glyphs for g, a in mapping.items()), mapping
    remapped = remap(font, mapping)
    rename(font)
    if 'DSIG' in font:
        del font['DSIG']
    font.recalcTimestamp = False
    font.save(TARGET)
    print('%s: %d glyphs replaced, characters %s' % (
        os.path.normpath(TARGET), len(mapping),
        ' '.join('U+%04X' % c for c in sorted(remapped))))


if __name__ == '__main__':
    main()

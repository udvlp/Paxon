r"""Converts the console fonts of src/Font/Paxon.fon into TrueType fonts.

Paxon's console font is "Paxon 08x12" of Paxon.fon: it becomes the font "Paxon", drawn at 12 to 36
pixels (100 to 300 %). "Paxon 08x09", the same design 9 pixels high, becomes "Paxon Small" for
75 %: scaling the 8x12 font below 12 pixels loses rows. Both go into one file, a TrueType
collection. The .fnt files next to Paxon.fon are older versions (lower-case "paxon", OEM characters
in the upper half of the "ansi" one).

Every set pixel becomes a square of the outline; the outline of each glyph is the traced boundary
of its pixels, so there are no seams between them. One pixel is PIXEL font units and the em is the
cell height, so at that many pixels per em (12 for "Paxon", 9 pt at 96 dpi) every edge lies on a
pixel boundary and the glyphs look exactly like the bitmap font; integer multiples (24, 36 pixels)
are sharp as well. No hinting.

ClearType ignores a program's request for unsmoothed text in some places (the rich edit control
builds its fonts itself), and smoothed pixel edges get coloured fringes. So the fonts also contain
embedded bitmaps (EBLC/EBDT) for the sizes Paxon offers (FONTS, ConsoleFontPercents in
GlobalU.pas): the bitmaps scaled by whole pixels. GDI draws embedded bitmaps unsmoothed, under
ClearType too, but under ClearType only for fonts that claim an East Asian code page: hence bit 17
(932) in ulCodePageRange1. GDI takes advance and ascent from the outline, so a strike must keep the
proportions of its font; that is why 75 % needs a font of its own.

Requires fontTools (pip install fonttools). Run it from any directory:

    python Tools/MakeTtf.py

Writes src/Font/Paxon.ttf, which Paxon loads at startup. The characters are mapped like the ANSI
font: byte b of Windows-1252 to its Unicode code point, bytes undefined there and control codes to
U+00xx (as Windows maps them), so a program drawing ANSI text gets the same glyphs as with the
.fon. Paxon.fon stays in the repository as the source.
"""
import io
import os
import struct

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection
from fontTools.ttLib.tables.O_S_2f_2 import Panose

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, '..', 'src', 'Font', 'Paxon.fon')
TARGET = os.path.join(HERE, '..', 'src', 'Font', 'Paxon.ttf')

PIXEL = 128  # font units per pixel
# Family, font of Paxon.fon, pixels per em of the embedded bitmaps: the sizes Paxon offers and,
# because Paxon uses GDI scaling (manifest), the same sizes doubled for displays at 200 %
FONTS = (
    ('Paxon', 'Paxon 08x12', (12, 15, 18, 24, 30, 36, 48, 60, 72)),
    ('Paxon Small', 'Paxon 08x09', (9, 18)),
)
# Space added above and below the cell, in pixels at the font's own size: the bitmap fonts had
# none, their lines touch. Part of the line height (usWinAscent/usWinDescent, so internal leading
# in GDI); the em stays the cell, so the glyphs keep their size and position on the baseline.
LEADING = (1, 1)


def fon_fonts(path):
    """Returns the font resources (RT_FONT, .fnt data) of a .fon file (NE executable)."""
    with open(path, 'rb') as f:
        data = f.read()
    ne = struct.unpack_from('<I', data, 0x3C)[0]
    if data[ne:ne + 2] != b'NE':
        raise SystemExit(path + ': not an NE font file')
    p = ne + struct.unpack_from('<H', data, ne + 0x24)[0]
    shift = struct.unpack_from('<H', data, p)[0]
    p += 2
    fonts = []
    while True:
        type_id, count = struct.unpack_from('<HH', data, p)
        if type_id == 0:
            break
        p += 8
        for _ in range(count):
            offset, length = struct.unpack_from('<HH', data, p)
            p += 12
            if type_id == 0x8008:  # RT_FONT
                fonts.append(data[offset << shift:(offset << shift) + (length << shift)])
    return fonts


def face_name(data):
    face = struct.unpack_from('<I', data, 105)[0]
    return data[face:data.index(b'\0', face)].decode('cp1252')


def read_source(face='Paxon 08x12'):
    for data in fon_fonts(SOURCE):
        if face_name(data) == face:
            return read_fnt(data)
    raise SystemExit('%s: no font %r' % (SOURCE, face))


def read_fnt(data):
    """Returns (ascent, height, {code: (width, rows)}) of Windows 2.x/3.x .fnt data.
    rows: one string of '0'/'1' per pixel row, top row first."""
    version = struct.unpack_from('<H', data, 0)[0]
    ascent = struct.unpack_from('<H', data, 74)[0]
    height = struct.unpack_from('<H', data, 88)[0]
    first, last = data[95], data[96]
    if version == 0x200:
        table, entry = 118, '<HH'
    elif version == 0x300:
        table, entry = 148, '<HI'
    else:
        raise SystemExit('unknown .fnt version %#x' % version)
    size = struct.calcsize(entry)
    glyphs = {}
    for n in range(last - first + 1):
        width, offset = struct.unpack_from(entry, data, table + n * size)
        columns = (width + 7) // 8
        rows = []
        for row in range(height):
            bits = ''
            for col in range(columns):
                bits += format(data[offset + col * height + row], '08b')
            rows.append(bits[:width])
        glyphs[first + n] = (width, rows)
    return ascent, height, glyphs


def contours(rows, ascent):
    """Traces the boundary of the set pixels. Returns closed polygons in pixel units (y up,
    baseline 0), outer ones clockwise and holes counter-clockwise, as TrueType wants them."""
    edges = set()
    for r, bits in enumerate(rows):
        y1 = ascent - r
        y0 = y1 - 1
        for x0, bit in enumerate(bits):
            if bit != '1':
                continue
            x1 = x0 + 1
            for edge in (((x0, y0), (x0, y1)), ((x0, y1), (x1, y1)),
                         ((x1, y1), (x1, y0)), ((x1, y0), (x0, y0))):
                reverse = (edge[1], edge[0])
                if reverse in edges:
                    edges.remove(reverse)  # shared by two pixels: inside
                else:
                    edges.add(edge)
    outgoing = {}
    for a, b in edges:
        outgoing.setdefault(a, []).append(b)

    polygons = []
    while outgoing:
        start = min(outgoing)
        points = [start]
        current = start
        direction = None
        while True:
            targets = outgoing[current]
            if direction is None or len(targets) == 1:
                target = targets[0]
            else:
                # Pixels touching only at a corner: turn right first, so that they stay
                # separate contours that meet in a point instead of crossing
                dx, dy = direction
                order = [(dy, -dx), (dx, dy), (-dy, dx)]
                target = min(targets, key=lambda t: order.index(
                    (t[0] - current[0], t[1] - current[1])))
            targets.remove(target)
            if not targets:
                del outgoing[current]
            direction = (target[0] - current[0], target[1] - current[1])
            current = target
            if current == start:
                break
            points.append(current)
        polygons.append(simplify(points))
    return polygons


def simplify(points):
    """Removes points in the middle of straight lines."""
    result = []
    n = len(points)
    for i in range(n):
        ax, ay = points[i - 1]
        bx, by = points[i]
        cx, cy = points[(i + 1) % n]
        if (bx - ax) * (cy - by) - (by - ay) * (cx - bx) != 0:
            result.append(points[i])
    return result


def add_bitmaps(font, names, glyphs, ascent, height, strikes):
    """Adds EBLC/EBDT with one strike per size in strikes (pixels per em). names: glyph name per
    byte, glyph ids contiguous. Every glyph is the full cell, scaled by nearest neighbour (exact at
    multiples of the cell height). Built as TTX XML, the simplest way fontTools offers to create
    these tables."""
    ids = [font.getGlyphID(names[byte]) for byte in sorted(glyphs)]
    if ids != list(range(ids[0], ids[0] + len(ids))):
        raise SystemExit('glyph ids not contiguous')
    width = glyphs[min(glyphs)][0]
    eblc = ['<EBLC>', '<header version="2.0"/>']
    ebdt = ['<EBDT>', '<header version="2.0"/>']
    for index, ppem in enumerate(strikes):
        cell_w = (width * ppem + height // 2) // height
        asc = (ascent * ppem + height // 2) // height
        line_asc = ((ascent + LEADING[0]) * ppem + height // 2) // height
        line_desc = ((height - ascent + LEADING[1]) * ppem + height // 2) // height
        line = ''.join('<%s value="%d"/>' % item for item in (
            ('ascender', line_asc), ('descender', -line_desc), ('widthMax', cell_w),
            ('caretSlopeNumerator', 1), ('caretSlopeDenominator', 0), ('caretOffset', 0),
            ('minOriginSB', 0), ('minAdvanceSB', 0), ('maxBeforeBL', asc),
            ('minAfterBL', asc - ppem), ('pad1', 0), ('pad2', 0)))
        eblc.append('<strike index="%d"><bitmapSizeTable>' % index)
        eblc.append('<sbitLineMetrics direction="hori">%s</sbitLineMetrics>' % line)
        eblc.append('<sbitLineMetrics direction="vert">%s</sbitLineMetrics>' % line)
        eblc.append('<colorRef value="0"/><startGlyphIndex value="%d"/><endGlyphIndex value="%d"/>'
                    '<ppemX value="%d"/><ppemY value="%d"/><bitDepth value="1"/><flags value="1"/>'
                    '</bitmapSizeTable>' % (ids[0], ids[-1], ppem, ppem))
        eblc.append('<eblc_index_sub_table_1 imageFormat="1" firstGlyphIndex="%d" lastGlyphIndex="%d">'
                    % (ids[0], ids[-1]))
        ebdt.append('<strikedata index="%d">' % index)
        for byte in sorted(glyphs):
            rows = glyphs[byte][1]
            name = names[byte]
            eblc.append('<glyphLoc id="%d" name="%s"/>' % (font.getGlyphID(name), name))
            ebdt.append('<ebdt_bitmap_format_1 name="%s"><SmallGlyphMetrics>'
                        '<height value="%d"/><width value="%d"/><BearingX value="0"/>'
                        '<BearingY value="%d"/><Advance value="%d"/></SmallGlyphMetrics>'
                        '<bitwiseimagedata bitDepth="1" height="%d" width="%d">'
                        % (name, ppem, cell_w, asc, cell_w, ppem, cell_w))
            for y in range(ppem):
                bits = rows[y * height // ppem]
                ebdt.append('<row value="%s"/>' % ''.join(
                    '@' if bits[x * width // cell_w] == '1' else '.' for x in range(cell_w)))
            ebdt.append('</bitwiseimagedata></ebdt_bitmap_format_1>')
        eblc.append('</eblc_index_sub_table_1></strike>')
        ebdt.append('</strikedata>')
    xml = '\n'.join(['<?xml version="1.0" encoding="UTF-8"?>', '<ttFont>'] + eblc + ['</EBLC>']
                    + ebdt + ['</EBDT>', '</ttFont>'])
    font.importXML(io.BytesIO(xml.encode('ascii')))


def code_point(byte):
    try:
        char = bytes([byte]).decode('cp1252')
    except UnicodeDecodeError:
        char = chr(byte)
    return ord(char)


def build_font(family, face, strikes):
    """Returns the TrueType font (TTFont) made from the font face of Paxon.fon."""
    ascent, height, glyphs = read_source(face)
    descent = height - ascent
    widths = set(width for width, rows in glyphs.values())
    if len(widths) != 1:
        raise SystemExit('%s: not a fixed-pitch font: widths %s' % (face, sorted(widths)))
    advance = widths.pop() * PIXEL

    order = ['.notdef']
    names = {}
    cmap = {}
    outlines = {}
    metrics = {}

    empty = TTGlyphPen(None)
    outlines['.notdef'] = empty.glyph()
    metrics['.notdef'] = (advance, 0)

    for byte in sorted(glyphs):
        width, rows = glyphs[byte]
        cp = code_point(byte)
        name = 'space' if cp == 0x20 else 'uni%04X' % cp
        order.append(name)
        names[byte] = name
        cmap[cp] = name
        pen = TTGlyphPen(None)
        xmin = None
        for polygon in contours(rows, ascent):
            first = True
            for x, y in polygon:
                point = (x * PIXEL, y * PIXEL)
                if first:
                    pen.moveTo(point)
                    first = False
                else:
                    pen.lineTo(point)
                xmin = point[0] if xmin is None else min(xmin, point[0])
            pen.closePath()
        outlines[name] = pen.glyph()
        metrics[name] = (advance, xmin or 0)

    fb = FontBuilder(height * PIXEL, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(outlines)
    fb.setupHorizontalMetrics(metrics)
    line_ascent = (ascent + LEADING[0]) * PIXEL
    line_descent = (descent + LEADING[1]) * PIXEL
    fb.setupHorizontalHeader(ascent=line_ascent, descent=-line_descent, lineGap=0)
    fb.setupNameTable({
        'copyright': 'Copyright 1996-2026 Ulf Haueisen',
        'familyName': family,
        'styleName': 'Regular',
        'uniqueFontIdentifier': family + ' Regular',
        'fullName': family,
        'psName': family.replace(' ', '') + '-Regular',
        'version': 'Version 1.000',
        'licenseDescription': 'MIT License',
        'licenseInfoURL': 'https://github.com/udvlp/Paxon/blob/main/LICENSE.md',
    })
    panose = Panose()
    panose.bFamilyType = 2
    panose.bProportion = 9  # monospaced
    fb.setupOS2(
        version=4,
        sTypoAscender=line_ascent, sTypoDescender=-line_descent, sTypoLineGap=0,
        usWinAscent=line_ascent, usWinDescent=line_descent,
        xAvgCharWidth=advance, panose=panose, achVendID='PAXN',
        fsSelection=0x40 | 0x80,  # REGULAR, USE_TYPO_METRICS
        ulCodePageRange1=1 | 1 << 17,  # Latin 1 (1252); 932 for the bitmaps, see above
    )
    fb.setupPost(isFixedPitch=1, underlinePosition=-PIXEL, underlineThickness=PIXEL)
    add_bitmaps(fb.font, names, glyphs, ascent, height, strikes)
    print('%s: %d glyphs from %s, bitmaps at %s pixels' % (
        family, len(order) - 1, face, ', '.join(str(s) for s in strikes)))
    return fb.font


def main():
    collection = TTCollection()
    for family, face, strikes in FONTS:
        # compile and reload, so that the collection writes the tables as built
        buf = io.BytesIO()
        build_font(family, face, strikes).save(buf)
        buf.seek(0)
        from fontTools.ttLib import TTFont
        collection.fonts.append(TTFont(buf))
    collection.save(TARGET)
    print('written', os.path.normpath(TARGET))


if __name__ == '__main__':
    main()

"""Generuje logo i ikony SYNX (SVG + PNG) z tej samej geometrii co SynxMark w aplikacji.
Użycie: python3 tool/make_brand_assets.py   (wymaga: pip install cairosvg fonttools)"""
import os

import cairosvg
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'assets', 'brand')
FONT = os.path.join(HERE, '..', 'assets', 'fonts', 'Manrope-700.ttf')
BG, GOLD, GOLD_LIGHT, TEXT = '#0B0B0B', '#C6A45C', '#E5C982', '#F5F2EA'


def mark_paths(x, y, s):
    """Ścieżki znaku SYNX w kwadracie (x, y, s) — jak _SynxMarkPainter."""
    stroke = s * 0.13
    inset = stroke / 2 + s * 0.06
    l, t, r, b = x + inset, y + inset, x + s - inset, y + s - inset
    w, h = r - l, b - t
    cx, cy = (l + r) / 2, (t + b) / 2
    a = f'M{l:.2f} {t:.2f} C{l + w * .55:.2f} {t + h * .05:.2f} {r - w * .55:.2f} {b - h * .05:.2f} {r:.2f} {b:.2f}'
    b_top = f'M{r:.2f} {t:.2f} Q{r - w * .18:.2f} {t + h * .22:.2f} {cx + stroke * .9:.2f} {cy - stroke * .9:.2f}'
    b_bot = f'M{cx - stroke * .9:.2f} {cy + stroke * .9:.2f} Q{l + w * .18:.2f} {b - h * .22:.2f} {l:.2f} {b:.2f}'
    common = f'fill="none" stroke-width="{stroke:.2f}" stroke-linecap="round"'
    return (f'<path d="{b_top}" stroke="{GOLD_LIGHT}" {common}/>'
            f'<path d="{b_bot}" stroke="{GOLD_LIGHT}" {common}/>'
            f'<path d="{a}" stroke="{GOLD}" {common}/>')


def wordmark(x, baseline, size, spacing):
    """Napis SYNX jako krzywe (Manrope Bold), żeby nie zależeć od zainstalowanych czcionek."""
    font = TTFont(FONT)
    gs = font.getGlyphSet()
    cmap = font.getBestCmap()
    upm = font['head'].unitsPerEm
    scale = size / upm
    out, pen_x = [], x
    for ch in 'SYNX':
        g = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        gs[g].draw(TransformPen(pen, (scale, 0, 0, -scale, pen_x, baseline)))
        out.append(f'<path d="{pen.getCommands()}" fill="{TEXT}"/>')
        pen_x += gs[g].width * scale + spacing
    return ''.join(out), pen_x - spacing - x


def svg(w, h, body, bg=None, radius=0):
    rect = f'<rect width="{w}" height="{h}" rx="{radius}" fill="{bg}"/>' if bg else ''
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{rect}{body}</svg>'


def save(name, content, png_size=None):
    with open(os.path.join(OUT, name + '.svg'), 'w') as f:
        f.write(content)
    if png_size:
        cairosvg.svg2png(bytestring=content.encode(), write_to=os.path.join(OUT, name + '.png'),
                         output_width=png_size[0], output_height=png_size[1])


os.makedirs(OUT, exist_ok=True)
# Ikona aplikacji: czarne tło, znak na środku (iOS sam zaokrągla rogi)
save('icon_1024', svg(1024, 1024, mark_paths(232, 232, 560), bg=BG), (1024, 1024))
# Android adaptive: sam znak w bezpiecznej strefie (66%)
save('icon_foreground_1024', svg(1024, 1024, mark_paths(312, 312, 400)), (1024, 1024))
# Ekran startowy
save('splash_logo', svg(512, 512, mark_paths(136, 136, 240)), (512, 512))
save('splash_android12', svg(960, 960, mark_paths(300, 300, 360)), (960, 960))
# Pełne logo poziome (strona pobierania, dokumenty)
words, ww = wordmark(0, 0, 120, 22)
mark_size = 150
total_w = mark_size + 48 + ww
logo_body = mark_paths(0, 0, mark_size) + words.replace('<path', '<path transform="translate(%d,118)"' % (mark_size + 48))
save('logo_horizontal', svg(int(total_w) + 2, 150, logo_body), (int(total_w) * 2, 300))
save('logo_mark', svg(512, 512, mark_paths(0, 0, 512)), (512, 512))
print('Zapisano w', os.path.abspath(OUT))

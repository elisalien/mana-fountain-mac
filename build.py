"""Pack the Mana Fountain skin and the player into one HTML file. Usage: python build.py"""
import base64, json, re
from pathlib import Path
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

root = Path(__file__).parent
skin = root.parent / "mana-fountain-winamp" / "skin"
uri = lambda p, mime: f"data:{mime};base64," + base64.b64encode(p.read_bytes()).decode()
html = (root / "src/player.html").read_text(encoding="utf-8")

names = """player-bg player-hover player-down player-on player-mana player-repeat-one eq-bg eq-hover eq-down eq-on eq-mana
pl-bg pl-hover pl-down pl-on pl-middle pl-top-mana pl-bottom-mana font-time font-small seek-thumb seek-thumb-down volume-thumb
volume-thumb-down eq-thumb eq-thumb-down scroll-back scroll-up scroll-down scroll-thumb scroll-thumb-down""".split()
art = {n: uri(skin / f"png/{n}.png", "image/png") for n in names}

# Glyph bitmaps: [advance, row bits...], so that text never depends on browser antialiasing
ttf = skin / "font/mana-pixel.ttf"
font = ImageFont.truetype(str(ttf), 10)
glyphs = {}
for code in TTFont(ttf).getBestCmap():
    im = Image.new("1", (16, 11)); d = ImageDraw.Draw(im); d.fontmode = "1"; d.text((0, 0), chr(code), 1, font)
    glyphs[chr(code)] = [round(font.getlength(chr(code)))] + [sum(1 << x for x in range(16) if im.getpixel((x, y))) for y in range(11)]

for key, value in {"FONT": uri(ttf, "font/ttf"), "ART": json.dumps(art), "GLYPHS": json.dumps(glyphs, ensure_ascii=True)}.items():
    html = html.replace(f"/*{key}*/", value)
out = root / "dist/Mana Fountain.html"
out.parent.mkdir(exist_ok=True)
out.write_text(html, encoding="utf-8", newline="\n")
print(out, out.stat().st_size // 1024, "KB,", len(glyphs), "glyphs")

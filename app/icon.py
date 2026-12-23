"""Cut the moon medallion out of the skin and save it as app/icon.icns."""
from pathlib import Path
from PIL import Image, ImageDraw
here = Path(__file__).parent
bg = Image.open(here.parent.parent / "mana-fountain-winamp/skin/png/player-bg.png").convert("RGBA")
art = bg.crop((116, 71, 160, 115)); art = art.resize((art.width * 19, art.height * 19), 0)
icon = Image.new("RGBA", (1024, 1024)); mask = Image.new("L", (1024, 1024)); ImageDraw.Draw(mask).rounded_rectangle((100, 100, 923, 923), 185, fill=255)
face = Image.new("RGBA", (1024, 1024), "#0a1a21"); face.alpha_composite(art, ((1024 - art.width) // 2, (1024 - art.height) // 2))
icon.paste(face, (0, 0), mask); icon.save(here / "icon.icns"); icon.save(here / "icon.png")

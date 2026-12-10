"""Render the DM Workspace brass-and-enamel pictograms (Python 3 + Pillow)."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1] / "public" / "table-art"
ROOT.mkdir(parents=True, exist_ok=True)
S = 4
gold, light, shade, ink = "#c99855", "#f7de9a", "#725334", "#141619"


def draw_icon(name):
    image = Image.new("RGBA", (64 * S, 64 * S))
    d = ImageDraw.Draw(image)

    def xy(points):
        return [(round(x * S), round(y * S)) for x, y in points]

    def poly(points, fill):
        d.polygon(xy(points), fill=fill)

    def line(points, fill=light, width=2):
        d.line(xy(points), fill=fill, width=round(width * S), joint="curve")

    def oval(box, fill, outline=None, width=1):
        d.ellipse(tuple(round(v * S) for v in box), fill=fill, outline=outline, width=round(width * S))

    oval((4, 5, 60, 61), "#121617ee", shade, 2)
    oval((7, 7, 57, 57), "#232629", "#dfb775", 1.2)
    if name == "die":
        poly([(32, 12), (50, 23), (49, 42), (32, 52), (15, 42), (14, 23)], gold)
        poly([(32, 13), (47, 24), (25, 28)], "#e8bb78")
        poly([(25, 28), (47, 24), (32, 46)], "#aa7746")
        poly([(47, 24), (48, 41), (32, 50), (32, 46)], shade)
        line([(14, 23), (25, 28), (32, 46), (47, 24), (50, 23)], light, 1.4)
        line([(15, 42), (32, 46), (32, 51)], "#e9c58f", 1.1)
    if name == "journal":
        poly([(13, 20), (22, 18), (32, 21), (42, 18), (51, 20), (51, 45),
              (42, 43), (32, 47), (22, 43), (13, 45)], shade)
        poly([(16, 18), (23, 16), (32, 20), (32, 42), (23, 39), (16, 41)], "#e5bd7f")
        poly([(32, 20), (42, 16), (48, 18), (48, 41), (42, 39), (32, 42)], gold)
        for y in (23, 29, 34):
            line([(20, y), (25, y), (28, y + 1)], shade, 1.5)
            line([(36, y + 1), (40, y), (45, y)], shade, 1.5)
        line([(32, 21), (32, 42)], shade, 1)
    if name == "party":
        for x, y, color in [(20, 28, gold), (44, 28, gold), (32, 23, light)]:
            oval((x-5.3, y-6, x+5.3, y+5), color)
        poly([(12, 45), (13, 38), (20, 34), (26, 38), (25, 46)], "#a2754c")
        poly([(38, 38), (44, 34), (51, 38), (52, 45), (39, 46)], "#a2754c")
        poly([(21, 47), (22, 38), (27, 33), (37, 33), (42, 38), (43, 47)], gold)
        line([(25, 39), (32, 36), (39, 39)], light, 1.4)
    if name == "map":
        poly([(15, 20), (26, 17), (38, 21), (49, 17), (49, 42),
              (38, 46), (26, 42), (15, 46)], "#dbb580")
        poly([(26, 17), (38, 21), (38, 46), (26, 42)], "#b28c5f")
        line([(19, 38), (24, 31), (28, 35), (34, 28), (43, 28)], "#62473b", 2)
        oval((41, 22, 49, 30), "#844a3a", light)
        poly([(42, 28), (48, 28), (45, 34)], "#844a3a")
    image.resize((128, 128), Image.Resampling.LANCZOS).save(ROOT / f"{name}.png", optimize=True)


for icon in ("die", "journal", "party", "map"):
    draw_icon(icon)

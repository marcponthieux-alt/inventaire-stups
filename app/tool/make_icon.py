"""Génère l'icône « Alice Inventaire Stupéfiants » (adaptative Android + anciennes versions)."""
import pathlib
from PIL import Image, ImageDraw, ImageFont

OUT = pathlib.Path(__file__).parent / "icon"
FONT_DIR = "/usr/share/fonts/opentype/inter/"
BLUE, ORANGE, BG = (15, 92, 140), (185, 56, 21), (255, 255, 255)
LINES = [("Alice", "Inter-Black.otf", BLUE, 1.0), ("Inventaire", "Inter-ExtraBold.otf", ORANGE, 0.0),
         ("Stupéfiants", "Inter-ExtraBold.otf", BLUE, 0.0)]


def fit(text, font_file, max_w, start):
    size = start
    while size > 6:
        f = ImageFont.truetype(FONT_DIR + font_file, size)
        if f.getbbox(text)[2] - f.getbbox(text)[0] <= max_w:
            return f
        size -= 1
    return ImageFont.truetype(FONT_DIR + font_file, 6)


def art(size, content):
    """Dessine le texte centré dans un carré de côté `content` (au centre d'une image `size`)."""
    S = 4  # sur-échantillonnage pour un rendu net
    img = Image.new("RGBA", (size * S, size * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = content * S
    fonts = [fit("Alice", LINES[0][1], c * 0.80, int(c * 0.40)),
             fit("Inventaire", LINES[1][1], c * 0.92, int(c * 0.22)),
             fit("Stupéfiants", LINES[2][1], c * 0.92, int(c * 0.22))]
    # les deux petites lignes à la même taille
    small = min(fonts[1].size, fonts[2].size)
    fonts[1] = ImageFont.truetype(FONT_DIR + LINES[1][1], small)
    fonts[2] = ImageFont.truetype(FONT_DIR + LINES[2][1], small)
    gaps = [0, c * 0.05, c * 0.015]
    boxes = [f.getbbox(t) for f, (t, *_ ) in zip(fonts, LINES)]
    heights = [b[3] - b[1] for b in boxes]
    total = sum(heights) + sum(gaps) + c * 0.06
    y = (size * S - total) / 2
    for i, (f, (t, _, col, _w)) in enumerate(zip(fonts, LINES)):
        y += gaps[i]
        if i == 1:  # filet de séparation sous « Alice »
            lw = c * 0.34
            d.rounded_rectangle([(size * S - lw) / 2, y, (size * S + lw) / 2, y + c * 0.03], radius=c * 0.015, fill=ORANGE)
            y += c * 0.06
        b = boxes[i]
        w = b[2] - b[0]
        d.text(((size * S - w) / 2 - b[0], y - b[1]), t, font=f, fill=col)
        y += heights[i]
    return img.resize((size, size), Image.LANCZOS)


def main():
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, k in densities.items():
        folder = OUT / ("mipmap-" + name)
        folder.mkdir(parents=True, exist_ok=True)
        # adaptative : calque 108 dp, zone sûre ~66 dp au centre
        fg_size = int(108 * k)
        art(fg_size, int(62 * k)).save(folder / "ic_launcher_foreground.png")
        # ancienne icône 48 dp : carré arrondi blanc
        leg = int(48 * k)
        base = Image.new("RGBA", (leg * 4, leg * 4), (0, 0, 0, 0))
        ImageDraw.Draw(base).rounded_rectangle([0, 0, leg * 4 - 1, leg * 4 - 1], radius=leg * 4 * 0.22, fill=BG + (255,))
        base = base.resize((leg, leg), Image.LANCZOS)
        base.alpha_composite(art(leg, int(leg * 0.86)))
        base.save(folder / "ic_launcher.png")
    # aperçu
    prev = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    ImageDraw.Draw(prev).rounded_rectangle([0, 0, 511, 511], radius=112, fill=BG + (255,))
    prev.alpha_composite(art(512, 400))
    prev.save(OUT / "apercu_512.png")


if __name__ == "__main__":
    main()

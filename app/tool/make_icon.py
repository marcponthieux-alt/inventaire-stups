"""Génère l'icône ronde « Alice Inventaire Stup » (adaptative Android + anciennes versions).

Cercle bleu nuit ; « Alice » petit et discret en haut ; « Inventaire » et « Stup » en grand.
Le fond adaptatif est transparent : l'icône reste ronde quelle que soit la forme imposée par le téléphone.
"""
import pathlib
from PIL import Image, ImageDraw, ImageFont

OUT = pathlib.Path(__file__).parent / "icon"
FONT_DIR = "/usr/share/fonts/opentype/inter/"
NAVY, LIGHT, ORANGE, WHITE, MUTED = (13, 47, 84), (84, 197, 248), (240, 128, 48), (255, 255, 255), (150, 172, 196)


def fit(font_file, text, max_w, start):
    size = start
    while size > 6:
        f = ImageFont.truetype(FONT_DIR + font_file, size)
        b = f.getbbox(text)
        if b[2] - b[0] <= max_w:
            return f
        size -= 1
    return ImageFont.truetype(FONT_DIR + font_file, 6)


def draw_icon(size, diameter):
    """Cercle de `diameter` px centré dans une image transparente de `size` px."""
    k = 4  # sur-échantillonnage
    S, D = size * k, diameter * k
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    o = (S - D) / 2
    d.ellipse([o, o, o + D, o + D], fill=NAVY)

    def line(y, text, f, fill):
        b = f.getbbox(text)
        d.text(((S - (b[2] - b[0])) / 2 - b[0], y - b[1]), text, font=f, fill=fill)
        return b[3] - b[1]

    f_alice = fit("Inter-SemiBold.otf", "Alice", D * 0.26, int(D * 0.10))
    f_inv = fit("Inter-Black.otf", "Inventaire", D * 0.74, int(D * 0.22))
    f_stup = fit("Inter-Black.otf", "Stup", D * 0.62, int(D * 0.30))
    h_alice = f_alice.getbbox("Alice")[3] - f_alice.getbbox("Alice")[1]
    h_inv = f_inv.getbbox("Inventaire")[3] - f_inv.getbbox("Inventaire")[1]
    h_stup = f_stup.getbbox("Stup")[3] - f_stup.getbbox("Stup")[1]
    g1, bar, g2 = D * 0.07, D * 0.025, D * 0.05
    total = h_alice + g1 + h_inv + g2 + bar + g2 + h_stup
    y = (S - total) / 2 + D * 0.01
    y += line(y, "Alice", f_alice, MUTED) + g1
    y += line(y, "Inventaire", f_inv, LIGHT) + g2
    w = D * 0.30
    d.rounded_rectangle([(S - w) / 2, y, (S + w) / 2, y + bar], radius=bar / 2, fill=ORANGE)
    y += bar + g2
    line(y, "Stup", f_stup, WHITE)
    return img.resize((size, size), Image.LANCZOS)


def main():
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, k in densities.items():
        folder = OUT / ("mipmap-" + name)
        folder.mkdir(parents=True, exist_ok=True)
        # adaptative : calque 108 dp, partie visible ~72 dp au centre -> cercle de 70 dp
        draw_icon(int(108 * k), int(70 * k)).save(folder / "ic_launcher_foreground.png")
        # ancienne icône 48 dp : cercle plein
        draw_icon(int(48 * k), int(47 * k)).save(folder / "ic_launcher.png")
    draw_icon(512, 504).save(OUT / "apercu_512.png")


if __name__ == "__main__":
    main()

"""Genera el logo y las banderas de Profit-Alchemy.

Salidas:
  logo.png                     512x512 para CurseForge y GitHub
  Media/logo.tga               64x64 para el juego (icono del .toc, minimapa y ventanas)
  Languages/<código>/flag.tga  64x32, bandera del menú de idioma

Uso (necesita Pillow):  python scripts/make-art.py
"""
import math
import struct
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

root = Path(__file__).resolve().parent.parent


def save_tga(image, path):
    """TGA de 32 bits sin compresión con origen abajo a la izquierda, el formato que WoW lee siempre."""
    image = image.convert("RGBA")
    width, height = image.size
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 8)
    rows = []
    pixels = image.load()
    for y in range(height - 1, -1, -1):
        row = bytearray()
        for x in range(width):
            r, g, b, a = pixels[x, y]
            row += bytes((b, g, r, a))
        rows.append(bytes(row))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + b"".join(rows))


def vertical_gradient(size, top, bottom):
    width, height = size
    image = Image.new("RGBA", size)
    draw = ImageDraw.Draw(image)
    for y in range(height):
        t = y / max(1, height - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))
        draw.line([(0, y), (width, y)], fill=color)
    return image


def circle_mask(size, center, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).ellipse([center[0] - radius, center[1] - radius, center[0] + radius, center[1] + radius], fill=255)
    return mask


def star(draw, cx, cy, size, color):
    points = []
    for i in range(8):
        angle = math.pi / 4 * i - math.pi / 2
        r = size if i % 2 == 0 else size * 0.28
        points.append((cx + math.cos(angle) * r, cy + math.sin(angle) * r))
    draw.polygon(points, fill=color)


def logo():
    S = 2048
    c = S // 2
    image = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Fondo: disco azul oscuro con degradado radial y aro dorado.
    disk = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(disk)
    for r in range(980, 0, -6):
        t = r / 980
        color = (int(14 + 22 * (1 - t)), int(19 + 30 * (1 - t)), int(28 + 40 * (1 - t)), 255)
        draw.ellipse([c - r, c - r, c + r, c + r], fill=color)
    image.alpha_composite(disk)
    draw = ImageDraw.Draw(image)
    draw.ellipse([c - 990, c - 990, c + 990, c + 990], outline=(168, 116, 31, 255), width=70)
    draw.ellipse([c - 945, c - 945, c + 945, c + 945], outline=(240, 199, 94, 255), width=16)

    # Matraz: cuello, boca y ampolla de vidrio.
    glass = (205, 232, 240, 70)
    outline = (232, 246, 250, 255)
    bulb_center, bulb_radius = (930, 1170), 430
    flask = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fd = ImageDraw.Draw(flask)
    fd.rounded_rectangle([800, 360, 1060, 820], radius=30, fill=glass, outline=outline, width=34)
    fd.rounded_rectangle([745, 300, 1115, 400], radius=40, fill=(220, 238, 244, 255), outline=outline, width=20)
    fd.ellipse([bulb_center[0] - bulb_radius, bulb_center[1] - bulb_radius,
                bulb_center[0] + bulb_radius, bulb_center[1] + bulb_radius], fill=glass)

    # Líquido verde dentro de la ampolla, con burbujas.
    liquid = vertical_gradient((S, S), (110, 235, 130, 255), (24, 128, 62, 255))
    mask = circle_mask((S, S), bulb_center, bulb_radius - 26)
    cut = Image.new("L", (S, S), 0)
    ImageDraw.Draw(cut).rectangle([0, 1100, S, S], fill=255)
    mask = Image.composite(mask, Image.new("L", (S, S), 0), cut)
    flask.paste(liquid, (0, 0), mask)
    fd = ImageDraw.Draw(flask)
    fd.ellipse([bulb_center[0] - 385, 1065, bulb_center[0] + 385, 1135], fill=(150, 245, 165, 255))
    for x, y, r in ((800, 1300, 52), (980, 1420, 34), (1080, 1250, 26), (870, 1180, 20), (1010, 1330, 18)):
        fd.ellipse([x - r, y - r, x + r, y + r], fill=(200, 255, 210, 200))
    fd.ellipse([bulb_center[0] - bulb_radius, bulb_center[1] - bulb_radius,
                bulb_center[0] + bulb_radius, bulb_center[1] + bulb_radius], outline=outline, width=34)
    # Cuello: tapa el borde superior de la ampolla para que se vean unidos.
    fd.rectangle([834, 700, 1026, 790], fill=(205, 232, 240, 255))
    fd.line([(834, 700), (834, 800)], fill=outline, width=34)
    fd.line([(1026, 700), (1026, 800)], fill=outline, width=34)
    # Reflejo del vidrio.
    fd.arc([bulb_center[0] - 330, bulb_center[1] - 330, bulb_center[0] + 330, bulb_center[1] + 330],
           start=200, end=250, fill=(255, 255, 255, 230), width=40)
    fd.line([(860, 430), (860, 640)], fill=(255, 255, 255, 200), width=26)
    image.alpha_composite(flask)

    # Moneda de oro con flecha de ganancia.
    coin = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cd = ImageDraw.Draw(coin)
    cx, cy, r = 1430, 1440, 330
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse([cx - r + 30, cy - r + 40, cx + r + 30, cy + r + 40], fill=(0, 0, 0, 150))
    image.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(30)))
    cd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(242, 193, 78, 255), outline=(150, 100, 24, 255), width=36)
    cd.ellipse([cx - r + 60, cy - r + 60, cx + r - 60, cy + r - 60], outline=(255, 226, 140, 255), width=18)
    arrow = [(cx, cy - 200), (cx + 160, cy - 20), (cx + 62, cy - 20), (cx + 62, cy + 190),
             (cx - 62, cy + 190), (cx - 62, cy - 20), (cx - 160, cy - 20)]
    cd.polygon(arrow, fill=(46, 150, 72, 255), outline=(20, 80, 36, 255))
    cd.arc([cx - r + 18, cy - r + 18, cx + r - 18, cy + r - 18], start=200, end=260, fill=(255, 240, 190, 255), width=22)
    image.alpha_composite(coin)

    # Destellos.
    draw = ImageDraw.Draw(image)
    star(draw, 1330, 640, 110, (255, 230, 150, 255))
    star(draw, 1520, 860, 60, (255, 240, 190, 255))
    star(draw, 520, 820, 55, (200, 255, 215, 230))

    image.resize((512, 512), Image.LANCZOS).save(root / "logo.png")
    save_tga(image.resize((64, 64), Image.LANCZOS), root / "Media" / "logo.tga")


def finish_flag(image, path):
    W, H = image.size
    draw = ImageDraw.Draw(image)
    draw.rectangle([0, 0, W - 1, H - 1], outline=(20, 20, 20, 255), width=4)
    save_tga(image.resize((64, 32), Image.LANCZOS), path)


def flag_us(path):
    W, H = 512, 256
    image = Image.new("RGBA", (W, H), (255, 255, 255, 255))
    draw = ImageDraw.Draw(image)
    stripe = H / 13
    for i in range(13):
        if i % 2 == 0:
            draw.rectangle([0, i * stripe, W, (i + 1) * stripe], fill=(178, 34, 52, 255))
    draw.rectangle([0, 0, W * 0.42, stripe * 7], fill=(60, 59, 110, 255))
    for row in range(5):
        for col in range(6):
            x = 20 + col * 33 + (16 if row % 2 else 0)
            y = 16 + row * 26
            if x < W * 0.42 - 10:
                draw.ellipse([x - 7, y - 7, x + 7, y + 7], fill=(255, 255, 255, 255))
    finish_flag(image, path)


def flag_es(path):
    W, H = 512, 256
    image = Image.new("RGBA", (W, H), (198, 11, 30, 255))
    draw = ImageDraw.Draw(image)
    draw.rectangle([0, H / 4, W, H * 3 / 4], fill=(255, 196, 0, 255))
    draw.rounded_rectangle([120, 92, 180, 164], radius=12, fill=(173, 21, 25, 255), outline=(120, 70, 20, 255), width=6)
    draw.rectangle([104, 84, 196, 96], fill=(200, 150, 40, 255))
    finish_flag(image, path)


def flag_mx(path):
    W, H = 512, 256
    image = Image.new("RGBA", (W, H), (255, 255, 255, 255))
    draw = ImageDraw.Draw(image)
    draw.rectangle([0, 0, W / 3, H], fill=(0, 104, 71, 255))
    draw.rectangle([W * 2 / 3, 0, W, H], fill=(206, 17, 38, 255))
    cx, cy = W / 2, H / 2
    draw.ellipse([cx - 46, cy - 46, cx + 46, cy + 46], outline=(0, 104, 71, 255), width=10)
    draw.ellipse([cx - 26, cy - 34, cx + 26, cy + 26], fill=(139, 90, 43, 255))
    finish_flag(image, path)


if __name__ == "__main__":
    logo()
    flag_us(root / "Languages" / "enUS" / "flag.tga")
    flag_es(root / "Languages" / "esES" / "flag.tga")
    flag_mx(root / "Languages" / "esMX" / "flag.tga")
    print("Listo: logo.png, Media/logo.tga y Languages/*/flag.tga")

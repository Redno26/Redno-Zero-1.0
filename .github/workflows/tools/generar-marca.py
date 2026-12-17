#!/usr/bin/env python3
"""Genera wallpaper, fondo de login, iconos y branding de Calamares
a partir de branding/logo-1x1.jpg y branding/banner.jpg.
Uso: python3 tools/generar-marca.py   (requiere python3-pil y python3-numpy)
"""
import base64
import io
import os
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INC = os.path.join(RAIZ, "config", "includes.chroot")
NAVY = (22, 34, 74)
NAVY_OSC = (8, 12, 28)
ROJO = (214, 45, 53)


def ruta(*p):
    r = os.path.join(INC, *p)
    os.makedirs(os.path.dirname(r), exist_ok=True)
    return r


def recortar(img, margen=0.04):
    """Recorta el fondo blanco alrededor del dibujo."""
    a = np.asarray(img.convert("L"))
    ys, xs = np.where(a < 235)
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    w, h = x1 - x0, y1 - y0
    m = int(max(w, h) * margen)
    return img.crop((max(0, x0 - m), max(0, y0 - m),
                     min(img.width, x1 + m), min(img.height, y1 + m)))


def fuente(tam, negrita=True):
    for f in ("DejaVuSans-Bold.ttf" if negrita else "DejaVuSans.ttf",
              "LiberationSans-Bold.ttf"):
        for base in ("/usr/share/fonts/truetype/dejavu/",
                     "/usr/share/fonts/truetype/liberation/"):
            if os.path.exists(base + f):
                return ImageFont.truetype(base + f, tam)
    return ImageFont.load_default()


def tarjeta(img, radio=48, pad=40):
    """Logo sobre tarjeta blanca redondeada (el logo tiene fondo blanco)."""
    w, h = img.width + pad * 2, img.height + pad * 2
    t = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(t).rounded_rectangle((0, 0, w - 1, h - 1), radio, fill=(255, 255, 255, 255))
    t.paste(img.convert("RGB"), (pad, pad))
    # redondea esquinas del contenido
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radio, fill=255)
    t.putalpha(mask)
    return t


def fondo(w, h):
    """Degradado azul oscuro + franja roja diagonal + líneas de circuito tenues."""
    y, x = np.mgrid[0:h, 0:w]
    t = (0.65 * y / h + 0.35 * x / w)[..., None]
    a, b = np.array(NAVY_OSC), np.array(NAVY)
    base = (a + (b - a) * t).astype("uint8")
    im = Image.fromarray(base).convert("RGBA")
    capa = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(capa)
    # franja roja diagonal
    d.polygon([(w * 0.72, 0), (w * 0.80, 0), (w * 0.52, h), (w * 0.44, h)], fill=ROJO + (230,))
    d.polygon([(w * 0.81, 0), (w * 0.83, 0), (w * 0.55, h), (w * 0.53, h)], fill=(255, 255, 255, 40))
    # circuitos tenues
    for i in range(14):
        yy = int(h * (0.08 + i * 0.065))
        d.line([(0, yy), (w * 0.18 + (i % 4) * 40, yy), (w * 0.18 + (i % 4) * 40 + 60, yy + 60)],
               fill=(255, 255, 255, 18), width=2)
        d.ellipse((w * 0.18 + (i % 4) * 40 + 54, yy + 54, w * 0.18 + (i % 4) * 40 + 66, yy + 66),
                  outline=(255, 255, 255, 40), width=2)
    im.alpha_composite(capa)
    return im


def cargar_fondo(w, h):
    """Usa branding/fondo.jpg (cubriendo la pantalla); si no existe, el degradado de Redno."""
    f = os.path.join(RAIZ, "branding", "fondo.jpg")
    if os.path.exists(f):
        return ImageOps.fit(Image.open(f).convert("RGB"), (w, h), Image.LANCZOS).convert("RGBA")
    return fondo(w, h)


def pegar_centro(base, objeto, dy=0):
    base.alpha_composite(objeto, ((base.width - objeto.width) // 2,
                                  (base.height - objeto.height) // 2 + dy))


def icono(logo, tam):
    r = tarjeta(logo.resize((int(tam * 0.84),) * 2, Image.LANCZOS), radio=int(tam * 0.18), pad=int(tam * 0.08))
    return r.resize((tam, tam), Image.LANCZOS)


def icono_imagen(archivo, nombre, logo, centro=(0.5, 0.5), lado=0.82):
    """Icono redondeado a partir de branding/<archivo>; si no existe, usa el logo de Redno."""
    tams = (16, 24, 32, 48, 64, 128, 256, 512)
    f = os.path.join(RAIZ, "branding", archivo)
    if not os.path.exists(f):
        for t in tams:
            icono(logo, t).save(ruta("usr", "share", "icons", "hicolor", f"{t}x{t}", "apps", nombre + ".png"))
        return
    im = Image.open(f).convert("RGB")
    L = int(min(im.size) * lado)
    x0 = max(0, min(im.width - L, int(im.width * centro[0]) - L // 2))
    y0 = max(0, min(im.height - L, int(im.height * centro[1]) - L // 2))
    im = im.crop((x0, y0, x0 + L, y0 + L))
    for t in tams:
        big = im.resize((t * 4, t * 4), Image.LANCZOS).convert("RGBA")
        mask = Image.new("L", (t * 4, t * 4), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, t * 4 - 1, t * 4 - 1), int(t * 4 * 0.2), fill=255)
        big.putalpha(mask)
        big.resize((t, t), Image.LANCZOS).save(
            ruta("usr", "share", "icons", "hicolor", f"{t}x{t}", "apps", nombre + ".png"))


def main():
    logo = recortar(Image.open(os.path.join(RAIZ, "branding", "logo-1x1.jpg")).convert("RGB"))
    cuadrado = max(logo.size)
    lienzo = Image.new("RGB", (cuadrado, cuadrado), "white")
    lienzo.paste(logo, ((cuadrado - logo.width) // 2, (cuadrado - logo.height) // 2))
    logo = lienzo
    banner = recortar(Image.open(os.path.join(RAIZ, "branding", "banner.jpg")).convert("RGB"), 0.03)

    # --- Wallpaper 1920x1080 y 3840x2160 ---
    for (w, h, nombre) in ((1920, 1080, "wallpaper.png"), (3840, 2160, "wallpaper-4k.png")):
        bg = fondo(w, h)
        bw = int(w * 0.42)
        ban = banner.resize((bw, int(bw * banner.height / banner.width)), Image.LANCZOS)
        card = tarjeta(ban, radio=int(w * 0.02), pad=int(w * 0.015))
        sombra = Image.new("RGBA", bg.size, (0, 0, 0, 0))
        ImageDraw.Draw(sombra).rounded_rectangle(
            ((w - card.width) // 2 + 6, (h - card.height) // 2 - int(h * 0.04) + 18,
             (w + card.width) // 2 + 6, (h + card.height) // 2 - int(h * 0.04) + 18),
            int(w * 0.02), fill=(0, 0, 0, 150))
        bg.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(w * 0.012)))
        pegar_centro(bg, card, dy=-int(h * 0.04))
        d = ImageDraw.Draw(bg)
        f = fuente(int(h * 0.05))
        txt = "ZERO OS"
        tw = d.textlength(txt, font=f)
        d.text(((w - tw) / 2, (h + card.height) // 2 - int(h * 0.04) + int(h * 0.035)), txt, font=f, fill=(255, 255, 255, 255))
        bg.convert("RGB").save(ruta("usr", "share", "backgrounds", "redno", nombre))

    # --- Fondo de escritorio por defecto: el de branding/fondo.jpg ---
    if os.path.exists(os.path.join(RAIZ, "branding", "fondo.jpg")):
        cargar_fondo(1920, 1080).convert("RGB").save(
            ruta("usr", "share", "backgrounds", "redno", "fondo.jpg"), quality=93)

    # --- Fondo de LightDM ---
    bg = cargar_fondo(1920, 1080)
    pegar_centro(bg, tarjeta(logo.resize((380, 380), Image.LANCZOS), 40, 24), dy=-250)
    bg.convert("RGB").save(ruta("usr", "share", "backgrounds", "redno", "login.png"))

    # --- Iconos / logos ---
    for t in (16, 24, 32, 48, 64, 128, 256, 512):
        icono(logo, t).save(ruta("usr", "share", "icons", "hicolor", f"{t}x{t}", "apps", "redno-zero.png"))
    icono(logo, 256).save(ruta("usr", "share", "pixmaps", "redno-logo.png"))
    # Icono para el menú de aplicaciones (whisker) y para Debian "start-here"
    for t in (24, 48):
        icono(logo, t).save(ruta("usr", "share", "icons", "hicolor", f"{t}x{t}", "places", "start-here-redno.png"))

    # --- Iconos de Redno Hub y Redno Configuración desde sus imágenes (si no existen, usa el logo) ---
    icono_imagen("hub.png", "redno-hub", logo, (0.575, 0.53), 0.81)
    icono_imagen("configuracion.png", "redno-ajustes", logo, (0.5, 0.505), 0.82)

    # --- Plymouth (loader de arranque estilo Windows 11) ---
    pl = os.path.join("usr", "share", "plymouth", "themes", "redno")
    icono(logo, 200).save(ruta(pl, "logo.png"))
    pt = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    ImageDraw.Draw(pt).ellipse((8, 8, 120, 120), fill=(255, 255, 255, 255))
    pt.resize((32, 32), Image.LANCZOS).save(ruta(pl, "dot.png"))

    # --- Calamares ---
    cal = os.path.join("etc", "calamares", "branding", "redno")
    icono(logo, 128).save(ruta(cal, "logo.png"))
    icono(logo, 64).save(ruta(cal, "icon.png"))
    bg = fondo(800, 400)
    pegar_centro(bg, tarjeta(banner.resize((560, int(560 * banner.height / banner.width)), Image.LANCZOS), 24, 16))
    bg.convert("RGB").save(ruta(cal, "welcome.png"))

    print("Marca generada en", INC)


def marca_arranque(carpeta):
    """Reemplaza splash/fondos y textos 'Debian' de las plantillas de arranque de live-build."""
    banner = recortar(Image.open(os.path.join(RAIZ, "branding", "banner.jpg")).convert("RGB"), 0.03)

    def splash(w, h):
        bg = cargar_fondo(w, h)
        bw = int(w * 0.6)
        ban = banner.resize((bw, int(bw * banner.height / banner.width)), Image.LANCZOS)
        pegar_centro(bg, tarjeta(ban, int(w * 0.02), int(w * 0.015)), dy=-int(h * 0.12))
        return bg.convert("RGB")

    n_img = n_txt = 0
    for raiz, _, fs in os.walk(carpeta):
        for f in fs:
            p = os.path.join(raiz, f)
            bajo = f.lower()
            clave = any(k in bajo for k in ("splash", "bg", "background"))
            if bajo.endswith(".svg") and clave:
                buf = io.BytesIO()
                splash(640, 480).save(buf, "PNG")
                b64 = base64.b64encode(buf.getvalue()).decode()
                open(p, "w").write(
                    '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
                    'width="640" height="480" viewBox="0 0 640 480"><image width="640" height="480" '
                    'xlink:href="data:image/png;base64,%s"/></svg>' % b64)
                n_img += 1
            elif bajo.endswith((".png", ".jpg", ".jpeg")) and clave:
                w, h = Image.open(p).size
                if w >= 300 and h >= 200:
                    splash(w, h).save(p)
                    n_img += 1
            elif bajo.endswith((".cfg", ".in", ".txt", ".theme", ".conf")) or ".cfg" in bajo:
                try:
                    t = open(p, encoding="utf-8").read()
                except (UnicodeDecodeError, OSError):
                    continue
                n = (t.replace("Live system", "Redno Zero OS (live)")
                      .replace("Debian GNU/Linux", "Redno Zero OS").replace("Debian", "Redno Zero OS"))
                if n != t:
                    open(p, "w", encoding="utf-8").write(n)
                    n_txt += 1
    print("Arranque: %d imágenes y %d textos reemplazados en %s" % (n_img, n_txt, carpeta))


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--bootloaders":
        marca_arranque(sys.argv[2])
    else:
        main()

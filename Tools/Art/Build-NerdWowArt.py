"""Gera as texturas do NerdWow a partir do mockup da Identidade (Tela 2 e nerdwow.css).

Origem: tela-2-configuracoes.html (símbolo n-corner da janela) e nerdwow.css (janela .cw, controles .cw-*, temas
[data-theme], --grain, --fx-star e o brasão da marca em brasoes/). --fonte troca as fontes (pode repetir: a página e o
CSS). Se algum trecho exigido não existir, o gerador para e lista o que falta, sem gravar nada.
As formas genéricas (disco, aros, tracejado, losango, pino, carimbo e sombra) são desenhadas em branco e tingidas no
jogo com os tokens do tema (SetVertexColor). As exceções guardam as cores do mockup: as cantoneiras da janela (uma
por tema, com o metal e a gema do selo), a estrela e o brasão do Nerdistórias.

Uso, na pasta Addons:  python -I Tools/Art/Build-NerdWowArt.py [--fonte ARQUIVO ...] [--addons PASTA]
--addons grava em PASTA/NerdWow (para conferir a geração numa cópia, sem tocar no repositório).
Saída: NerdWow/Art/*.tga (32 bits, sem compressão, potência de 2), NerdWow/Art/SOURCES.txt e
NerdWow/Interface/BookArt.lua (catálogo: caminho, tamanho do desenho e coordenadas usadas).
O Chrome (ou Edge) é chamado sem janela só para rasterizar o SVG das cantoneiras e o ruído do --grain.
"""
import base64
import math
import os
import re
import json
import struct
import subprocess
import sys
import tempfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ADDONS = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ADDONS, "NerdWow", "Art")
CATALOG = os.path.join(ADDONS, "NerdWow", "Interface", "BookArt.lua")
IDENTIDADE = os.path.join(os.path.dirname(ADDONS), "Identidade")
SOURCES = [os.path.join(IDENTIDADE, "tela-2-configuracoes.html"), os.path.join(IDENTIDADE, "nerdwow.css")]
CREST = os.path.join(IDENTIDADE, "brasoes", "nerdistorias-brasao.png")
GREGSON = os.path.join(IDENTIDADE, "brasoes", "gregson.png")
# Trechos que o gerador lê da fonte; sem algum deles, nada é gravado.
REQUIRED = ['<symbol id="n-corner"', '<linearGradient id="gCorner"', '<radialGradient id="gCornerGem"',
            '--fx-star:url("data:image/png;base64,', "--grain:url(\"data:image/svg+xml", ".cw-in::before",
            ".screen,.tcard,.doc{", ".mmap-rim::before", ".mmap-view::after"]
THUMB = ".cw-range input::-webkit-slider-thumb"
KNOB = ".cw-sw i"
STAMP = "carimbo do modo de edição (.nb-saved do livro da 0.19.0)"
THEMES = ["neutral", "quelthalas", "alliance", "horde", "druid", "nerdistorias", "hunter"]
BROWSERS = [r"C:\Program Files\Google\Chrome\Application\chrome.exe",
            r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
            r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"]
SS = 4  # amostras por eixo em cada texel

entries = []   # (nome, largura, altura, u1, v1, uso, origem, meta)


def pow2(n):
    p = 1
    while p < n:
        p *= 2
    return p


def write_tga(name, w, h, px):
    """px: lista de linhas (de cima para baixo) com tuplas (r, g, b, a) em 0..1."""
    os.makedirs(OUT, exist_ok=True)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    body = bytearray()
    for row in reversed(px):  # origem embaixo, à esquerda
        for r, g, b, a in row:
            body += bytes((clamp8(b), clamp8(g), clamp8(r), clamp8(a)))
    with open(os.path.join(OUT, name + ".tga"), "wb") as f:
        f.write(header + bytes(body))


def clamp8(v):
    return max(0, min(255, int(round(v * 255))))


def canvas(w, h, fill=(0.0, 0.0, 0.0, 0.0)):
    return [[fill for _ in range(w)] for _ in range(h)]


def save(name, px, used_w, used_h, use, origin, **meta):
    h, w = len(px), len(px[0])
    write_tga(name, w, h, px)
    entries.append((name, w, h, used_w / w, used_h / h, use, origin, meta))


def coverage(w, h, scale, inside, ox=0.0, oy=0.0):
    """Cobertura média de `inside(x, y)` (coordenadas em px do mockup) por texel."""
    out = [[0.0] * w for _ in range(h)]
    step = 1.0 / SS
    for j in range(h):
        for i in range(w):
            hit = 0
            for sy in range(SS):
                y = (j + (sy + .5) * step) / scale - oy
                for sx in range(SS):
                    x = (i + (sx + .5) * step) / scale - ox
                    if inside(x, y):
                        hit += 1
            out[j][i] = hit / (SS * SS)
    return out


def sampled(w, h, scale, value, ox=0.0, oy=0.0):
    """Média de `value(x, y)` -> (r, g, b, a) por texel, com supersamostragem."""
    out = canvas(w, h)
    step = 1.0 / SS
    n = SS * SS
    for j in range(h):
        for i in range(w):
            acc = [0.0, 0.0, 0.0, 0.0]
            for sy in range(SS):
                y = (j + (sy + .5) * step) / scale - oy
                for sx in range(SS):
                    x = (i + (sx + .5) * step) / scale - ox
                    r, g, b, a = value(x, y)
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            a = acc[3] / n
            out[j][i] = (acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3], a) if acc[3] > 0 else (0.0, 0.0, 0.0, 0.0)
    return out


def blur(mask, sigma):
    """Desfoque gaussiano separável de uma grade de alfa (sigma em texels)."""
    if sigma <= 0:
        return mask
    radius = int(math.ceil(sigma * 3))
    kernel = [math.exp(-(k * k) / (2 * sigma * sigma)) for k in range(-radius, radius + 1)]
    total = sum(kernel)
    kernel = [k / total for k in kernel]
    h, w = len(mask), len(mask[0])
    tmp = [[0.0] * w for _ in range(h)]
    for j in range(h):
        row = mask[j]
        for i in range(w):
            s = 0.0
            for k, kv in enumerate(kernel):
                x = i + k - radius
                if 0 <= x < w:
                    s += row[x] * kv
            tmp[j][i] = s
    out = [[0.0] * w for _ in range(h)]
    for j in range(h):
        for i in range(w):
            s = 0.0
            for k, kv in enumerate(kernel):
                y = j + k - radius
                if 0 <= y < h:
                    s += tmp[y][i] * kv
            out[j][i] = s
    return out


def phi(z):
    return .5 * (1 + math.erf(z / math.sqrt(2)))


def gray(mask, value=1.0):
    return [[(value, value, value, a) for a in row] for row in mask]


def over(top, bottom):
    """Composição normal (alfa não pré-multiplicado)."""
    out = []
    for rt, rb in zip(top, bottom):
        row = []
        for (r1, g1, b1, a1), (r2, g2, b2, a2) in zip(rt, rb):
            a = a1 + a2 * (1 - a1)
            if a <= 0:
                row.append((0.0, 0.0, 0.0, 0.0)); continue
            row.append(((r1 * a1 + r2 * a2 * (1 - a1)) / a, (g1 * a1 + g2 * a2 * (1 - a1)) / a,
                        (b1 * a1 + b2 * a2 * (1 - a1)) / a, a))
        out.append(row)
    return out


def ramp():
    w = 256
    px = [[(1.0, 1.0, 1.0, 1 - i / (w - 1)) for i in range(w)] for _ in range(4)]
    save("ramp", px, w, 4, "degradê linear do couro: alfa 1→0 em u, cor do tema por cima de outra",
         "linear-gradient(165deg,var(--cover1),...,var(--cover2)) — .cw-in (background)")


def disk():
    n, r = 64, 32.0
    m = coverage(n, n, 1, lambda x, y: (x - r) ** 2 + (y - r) ** 2 <= r * r)
    save("disk", gray(m), n, n, "disco: quartos fazem os cantos arredondados e os círculos", "border-radius do mockup")


def ring(radius, width):
    n, r = 64, 32.0
    inner = r * (1 - width / radius)
    m = coverage(n, n, 1, lambda x, y: inner * inner < (x - r) ** 2 + (y - r) ** 2 <= r * r)
    name = "ring%d_%d" % (radius, width)
    save(name, gray(m), n, n, "aro de %g px em canto de raio %g px" % (width, radius),
         "bordas, sombras internas e anel de foco com border-radius")


def dash():
    px = [[(1.0, 1.0, 1.0, 1.0 if i < 4 else 0.0) for i in range(8)] for _ in range(8)]
    save("dash", px, 8, 8, "tracejado do contorno (metade cheia, metade vazia), repetido em NEAREST",
         "costura tracejada da janela (.cw-in::before) e contorno do modo de edição")


def thumb():
    # ::-webkit-slider-thumb: 14×14 girado 45°, borda 1 px, sombra 0 1px 2px rgba(0,0,0,.4).
    css, n = 26.0, 64
    scale = n / css
    c = css / 2
    half = 7 * math.sqrt(2)
    fill = coverage(n, n, scale, lambda x, y: abs(x - c) + abs(y - c) <= half - math.sqrt(2))
    edge = coverage(n, n, scale, lambda x, y: half - math.sqrt(2) < abs(x - c) + abs(y - c) <= half)
    body = coverage(n, n, scale, lambda x, y: abs(x - c) + abs(y - c - 1) <= half)
    shadow = blur(body, 1 * scale)
    save("thumbFill", gray(fill), n, n, "miolo do losango do controle deslizante (metal)", THUMB, css=css)
    save("thumbEdge", gray(edge), n, n, "borda do losango (rgba(0,0,0,.65))", THUMB)
    save("thumbShadow", [[(0.0, 0.0, 0.0, .4 * a) for a in row] for row in shadow], n, n, "sombra do losango", THUMB)


def knob():
    # .c-sw i: 20×20, radial-gradient(circle at 35% 30%, claro, escuro), sombra 0 1px 2px rgba(0,0,0,.35).
    css, n = 28.0, 64
    scale = n / css
    o = 4.0
    far = math.hypot(20 - 7, 20 - 6)

    def fade(x, y):
        if (x - o - 10) ** 2 + (y - o - 10) ** 2 > 100:
            return (0.0, 0.0, 0.0, 0.0)
        t = min(1.0, math.hypot(x - o - 7, y - o - 6) / far)
        return (1.0, 1.0, 1.0, 1 - t)
    base = coverage(n, n, scale, lambda x, y: (x - o - 10) ** 2 + (y - o - 10) ** 2 <= 100)
    body = coverage(n, n, scale, lambda x, y: (x - o - 10) ** 2 + (y - o - 11) ** 2 <= 100)
    save("knobBase", gray(base), n, n, "pino do interruptor: cor escura do degradê", KNOB, css=css, pad=o)
    save("knobLight", sampled(n, n, scale, fade), n, n, "pino do interruptor: cor clara com alfa 1 − t", KNOB)
    save("knobShadow", [[(0.0, 0.0, 0.0, .35 * a) for a in row] for row in blur(body, scale)], n, n,
         "sombra do pino", KNOB)


RAD = {"h": (46, 54, 50, 50), "v": (52, 48, 54, 46)}  # TL, TR, BR, BL em %


def blob_inside(x, y, size, inset):
    # border-radius: 46% 54% 50% 50% / 52% 48% 54% 46%, com o fator de redução da especificação CSS.
    h = [v / 100 * size for v in RAD["h"]]
    v = [k / 100 * size for k in RAD["v"]]
    f = min(1.0, size / (h[0] + h[1]), size / (h[3] + h[2]), size / (v[0] + v[3]), size / (v[1] + v[2]))
    h = [max(0.0, a * f - inset) for a in h]
    v = [max(0.0, a * f - inset) for a in v]
    lo, hi = inset, size - inset
    if x < lo or x > hi or y < lo or y > hi:
        return False
    corners = ((lo + h[0], lo + v[0], h[0], v[0], -1, -1), (hi - h[1], lo + v[1], h[1], v[1], 1, -1),
               (hi - h[2], hi - v[2], h[2], v[2], 1, 1), (lo + h[3], hi - v[3], h[3], v[3], -1, 1))
    for cx, cy, rx, ry, sx, sy in corners:
        if (x - cx) * sx > 0 and (y - cy) * sy > 0:
            if rx <= 0 or ry <= 0:
                return False
            return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1
    return True


def stamp():
    size, pad, n = 62.0, 10.0, 256
    scale = n / (size + 2 * pad)
    c = size / 2
    angle = math.radians(12)  # rotate(-12deg): a amostra gira +12°
    cos, sin = math.cos(angle), math.sin(angle)

    def unrot(x, y):
        dx, dy = x - c, y - c
        return c + dx * cos - dy * sin, c + dx * sin + dy * cos
    far = max(math.hypot(px - .4 * size, py - .35 * size) for px in (0, size) for py in (0, size))

    def layers(x, y):
        x, y = unrot(x, y)
        if not blob_inside(x, y, size, 0):
            return None
        t = math.hypot(x - .4 * size, y - .35 * size) / far
        if t < .6:
            g, w = .7 + .3 * t / .6, .3 * (1 - t / .6)
        else:
            g, w = 1 - .4 * (t - .6) / .4, 0.0
        if not blob_inside(x, y, size, 4):
            return .75, 0.0  # inset 0 0 0 4px mix(seal 75%, #000)
        if not blob_inside(x, y, size, 5):
            return .75 * g, .75 * w + .25  # inset 0 0 0 5px rgba(255,255,255,.25)
        return g, w

    def a_layer(x, y):
        v = layers(x, y)
        return (v[0], v[0], v[0], 1.0) if v else (0.0, 0.0, 0.0, 0.0)

    def b_layer(x, y):
        v = layers(x, y)
        return (v[1], v[1], v[1], 1.0) if v else (0.0, 0.0, 0.0, 0.0)
    moved = coverage(n, n, scale, lambda x, y: blob_inside(*unrot(x, y - 2), size, 0), pad, pad)
    shadow = blur(moved, 2 * scale)
    used = (size + 2 * pad) * scale
    save("stampTint", sampled(n, n, scale, a_layer, pad, pad), used, used,
         "carimbo girado −12°: cinza multiplicado pelo selo (BLEND); margem de 10 px", STAMP, pad=10)
    save("stampLight", sampled(n, n, scale, b_layer, pad, pad), used, used,
         "carimbo: claridade somada (ADD)", STAMP)
    save("stampShadow", [[(0.0, 0.0, 0.0, .35 * a) for a in row] for row in shadow], used, used,
         "carimbo: sombra 0 2px 4px rgba(0,0,0,.35)", STAMP)


def cover_shadow():
    # box-shadow: 0 26px 70px rgba(0,0,0,.6) da capa 1680×723,2; textura cobre a capa + 105 px de cada lado.
    W, H, sigma, ext = 1680.0, 723.2, 35.0, 105.0
    tw, th = 256, 128
    left, top = -ext, -ext + 26

    def alpha(x, y):
        return .6 * phi(x / sigma) * phi((W - x) / sigma) * phi((y - 26) / sigma) * phi((H + 26 - y) / sigma)
    px = []
    for j in range(th):
        y = top + (j + .5) / th * (H + 2 * ext)
        px.append([(0.0, 0.0, 0.0, alpha(left + (i + .5) / tw * (W + 2 * ext), y)) for i in range(tw)])
    save("coverShadow", px, tw, th, "sombra da janela, esticada sobre ela; cobre a caixa mais 105 px de cada lado, descida 26 px",
         ".cw (box-shadow 0 .7u 2.2u rgba(0,0,0,.7))", padX=105, padTop=105 - 26, padBottom=105 + 26)


def browser():
    for path in BROWSERS:
        if os.path.exists(path):
            return path
    sys.exit("Nenhum Chrome ou Edge encontrado para rasterizar o SVG do mockup.")


def read_png(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, idat, width = 8, b"", 0
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, ctype = struct.unpack(">IIBB", chunk[:10])
            assert depth == 8 and ctype == 6, "PNG RGBA de 8 bits esperado"
        elif kind == b"IDAT":
            idat += chunk
        pos += 12 + length
    raw = zlib.decompress(idat)
    stride = width * 4
    rows, prev, i = [], bytearray(stride), 0
    while i < len(raw):
        f = raw[i]; line = bytearray(raw[i + 1:i + 1 + stride]); i += 1 + stride
        for x in range(stride):
            a = line[x - 4] if x >= 4 else 0
            b = prev[x]
            c = prev[x - 4] if x >= 4 else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append([tuple(line[k + n] / 255 for n in range(4)) for k in range(0, stride, 4)])
        prev = line
    return rows


def render(html, width, height, dsf, tag):
    folder = tempfile.mkdtemp(prefix="nerdwow-art-")
    page = os.path.join(folder, tag + ".html")
    shot = os.path.join(folder, tag + ".png")
    with open(page, "w", encoding="utf-8") as f:
        f.write('<!DOCTYPE html><html><head><meta charset="utf-8"><style>html,body{margin:0;background:transparent}'
                '</style></head><body>' + html + '</body></html>')
    subprocess.run([browser(), "--headless=new", "--disable-gpu", "--hide-scrollbars", "--default-background-color=00000000",
                    "--force-device-scale-factor=%s" % dsf, "--window-size=%d,%d" % (width, height),
                    "--screenshot=" + shot, "file:///" + page.replace("\\", "/")], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return read_png(shot)


def crop(rows, x0, y0, w, h):
    return [row[x0:x0 + w] for row in rows[y0:y0 + h]]


def pad_to(rows, tw, th):
    out = canvas(tw, th)
    for j, row in enumerate(rows[:th]):
        for i, v in enumerate(row[:tw]):
            out[j][i] = v
    return out




# ---------------------------------------------------------------- fonte (mockup)
def source_text():
    return "\n".join(open(path, encoding="utf-8").read() for path in SOURCES)


def check_sources():
    missing = [path for path in SOURCES + [CREST, GREGSON] if not os.path.isfile(path)]
    if missing:
        sys.exit("Fonte não encontrada: " + "; ".join(missing) + ". Nada foi gravado.")
    text = source_text()
    absent = [piece for piece in REQUIRED if piece not in text]
    if absent:
        sys.exit("A fonte não tem o desenho da janela da Identidade. Trechos ausentes: " + "; ".join(absent) + ".\n"
                 "Fonte lida: " + "; ".join(SOURCES) + ". Nada foi gravado.")


def hex_rgb(value):
    value = value.strip().lstrip("#")
    return tuple(int(value[i:i + 2], 16) / 255 for i in (0, 2, 4))


def mix(a, p, b):
    """color-mix(in srgb, a p, b)."""
    return tuple(x * p + y * (1 - p) for x, y in zip(a, b))


def css_hex(c):
    return "#%02x%02x%02x" % tuple(clamp8(v) for v in c)


def theme_vars(text):
    """Variáveis de cada tema: o bloco padrão (.screen,.tcard,.doc) vale para o Neutro; [data-theme] sobrepõe."""
    def block(start):
        i = text.index(start)
        return text[i + len(start):text.index("}", i)]

    def parse(chunk):
        out = {}
        for name, value in re.findall(r"--([\w-]+):([^;]+?)(?:;|$)", chunk):
            out[name] = value.strip()
        return out
    base = parse(block(".screen,.tcard,.doc{"))
    result = {}
    for key in THEMES:
        values = dict(base)
        if key != "neutral":
            values.update(parse(block('[data-theme="%s"]{' % key)))
        a2 = hex_rgb(values["a2"])
        white, black = (1.0, 1.0, 1.0), (0.0, 0.0, 0.0)

        def color(name, fallback):
            value = values.get(name, "")
            return hex_rgb(value) if value.startswith("#") else fallback
        result[key] = {"metalHi": color("metal-hi", mix(a2, .55, white)), "metal": color("metal", a2),
                       "metalLo": color("metal-lo", mix(a2, .42, black)), "seal": hex_rgb(values["seal"])}
    return result


def corners(text):
    """Cantoneira da janela (.cw-corner, símbolo n-corner) em cada tema, com o metal e a gema do selo do próprio tema."""
    symbol = text[text.index('<symbol id="n-corner"'):]
    symbol = symbol[symbol.index(">") + 1:symbol.index("</symbol>")]
    for key, c in theme_vars(text).items():
        gem_hi, gem_lo = mix(c["seal"], .4, (1.0, 1.0, 1.0)), mix(c["seal"], .4, (0.0, 0.0, 0.0))
        defs = ('<defs><linearGradient id="gCorner" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="%s"/>'
                '<stop offset=".45" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
                '<radialGradient id="gCornerGem" cx=".35" cy=".3" r=".8"><stop offset="0" stop-color="%s"/>'
                '<stop offset=".5" stop-color="%s"/><stop offset="1" stop-color="%s"/></radialGradient></defs>'
                % (css_hex(c["metalHi"]), css_hex(c["metal"]), css_hex(c["metalLo"]), css_hex(gem_hi), css_hex(c["seal"]),
                   css_hex(gem_lo)))
        body = symbol.replace("var(--metal-hi)", css_hex(c["metalHi"]))
        # 40 do viewBox em 64 px, com 4 de margem para a sombra drop-shadow(0 .08u .12u rgba(0,0,0,.7)).
        html = ('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="-4 -4 48 48" '
                'style="filter:drop-shadow(0 .8px 1.2px rgba(0,0,0,.7))">%s%s</svg>' % (defs, body))
        rows = render(html, 48, 48, 64 / 48 * 2, "corner_" + key)
        rows = shrink(rows, 2)
        save("cwCorner_" + key, pad_to(rows, 64, 64), 64, 64,
             "cantoneira da janela no tema %s (metal e gema do selo); 40 do viewBox mais 4 de margem" % key,
             "tela-2-configuracoes.html #n-corner — .cw-corner", pad=4, box=40)


# Ícones do índice e do rodapé da janela: símbolos SVG da própria Tela 2 (desenhos do game-icons.net que o mockup
# usa). Capítulo do addon → símbolo do mockup; os que o mockup não tem página usam o ícone do mesmo assunto no mockup.
ICONS = ["n-cog", "n-user", "n-bars", "i-mmap", "i-mm-lfg", "i-bell", "i-tip", "i-ck-bag", "i-dialog", "i-eye", "i-rg",
         "i-ck-scroll", "n-palette", "n-profile", "i-mm-cog", "i-mm-ej", "n-search", "n-check", "n-move", "n-reset",
         # 0.23.0: botões dos cantos (CORNER_BTNS) e itens do menu do jogo (MICRO) de nerdwow.js.
         "i-mm-menu", "i-mm-chat", "i-mm-bars", "i-nd-star", "i-ck-horse", "i-ck-cash", "i-mm-ach", "i-mm-char", "i-mm-prof",
         "i-mm-spells", "i-mm-quest", "i-mm-house", "i-mm-guild", "i-mm-coll", "i-mm-shop", "i-ch-copy", "i-ab-ok", "i-vortex",
         # 0.26.0: rastreamento e correio do minimapa (.mmap-track, .mmap-mail).
         "mp-track", "mp-mail"]


def icons(text):
    """Símbolos do mockup em branco, 64×64: o jogo pinta com a cor do tema (.cw-nav button svg, .cw-btn svg)."""
    for name in ICONS:
        start = text.index('<symbol id="%s"' % name)
        head = text[start:text.index(">", start) + 1]
        box = re.search(r'viewBox="([^"]+)"', head).group(1)
        body = text[start + len(head):text.index("</symbol>", start)]
        html = ('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="%s" style="color:#fff;fill:#fff">'
                '<g fill="#fff">%s</g></svg>' % (box, body))
        rows = shrink(render(html, 64, 64, 2, "icon_" + name), 2)
        save("icon_" + name.replace("-", "_"), pad_to(rows, 64, 64), 64, 64,
             "ícone %s do índice e dos botões da janela (branco: o jogo pinta com a tinta do tema)" % name,
             "tela-2-configuracoes.html #%s — .cw-nav button svg" % name)


# QR code do portfólio na janela Sobre: o gerador do próprio mockup (qrMake de nerdwow.js: modo byte, correção M) com o
# endereço ABOUT.qr, rasterizado módulo a módulo (4 px por módulo, zona de silêncio de 3 módulos, preto sobre branco).
SCRIPT = os.path.join(IDENTIDADE, "nerdwow.js")


def qr():
    code = open(SCRIPT, encoding="utf-8").read()
    start = code.index("const qrMake=(function(){")
    end = code.index("})();", start) + len("})();")
    url = re.search(r'qr:"(https://gregson\.com\.br/[^"]*)"', code).group(1)
    probe = ('<script>' + code[start:end] + 'const q=qrMake(%s);document.title=q.size;'
             'const k=4,z=3,n=q.size+2*z,c=document.createElement("canvas");c.width=c.height=n*k;const g=c.getContext("2d");'
             'g.fillStyle="#fff";g.fillRect(0,0,n*k,n*k);g.fillStyle="#000";'
             'q.modules.forEach((row,y)=>row.forEach((on,x)=>{if(on)g.fillRect((x+z)*k,(y+z)*k,k,k)}));'
             'c.style.cssText="position:fixed;left:0;top:0";document.body.appendChild(c);</script>' % json.dumps(url))
    rows = render(probe, 256, 256, 1, "qr")
    # Lado da imagem: o último módulo preto fica em (tamanho + 3) · 4 − 1; somam-se os 3 módulos de silêncio da direita.
    n = 0
    for x in range(255, -1, -1):
        if any(rows[y][x][0] < .5 and rows[y][x][3] > .5 for y in range(256)):
            n = x + 1 + 12; break
    size = pow2(n)
    save("qrPortfolio", pad_to(crop(rows, 0, 0, n, n), size, size), n, n,
         "QR code do portfólio (%s), 4 px por módulo e zona de silêncio de 3 módulos" % url,
         "nerdwow.js qrMake(ABOUT.qr)")


def shrink(rows, f):
    """Média de blocos f×f com alfa pré-multiplicado."""
    h, w = len(rows) // f, len(rows[0]) // f
    out = []
    for j in range(h):
        row = []
        for i in range(w):
            acc = [0.0, 0.0, 0.0, 0.0]
            for y in range(f):
                for x in range(f):
                    r, g, b, a = rows[j * f + y][i * f + x]
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            a = acc[3] / (f * f)
            row.append((acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3], a) if acc[3] > 0 else (0.0, 0.0, 0.0, 0.0))
        out.append(row)
    return out


def resample(rows, tw, th):
    """Redução por área (alfa pré-multiplicado) para tw×th."""
    h, w = len(rows), len(rows[0])
    out = []
    for j in range(th):
        y0, y1 = j * h / th, (j + 1) * h / th
        row = []
        for i in range(tw):
            x0, x1 = i * w / tw, (i + 1) * w / tw
            acc = [0.0, 0.0, 0.0, 0.0]; total = 0.0
            for y in range(int(y0), min(h, int(math.ceil(y1)))):
                wy = min(y1, y + 1) - max(y0, y)
                for x in range(int(x0), min(w, int(math.ceil(x1)))):
                    wx = min(x1, x + 1) - max(x0, x)
                    k = wx * wy
                    r, g, b, a = rows[y][x]
                    acc[0] += r * a * k; acc[1] += g * a * k; acc[2] += b * a * k; acc[3] += a * k; total += k
            a = acc[3] / total if total else 0.0
            row.append((acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3], a) if acc[3] > 0 else (0.0, 0.0, 0.0, 0.0))
        out.append(row)
    return out


def star(text):
    """Estrela do tema Nerdistórias (--fx-star): o PNG embutido no CSS, sem mudança."""
    start = text.index('--fx-star:url("data:image/png;base64,') + len('--fx-star:url("data:image/png;base64,')
    data = base64.b64decode(text[start:text.index('")', start)])
    folder = tempfile.mkdtemp(prefix="nerdwow-art-")
    path = os.path.join(folder, "star.png")
    with open(path, "wb") as f:
        f.write(data)
    rows = read_png(path)
    w, h = len(rows[0]), len(rows)
    tw, th = pow2(w), pow2(h)
    save("fxStar", pad_to(rows, tw, th), w, h, "estrela dos cantos e do pó de fada (branca: o jogo pinta com a cor do efeito)",
         '[data-theme="nerdistorias"] --fx-star (PNG embutido)')


def grain(text):
    """Grão do couro e do vidro (--grain): feTurbulence do mockup, branco com alfa .09, ladrilho de 220 px."""
    start = text.index('--grain:url("data:image/svg+xml;utf8,') + len('--grain:url("data:image/svg+xml;utf8,')
    svg = text[start:text.index('")', start)].replace("%23", "#")
    n = 256
    rows = render('<div style="width:220px;height:220px;background:url(&quot;data:image/svg+xml;utf8,%s&quot;) 0 0/220px 220px"></div>'
                  % svg.replace('"', "&quot;").replace("#", "%23"), 220, 220, n / 220.0, "grain")
    rows = pad_to(crop(rows, 0, 0, n, n), n, n)
    save("grain", rows, n, n, "grão do couro e do vidro, ladrilho de 220 px (branco com alfa)", "--grain (feTurbulence)")


def glass_frost():
    """Véu fosco do NerdWow, com névoa difusa e borda suave para o vidro da janela."""
    w, h = 256, 128
    rows = canvas(w, h)
    for y, row in enumerate(rows):
        v = (y + .5) / h
        for x in range(w):
            u = (x + .5) / w
            broad = math.sin(math.tau * (1.7 * u + .8 * v)) * math.cos(math.tau * (1.1 * v - .3 * u))
            fine = math.sin(math.tau * (5.1 * u - 2.7 * v)) * math.sin(math.tau * (3.4 * v + 2.2 * u))
            edge = min(1, u * 36, (1 - u) * 36, v * 24, (1 - v) * 24)
            edge = edge * edge * (3 - 2 * edge)
            row[x] = (.56, .56, .56, edge * (.20 + .07 * broad + .025 * fine))
    save("glassFrost", rows, w, h, "véu de vidro fosco para a moldura da Identidade", "arte procedural própria do NerdWow")


def glow_top():
    # radial-gradient(80% 55% at 50% 0%, glow 11%, transparent 70%) sobre a área interna da janela.
    tw, th = 256, 128
    px = []
    for j in range(th):
        y = (j + .5) / th
        px.append([(1.0, 1.0, 1.0, max(0.0, 1 - math.hypot(((i + .5) / tw - .5) / .8, y / .55) / .7)) for i in range(tw)])
    save("glowTop", px, tw, th, "brilho do alto da janela (alfa 1 → 0 a 70%; o jogo aplica a cor glow a 11%)",
         ".cw-in (radial-gradient 80% 55% at 50% 0%)")


def soft():
    # radial-gradient(closest-side, cor, transparent 70%): auroras do vidro e partículas do pó de fada.
    n = 64
    px = [[(1.0, 1.0, 1.0, max(0.0, 1 - math.hypot((i + .5) / n - .5, (j + .5) / n - .5) / .5 / .7)) for i in range(n)]
          for j in range(n)]
    save("soft", px, n, n, "mancha radial suave: auroras do vidro e partículas do pó de fada",
         '[data-theme="nerdistorias"] .cw-in (radial-gradient ... transparent 70%)')


def crest():
    """Brasão alado do Nerdistórias (brasoes/nerdistorias-brasao.png, arte própria da marca), reduzido a 256 px."""
    rows = read_png(CREST)
    w, h = len(rows[0]), len(rows)
    tw = 256
    th = int(round(h * tw / w))
    small = resample(rows, tw, th)
    save("crestNerdistorias", pad_to(small, tw, pow2(th)), tw, th,
         "brasão alado do tema Nerdistórias (arte própria da marca), %dx%d px" % (tw, th), "brasoes/nerdistorias-brasao.png",
         ratio=w / h)


def polygon(points):
    """inside(x, y) de um polígono (par-ímpar), em px da textura."""
    def inside(x, y):
        hit, n = False, len(points)
        for k in range(n):
            (x1, y1), (x2, y2) = points[k], points[(k + 1) % n]
            if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
                hit = not hit
        return hit
    return inside


def arrows():
    """0.23.1: seta de menu dos botões dos cantos e setas do rodapé do menu do jogo (a Noto Sans não tem U+2191/U+2193)."""
    n = 64
    # .slot.has-menu .menu-tip: clip-path polygon(50% 8%, 100% 92%, 0 92%).
    tri = coverage(n, n, 1, polygon([(32, 5.12), (64, 58.88), (0, 58.88)]))
    save("menuTip", gray(tri), n, n, "seta de menu no canto de cima do botão (branco: o jogo pinta com o metal do tema)",
         "nerdwow.css .slot.has-menu .menu-tip (clip-path polygon(50% 8%,100% 92%,0 92%))")
    # "↑ ↓" do rodapé (MM_HINT): seta de haste e ponta, no peso do negrito da Noto Sans.
    up = [(32, 6), (56, 32), (41, 32), (41, 58), (23, 58), (23, 32), (8, 32)]
    for name, points, word in (("arrowUp", up, "cima"), ("arrowDown", [(x, 64 - y) for x, y in up], "baixo")):
        save(name, gray(coverage(n, n, 1, polygon(points))), n, n,
             "seta para %s do rodapé do menu do jogo (no lugar do glifo que a Noto Sans não tem)" % word,
             "nerdwow.js MM_HINT (<b>↑ ↓</b> escolher)")


def notify_glyphs():
    """0.24.0: glifos dos tipos de notificação (NTF_G de nerdwow.js, 24×24) em branco, 64×64: o jogo pinta com a cor do
    tipo (.ntf-hd svg). Só os tipos e o sino do histórico."""
    script = open(SCRIPT, encoding="utf-8").read()
    start = script.index("const NTF_G={")
    block = script[start:script.index("};", start)]
    for name in ("talk", "quest", "done", "whisper", "explore", "loot", "ach", "invite", "order", "level", "rep", "system", "bell"):
        found = re.search(r'\b%s:"([^"]+)"' % name, block)
        if not found:
            sys.exit("Glifo %s ausente em NTF_G de nerdwow.js. Nada foi gravado." % name)
        html = ('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24">'
                '<path fill="#fff" d="%s"/></svg>' % found.group(1))
        rows = shrink(render(html, 64, 64, 2, "ntf_" + name), 2)
        save("ntf_" + name, pad_to(rows, 64, 64), 64, 64,
             "glifo do tipo %s nos cartões de notificação (branco: o jogo pinta com a cor do tipo)" % name,
             "nerdwow.js NTF_G.%s — .ntf-hd svg" % name)


def theme_values(text):
    """Variáveis CSS cruas de cada tema (bloco padrão + [data-theme]), como em theme_vars."""
    def block(start):
        i = text.index(start)
        return text[i + len(start):text.index("}", i)]

    def parse(chunk):
        return {name: value.strip() for name, value in re.findall(r"--([\w-]+):([^;]+?)(?:;|$)", chunk)}
    base = parse(block(".screen,.tcard,.doc{"))
    out = {}
    for key in THEMES:
        values = dict(base)
        if key != "neutral":
            values.update(parse(block('[data-theme="%s"]{' % key)))
        out[key] = values
    return out


# 0.26.0: minimapa (.mmap de tela-1-jogo.html, nerdwow.css .mmap-rim e .mmap-view::after). O aro é desenhado pelo
# navegador com as mesmas regras do mockup (máscara radial, degradê cônico, fios escuros, quatro rebites e sombra),
# um por tema, e o brilho que gira (.mmap-rim::after do Nerdistórias) e a sombra interna do disco à parte.
# Medidas em u do mockup: disco 7,4u, aro a .34u do disco. Desenhado com u = 59,4 px (caixa do aro de 480 px numa tela de
# 512, margem para a sombra) e reduzido à metade: 256 px, caixa do aro em 240 px.
MM_U = 480 / 8.08


def minimap_art(text):
    css_u = MM_U
    box = 8.08 * css_u
    values = theme_values(text)
    tv = theme_vars(text)
    def var(c):
        return css_hex(c)
    mask = ("radial-gradient(closest-side,transparent calc(100%% - %.3fpx),#000 calc(100%% - %.3fpx) calc(100%% - 1px),transparent)"
            % (.38 * css_u, .36 * css_u))
    for key in THEMES:
        c = tv[key]
        hi, mid, lo = var(c["metalHi"]), var(c["metal"]), var(c["metalLo"])
        glass = key == "nerdistorias"
        dark = "rgba(0,0,0,.7)" if glass else "rgba(0,0,0,.85)"
        lines = ("radial-gradient(closest-side,transparent calc(100%% - %.3fpx),%s calc(100%% - %.3fpx),transparent calc(100%% - %.3fpx) "
                 "calc(100%% - %.3fpx),%s calc(100%% - %.3fpx))" % (.37 * css_u, dark, .35 * css_u, .3 * css_u, .06 * css_u, dark, .02 * css_u))
        if glass:
            fx = [values[key].get("fx%d" % i, d) for i, d in ((1, "#6ee4b4"), (4, "#8cead9"), (2, "#b69bff"), (3, "#f6a28c"))]
            conic = "conic-gradient(from 210deg,%s,%s,%s,%s,%s)" % (fx[0], fx[1], fx[2], fx[3], fx[0])
            fx2 = values[key].get("fx2", "#b69bff")
            rivet = "radial-gradient(circle at 35%% 30%%,#fff,%s 45%%,color-mix(in srgb,%s 40%%,#000))" % (fx2, fx2)
        else:
            conic = ("conic-gradient(from 200deg,%s,%s 16%%,%s 32%%,%s 50%%,%s 64%%,%s 82%%,%s)" % (hi, mid, lo, mid, hi, lo, hi))
            rivet = "radial-gradient(circle at 35%% 30%%,#fff,%s 35%%,%s)" % (hi, lo)
        r = .3 * css_u
        inset = .17 * css_u
        rivets = "".join('<i style="position:absolute;width:%.3fpx;height:%.3fpx;border-radius:50%%;left:%s;top:%s;transform:translate(-50%%,-50%%);'
                         'background:%s;box-shadow:0 1px 1px rgba(0,0,0,.8)"></i>' % (r, r, x, y, rivet)
                         for x, y in (("50%", "%.3fpx" % inset), ("calc(100%% - %.3fpx)" % inset, "50%"),
                                      ("50%", "calc(100%% - %.3fpx)" % inset), ("%.3fpx" % inset, "50%")))
        html = ('<div style="position:absolute;left:16px;top:16px;width:%.3fpx;height:%.3fpx;border-radius:50%%;'
                'filter:drop-shadow(0 %.3fpx %.3fpx rgba(0,0,0,.65))">'
                '<div style="position:absolute;inset:0;border-radius:50%%;-webkit-mask:%s;mask:%s;background:%s,%s"></div>%s</div>'
                % (box, box, .08 * css_u, .2 * css_u, mask, mask, lines, conic, rivets))
        rows = shrink(render(html, 512, 512, 1, "mmrim_" + key), 2)
        save("mmRim_" + key, rows, 256, 256, "aro do minimapa no tema %s (degradê do mockup, fios escuros, rebites e sombra); "
             "caixa do aro em 240 px a partir de 8 px" % key, "nerdwow.css .mmap-rim (::before e i)", box=240, pad=8)
    # Brilho que gira (.mmap-rim::after do Nerdistórias): branco na faixa do aro, de 76% a 95% do giro, pico a 86%.
    html = ('<div style="position:absolute;left:16px;top:16px;width:%.3fpx;height:%.3fpx;border-radius:50%%;-webkit-mask:%s;mask:%s;'
            'background:conic-gradient(from 0deg,transparent 0 76%%,rgba(255,255,255,.55) 86%%,transparent 95%%)"></div>'
            % (box, box, mask, mask))
    save("mmSweep", shrink(render(html, 512, 512, 1, "mmsweep"), 2), 256, 256,
         "brilho que gira no aro do minimapa (Nerdistórias, 9 s por volta; o jogo gira a textura)", "nerdwow.css .mmap-rim::after",
         box=240, pad=8)
    # Sombra interna do disco (.mmap-view::after): fio escuro, sombra de 1,1u e brilho no alto à esquerda.
    d = 7.4 * css_u
    html = ('<div style="position:absolute;left:%.3fpx;top:%.3fpx;width:%.3fpx;height:%.3fpx;border-radius:50%%;'
            'box-shadow:inset 0 0 0 %.3fpx rgba(0,0,0,.85),inset 0 0 %.3fpx rgba(0,0,0,.62);'
            'background:radial-gradient(circle at 38%% 26%%,rgba(255,255,255,.1),transparent 45%%)"></div>'
            % ((512 - d) / 2, (512 - d) / 2, d, d, .05 * css_u, 1.1 * css_u))
    save("mmShade", shrink(render(html, 512, 512, 1, "mmshade"), 2), 256, 256,
         "sombra interna e brilho do disco do minimapa, por cima do mapa", "nerdwow.css .mmap-view::after", box=d / 2, pad=(256 - d / 2) / 2)


def avatar():
    """Logo do Gregson da janela Sobre (.ab-av, brasoes/gregson.png, 256 px, versão transparente)."""
    rows = read_png(GREGSON)
    save("avatarGregson", rows, len(rows[0]), len(rows), "logo do Gregson na janela Sobre (arte própria do desenvolvedor)",
         "brasoes/gregson.png (.ab-av)")


def catalog():
    lines = ["local _, addon = ...",
             "-- Gerado por Tools/Art/Build-NerdWowArt.py a partir do mockup da Identidade (Tela 2 e nerdwow.css). Não editar à mão.",
             "-- w, h: tamanho do arquivo; u, v: fração usada pelo desenho (o resto é margem de potência de 2).",
             "addon.BookArt = {"]
    for name, w, h, u, v, _, _, meta in entries:
        extra = "".join(", %s = %g" % (k, meta[k]) for k in sorted(meta))
        lines.append('    %s = { path = "Interface\\\\AddOns\\\\NerdWow\\\\Art\\\\%s", w = %d, h = %d, u = %.6f, v = %.6f%s },'
                     % (name, name, w, h, u, v, extra))
    lines.append("}")
    with open(CATALOG, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(OUT, "SOURCES.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write("NerdWow - texturas da janela da Identidade, do livro de Configurações e do modo de edição.\n")
        f.write("Geradas por Tools/Art/Build-NerdWowArt.py a partir do mockup (Identidade/tela-2-configuracoes.html e nerdwow.css) ou de arte procedural própria.\n")
        f.write("Branco e cinza são tingidos no jogo com os tokens do tema; as cantoneiras, a estrela e o brasão do\n")
        f.write("Nerdistórias guardam as cores do mockup. Arquivo, tamanho, uso e origem:\n\n")
        for name, w, h, _, _, use, origin, _ in entries:
            f.write("%s.tga %dx%d - %s. Origem: %s\n" % (name, w, h, use, origin))


def arguments(argv):
    global SOURCES, OUT, CATALOG
    sources, i = [], 0
    while i < len(argv):
        if argv[i] == "--fonte" and i + 1 < len(argv):
            sources.append(os.path.abspath(argv[i + 1])); i += 2
        elif argv[i] == "--addons" and i + 1 < len(argv):
            root = os.path.abspath(argv[i + 1])
            OUT = os.path.join(root, "NerdWow", "Art")
            CATALOG = os.path.join(root, "NerdWow", "Interface", "BookArt.lua")
            i += 2
        else:
            sys.exit("Argumento desconhecido: %s. Uso: [--fonte ARQUIVO ...] [--addons PASTA]" % argv[i])
    if sources:
        SOURCES = sources
    if not os.path.isdir(OUT) or not os.path.isdir(os.path.dirname(CATALOG)):
        sys.exit("Pasta de saída inexistente: " + OUT)


def main():
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    arguments(sys.argv[1:])
    check_sources()
    text = source_text()
    ramp(); disk()
    for radius, width in ((3, 1), (4, 1), (5, 1), (9, 1), (13, 1), (5, 2), (6, 2), (7, 2), (16, 2)):
        ring(radius, width)
    dash(); thumb(); knob(); stamp(); cover_shadow()
    glow_top(); soft(); grain(text); glass_frost(); star(text); crest(); corners(text); icons(text); qr(); arrows(); avatar(); notify_glyphs()
    minimap_art(text)
    catalog()
    print("%d texturas em %s" % (len(entries), OUT))


if __name__ == "__main__":
    main()

"""Gera as texturas do livro de Configurações e do modo de edição a partir do mockup aprovado.

Origem: o CSS do livro aprovado na 0.19.0 (regras .cfg, .nb-*, .c-sw, .c-range e
.screen.cfg-edit [data-cfg-key]). A fonte padrão são as páginas novas do mockup, Identidade/tela-2-configuracoes.html
e Identidade/nerdwow.css; --fonte troca a fonte (pode repetir). Se alguma regra exigida não existir na fonte, o
gerador para e lista os seletores ausentes, sem procurar outra fonte. Cada textura reproduz um desenho do CSS em branco e preto: a cor vem do tema no
jogo (SetVertexColor), então nenhuma cor de tema fica gravada aqui. As exceções são as artes de
ornamento (cipó do Druida e espinhos da Horda), rasterizadas do SVG do mockup com as cores dele, e o
ruído do papel, rasterizado do feTurbulence e convertido para o modo MOD.

Uso, na pasta Addons:  python -I Tools/Art/Build-NerdWowArt.py [--fonte ARQUIVO ...] [--addons PASTA]
--addons grava em PASTA/NerdWow (para conferir a geração numa cópia, sem tocar no repositório).
Saída: NerdWow/Art/*.tga (32 bits, sem compressão, potência de 2), NerdWow/Art/SOURCES.txt e
NerdWow/Interface/BookArt.lua (catálogo: caminho, tamanho do desenho e coordenadas usadas).
O Chrome (ou Edge) é chamado sem janela só para o SVG e o ruído do mockup.
"""
import math
import os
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
# Regras de onde o gerador lê SVG embutido (as demais texturas são desenhadas a partir dos valores do CSS).
REQUIRED = ['.cfg[data-theme="druida"]::before', '.cfg[data-theme="horda"]::before', '.nb-page::after']
THUMB = ".cfg .c-range input::-webkit-slider-thumb"
RIVET = '.cfg[data-theme="cacador"]::before, .cfg[data-theme="pergaminho"]::before'
BROWSERS = [r"C:\Program Files\Google\Chrome\Application\chrome.exe",
            r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
            r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"]
SS = 4  # amostras por eixo em cada texel

entries = []   # (nome, largura, altura, u1, v1, uso, origem)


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


# ---------------------------------------------------------------- formas simples
def ramp():
    w = 256
    px = [[(1.0, 1.0, 1.0, 1 - i / (w - 1)) for i in range(w)] for _ in range(4)]
    save("ramp", px, w, 4, "degradê linear (capa a 160°): alfa 1→0 em u, cor do tema por cima de outra",
         "linear-gradient(160deg,var(--cover1),var(--cover2)) — .cfg (background)")


def stripe():
    # repeating-linear-gradient(115deg, rgba(255,255,255,.018) 0 2px, transparent 2px 6px): um período em 8 texels.
    w = 8
    row = []
    for i in range(w):
        part = 0.0
        for s in range(SS):
            x = (i + (s + .5) / SS) * 6 / w
            part += 1 if x < 2 else 0
        row.append((1.0, 1.0, 1.0, .018 * part / SS))
    save("stripe", [row[:] for _ in range(w)], w, w, "veios do couro, um período de 6 px", ".cfg (background)")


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


def corner():
    # linear-gradient(135deg, a2 0 calc(50% - 2px), mix(a2 40%, #000) calc(50% - 2px) 50%, transparent 50%) em 38×38.
    n, size = 128, 38.0
    scale = n / size
    half = size * math.sqrt(2) / 2

    def value(x, y):
        # border-radius: 12px da .cfg recorta a ponta de fora da cantoneira.
        if x < 12 and y < 12 and (x - 12) ** 2 + (y - 12) ** 2 > 144:
            return (0.0, 0.0, 0.0, 0.0)
        p = (x + y) / math.sqrt(2)
        if p < half - 2:
            return (1.0, 1.0, 1.0, 1.0)
        if p < half:
            return (.4, .4, .4, 1.0)
        return (0.0, 0.0, 0.0, 0.0)
    save("corner", sampled(n, n, scale, value), n, n, "cantoneira de 38 px, ponta recortada no raio 12; branco = a2, cinza 0,4 = mix(a2 40%, #000)",
         ".cfg (background)")


def diamond():
    n = 64
    m = coverage(n, n, 1, lambda x, y: abs(x - 32) + abs(y - 32) <= 32)
    save("diamond", gray(m), n, n, "losango do filete do índice", "svg .nb-rule")


def dash():
    px = [[(1.0, 1.0, 1.0, 1.0 if i < 4 else 0.0) for i in range(8)] for _ in range(8)]
    save("dash", px, 8, 8, "tracejado do contorno (metade cheia, metade vazia), repetido em NEAREST",
         "outline:1px dashed — .screen.cfg-edit [data-cfg-key]")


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
    save("thumbFill", gray(fill), n, n, "miolo do losango do controle deslizante (a2)", THUMB, css=css)
    save("thumbEdge", gray(edge), n, n, "borda do losango (rgba(60,35,15,.6))", THUMB)
    save("thumbShadow", [[(0.0, 0.0, 0.0, .4 * a) for a in row] for row in shadow], n, n, "sombra do losango", THUMB)


def rivet():
    # radial-gradient(circle 4px, #fff, var(--a2) 60%, transparent 70%).
    css, n = 8.0, 32
    scale = n / css

    def t_of(x, y):
        return math.hypot(x - 4, y - 4) / 4

    def tint(x, y):
        t = t_of(x, y)
        if t < .6:
            g = t / .6
            return (g, g, g, 1.0)
        if t < .7:
            return (1.0, 1.0, 1.0, (.7 - t) / .1)
        return (0.0, 0.0, 0.0, 0.0)

    def light(x, y):
        t = t_of(x, y)
        if t < .6:
            w = 1 - t / .6
            return (w, w, w, 1.0)
        return (0.0, 0.0, 0.0, 0.0)
    save("rivetTint", sampled(n, n, scale, tint), n, n, "rebite: parte na cor a2 (BLEND)", RIVET)
    save("rivetLight", sampled(n, n, scale, light), n, n, "rebite: brilho branco do centro (ADD)", RIVET)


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
    save("knobBase", gray(base), n, n, "pino do interruptor: cor escura do degradê", ".cfg .c-sw i", css=css, pad=o)
    save("knobLight", sampled(n, n, scale, fade), n, n, "pino do interruptor: cor clara com alfa 1 − t", ".cfg .c-sw i")
    save("knobShadow", [[(0.0, 0.0, 0.0, .35 * a) for a in row] for row in blur(body, scale)], n, n,
         "sombra do pino", ".cfg .c-sw i")


def pill_box(w, h, r, x, y):
    if x < 0 or y < 0 or x > w or y > h:
        return False
    cx = min(max(x, r), w - r)
    cy = min(max(y, r), h - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def switch():
    # .c-sw: 54×26, border-radius 999px, borda 1px.
    w, h, n = 54.0, 26.0, 128
    scale = n / w
    th = pow2(int(math.ceil(h * scale)))
    fill = coverage(n, th, scale, lambda x, y: pill_box(w, h, h / 2, x, y))
    edge = coverage(n, th, scale, lambda x, y: pill_box(w, h, h / 2, x, y) and not pill_box(w - 2, h - 2, h / 2 - 1, x - 1, y - 1))
    save("switchFill", gray(fill), n, h * scale, "trilho do interruptor", ".c-sw e .cfg .c-sw")
    save("switchEdge", gray(edge), n, h * scale, "borda do trilho (rgba(60,35,15,.45))", ".c-sw e .cfg .c-sw")


def ribbon():
    # .nb-ribbon: 22×104, degradê seal → mix(seal 65%, #000), ponta em V a 84%, drop-shadow(0 2px 3px rgba(0,0,0,.4)).
    pad, w, h = 6.0, 22.0, 104.0
    scale = 2.0
    tw, th = pow2(int((w + 2 * pad) * scale)), pow2(int((h + 2 * pad) * scale))

    def inside(x, y):
        if x < 0 or x > w or y < 0 or y > h:
            return False
        notch = h * .84 + (h - h * .84) * abs(x - w / 2) / (w / 2)
        return y <= notch
    shape = coverage(tw, th, scale, inside, pad, pad)
    moved = coverage(tw, th, scale, lambda x, y: inside(x, y - 2), pad, pad)
    shadow = blur(moved, 1.5 * scale)
    px = []
    for j in range(th):
        y = j / scale - pad
        g = 1 - .35 * max(0.0, min(1.0, y / h))
        px.append([(g, g, g, a) for a in shape[j]])
    px = over(px, [[(0.0, 0.0, 0.0, .4 * a) for a in row] for row in shadow])
    save("ribbon", px, (w + 2 * pad) * scale, (h + 2 * pad) * scale,
         "fita (cor do selo multiplica o cinza; a sombra fica preta); margem de 6 px em volta", ".nb-ribbon", pad=6)


# ---------------------------------------------------------------- carimbo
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
         "carimbo girado −12°: cinza multiplicado pelo selo (BLEND); margem de 10 px", ".nb-saved", pad=10)
    save("stampLight", sampled(n, n, scale, b_layer, pad, pad), used, used,
         "carimbo: claridade somada (ADD)", ".nb-saved")
    save("stampShadow", [[(0.0, 0.0, 0.0, .35 * a) for a in row] for row in shadow], used, used,
         "carimbo: sombra 0 2px 4px rgba(0,0,0,.35)", ".nb-saved (box-shadow)")


# ---------------------------------------------------------------- ícone das quatro setas
SEGMENTS = [((12, 3), (12, 21)), ((3, 12), (21, 12)), ((12, 3), (9.5, 5.5)), ((12, 3), (14.5, 5.5)),
            ((12, 21), (9.5, 18.5)), ((12, 21), (14.5, 18.5)), ((3, 12), (5.5, 9.5)), ((3, 12), (5.5, 14.5)),
            ((21, 12), (18.5, 9.5)), ((21, 12), (18.5, 14.5))]


def arrows():
    n = 64
    scale = n / 24.0

    def near(x, y):
        for (x1, y1), (x2, y2) in SEGMENTS:
            dx, dy = x2 - x1, y2 - y1
            t = max(0.0, min(1.0, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)))
            if math.hypot(x - x1 - t * dx, y - y1 - t * dy) <= 1:
                return True
        return False
    save("arrows", gray(coverage(n, n, scale, near)), n, n, "ícone do botão Modo de edição (viewBox 24, traço 2)",
         "svg de #cfgEdit")


# ---------------------------------------------------------------- texturas de página e capa (proporção fixa)
def cover_glow():
    # radial-gradient(70% 90% at 50% 0%, rgba(255,255,255,.08), transparent 60%) sobre 1680×723,2.
    W, H, tw, th = 1680.0, 723.2, 256, 128
    px = []
    for j in range(th):
        y = (j + .5) / th * H
        px.append([(1.0, 1.0, 1.0, .08 * max(0.0, 1 - math.hypot(((i + .5) / tw * W - W / 2) / (.7 * W), y / (.9 * H)) / .6))
                   for i in range(tw)])
    save("coverGlow", px, tw, th,
         "brilho de cima da capa, esticado sobre ela", ".cfg (background)")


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
    save("coverShadow", px, tw, th, "sombra da capa; cobre a capa mais 105 px de cada lado, descida 26 px",
         ".cfg (box-shadow)", padX=105, padTop=105 - 26, padBottom=105 + 26)


def page_layers(name, W, H, shift):
    # .nb-page: radial-gradient(140% 70% at 50% 0%, rgba(255,255,255,.18), transparent 60%).
    tw, th = (128, 256) if W < H else (256, 128)
    glow = []
    shade = []
    for j in range(th):
        y = (j + .5) / th * H
        grow, srow = [], []
        for i in range(tw):
            x = (i + .5) / tw * W
            t = math.hypot((x - W / 2) / (1.4 * W), y / (.7 * H))
            grow.append((1.0, 1.0, 1.0, .18 * max(0.0, 1 - t / .6)))
            # inset ±18px 0 24px -12px rgba(80,50,20,.45): caixa recolhida 12, deslocada 18, sigma 12.
            left, right = 12 + shift, W - 12 + shift
            inside = phi((x - left) / 12) * phi((right - x) / 12) * phi((y - 12) / 12) * phi((H - 12 - y) / 12)
            srow.append((1.0, 1.0, 1.0, .45 * (1 - inside)))
        glow.append(grow)
        shade.append(srow)
    save(name + "Glow", glow, tw, th, "brilho do papel, esticado sobre a página", ".nb-page (background)")
    save(name + "Shade", shade, tw, th, "sombra interna da lombada (cor bookLine)", ".nb-left e .nb-right (box-shadow)")


# ---------------------------------------------------------------- rasterização pelo navegador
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


def source_text():
    return "\n".join(open(path, encoding="utf-8").read() for path in SOURCES)


def rule_svg(text, selector_start):
    start = text.find(selector_start)
    if start < 0:
        return None
    url_start = text.find('url("data:image/svg+xml,', start)
    if url_start < 0:
        return None
    url_start += 5
    return text[url_start:text.index('")', url_start)]


def mockup_rule(selector_start):
    svg = rule_svg(source_text(), selector_start)
    if svg is None:
        sys.exit("Regra ausente na fonte: " + selector_start)
    return svg


def check_sources():
    missing = [path for path in SOURCES if not os.path.isfile(path)]
    if missing:
        sys.exit("Fonte não encontrada: " + "; ".join(missing))
    text = source_text()
    absent = [selector for selector in REQUIRED if rule_svg(text, selector) is None]
    if absent:
        sys.exit("A fonte não tem o CSS do livro da 0.19.0. Seletores ausentes: " + "; ".join(absent) + ".\n"
                 "Fonte lida: " + "; ".join(SOURCES) + ".\n"
                 "A Tela 2 nova (classes cw-*) é outro desenho; o alinhamento do livro é a tarefa 0.19.1. "
                 "Nada foi gravado. Para regerar a arte da 0.19.0, passe --fonte com a página que contém o livro aprovado.")


def crop(rows, x0, y0, w, h):
    return [row[x0:x0 + w] for row in rows[y0:y0 + h]]


def pad_to(rows, tw, th):
    out = canvas(tw, th)
    for j, row in enumerate(rows[:th]):
        for i, v in enumerate(row[:tw]):
            out[j][i] = v
    return out


def ornament(name, selector, tile_w, tile_h, filt, top_pad, bottom_pad, tw, use):
    # O ornamento do topo, com o mesmo SVG, tamanho de ladrilho e filtro do mockup, num trecho de três ladrilhos.
    svg = mockup_rule(selector)
    dsf = tw / tile_w
    width, height = int(tile_w * 3), int(tile_h + top_pad + bottom_pad)
    html = ('<div style="position:absolute;left:0;top:%dpx;width:%dpx;height:%dpx;background:url(&quot;%s&quot;) 0 0/%gpx 100%% repeat-x;'
            'filter:%s"></div>') % (top_pad, width, tile_h, svg.replace('"', '&quot;'), tile_w, filt)
    rows = render(html, width, height, dsf, name)
    tile = crop(rows, int(round(tile_w * dsf)), 0, tw, int(round(height * dsf)))
    th = pow2(len(tile))
    save(name, pad_to(tile, tw, th), tw, len(tile), use, "%s — %s" % (selector, filt), padTop=top_pad, padBottom=bottom_pad,
         tile=tile_w)


def noise():
    svg = mockup_rule('.nb-page::after')
    n = 256
    dsf = n / 220.0
    rows = render('<div style="width:220px;height:220px;background:url(&quot;%s&quot;) 0 0/220px 220px"></div>'
                  % svg.replace('"', '&quot;'), 220, 220, dsf, "noise")
    rows = pad_to(crop(rows, 0, 0, n, n), n, n)
    # mix-blend-mode: multiply com opacity .32 → MOD: destino × (1 − 0,32·α·(1 − cor)).
    px = [[tuple(1 - .32 * a * (1 - c) for c in (r, g, b)) + (1.0,) for r, g, b, a in row] for row in rows]
    save("paperNoise", px, n, n, "ruído do papel, em modo MOD (multiply a 32% pré-calculado); ladrilho de 220 px",
         ".nb-page::after")


def catalog():
    lines = ["local _, addon = ...",
             "-- Gerado por Tools/Art/Build-NerdWowArt.py a partir do CSS do livro aprovado na 0.19.0. Não editar à mão.",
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
        f.write("NerdWow - texturas do livro de Configurações e do modo de edição.\n")
        f.write("Geradas por Tools/Art/Build-NerdWowArt.py a partir do CSS do livro aprovado na 0.19.0 (.cfg, .nb-*).\n")
        f.write("Branco e cinza são tingidos no jogo com os tokens do tema; os ornamentos do Druida e da Horda\n")
        f.write("guardam as cores do SVG do mockup. Arquivo, tamanho, uso e origem (regra CSS):\n\n")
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
    ramp(); stripe(); disk()
    for radius, width in ((3, 1), (4, 1), (5, 1), (8, 3), (8, 4), (9, 1), (13, 1), (12, 2), (12, 7), (12, 8),
                          (5, 2), (6, 2), (7, 2), (16, 2)):
        ring(radius, width)
    corner(); diamond(); dash(); thumb(); rivet(); knob(); switch(); ribbon(); stamp(); arrows()
    cover_glow(); cover_shadow()
    page_layers("pageLeft", 477.9, 691.2, -18)
    page_layers("pageRight", 1170.1, 691.2, 18)
    ornament("vine", '.cfg[data-theme="druida"]::before', 72, 16, "drop-shadow(0 2px 2px rgba(0,0,0,.6))", 2, 8, 256,
             "cipó do Druida, ladrilho de 72×16 px repetido na borda de cima (com a sombra)")
    ornament("spikes", '.cfg[data-theme="horda"]::before', 18, 14, "drop-shadow(0 -1px 1px rgba(0,0,0,.6))", 4, 2, 128,
             "espinhos da Horda, ladrilho de 18×14 px repetido acima da capa (com a sombra)")
    noise()
    catalog()
    print("%d texturas em %s" % (len(entries), OUT))


if __name__ == "__main__":
    main()

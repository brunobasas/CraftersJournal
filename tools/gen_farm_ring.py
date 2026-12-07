"""Genera el anillo de los sitios de farmeo del mapa grande de la pestaña Farmeo
(FarmUI.lua, vista de detalle): un círculo blanco con el borde marcado y el
interior translúcido. El color lo pone el juego (SetVertexColor), uno por bicho.

Sale en Media/Farm/Ring.tga, 64x64 sin compresión, con alfa.

    python tools/gen_farm_ring.py
"""
import math
import struct
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "Media" / "Farm" / "Ring.tga"
SIZE = 64
SS = 4             # supermuestreo por lado
EDGE_R = 29.0      # radio del centro del borde (en píxeles, desde el centro)
EDGE_W = 2.6       # medio grosor del borde
FILL_A = 0.22      # alfa del interior


def sample(x, y):
    """Alfa de un punto (x, y desde el centro)."""
    d = math.hypot(x, y)
    if abs(d - EDGE_R) <= EDGE_W:
        return 1.0
    if d < EDGE_R:
        return FILL_A
    return 0.0


def render():
    pixels = []
    c = SIZE / 2
    for py in range(SIZE):
        for px in range(SIZE):
            a = 0.0
            for sy in range(SS):
                for sx in range(SS):
                    a += sample(px + (sx + 0.5) / SS - c, py + (sy + 0.5) / SS - c)
            a /= SS * SS
            pixels.append((255, 255, 255, int(round(a * 255))))
    return pixels


def write_tga(path, pixels):
    # Sin compresión, 32 bits, origen arriba a la izquierda (descriptor 0x28)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 0x28)
    body = bytearray()
    for r, g, b, a in pixels:
        body += bytes((b, g, r, a))
    path.write_bytes(header + bytes(body))


def main():
    OUT.parent.mkdir(parents=True, exist_ok=True)
    write_tga(OUT, render())
    print("escrito", OUT)


if __name__ == "__main__":
    main()

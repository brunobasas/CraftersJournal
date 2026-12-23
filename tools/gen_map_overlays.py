"""Genera Data/MapOverlays.lua para Crafter's Journal: las capas de exploración de cada mapa
de zona de WoW Forever, para pintar el mapa del detalle de Farmeo sin niebla de guerra.

El juego solo da las capas que el personaje ya exploró (C_MapExplorationInfo), así que
van en datos: las tablas WorldMapOverlay (tamaño y sitio de cada capa) y
WorldMapOverlayTile (las piezas de 256 × 256 de cada capa), leídas del CASC local del
juego con el lector de la web (casc.py, wdc5.py y extract-zone-maps.py de
CraftersJournal-Services/server/scripts), el mismo que saca los mapas de la web.

  * Solo los mapas de zona de Data/FarmSpawns.lua.
  * [uiMapID] = { { ancho, alto, x, y, fdid, fdid, ... } }: x, y y el tamaño en píxeles
    del mapa de Classic (1002 × 668 de lo visible); las piezas por filas, de izquierda a
    derecha (ceil(ancho / 256) por fila).
  * Comprueba que cada BLP mide lo que el addon supone (como MapExplorationPin de
    Blizzard: 256, o la potencia de 2 desde 32 que cubre lo que queda en la última pieza).

Se lanza a mano en el PC con el juego instalado, una vez por parche:

  python tools/gen_map_overlays.py [--wow "C:\\Program Files (x86)\\World of Warcraft"] [--services ruta]
"""
import argparse
import importlib.util
import math
import re
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
DEST = ADDON / "CraftersJournal_Farming" / "Data" / "MapOverlays.lua"  # (módulo de Farmeo, split-farming-module)
SPAWNS = ADDON / "CraftersJournal_Farming" / "Data" / "FarmSpawns.lua"
TILE = 256


def file_side(pixels):
    """Lado del archivo de la última pieza (como MapExplorationPin): potencia de 2 desde 32."""
    side = 32  # (los BLP de Forever no bajan de 32)
    while side < pixels:
        side *= 2
    return side


def piece_sides(total):
    """Lo que se ve de cada pieza y el lado de su archivo, en una dirección."""
    n = math.ceil(total / TILE)
    out = []
    for i in range(n):
        if i < n - 1:
            out.append((TILE, TILE))
        else:
            px = total % TILE or TILE
            out.append((px, TILE if px == TILE else file_side(px)))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wow")
    ap.add_argument("--product", default="wowf")
    ap.add_argument("--services", default=str(ADDON.parent.parent / "CraftersJournal-Services"))
    args = ap.parse_args()

    scripts = Path(args.services) / "server" / "scripts"
    sys.path.insert(0, str(scripts))
    spec = importlib.util.spec_from_file_location("extract_zone_maps", scripts / "extract-zone-maps.py")
    ezm = importlib.util.module_from_spec(spec)
    sys.modules["extract_zone_maps"] = ezm  # (dataclass lo busca ahí)
    spec.loader.exec_module(ezm)

    maps = sorted({int(m) for m in re.findall(r"^  \[(\d+)\] = \{$", SPAWNS.read_text(encoding="utf-8"), re.M)})
    wow = ezm.find_wow(args.wow)
    casc = ezm.LocalCasc(wow, args.product)
    print(f"WoW: {wow} · {args.product} {casc.build.get('Version')}", file=sys.stderr)
    table = ezm.tiles_from_tables(casc)
    overlays = ezm.overlays_from_tables(casc)

    out = [
        "-- Generado por tools/gen_map_overlays.py desde el CASC de WoW Forever "
        f"({casc.build.get('Version')}). No editar a mano.",
        "-- Mapas © Blizzard Entertainment: solo para pintar el mapa del detalle de Farmeo.",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "",
        "-- [mapa de zona] = { { ancho, alto, x, y, fdid, ... } }: las capas de exploración (todas,",
        "--   como con la zona explorada), en píxeles del mapa de Classic; las piezas de 256 por filas",
        "ES.Data.MapOverlays = {",
    ]
    n_maps = n_layers = n_pieces = bad = 0
    missing = []
    for ui in maps:
        art = table.get(ui, (None,))[0]
        layers = overlays.get(art) if art is not None else None
        if not layers:
            missing.append(ui)
            continue
        lines = []
        for o in layers:
            cols, rows = piece_sides(o.width), piece_sides(o.height)
            by_pos = {(r, c): f for r, c, f in o.tiles}
            fdids = []
            for r in range(len(rows)):
                for c in range(len(cols)):
                    f = by_pos.get((r, c))
                    if f is None:
                        break
                    fdids.append(f)
                    # El BLP mide lo que el addon supone
                    try:
                        head = casc.read_fdid(f)[:20]
                        w, h = struct.unpack_from("<II", head, 12)
                        if (w, h) != (cols[c][1], rows[r][1]):
                            bad += 1
                            print(f"  {ui} capa {o.id} pieza {r},{c}: BLP {w}x{h}, se esperaba "
                                  f"{cols[c][1]}x{rows[r][1]}", file=sys.stderr)
                    except Exception as e:  # noqa: BLE001
                        print(f"  {ui} capa {o.id}: {e}", file=sys.stderr)
                else:
                    continue
                break
            if len(fdids) != len(cols) * len(rows):
                print(f"  {ui} capa {o.id}: faltan piezas ({len(fdids)}/{len(cols) * len(rows)}), fuera", file=sys.stderr)
                continue
            n_layers += 1
            n_pieces += len(fdids)
            lines.append("{ " + ", ".join(map(str, [o.width, o.height, o.x, o.y, *fdids])) + " }")
        if lines:
            n_maps += 1
            out.append(f"  [{ui}] = {{")
            out += [f"    {s}," for s in lines]
            out.append("  },")
    out += ["}", ""]
    DEST.write_text("\n".join(out), encoding="utf-8", newline="\n")
    print(f"{DEST}: {n_maps} mapas, {n_layers} capas, {n_pieces} piezas, {bad} BLP de otro tamaño, "
          f"{DEST.stat().st_size // 1024} KB; sin capas: {missing}")


if __name__ == "__main__":
    main()

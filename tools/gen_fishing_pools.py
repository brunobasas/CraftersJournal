"""Genera Data/FishingPools.lua: dónde salen los bancos de peces y de restos (Floating
Wreckage, Oily Blackmouth School...) de cada zona, para que el mapa de los spots de pesca
de la pestaña Farmeo pinte dónde se pesca (map-every-farm).

QuestieDB casi no trae bancos de pesca y Wowhead los da como «ubicación desconocida»: los
sitios salen de la base de datos del mundo de CMaNGOS (classic-db, GPL-2.0,
https://github.com/cmangos/classic-db, Full_DB/ClassicDB_*.sql.gz), la misma que usa
tools/extract_cmangos.py:
  * gameobject_template: los bancos son los objetos de tipo 25 (FISHINGHOLE); data1 es su
    botín (gameobject_loot_template, con sus referencias).
  * gameobject: cada sitio donde puede salir uno (x, y del mundo y continente). Los bancos
    van por grupos (pool_gameobject) y solo sale una parte a la vez: se guardan todos los
    sitios posibles.
  * Del mundo al mapa de la zona, con los rectángulos de UiMapAssignment (tools/wago, Classic
    Era y encima Forever, como tools/gen_map_rects.py): x (0-1) de oeste a este (Y del mundo
    baja), y (0-1) de norte a sur (X del mundo baja). Un sitio va al mapa de zona (UiMap tipo
    3) cuyo rectángulo lo cubre más hacia el centro (los de zonas vecinas se pisan).
  * Los bancos del mismo nombre van juntos (Floating Wreckage tiene varias entradas): la
    clave es la entrada más baja.

Monte Hyjal y lo demás que solo tiene Forever no están. classic-db casi no trae sitios de
bancos (ni restos, ni Oily Blackmouth, ni Firefin): se usa la de VMaNGOS, fiel a Classic 1.12
(github.com/brotalnia/database, world_full_14_june_2021.7z, GPL-2.0; Bruno lo aprobó el
2026-12-17), descomprimida en un .sql. Para la pesca sin banco que dé lo que cae, `water` guarda el agua de pesca aproximada de cada zona, sacada
del mapa de la zona (coast_water, con los mapas de CraftersJournal-Services; necesita Pillow).

Uso:  python -I tools/gen_fishing_pools.py <ClassicDB_*.sql.gz> [carpeta de mapas .webp]
"""
import csv
import gzip
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
DEST = ADDON / "CraftersJournal_Farming" / "Data" / "FishingPools.lua"  # (módulo de Farmeo, split-farming-module)
WAGO = HERE / "wago"
FISHINGHOLE = 25
B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
TABLES = ("gameobject_template", "gameobject", "gameobject_loot_template", "reference_loot_template")


def tuples(values):
    """Valores de un INSERT ... VALUES (...),(...): respeta comillas y escapes (como extract_cmangos.py)."""
    row, field, i, n = [], [], 0, len(values)
    depth, quoted = 0, False
    while i < n:
        c = values[i]
        if quoted:
            if c == "\\":
                field.append(values[i + 1])
                i += 2
                continue
            if c == "'":
                quoted = False
            else:
                field.append(c)
        elif c == "'":
            quoted = True
        elif c == "(" and depth == 0:
            depth, row, field = 1, [], []
        elif c == "," and depth == 1:
            row.append("".join(field).strip())
            field = []
        elif c == ")" and depth == 1:
            row.append("".join(field).strip())
            yield row
            depth = 0
        elif depth == 1:
            field.append(c)
        i += 1


def read_dump(path):
    columns, data = {}, {t: [] for t in TABLES}
    current = None
    # (classic-db: una línea por INSERT, columnas del CREATE TABLE; VMaNGOS: columnas en el INSERT y
    # filas que pueden seguir en las líneas de abajo hasta el «;»)
    opener = gzip.open if str(path).endswith(".gz") else open
    insert = None
    with opener(path, "rt", encoding="utf-8", errors="replace") as f:
        for line in f:
            if insert:
                data[insert].extend(tuples(line))
                if line.rstrip().endswith(";"):
                    insert = None
                continue
            m = re.match(r"CREATE TABLE `(\w+)`", line)
            if m:
                current = m.group(1) if m.group(1) in data else None
                if current:
                    columns[current] = []
                continue
            if current and line.startswith("  `"):
                columns[current].append(re.match(r"\s*`(\w+)`", line).group(1))
                continue
            m = re.match(r"INSERT INTO `(\w+)`(?: \(([^)]*)\))? VALUES\s*", line)
            if m and m.group(1) in data:
                if m.group(2):
                    columns[m.group(1)] = re.findall(r"`(\w+)`", m.group(2))
                data[m.group(1)].extend(tuples(line[m.end():]))
                if not line.rstrip().endswith(";"):
                    insert = m.group(1)
    return columns, data


def read_rects():
    """{uiMap: (continente, X mín, Y mín, X máx, Y máx)} de los mapas de zona; Forever gana."""
    zone_maps = set()
    for name in ("UiMap_era.csv", "UiMap_forever.csv"):
        with open(WAGO / name, encoding="utf-8") as f:
            for r in csv.DictReader(f):
                if r["Type"] == "3":
                    zone_maps.add(int(r["ID"]))
    rects = {}
    for name in ("UiMapAssignment_era.csv", "UiMapAssignment_forever.csv"):
        mine = {}
        with open(WAGO / name, encoding="utf-8") as f:
            for r in csv.DictReader(f):
                whole = float(r["UiMin_0"]) == 0 and float(r["UiMin_1"]) == 0 \
                    and float(r["UiMax_0"]) == 1 and float(r["UiMax_1"]) == 1
                ui = int(r["UiMapID"])
                if not whole or ui in mine or ui not in zone_maps:
                    continue
                x0, y0, x1, y1 = (float(r[k]) for k in ("Region_0", "Region_1", "Region_3", "Region_4"))
                if x1 > x0 and y1 > y0:
                    mine[ui] = (int(r["MapID"]), x0, y0, x1, y1)
        rects.update(mine)
    return rects


def to_map(rects, cont, wx, wy):
    """(uiMap, x, y) de 0 a 1 del mapa de zona donde cae el sitio del mundo, o None. Los rectángulos de
    zonas vecinas se pisan (el de Durotar entra en Los Baldíos): sin el área del sitio, gana el mapa en
    el que cae más hacia el centro."""
    best = None
    for ui, (c, x0, y0, x1, y1) in rects.items():
        if c == cont and x0 <= wx <= x1 and y0 <= wy <= y1:
            x, y = (y1 - wy) / (y1 - y0), (x1 - wx) / (x1 - x0)
            edge = max(abs(x - 0.5), abs(y - 0.5))
            if best is None or edge < best[0]:
                best = (edge, ui, x, y)
    return best and best[1:]


def pools(dump):
    """{"names": {clave: nombre}, "loot": {clave: [objetos]}, "zones": {uiMap: {clave: [(x, y)]}}}"""
    columns, data = read_dump(dump)

    def col(t, name):
        return columns[t].index(name)

    gt = "gameobject_template"
    entries = {}  # entrada -> (nombre, botín)
    for r in data[gt]:
        if int(r[col(gt, "type")]) == FISHINGHOLE:
            entries[int(r[col(gt, "entry")])] = (r[col(gt, "name")], int(r[col(gt, "data1")]))
    key_of = {}
    for e, (name, _) in sorted(entries.items()):
        key_of[e] = min(x for x, (n, _) in entries.items() if n == name)

    # El botín (con las referencias: mincountOrRef < 0)
    def loot_table(t):
        out = {}
        for r in data[t]:
            out.setdefault(int(r[col(t, "entry")]), []).append((int(r[col(t, "item")]), int(r[col(t, "mincountOrRef")])))
        return out
    lt, ref = loot_table("gameobject_loot_template"), loot_table("reference_loot_template")

    def items_of(rows, seen=()):
        out = set()
        for item, mc in rows:
            if mc < 0:
                if -mc not in seen:
                    out |= items_of(ref.get(-mc, []), seen + (-mc,))
            else:
                out.add(item)
        return out

    names, loot = {}, {}
    for e, (name, loot_id) in entries.items():
        k = key_of[e]
        names[k] = name
        loot.setdefault(k, set()).update(items_of(lt.get(loot_id, [])))

    rects = read_rects()
    go = "gameobject"
    zones = {}
    for r in data[go]:
        e = int(r[col(go, "id")])
        if e not in entries:
            continue
        cont, wx, wy = int(r[col(go, "map")]), float(r[col(go, "position_x")]), float(r[col(go, "position_y")])
        where = to_map(rects, cont, wx, wy)
        if where:
            ui, x, y = where
            zones.setdefault(ui, {}).setdefault(key_of[e], []).append((x, y))
    return {"names": names, "loot": {k: sorted(v) for k, v in loot.items()}, "zones": zones}


WATER_COLS, WATER_ROWS = 100, 66


def coast_water(path):
    """El agua de pesca aproximada de una zona, desde su mapa (public/maps/<uiMap>.webp de
    CraftersJournal-Services, el arte del juego): las casillas de agua (gris azulado, poco
    saturado) junto a tierra (naranja o marrón), sin las sueltas ni el marco de pergamino.
    Para la pesca de una zona sin bancos que den lo que cae (map-every-farm). [(x, y)] de 0 a 1."""
    from PIL import Image, ImageFilter  # (solo aquí: el resto del generador no lo necesita)

    im = Image.open(path).convert("RGB").filter(ImageFilter.BoxBlur(3))
    W, H = im.size
    cw, ch = W / WATER_COLS, H / WATER_ROWS
    water = [[False] * WATER_COLS for _ in range(WATER_ROWS)]
    land = [[False] * WATER_COLS for _ in range(WATER_ROWS)]
    for r in range(WATER_ROWS):
        for c in range(WATER_COLS):
            n = w = l = 0
            for yy in range(4):
                for xx in range(4):
                    pr, pg, pb = im.getpixel((int((c + (xx + .5) / 4) * cw), int((r + (yy + .5) / 4) * ch)))
                    n += 1
                    w += pr < 170 and pb >= 0.55 * pr and pg >= 0.75 * pr
                    l += pb < 0.5 * pr
            water[r][c], land[r][c] = w / n >= 0.6, l / n >= 0.5
    out = []
    for r in range(1, WATER_ROWS - 1):
        for c in range(1, WATER_COLS - 1):
            if not water[r][c]:
                continue
            wet = sum(water[r + dr][c + dc] for dr in (-1, 0, 1) for dc in (-1, 0, 1))
            shore = any(land[r + dr][c + dc] for dr in range(-2, 3) for dc in range(-2, 3)
                        if 0 <= r + dr < WATER_ROWS and 0 <= c + dc < WATER_COLS)
            x, y = (c + .5) / WATER_COLS, (r + .5) / WATER_ROWS
            if wet >= 5 and shore and 0.04 <= x <= 0.93 and 0.07 <= y <= 0.93:
                out.append((x, y))
    return out


def water_by_zone(maps_dir):
    """{uiMap: [(x, y)]} de los mapas de maps_dir que tienen agua de pesca."""
    out = {}
    for f in sorted(Path(maps_dir).glob("*.webp")):
        if f.stem.isdigit():
            pts = coast_water(f)
            if pts:
                out[int(f.stem)] = pts
    return out


def encode_points(points):
    """Como tools/gen_farm_spawns.py: 4 caracteres por sitio (x, y en milésimas, base 64)."""
    seen = sorted({(round(x * 1000), round(y * 1000)) for x, y in points})
    return "".join(B64[v // 64] + B64[v % 64] for p in seen for v in p), len(seen)


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    if len(sys.argv) < 2:
        sys.exit("Uso: python -I tools/gen_fishing_pools.py <ClassicDB_*.sql.gz> [carpeta de mapas .webp]")
    p = pools(sys.argv[1])
    maps = Path(sys.argv[2] if len(sys.argv) > 2 else ADDON.parent.parent / "CraftersJournal-Services" / "server" / "public" / "maps")
    water = water_by_zone(maps) if maps.is_dir() else {}
    used = sorted({k for z in p["zones"].values() for k in z})
    out = [
        "-- Generado por tools/gen_fishing_pools.py desde la base del mundo de VMaNGOS (GPL-2.0). No editar a mano.",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "",
        "-- names[banco] = nombre; loot[banco] = { objetos que da }; zones[mapa de zona][banco] = sitios",
        "-- (4 caracteres por sitio, como FarmSpawns: x e y en milésimas del mapa, en base 64)",
        "ES.Data.FishingPools = {",
        "  names = {",
    ]
    out += [f"    [{k}] = {lua_str(p['names'][k])}," for k in used]
    out += ["  },", "  loot = {"]
    out += [f"    [{k}] = {{ {', '.join(map(str, p['loot'][k]))} }}," for k in used if p["loot"].get(k)]
    out += ["  },", "  zones = {"]
    n_points = 0
    for ui in sorted(p["zones"]):
        out.append(f"    [{ui}] = {{")
        for k, pts in sorted(p["zones"][ui].items()):
            s, n = encode_points(pts)
            n_points += n
            out.append(f"      [{k}] = \"{s}\",")
        out.append("    },")
    out += ["  },",
            "  -- water[mapa de zona] = el agua de pesca aproximada (coast_water, del mapa de la zona):",
            "  -- para la pesca sin bancos que den lo que cae. Mismos 4 caracteres por sitio",
            "  water = {"]
    for ui in sorted(water):
        s, n = encode_points(water[ui])
        out.append(f"    [{ui}] = \"{s}\",")
    out += ["  },", "}", ""]
    DEST.write_text("\n".join(out), encoding="utf-8")
    print(f"{DEST}: {len(used)} bancos, {len(p['zones'])} zonas, {n_points} sitios; agua en {len(water)} zonas, "
          f"{DEST.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()

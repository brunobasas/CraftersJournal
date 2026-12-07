"""Genera Data/FarmSpawns.lua para Crafter's Journal desde QuestieDB (Forever).

Dónde salen los bichos y las vetas o hierbas que sueltan lo que se farmea: el mapa
grande de la vista de detalle de un spot de farmeo (FarmUI.lua) pinta un círculo por
cada grupo de sitios donde aparecen.

  * Lo que se farmea: los objetos de comercio (clase 7, tools/wago/Item_forever.csv)
    que sueltan criaturas o nodos de recolección.
  * FarmDrops, criaturas: las de npcDrops de QuestieDB, si son FARM_MAX_NPCS o menos (con
    más es botín del mundo: Copper Ore lo sueltan 782 criaturas y no dice dónde
    farmearlo). QuestieDB no tiene el botín de desollar ni el de la ropa (Linen
    Cloth...): esos objetos no llevan criaturas.
  * FarmSpawns, criaturas: todas las que se pueden atacar (sin bando amigo ni oficio de
    PNJ) y salen en alguna zona, suelten lo que suelten: el mapa pinta los bichos que
    el jugador mató allí (acts.mobs de sus sesiones, Farm.lua).
  * Nodos: los objetos del mundo de objectDrops que son vetas o hierbas (su nombre
    acaba en Vein / Deposit o es el de una hierba). Los cofres y cajas no.
  * Solo mapas de zona (UiMap tipo 3, tools/wago/UiMap_forever.csv): nada de mazmorras.
  * Los sitios de cada criatura o nodo en una zona se juntan en círculos (como mucho
    MAX_CIRCLES): x, y, radio, de 0 a 1 en el mapa de la zona.

Uso:  python tools/gen_farm_spawns.py
"""
import csv
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from questie import ITEM, NPC, all_ids, field, ids, load_store, row, seq, zone_tables  # noqa: E402

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
DEST = ADDON / "Data" / "FarmSpawns.lua"

TRADE_GOODS = 7
HERB_SUBCLASS = 9
FARM_MAX_NPCS = 40     # más criaturas que esto: botín del mundo, no se guarda
OBJECT = {"name": 1, "spawns": 4}
JOIN = 0.07            # dos sitios a menos de esto (en el mapa, de 0 a 1) van al mismo círculo
MAX_CIRCLES = 8        # círculos por criatura o nodo en una zona
MAX_CIRCLES_OTHER = 8  # los de los bichos que no sueltan objetos de comercio
MIN_R, MAX_R, PAD = 0.015, 0.2, 0.008
# Criaturas que no se pueden atacar: las que dan un servicio (vendedor, instructor,
# posadero, banquero, subastador, maestro de vuelo...) aunque no digan su bando
SERVICE_FLAGS = 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 | 1024 | 2048 | 4096 | 8192
JUNK_NAME = r"(Trigger|Bunny|\bDND\b|Dummy|Invisible|\(|Spirit Healer|Stalker$)"


def text(v):
    return v.decode("utf-8", "replace") if isinstance(v, bytes) else (v or "")


def circles(points, most=MAX_CIRCLES):
    """Sitios (x, y de 0 a 1) juntados en círculos (como mucho `most`): [(x, y, r)], los más
    poblados primero."""
    groups = []  # [sx, sy, n, puntos]
    for x, y in sorted(points):
        best = None
        for g in groups:
            cx, cy = g[0] / g[2], g[1] / g[2]
            d = math.hypot(x - cx, y - cy)
            if d <= JOIN and (best is None or d < best[0]):
                best = (d, g)
        if best:
            g = best[1]
            g[0] += x
            g[1] += y
            g[2] += 1
            g[3].append((x, y))
        else:
            groups.append([x, y, 1, [(x, y)]])
    # Con demasiados, se juntan los dos más cercanos hasta que quedan MAX_CIRCLES
    while len(groups) > most:
        best = None
        for i in range(len(groups)):
            for j in range(i + 1, len(groups)):
                a, b = groups[i], groups[j]
                d = math.hypot(a[0] / a[2] - b[0] / b[2], a[1] / a[2] - b[1] / b[2])
                if best is None or d < best[0]:
                    best = (d, i, j)
        _, i, j = best
        a, b = groups[i], groups[j]
        groups[i] = [a[0] + b[0], a[1] + b[1], a[2] + b[2], a[3] + b[3]]
        del groups[j]
    out = []
    for sx, sy, n, pts in sorted(groups, key=lambda g: -g[2]):
        cx, cy = sx / n, sy / n
        r = max(math.hypot(x - cx, y - cy) for x, y in pts) + PAD
        out.append((round(cx, 3), round(cy, 3), round(min(MAX_R, max(MIN_R, r)), 3)))
    return out


def main():
    print("Leyendo QuestieDB ...", file=sys.stderr)
    load_store()
    zt = zone_tables()
    area, area_o = zt.get("areaIdToUiMapId", {}), zt.get("areaIdToUiMapIdOverride", {})
    parent, parent_o = zt.get("subZoneToParentZone", {}), zt.get("subZoneToParentZoneOverride", {})

    zone_maps = set()
    with open(HERE / "wago" / "UiMap_forever.csv", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            if r["Type"] == "3":
                zone_maps.add(int(r["ID"]))

    def ui_map(a):
        m = area_o.get(a) or area.get(a)
        if not m:
            p = parent_o.get(a) or parent.get(a)
            m = p and (area_o.get(p) or area.get(p))
        return m if m in zone_maps else None

    classes = {}
    with open(HERE / "wago" / "Item_forever.csv", encoding="utf-8") as f:
        rd = csv.reader(f)
        next(rd)
        for r in rd:
            classes[int(r[0])] = (int(r[1]), int(r[2]))

    # Las hierbas por su nombre: un nodo que se llama como una hierba es de herborista
    herbs = set()
    goods = []
    for item_id in all_ids("Item"):
        cls = classes.get(item_id)
        if not cls or cls[0] != TRADE_GOODS:
            continue
        r = row("Item", item_id)
        if not r:
            continue
        goods.append((item_id, r))
        if cls[1] == HERB_SUBCLASS:
            herbs.add(text(field("Item", item_id, ITEM["name"], r)))

    node_cache = {}

    def is_node(obj_id):
        if obj_id not in node_cache:
            r = row("Object", obj_id)
            name = text(r and field("Object", obj_id, OBJECT["name"], r))
            node_cache[obj_id] = bool(name) and (re.search(r"(Vein|Deposit)$", name) is not None or name in herbs)
        return node_cache[obj_id]

    drops = {}  # objeto -> (criaturas, nodos)
    for item_id, r in goods:
        npcs = ids(field("Item", item_id, ITEM["npcDrops"], r))
        if len(npcs) > FARM_MAX_NPCS:
            npcs = []
        objs = [o for o in ids(field("Item", item_id, ITEM["objectDrops"], r)) if is_node(o)]
        if npcs or objs:
            drops[item_id] = (sorted(set(npcs)), sorted(set(objs)))

    def spawns_by_map(spawns):
        """{uiMap: [(x, y)]} de 0 a 1, solo zonas"""
        out = {}
        if isinstance(spawns, dict):
            pairs = spawns.items()
        else:
            pairs = enumerate(seq(spawns), 1)
        for a, pts in pairs:
            m = ui_map(int(a))
            if not m:
                continue
            for p in seq(pts):
                p = seq(p)
                if len(p) >= 2 and isinstance(p[0], (int, float)) and isinstance(p[1], (int, float)) \
                        and 0 <= p[0] <= 100 and 0 <= p[1] <= 100:
                    out.setdefault(m, []).append((p[0] / 100, p[1] / 100))
        return out

    # Las criaturas que se pueden atacar (sin bando amigo ni oficio de PNJ): el mapa de la
    # vista de detalle pinta los sitios de los bichos que el jugador ha matado allí, sean
    # los que sean (no solo los que sueltan objetos de comercio)
    hostile = set()
    for nid in all_ids("Npc"):
        r = row("Npc", nid)
        if not r:
            continue
        if field("Npc", nid, NPC["friendlyToFaction"], r):
            continue
        flags = field("Npc", nid, NPC["npcFlags"], r)
        if isinstance(flags, int) and flags & SERVICE_FLAGS:
            continue
        name = text(field("Npc", nid, NPC["name"], r))
        if not name or name.startswith("[") or re.search(JUNK_NAME, name):
            continue
        hostile.add(nid)

    # Dónde sale cada criatura y nodo: { uiMap: { id: entrada } }
    spawns = {"npc": {}, "obj": {}}
    found = {"npc": set(), "obj": set()}
    dropper = {x for n, _ in drops.values() for x in n}
    for kind in ("npc", "obj"):
        wanted = sorted({x for n, o in drops.values() for x in (n if kind == "npc" else o)}
                        | (hostile if kind == "npc" else set()))
        for eid in wanted:
            prefix = "Npc" if kind == "npc" else "Object"
            r = row(prefix, eid)
            if not r:
                continue
            name = text(field(prefix, eid, NPC["name"] if kind == "npc" else OBJECT["name"], r))
            where = spawns_by_map(field(prefix, eid, NPC["spawns"] if kind == "npc" else OBJECT["spawns"], r))
            if not name or not where:
                continue
            lo = hi = 0
            if kind == "npc":
                lo = field("Npc", eid, NPC["minLevel"], r)
                hi = field("Npc", eid, NPC["maxLevel"], r)
                lo = int(lo) if isinstance(lo, (int, float)) and lo > 0 else 0
                hi = int(hi) if isinstance(hi, (int, float)) and hi > 0 else lo
            most = MAX_CIRCLES if kind == "obj" or eid in dropper else MAX_CIRCLES_OTHER
            for m, pts in where.items():
                spawns[kind].setdefault(m, {})[eid] = (name, lo, hi, circles(pts, most))
            found[kind].add(eid)

    # Fuera de las listas lo que no sale en ninguna zona
    farm_drops = {}
    for item_id, (npcs, objs) in drops.items():
        npcs = [n for n in npcs if n in found["npc"]]
        objs = [o for o in objs if o in found["obj"]]
        if npcs or objs:
            farm_drops[item_id] = (npcs, objs)

    def lua_str(s):
        return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'

    def num(v):
        s = f"{v:.3f}".rstrip("0").rstrip(".")
        s = s[1:] if s.startswith("0.") else s  # (.5 en vez de 0.5: Lua lo lee igual)
        return s if s not in ("", "-0") else "0"

    out = [
        "-- Generado por tools/gen_farm_spawns.py desde QuestieDB (Forever). No editar a mano.",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "",
        "-- [objeto de comercio] = { npc = { criaturas que lo sueltan }, obj = { vetas o hierbas que lo dan } }",
        f"-- (sin el botín del mundo: objetos que sueltan más de {FARM_MAX_NPCS} criaturas)",
        "ES.Data.FarmDrops = {",
    ]
    for item_id, (npcs, objs) in sorted(farm_drops.items()):
        parts = []
        if npcs:
            parts.append("npc = { " + ", ".join(map(str, npcs)) + " }")
        if objs:
            parts.append("obj = { " + ", ".join(map(str, objs)) + " }")
        out.append(f"  [{item_id}] = {{ {', '.join(parts)} }},")
    out += ["}", "",
            "-- [mapa de zona] = { npc = { [criatura] = { nombre, nivel mínimo, nivel máximo, { x, y, r, x, y, r, ... } } },",
            "--   obj = { [nodo] = { nombre, 0, 0, { x, y, r, ... } } } } (x, y, r de 0 a 1 en el mapa de la zona: los",
            "--   círculos donde sale, el más poblado primero). Las criaturas son todas las que se pueden",
            "--   atacar, suelten o no objetos de comercio",
            "ES.Data.FarmSpawns = {"]
    n_circles = 0
    maps = sorted(set(spawns["npc"]) | set(spawns["obj"]))
    for m in maps:
        out.append(f"  [{m}] = {{")
        for kind in ("npc", "obj"):
            entries = spawns[kind].get(m)
            if not entries:
                continue
            out.append(f"    {kind} = {{")
            for eid, (name, lo, hi, circ) in sorted(entries.items()):
                n_circles += len(circ)
                flat = ", ".join(num(v) for c in circ for v in c)
                out.append(f"      [{eid}] = {{ {lua_str(name)}, {lo}, {hi}, {{ {flat} }} }},")
            out.append("    },")
        out.append("  },")
    out += ["}", ""]
    DEST.write_text("\n".join(out), encoding="utf-8")
    print(f"{DEST}: {len(farm_drops)} objetos, {len(maps)} zonas, {len(found['npc'])} criaturas "
          f"({len(found['npc'] & dropper)} sueltan objetos de comercio), "
          f"{len(found['obj'])} nodos, {n_circles} círculos, {DEST.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()

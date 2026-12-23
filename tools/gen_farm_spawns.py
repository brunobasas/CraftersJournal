"""Genera Data/FarmSpawns.lua para Crafter's Journal desde QuestieDB (Forever).

Dónde salen los bichos y las vetas o hierbas que sueltan lo que se farmea: el mapa
grande de la vista de detalle de un spot de farmeo (FarmUI.lua) pinta un pin en cada
sitio donde aparecen.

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
  * Los sitios exactos de cada criatura o nodo en una zona (un pin por sitio, como
    Wowhead): x, y en milésimas del mapa de la zona, 4 caracteres por sitio (encode_points).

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
DEST = ADDON / "CraftersJournal_Farming" / "Data" / "FarmSpawns.lua"  # (módulo de Farmeo, split-farming-module)

TRADE_GOODS = 7
HERB_SUBCLASS = 9
FARM_MAX_NPCS = 40     # más criaturas que esto: botín del mundo, no se guarda
OBJECT = {"name": 1, "spawns": 4}
# Criaturas que no se pueden atacar: las que dan un servicio (vendedor, instructor,
# posadero, banquero, subastador, maestro de vuelo...) aunque no digan su bando
SERVICE_FLAGS = 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 | 512 | 1024 | 2048 | 4096 | 8192
JUNK_NAME = r"(Trigger|Bunny|\bDND\b|Dummy|Invisible|\(|Spirit Healer|Stalker$)"


def text(v):
    return v.decode("utf-8", "replace") if isinstance(v, bytes) else (v or "")


# Cada sitio en 4 caracteres: x e y en milésimas del mapa (0-1000), cada una en 2 dígitos
# de base 64 (FarmData.lua los lee con el mismo alfabeto)
B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"


def encode_points(points):
    """Sitios (x, y de 0 a 1) en una cadena de 4 caracteres por sitio, sin repetidos al
    redondear a milésimas, de izquierda a derecha. Y cuántos son."""
    seen = sorted({(round(x * 1000), round(y * 1000)) for x, y in points})
    out = []
    for x, y in seen:
        for v in (x, y):
            out.append(B64[v // 64] + B64[v % 64])
    return "".join(out), len(seen)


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

    # Los nodos de hierba por su nombre: QuestieDB no dice de qué nodo sale alguna hierba
    # (Blindweed, 8839, no trae objectDrops): sale del nodo que se llama igual (map-every-farm)
    herb_nodes = {}
    for obj_id in all_ids("Object"):
        r = row("Object", obj_id)
        name = text(r and field("Object", obj_id, OBJECT["name"], r))
        if name in herbs:
            herb_nodes.setdefault(name, []).append(obj_id)

    drops = {}  # objeto -> (criaturas, nodos)
    for item_id, r in goods:
        npcs = ids(field("Item", item_id, ITEM["npcDrops"], r))
        if len(npcs) > FARM_MAX_NPCS:
            npcs = []
        objs = [o for o in ids(field("Item", item_id, ITEM["objectDrops"], r)) if is_node(o)]
        if not objs and classes.get(item_id, (0, 0))[1] == HERB_SUBCLASS:
            objs = herb_nodes.get(text(field("Item", item_id, ITEM["name"], r)), [])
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
            for m, pts in where.items():
                spawns[kind].setdefault(m, {})[eid] = (name, lo, hi, encode_points(pts))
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
            "-- [mapa de zona] = { npc = { [criatura] = { nombre, nivel mínimo, nivel máximo, sitios } },",
            "--   obj = { [nodo] = { nombre, 0, 0, sitios } } }. sitios: los sitios exactos, 4 caracteres",
            "--   por sitio: x e y en milésimas del mapa de la zona, cada una en 2 dígitos de base 64",
            "--   (" + B64 + "). Las criaturas son todas las que se pueden",
            "--   atacar, suelten o no objetos de comercio",
            "ES.Data.FarmSpawns = {"]
    n_points = 0
    maps = sorted(set(spawns["npc"]) | set(spawns["obj"]))
    for m in maps:
        out.append(f"  [{m}] = {{")
        for kind in ("npc", "obj"):
            entries = spawns[kind].get(m)
            if not entries:
                continue
            out.append(f"    {kind} = {{")
            for eid, (name, lo, hi, (pts, n)) in sorted(entries.items()):
                n_points += n
                out.append(f"      [{eid}] = {{ {lua_str(name)}, {lo}, {hi}, \"{pts}\" }},")
            out.append("    },")
        out.append("  },")
    out += ["}", ""]
    DEST.write_text("\n".join(out), encoding="utf-8")
    print(f"{DEST}: {len(farm_drops)} objetos, {len(maps)} zonas, {len(found['npc'])} criaturas "
          f"({len(found['npc'] & dropper)} sueltan objetos de comercio), "
          f"{len(found['obj'])} nodos, {n_points} sitios, {DEST.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()

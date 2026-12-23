"""Genera Data/Dungeons.lua para Crafter's Journal desde QuestieDB (Forever) (farm-dungeons).

Las mazmorras y bandas por su instanceID (el 8.º valor de GetInstanceInfo, el mismo que usa
Farm.lua para el tramo: mapID = -instanceID): su nombre en inglés y la entrada, el uiMapID de la
zona de fuera y x, y de 0 a 1 en ese mapa (la primera entrada de QuestieDB, ya en coordenadas de
Forever). La ficha de un spot de mazmorra pinta ese mapa con la puerta: Forever no tiene mapas de
mazmorra.

  * instanceID -> zona de la mazmorra: support/Forever/Zones/instanceIdToAreaId.lua (con los
    nombres de src/corrections/enum/zones.lua).
  * zona de la mazmorra -> nombre y entradas: support/Forever/Zones/dungeons.lua.
  * zona de fuera -> uiMapID: areaIdToUiMapId (tools/questie.py).

También escribe el mismo dato en JSON para la web, si está CraftersJournal-Services junto al
repositorio: server/src/data/dungeons.json = {"<instanceID>": {"name", "map", "x", "y"}}.

Uso:  python tools/gen_dungeons.py
"""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from questie import ZONES, zone_tables  # noqa: E402

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
DEST = ADDON / "CraftersJournal_Farming" / "Data" / "Dungeons.lua"  # (módulo de Farmeo, split-farming-module)
WEB = ADDON.parent.parent / "CraftersJournal-Services" / "server" / "src" / "data" / "dungeons.json"
ENUM = ZONES.parents[2] / "src" / "corrections" / "enum" / "zones.lua"


def main():
    enum = {k: int(v) for k, v in re.findall(r"^\s*(\w+)\s*=\s*(\d+)\s*,", ENUM.read_text(encoding="utf-8"), re.M)}
    inst = {}
    for iid, ref in re.findall(r"\[(\d+)\]\s*=\s*([\w.]+|\d+)\s*,", (ZONES / "instanceIdToAreaId.lua").read_text(encoding="utf-8")):
        area = int(ref) if ref.isdigit() else enum.get(ref.rsplit(".", 1)[-1])
        if area:
            inst[int(iid)] = area

    dungeons = {}
    pat = re.compile(r"\[(\d+)\]\s*=\s*\{\s*\"([^\"]*)\"\s*,\s*(?:\{[^}]*\}|nil)\s*,\s*\d+\s*,\s*\{\s*\{\s*(\d+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*\}")
    for m in pat.finditer((ZONES / "dungeons.lua").read_text(encoding="utf-8")):
        dungeons[int(m.group(1))] = (m.group(2), int(m.group(3)), float(m.group(4)), float(m.group(5)))

    zt = zone_tables()
    area_map = {**zt.get("areaIdToUiMapId", {}), **zt.get("areaIdToUiMapIdOverride", {})}
    out = {}
    for iid, area in sorted(inst.items()):
        d = dungeons.get(area)
        ui = d and area_map.get(d[1])
        if not (d and ui and ui > 0):
            continue
        out[iid] = {"name": d[0], "map": ui, "x": round(d[2] / 100, 3), "y": round(d[3] / 100, 3)}

    lines = [
        "local _, ES = ...",
        "",
        "-- Generado por tools/gen_dungeons.py desde QuestieDB: no editar a mano.",
        "-- Mazmorras y bandas por instanceID (farm-dungeons): nombre en inglés (el del juego sale de",
        "-- GetRealZoneText) y la entrada: uiMapID de la zona de fuera y x, y de 0 a 1",
        "",
        "ES.Data = ES.Data or {}",
        "ES.Data.Dungeons = {",
    ]
    for iid, d in out.items():
        name = d["name"].replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'  [{iid}] = {{ name = "{name}", map = {d["map"]}, x = {d["x"]}, y = {d["y"]} }},')
    lines.append("}")
    DEST.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"{DEST.relative_to(ADDON)}: {len(out)} mazmorras", file=sys.stderr)
    if WEB.parent.exists():
        WEB.write_text(json.dumps({str(k): v for k, v in out.items()}, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
        print(f"{WEB}: {len(out)} mazmorras", file=sys.stderr)


if __name__ == "__main__":
    main()

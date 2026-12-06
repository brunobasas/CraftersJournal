"""Genera tools/tests/maps.lua: dónde está cada mapa de zona en su continente, para que las
pruebas midan yardas como el juego (C_Map.GetWorldPosFromMapPos), sin el juego.

Solo para las pruebas (el addon usa C_Map). Sale de las tablas de wago.tools, guardadas en
tools/wago: las de Classic Era y, encima, las del cliente de Forever, que solo traen los
mapas que Forever añade (Mount Hyjal, Zephras Isle...) o mueve (Stormwind, Mulgore,
Redridge, Eastern Plaguelands). Lo de Forever gana: las posiciones de los PNJ son de Forever.
  UiMapAssignment_era.csv      https://wago.tools/db2/UiMapAssignment/csv?branch=wow_classic_era
  UiMap_era.csv                https://wago.tools/db2/UiMap/csv?branch=wow_classic_era
  UiMapAssignment_forever.csv  https://wago.tools/db2/UiMapAssignment/csv?build=1.60.1.70862
  UiMap_forever.csv            https://wago.tools/db2/UiMap/csv?build=1.60.1.70862

Cada fila de UiMapAssignment que cubre el mapa entero (UiMin 0,0 - UiMax 1,1) da su
rectángulo en el mundo: X de Region_0 a Region_3 (norte), Y de Region_1 a Region_4 (oeste),
y el continente (MapID: 0 Reinos del Este, 1 Kalimdor). En el mapa, x (0-1) va de oeste a
este (Y del mundo baja) e y (0-1) de norte a sur (X del mundo baja).

Uso:  python tools/gen_map_rects.py
"""
import csv
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
WAGO = TOOLS / "wago"
OUT = TOOLS / "tests" / "maps.lua"


def read_rects(path):
    rects = {}
    with open(path, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            whole = float(r["UiMin_0"]) == 0 and float(r["UiMin_1"]) == 0 \
                and float(r["UiMax_0"]) == 1 and float(r["UiMax_1"]) == 1
            ui = int(r["UiMapID"])
            if not whole or ui in rects:
                continue
            x0, y0 = float(r["Region_0"]), float(r["Region_1"])
            x1, y1 = float(r["Region_3"]), float(r["Region_4"])
            if x1 <= x0 or y1 <= y0:
                continue
            rects[ui] = (int(r["MapID"]), x0, y0, x1, y1)
    return rects


def main():
    names = {}
    for name in ("UiMap_era.csv", "UiMap_forever.csv"):
        with open(WAGO / name, encoding="utf-8") as f:
            for r in csv.DictReader(f):
                names[int(r["ID"])] = r["Name_lang"]
    rects = read_rects(WAGO / "UiMapAssignment_era.csv")
    rects.update(read_rects(WAGO / "UiMapAssignment_forever.csv"))
    lines = [
        "-- Generado por tools/gen_map_rects.py desde wago.tools (Classic Era y Forever): no editar a mano.",
        "-- MAP_RECTS[uiMapID] = { continente, X mín, Y mín, X máx, Y máx } (yardas del mundo)",
        "MAP_RECTS = {",
    ]
    for ui in sorted(rects):
        inst, x0, y0, x1, y1 = rects[ui]
        lines.append(f"  [{ui}] = {{ {inst}, {x0:.1f}, {y0:.1f}, {x1:.1f}, {y1:.1f} }}, -- {names.get(ui, '?')}")
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{OUT}: {len(rects)} mapas")


if __name__ == "__main__":
    main()

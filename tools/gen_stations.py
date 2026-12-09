"""Genera Data/Stations.lua: las recetas que piden una estación que no hay en la ciudad.

Lee tools/wago/SpellCastingRequirements_forever.csv (RequiresSpellFocus: el foco que
pide cada hechizo). Las rutas no usan estas recetas (openspec route-crafting-stations,
opción (a) elegida por Bruno el 8 dic 2026): ni como paso ni como material intermedio.
  - campamento: estaciones nuevas de Forever que se fabrican y se ponen junto a una
    hoguera (Fermenter, Tanning Rack, Spinning Wheel, Loom...). Comentario en CurseForge:
    la ruta mandó hacer Viridian Dye en Felwood sin decir que pide el Fermenter
  - fija: solo existe en un sitio (Black Anvil de Blackrock Depths, Moonwell...)
Las de ciudad (yunque 1, forja 3, fuego 4) sí se usan: están junto a los instructores
y el cocinero hace su hoguera.

Uso:  python tools/gen_stations.py
"""
import csv
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ADDON = TOOLS.parent

# Foco -> (tipo, nombre). Los de campamento, emparejados por profesión y nivel con los
# objetos que los ponen (ItemSparse: Fermenter 279970...); los marcados con «?» están
# por confirmar en el juego (ver design.md del cambio)
FOCI = {
    2248: ("camp", "Fermenter"),
    2249: ("camp", "Tanning Rack"),
    2250: ("camp", "Spinning Wheel"),
    2264: ("camp", "Sewing Machine"),
    2265: ("camp", "Loom"),
    2261: ("camp", "Master Forge"),
    2257: ("camp", "Iron Oven?"),
    2266: ("camp", "Arcane Forge"),
    2267: ("camp", "Anarchist's Workbench?"),
    663: ("camp", "Alchemy Laboratory?"),
    2259: ("camp", "Molten Foundry"),
    623: ("fixed", "Black Anvil"),
    543: ("fixed", "Black Forge"),
    883: ("fixed", "Moonwell"),
    1362: ("fixed", "Icebane?"),
    2230: ("fixed", "Scarlet (Tailoring)?"),
    2231: ("fixed", "Scarlet (Leatherworking)?"),
    2232: ("fixed", "Scarlet (Blacksmithing)?"),
}
CITY = {1, 3, 4}  # yunque, forja, fuego


def main():
    spells = {}
    unknown = set()
    with open(TOOLS / "wago" / "SpellCastingRequirements_forever.csv", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            focus = int(r["RequiresSpellFocus"] or 0)
            if focus in FOCI:
                spells[int(r["SpellID"])] = focus
            elif focus and focus not in CITY:
                unknown.add(focus)
    # Un foco nuevo (parche de Forever) tiene que clasificarse a mano: mejor fallar
    assert not unknown, f"focos sin clasificar en FOCI: {sorted(unknown)}"
    out = [
        "local _, ES = ...",
        "",
        "-- Generado por tools/gen_stations.py: no editar a mano.",
        "-- Recetas que piden una estación que no está en la ciudad (de campamento de Forever",
        "-- o de un sitio fijo): las rutas no las usan (Planner.NeedsStation)",
        "ES.Data = ES.Data or {}",
        "",
        "-- [foco] = { tipo (\"camp\" o \"fixed\"), nombre }",
        "ES.Data.StationFoci = {",
    ]
    for focus in sorted(FOCI):
        kind, name = FOCI[focus]
        out.append(f'  [{focus}] = {{ "{kind}", "{name}" }},')
    out += ["}", "", "-- [hechizo de la receta] = foco", "ES.Data.StationRecipes = {"]
    for sid in sorted(spells):
        out.append(f"  [{sid}] = {spells[sid]},")
    out += ["}", ""]
    (ADDON / "Data" / "Stations.lua").write_text("\n".join(out), encoding="utf-8", newline="\n")
    print(f"Data/Stations.lua: {len(spells)} recetas, {len(FOCI)} focos")


if __name__ == "__main__":
    main()

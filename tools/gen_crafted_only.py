"""Los objetos que solo se fabrican (farm-only-own-loot): lo que sale de una receta de Herrería,
Peletería, Sastrería, Ingeniería o Encantamiento y no consta que caiga de nada.

El addon ya no cuenta en Farmeo lo que fabricas con el contador en marcha («You create»), pero
una sesión de una versión antigua o tocada a mano podría traerlo. El panel de admin del servidor
avisa cuando una sesión trae alguno de estos objetos (CraftersJournal-Services,
server/src/data/crafted-only.json).

Fuera quedan, para no avisar de más: Alquimia, Cocina y Primeros auxilios (los bichos sueltan
pociones, comida y vendas) y Minería (algunos sueltan barras); y todo lo que Data/Sources.lua da
como botín (d, w), dentro de cofres (o) o de vendedor (v), lo que se recolecta (GatheredBy) y lo
que trae alguna caja (Data/Containers.lua).

Uso:  python -I tools/gen_crafted_only.py --services <CraftersJournal-Services>
"""
import argparse
import json
from pathlib import Path

from lupa import lua51

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
PROFESSIONS = ["Blacksmithing", "Leatherworking", "Tailoring", "Engineering", "Enchanting"]
OTHERS = ["Alchemy", "Cooking", "FirstAid", "Mining"]


def load():
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    ES = lua.eval("{}")
    run = lua.eval("function(src, name, ES) assert(loadstring(src, '@' .. name))('CraftersJournal', ES) end")
    for name in PROFESSIONS + OTHERS + ["Sources", "Containers"]:
        # (Containers.lua está en el módulo de Farmeo, split-farming-module)
        where = ADDON / "CraftersJournal_Farming" if name == "Containers" else ADDON
        run((where / "Data" / f"{name}.lua").read_text(encoding="utf-8"), name, ES)
    return ES.Data


def crafted_only(data):
    products = set()
    for prof in PROFESSIONS:
        for _, r in data[prof].recipes.items():
            if r.out and r.out[1]:
                products.add(int(r.out[1]))
    # Lo que sale también de otra profesión de las que no se miran (barras, pociones...)
    for prof in OTHERS:
        for _, r in data[prof].recipes.items():
            if r.out and r.out[1]:
                products.discard(int(r.out[1]))
    sources = data.ItemSources or {}
    gathered = data.GatheredBy or {}
    for item_id in list(products):
        s = sources[item_id]
        if s is not None and (s.d or s.w or s.o or s.v):
            products.discard(item_id)
        elif gathered[item_id] is not None:
            products.discard(item_id)
    for _, box in (data.Containers or {}).items():
        for item_id in (box.i or {}).keys():
            products.discard(int(item_id))
    return sorted(products)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--services", required=True, help="carpeta de CraftersJournal-Services")
    args = ap.parse_args()
    items = crafted_only(load())
    dest = Path(args.services) / "server" / "src" / "data" / "crafted-only.json"
    dest.write_text(json.dumps({
        "source": "tools/gen_crafted_only.py (CraftersJournal): recetas de Herrería, Peletería, Sastrería, "
                  "Ingeniería y Encantamiento sin otra fuente conocida",
        "items": items,
    }, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(items)} objetos que solo se fabrican -> {dest}")


if __name__ == "__main__":
    main()

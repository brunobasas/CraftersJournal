"""Genera Data/Containers.lua: lo que traen de media los objetos que se abren (Mithril Bound Trunk,
almejas, cajas de pesca...), para que en la pestaña Farmeo valgan lo que traen dentro y no 0
(container-contents-value). Con --services escribe lo mismo para la web
(CraftersJournal-Services/server/src/data/containers.json), que lo valora igual.

Fuentes:
  * La base del mundo de CMaNGOS (classic-db, GPL-2.0, https://github.com/cmangos/classic-db,
    Full_DB/ClassicDB_*.sql.gz), la misma que usan tools/extract_cmangos.py y
    tools/gen_fishing_pools.py: item_loot_template (con sus referencias, reference_loot_template)
    y el dinero de item_template (minMoneyLoot/maxMoneyLoot). Lo que se espera de cada objeto:
      - sin grupo: probabilidad × cantidad media (min+max)/2;
      - en un grupo sale uno solo: los de probabilidad 0 se reparten lo que dejan los demás;
      - una referencia (mincountOrRef < 0) vale lo esperado de su tabla, maxcount veces.
    Sin las de misión (probabilidad negativa) ni lo que no llega a 0,001 por caja.
  * Las cajas que solo tiene Forever, de EG Link (github.com/JIVESCORP/eg-link-output-wowf,
    data/wowf/<build>/loot.json, CC BY 4.0: «Data from Efficient Games (https://efficient.games),
    licensed under CC BY 4.0»): las fuentes `item:<id>` con al menos EG_MIN_WINDOWS cajas
    abiertas (sumando todas las versiones): cantidad / cajas.
Fuera: las que llevan cerradura (lockid): sin abrirlas valen lo que den por ellas. Salvo las «Junkbox» de robar
bolsillos (farm-addon-data-as-is, sesión 2436): solo las roba un pícaro, que las abre él mismo.

Uso:  python -I tools/gen_containers.py <ClassicDB_*.sql.gz> [carpeta con loot-*.json de EG Link]
          [--services <CraftersJournal-Services>]
"""
import glob
import gzip
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
DEST = ADDON / "CraftersJournal_Farming" / "Data" / "Containers.lua"  # (módulo de Farmeo, split-farming-module)
TABLES = ("item_loot_template", "reference_loot_template", "item_template")
MIN_EXPECTED = 0.001
EG_MIN_WINDOWS = 10


def tuples(values):
    """Filas de un INSERT ... VALUES (...),(...): respeta comillas y escapes."""
    out, row, field, quoted, depth, i, n = [], [], [], False, 0, 0, len(values)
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
        elif c == "(" and not depth:
            depth, row, field = 1, [], []
        elif c == ")" and depth:
            row.append("".join(field))
            out.append(row)
            depth, field = 0, []
        elif c == "," and depth:
            row.append("".join(field))
            field = []
        elif depth:
            field.append(c)
        i += 1
    return out


def read_dump(path):
    cols, rows, cur = {t: [] for t in TABLES}, {t: [] for t in TABLES}, None
    with gzip.open(path, "rt", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = re.match(r"CREATE TABLE `(\w+)`", line)
            if m:
                cur = m.group(1)
                continue
            if cur in cols and line.strip().startswith("`") and not rows[cur]:
                cols[cur].append(line.strip().split("`")[1])
            if line.startswith("INSERT INTO `"):
                table = line.split("`")[1]
                if table in rows:
                    rows[table].extend(tuples(line[line.index("VALUES") + 6:]))
    return cols, rows


def loot_table(rows):
    out = {}
    for r in rows:
        entry, item, chance, group, mn, mx = int(r[0]), int(r[1]), float(r[2]), int(r[3]), int(r[4]), int(r[5])
        out.setdefault(entry, []).append((item, chance, group, mn, mx))
    return out


def expect(entries, refs, mult, acc, depth=0):
    if depth > 5:
        return
    groups = {}
    for row in entries:
        item, chance, group, mn, mx = row
        if chance < 0:
            continue  # (de misión)
        if group:
            groups.setdefault(group, []).append(row)
        elif mn < 0:
            for _ in range(mx or 1):
                expect(refs.get(-mn, []), refs, mult * chance / 100, acc, depth + 1)
        else:
            acc[item] = acc.get(item, 0) + mult * chance / 100 * (mn + mx) / 2
    for rows in groups.values():
        explicit = sum(r[1] for r in rows if r[1] > 0)
        zero = [r for r in rows if r[1] == 0]
        rest = max(0.0, 100 - explicit) / len(zero) if zero else 0
        for item, chance, group, mn, mx in rows:
            p = (chance if chance > 0 else rest) / 100
            if mn < 0:
                # Una referencia dentro de un grupo tira solo ese grupo de la tabla referenciada (las cajas de
                # chatarra: el grupo 1, al 0,1 %, son las armas épicas; el 4, siempre, los venenos). Tirarla
                # entera daba a la Heavy Junkbox 2.581 oros de media por la Teebu's Blazing Longsword (QA 12-19).
                ref = refs.get(-mn, [])
                same = [r for r in ref if r[2] == group]
                for _ in range(mx or 1):
                    expect(same or ref, refs, mult * p, acc, depth + 1)
            else:
                acc[item] = acc.get(item, 0) + mult * p * (mn + mx) / 2


def from_cmangos(path):
    cols, rows = read_dump(path)
    ic = {c.lower(): i for i, c in enumerate(cols["item_template"])}
    meta = {}
    for r in rows["item_template"]:
        meta[int(r[0])] = {
            "name": r[ic["name"]],
            "lock": int(r[ic["lockid"]]),
            "money": (int(r[ic["minmoneyloot"]]) + int(r[ic["maxmoneyloot"]])) / 2,
        }
    items, refs = loot_table(rows["item_loot_template"]), loot_table(rows["reference_loot_template"])
    out = {}
    for entry, lst in items.items():
        m = meta.get(entry)
        if not m or (m["lock"] and not m["name"].endswith("Junkbox")):
            continue
        acc = {}
        expect(lst, refs, 1, acc)
        acc = {k: round(v, 3) for k, v in acc.items() if v >= MIN_EXPECTED and k != entry}
        if acc or m["money"] > 0:
            out[entry] = {"name": m["name"], "money": round(m["money"]), "items": acc}
    return out


def from_eg(folder):
    agg = {}
    for f in sorted(glob.glob(str(Path(folder) / "loot-*.json"))):
        try:
            data = json.load(open(f, encoding="utf-8"))
        except ValueError:
            continue
        for key, s in (data.get("sources") or {}).items():
            base = key.split("|")[0]
            if not base.startswith("item:") or "|" in key:
                continue
            a = agg.setdefault(int(base[5:]), {"windows": 0, "items": {}, "copper": 0})
            a["windows"] += s.get("windows", 0)
            a["copper"] += s.get("copper", 0)
            for it, v in (s.get("items") or {}).items():
                a["items"][int(it)] = a["items"].get(int(it), 0) + v.get("quantity", 0)
    out = {}
    for entry, a in agg.items():
        w = a["windows"]
        if w < EG_MIN_WINDOWS:
            continue
        acc = {k: round(n / w, 3) for k, n in a["items"].items() if n / w >= MIN_EXPECTED and k != entry}
        out[entry] = {"name": None, "money": round(a["copper"] / w), "items": acc, "eg": w}
    return out


def lua_name(name):
    return (name or "").replace("\n", " ")


def write_lua(boxes):
    lines = [
        "-- Generado por tools/gen_containers.py (CMaNGOS classic-db, GPL-2.0; y las cajas que solo tiene Forever,",
        "-- de EG Link: Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0). No editar a mano.",
        "-- Lo que trae de media cada objeto que se abre (container-contents-value): m = cobre, i = { [objeto] = cantidad }.",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "ES.Data.Containers = {",
    ]
    for entry in sorted(boxes):
        b = boxes[entry]
        items = ", ".join(f"[{k}] = {v:g}" for k, v in sorted(b["items"].items()))
        note = lua_name(b["name"]) or ("EG Link, %d abiertas" % b.get("eg", 0))
        lines.append(f"  [{entry}] = {{ m = {b['money']}, i = {{ {items} }} }}, -- {note}")
    lines.append("}")
    DEST.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_json(boxes, services):
    dest = Path(services) / "server" / "src" / "data" / "containers.json"
    data = {
        "source": "CMaNGOS classic-db (GPL-2.0); Forever-only containers: Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0",
        "containers": {
            str(e): {"money": b["money"], "items": [[k, v] for k, v in sorted(b["items"].items(), key=lambda x: (-x[1], x[0]))]}
            for e, b in sorted(boxes.items())
        },
    }
    dest.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")


def main(argv):
    args, services = [], None
    i = 0
    while i < len(argv):
        if argv[i] == "--services":
            services = argv[i + 1]
            i += 2
            continue
        args.append(argv[i])
        i += 1
    if not args:
        print(__doc__)
        return 2
    boxes = from_cmangos(args[0])
    if len(args) > 1:
        for entry, b in from_eg(args[1]).items():
            boxes.setdefault(entry, b)
    write_lua(boxes)
    if services:
        write_json(boxes, services)
    print(f"{len(boxes)} contenedores -> {DEST}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

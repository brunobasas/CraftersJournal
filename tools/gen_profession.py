"""Genera Data/<Profesion>.lua para Crafter's Journal desde sus fuentes originales:

  tools/wago/     tablas del cliente de WoW Forever (wago.tools, ver filter_wago.py):
                  recetas, umbrales, nombres, materiales, lo que fabrican, pergaminos,
                  herramientas, precios de vendedor y tipo de cada objeto
  tools/cmangos/  instructores de Classic (CMaNGOS classic-db, ver extract_cmangos.py):
                  precio y nivel de cada receta en el instructor, rangos e instructores
  QuestieDB       qué objetos vende algún PNJ (para saber qué materiales son de vendedor)

Uso:  python gen_profession.py [Leatherworking]
"""
import csv
import os
import re
import sys
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
WAGO = HERE / "wago"
CMANGOS = HERE / "cmangos" / "trainer_spells.csv"

sys.path.insert(0, str(HERE))
import questie  # noqa: E402

SKILL_LINES = {"Leatherworking": 165, "Enchanting": 333, "Tailoring": 197, "Blacksmithing": 164, "Alchemy": 171,
               "Engineering": 202, "Cooking": 185, "FirstAid": 129, "Poisons": 40}

# Líneas cuyo tope no va por rangos sino por el nivel del personaje: tope = nivel x
# LEVEL_CAP_PER_LEVEL (Venenos: SKILL_RANGE_LEVEL en CMaNGOS, ObjectMgr.cpp GetSkillRangeType
# y Unit.h GetSkillMaxForLevel = nivel * 5). Sin rangos ni instructor de profesión: las
# recetas las enseña el instructor de clase, y cada una pide un nivel de personaje
# (reqlevel de CMaNGOS, `lvl` en los datos). minLevel = nivel de la misión que da la
# profesión (CMaNGOS quest_template: Klaven's Tower 2359 y Hinott's Assistance 2480,
# MinLevel 20, solo pícaro). En Forever, sin comprobar en el juego
LEVEL_CAPPED = {40: {"perLevel": 5, "minLevel": 20}}
# Instructores de clase que enseñan una línea (subtítulo en QuestieDB). Enseñan todas
# sus recetas: máscara de los cuatro tramos (WP.RankBit), para que la flecha lleve a ellos
TRAINER_CLASS = {"Poisons": {"Rogue Trainer"}}
# Clase de SkillLineAbility.ClassMask (bit de la clase) -> UnitClass. En las profesiones es 0
CLASS_MASKS = {1: "WARRIOR", 2: "PALADIN", 4: "HUNTER", 8: "ROGUE", 16: "PRIEST", 64: "SHAMAN", 128: "MAGE",
               256: "WARLOCK", 1024: "DRUID"}

# Rangos que no da el instructor en las secundarias (CMaNGOS solo trae hasta
# Oficial): Experto = libro del vendedor (1 oro), Artesano = misión (gratis)
# Nivel de personaje: el libro no pide (cliente de Forever: RequiredLevel 0 en 16072 y
# 16084; un jugador aprendió Experto de Cocina a nivel 33). Artesano, el de su misión:
# Clamlette Surprise (6610) y Triage (6622/6624) piden 35 (QuestieDB)
EXTRA_RANKS = {
    185: [(225, 10000, 125, 0), (300, 0, 225, 35)],  # Expert Cookbook; misión de Artesano
    129: [(225, 10000, 125, 0), (300, 0, 225, 35)],  # Expert First Aid - Under Wraps; misión "Triage"
}
RANK_CAP = {1: 75, 2: 150, 3: 225, 4: 300}  # paso de rango -> tope de habilidad

# Materiales de vendedor que QuestieDB no conoce (Mote of Magic es nuevo de Forever)
EXTRA_VENDOR = {247786, 6217, 5956, 6219}  # + Copper Rod, Blacksmith Hammer, Arclight Spanner

# Conversión de esencias de encantamiento (clic derecho): 3 menores <-> 1 mayor
ESSENCES = [(10938, 10939), (10998, 11082), (11134, 11135), (11174, 11175), (16202, 16203)]

# Herramientas (categoría de tótem -> objeto) y su familia. Dentro de una
# familia uno superior sirve para lo inferior (bastones rúnicos de Encantamiento).
TOOL_ITEMS = {373: 6218, 374: 6339, 375: 11130, 376: 11145, 377: 16207,
              162: 5956,   # Blacksmith Hammer (Herrería)
              12: 9149,    # Philosopher's Stone (transmutaciones de Alquimia)
              14: 6219,    # Arclight Spanner (Ingeniería)
              15: 10498}   # Gyromatic Micro-Adjustor (Ingeniería, se fabrica)
TOOL_FAMILY = {373: "rod", 374: "rod", 375: "rod", 376: "rod", 377: "rod", 162: "hammer", 12: "stone",
               14: "spanner", 15: "adjustor"}

# Estaciones (SpellCastingRequirements.RequiresSpellFocus) que pone un objeto que pide nivel
# de profesión: la receta no se puede fabricar hasta ese nivel, aunque se aprenda antes.
# Sewing Machine: Blue Suede Hat (280) y muchas de Peletería de 285-300 la piden, y la
# máquina pide Peletería 300 para ponerla (Discord: «la guía me manda hacer Blue Suede Hat
# de 290 a 300 y pide una máquina de coser que solo se pone a 300»). Las de la ciudad
# (yunque, forja) no van aquí: no piden nivel
STATION_ITEMS = {2264: 279945}  # Sewing Machine

# Materiales que se recolectan: (clase, subclase) de objeto -> profesión de recolección
# Bienes comerciales (7): 6 cuero -> Desuello (393), 7 metal y piedra -> Minería (186), 9 hierba -> Herboristería (182)
GATHER_SUBCLASS = {(7, 6): 393, (7, 7): 186, (7, 9): 182}
# Excepciones a la regla por tipo de objeto:
#  - cueros que se desuellan aunque alguna receta también los fabrique (Light Leather
#    sale también de Ruined Leather Scraps)
#  - Deeprock Salt: el juego la clasifica como "cuero", pero sale minando
ALSO_GATHERED = {2318: 393, 2319: 393, 4234: 393, 4304: 393, 8170: 393, 8150: 186}

ALL_PROFS = list(SKILL_LINES)

# Minería: no es una profesión del addon (sin página ni ruta). Solo se genera su
# fundición (Data/Mining.lua) para que la ruta de otra profesión pueda fundir el
# mineral en vez de comprar las barras, si el personaje sabe la receta
MINING_LINE = 186

# Instructores (QuestieDB). En Forever cada rango tiene sus instructores, y su
# subtítulo dice el rango SIGUIENTE al que enseña (comprobado con las guías de
# Mobalytics: 61 de 61): "Journeyman Tailor" enseña Aprendiz, "Expert" Oficial,
# "Artisan" Experto (Georgio Bolero) y "Master" Artesano. Los nuevos de Forever con
# subtítulo genérico ("Tailor", "Tailoring Trainer") enseñan Aprendiz y Oficial
# (los de la isla Zephras); las excepciones documentadas, en tools/forever/trainer_overrides.csv.
TRAINER_NOUN = {"Alchemy": "Alchemist", "Blacksmithing": "Blacksmith", "Enchanting": "Enchanter",
                "Engineering": "Engineer", "Leatherworking": "Leatherworker", "Tailoring": "Tailor"}
TRAINER_SECONDARY = {"Cooking": {"Cooking Trainer", "Cook", "Superior Cook"},
                     "FirstAid": {"First Aid Trainer", "Physician"}}
PREFIX_RANK = {"Journeyman": 75, "Expert": 150, "Artisan": 225, "Master": 300}
RANK_BIT = {75: 1, 150: 2, 225: 4, 300: 8}
NPC_FLAG_TRAINER = 16
FOREVER_NPC_IDS = 200000  # los PNJ nuevos de Forever tienen ID altos (p. ej. 251991)
OVERRIDES = HERE / "forever" / "trainer_overrides.csv"
# Recetas en que valen los instructores de Forever del tramo por nivel, no los de Classic
# que la regla de Soft-soled Linen Boots deja (ver tr). Jugador, 2026-11-28: a 180 la ruta
# mandaba a Hahrana Ironhide (Artesano, Feralas) a aprender Nightscape Headband y no se la
# enseñaba. En Forever las enseñan Una y Telonis (Experto); en Classic, Drakk y Hahrana.
# Las otras cinco, del mismo tramo, están igual en los datos
FOREVER_TEACHERS = {
    10499,  # Nightscape Tunic
    10507,  # Nightscape Headband
    10511,  # Turtle Scale Breastplate
    10518,  # Turtle Scale Bracers
    14930,  # Quickdraw Quiver
    14932,  # Thick Leather Ammo Pouch
}

# Hotfixes de Blizzard que el volcado DB2 de wago todavía no refleja (notas oficiales
# de WoW: Forever, 6-13 de noviembre de 2026). Quitar cuando wago los traiga.
# Cantidades de reactivos: {spell: {item: cantidad}} (hotfix del 11 de noviembre)
REAGENT_HOTFIXES = {
    12079: {4339: 5},  # Red Mageweave Bag: 4 -> 5 Bolt of Mageweave
    6693: {4305: 5},   # Green Silk Pack: 4 -> 5 Bolt of Silk Cloth
    6695: {4305: 6},   # Black Silk Pack: 5 -> 6 Bolt of Silk Cloth
    3758: {2997: 5},   # Green Woolen Bag: 4 -> 5 Bolt of Woolen Cloth
    6688: {2997: 5},   # Red Woolen Bag: 4 -> 5 Bolt of Woolen Cloth
}
# Umbrales de puntos: {spell: (amarilla, gris)}
SKILL_HOTFIXES = {
    3326: (50, 90),       # Coarse Grinding Stone: da puntos hasta 90 (era 75), 10 nov
    1263031: (125, 130),  # Tanning Rack: 15 menos (era 140/145), 6 nov (y de campamento: gris a 125)
}
# Recetas de campamento (de Camp Tent a Expert Campfire): se ponen grises donde antes
# se ponían amarillas (hotfixes de noviembre). Las que ya salen grises al aprenderlas
# (Camp Tent a 20, Anvil a 140, Tanning Rack a 125) no dan ningún punto
CAMP_RECIPES = {
    1229432,  # Camp Tent
    1229504, 1263425,  # Faction Banner (Horda, Alianza)
    1229737,  # Basic Campfire
    1230117,  # First Aid Kit
    1230171,  # Sharpening Wheel
    1230564,  # Mana Well
    1230643,  # Enchanted Lute
    1230656,  # Reagent Bot
    1262978,  # Cookie's Feast
    1262996,  # Toxin Study
    1263005,  # Fermenter
    1263031,  # Tanning Rack
    1263032,  # Spinning Wheel
    1263034,  # Repair Bot
    1263041,  # Anvil
    1263056,  # Arcane Salvager
    1283400,  # Journeyman Campfire
    1291341,  # Expert Campfire
}
# Nivel que pide un pergamino: {item: habilidad}
SCROLL_SKILL_HOTFIXES = {
    273096: 125,  # Plans: Tanning Rack, 125 (era 140), 6 nov
    # Pergaminos que faltan en el ItemSparse de wago (sin ellos, train salía de amarilla - 10):
    # nivel del tooltip del pergamino en Forever (17 nov)
    234271: 300,  # Formula: Scroll: Wrath of the Swarm (salía 310)
    274049: 125,  # Schematic: 9-60 Battery Pack (salía 115)
}
# Herramienta que pide una receta: {spell: categoría de TOOL_ITEMS}
TOOL_HOTFIXES = {
    1263056: 375,  # Arcane Salvager: Runed Golden Rod (era Runed Truesilver Rod), 10 nov
}
# Recetas que solo aprende una clase: {spell: clase de UnitClass}. En el cliente no se ve
# (la ClassMask de SkillLineAbility es 0): la clase la pide el pergamino o su misión
CLASS_ONLY = {
    9513: "ROGUE",  # Thistle Tea: misión de pícaro (Recipe: Thistle Tea), 5 dic
}
# Venenos de Season of Discovery que trae el cliente de Forever y que no enseña ningún instructor de
# pícaro: ni Osborne the Night Man (918, Stormwind) ni Fenthwick (5167, Ironforge) ni Eltheen
# Nightbreeze (252379, de Forever, Zephras Isle), con la lista entera a la vista (hasta nivel 60),
# 2026-12-20 y 2026-12-27. No tienen pergamino, y lo que los enseña en SoD (226394-226397, 234124)
# no está en el ItemSparse de Forever ni en QuestieDB. Sin instructor en Forever: gone
# [receta] = objeto que la enseña en SoD. Si Forever le da una fuente (instructor, pergamino, ese
# objeto en el cliente o en QuestieDB), el generador avisa (not_taught_warnings): hay que quitarla
NOT_TAUGHT = {
    439500: 226397,   # Sebacious Poison
    439503: 226394,   # Atrophic Poison
    439505: 226395,   # Numbing Poison
    458822: 226396,   # Occult Poison I
    1214168: 234124,  # Occult Poison II
}


def not_taught_warnings(c, recipes):
    """Avisos de NOT_TAUGHT que ya no valen: la receta tiene instructor o pergamino en los datos,
    o lo que la enseña en SoD ya está en el cliente de Forever o en QuestieDB"""
    out = []
    questie.load_store()
    for sid, item in sorted(NOT_TAUGHT.items()):
        if sid not in recipes:
            continue
        name = c["names"].get(sid, str(sid))
        if sid in c["fees"]:
            out.append(f"{name} ({sid}): ya la enseña un instructor (sale con su precio): quítala de NOT_TAUGHT")
        if sid in c["scrolls"]:
            out.append(f"{name} ({sid}): ya tiene pergamino ({c['scrolls'][sid]}): quítala de NOT_TAUGHT")
        if item in c["item_info"]:
            out.append(f"{name} ({sid}): su objeto de SoD ({item}) ya está en el cliente de Forever: revisa NOT_TAUGHT")
        if questie.row("Item", item):
            out.append(f"{name} ({sid}): su objeto de SoD ({item}) ya está en QuestieDB: revisa NOT_TAUGHT")
    return out
# Ya no se ligan al recogerlo (10 nov): Swiftfeather Arrow, Swiftstrike Shot
NOT_BOP_HOTFIXES = {274387, 274388}
FOREVER_FEES = HERE / "forever" / "trainer_fees.csv"
# Datos de Forever que no van en el repositorio (instructores, vendedores y PNJ): su
# carpeta, junto al repositorio o en CJ_PRIVATE_DATA. Sin ella, se usa solo lo demás
PRIVATE = Path(os.environ.get("CJ_PRIVATE_DATA") or (HERE.parent.parent / "CraftersJournal-private"))
FOREVER_TRAINERS = PRIVATE / "forever_trainers.csv"
FOREVER_SELL = HERE / "forever" / "sell_prices.csv"
# Recetas cuyos reactivos cambió Forever después de nuestros CSV de tools/wago (parche de
# diciembre de 2026: 191 recetas de reputación y Runecloth Bag; arreglos del 25 nov): lista
# completa nueva por hechizo, que sustituye a la del cliente
REAGENT_CHANGES = HERE / "forever" / "reagent_changes.csv"
# Recetas que el instructor solo enseña tras una misión (Discolored Healing Potion: Odd
# Child y Apothecary Renferrel), con la misión y quién la da por bando
QUEST_UNLOCKS = HERE / "forever" / "quest_unlocks.csv"
# Recetas que se compran con Merchant's Favor
MERCHANTS_FAVOR = HERE / "forever" / "merchants_favor.csv"


# Instructores de especialización (subtítulo en QuestieDB): sus recetas solo las
# aprende quien tiene esa especialización (ES:HasSpecialization, con su hechizo)
SPEC_SUBNAMES = {
    "Armor Crafter": "Armorsmith", "Armorsmith": "Armorsmith",
    "Weapon Crafter": "Weaponsmith", "Weaponsmith": "Weaponsmith",
    "Master Gnome Engineer": "Gnomish", "Master Goblin Engineer": "Goblin",
    "Master Dragonscale Leatherworker": "Dragonscale", "Master Elemental Leatherworker": "Elemental",
    "Master Tribal Leatherworker": "Tribal",
}
_npc_spec = {}

# Hechizo de cada especialización -> su clave en los datos (la misma tabla que
# SPEC_SPELLS en Core.lua). Los pergaminos que piden una (RequiredAbility del objeto en
# el cliente: Pattern: Frostsaber Boots pide Tribal) solo los aprende quien la tiene
SPEC_SPELLS = {
    9788: "Armorsmith", 9787: "Weaponsmith",
    17039: "Swordsmith", 17040: "Hammersmith", 17041: "Axesmith",
    20219: "Gnomish", 20222: "Goblin",
    10656: "Dragonscale", 10658: "Elemental", 10660: "Tribal",
}


def scroll_spec(c, scroll):
    """Especialización que pide el pergamino para aprenderlo, o None. Para si pide un
    hechizo que no es una especialización conocida (una nueva de Forever: añádela aquí
    y en Core.lua)"""
    ability = c["item_ability"].get(scroll)
    if not ability:
        return None
    if ability not in SPEC_SPELLS:
        raise SystemExit(f"El pergamino {scroll} pide el hechizo {ability}, que no está en SPEC_SPELLS")
    return SPEC_SPELLS[ability]


def npc_spec(npc):
    """Especialización que enseña un instructor, o None"""
    if npc not in _npc_spec:
        questie.load_store()
        r = questie.row("Npc", npc)
        sub = r and questie.field("Npc", npc, 14, r)
        _npc_spec[npc] = SPEC_SUBNAMES.get(sub) if isinstance(sub, str) else None
    return _npc_spec[npc]


def favor_key(name):
    """Nombre para cruzar con merchants_favor.csv: en minúsculas y sin la "s" final de
    "Shoulders" (el cliente definitivo renombró "Mender's Mail Shoulder" a "...Shoulders")."""
    return re.sub(r"shoulders$", "shoulder", (name or "").lower())


def quest_unlocks():
    """{spell: {"A"/"H": (misión o None, su nombre o None, PNJ que la da)}} de QUEST_UNLOCKS."""
    out = defaultdict(dict)
    with open(QUEST_UNLOCKS, encoding="utf-8") as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            side = r["faction"].strip()
            if side not in ("A", "H"):
                raise SystemExit(f"{QUEST_UNLOCKS.name}: bando '{side}' en {r['name']} (A o H)")
            quest = r["quest"].strip()
            out[int(r["spell"])][side] = (int(quest) if quest else None, r["quest_name"].strip() or None, int(r["npc"]))
    return out


def merchants_favor(prof):
    """{ favor_key(receta): (coste, reputación) } de una profesión."""
    if not MERCHANTS_FAVOR.exists():
        return {}
    with open(MERCHANTS_FAVOR, encoding="utf-8") as f:
        rows = csv.DictReader(line for line in f if not line.startswith("#"))
        return {favor_key(r["recipe"]): (int(r["favor"]), int(r["rep"])) for r in rows if r["profession"] == prof}


def quest_trainers():
    """{profesión: {npc: máscara de rangos (1 aprendiz, 2 oficial, 4 experto, 8 artesano)}}"""
    import re
    questie.load_store()
    out = {p: {} for p in SKILL_LINES}
    for key in questie.store:
        m = re.match(r"X-Npc-(\d+)-S$", key)
        if not m:
            continue
        nid = int(m.group(1))
        r = questie.row("Npc", nid)
        sub = questie.field("Npc", nid, 14, r)
        flags = questie.field("Npc", nid, 15, r) or 0
        if not isinstance(sub, str) or not (int(flags) & NPC_FLAG_TRAINER):
            continue
        for prof, noun in TRAINER_NOUN.items():
            # ("Master Leatherworker" o "Master Leatherworking Trainer": Drakk Stonehand, el
            # Artesano de la Alianza, lleva el segundo y se quedaba fuera. Discord, 2026-11-26:
            # "Entrenar Artesano" decía que no había ningún instructor de tu bando)
            pm = re.match(rf"^(?:(Journeyman|Expert|Artisan|Master) )?(?:{noun}(?: Trainer)?|{prof} Trainer)$", sub)
            generic = sub == f"{prof} Trainer"
            prefix = pm and pm.group(1)
            if prefix:
                out[prof][nid] = RANK_BIT[PREFIX_RANK[prefix]]
            elif (pm or generic) and nid >= FOREVER_NPC_IDS:
                # Subtítulo genérico: solo los nuevos de Forever (isla Zephras): aprendiz y oficial.
                # Los genéricos de Classic no se sabe qué enseñan: fuera (si alguno sí, a overrides)
                out[prof][nid] = RANK_BIT[75] | RANK_BIT[150]
        for prof, subs in TRAINER_SECONDARY.items():
            if sub in subs:
                out[prof][nid] = RANK_BIT[75] | RANK_BIT[150]
        for prof, subs in TRAINER_CLASS.items():
            if sub in subs:
                out[prof][nid] = RANK_BIT[75] | RANK_BIT[150] | RANK_BIT[225] | RANK_BIT[300]
    with open(OVERRIDES, encoding="utf-8") as f:
        for row in csv.DictReader(f):
            mask = 0
            for rank in row["ranks"].split("|"):
                mask |= RANK_BIT[int(rank)]
            out[row["profession"]][int(row["npc"])] = mask
    return out


def rows(name):
    with open(WAGO / f"{name}.csv", encoding="utf-8") as f:
        yield from csv.DictReader(f)


def reagent_changes():
    """{hechizo: [(objeto, cantidad)]} de REAGENT_CHANGES: los reactivos nuevos, completos."""
    if not REAGENT_CHANGES.exists():
        return {}
    out = {}
    with open(REAGENT_CHANGES, encoding="utf-8") as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            lst = []
            for part in r["reagents"].split(";"):
                item, n = part.split(":")
                lst.append((int(item), int(n)))
            out[int(r["spell"])] = lst
    return out


def load_common():
    """Lo que no depende de la profesión (se usa para todas)."""
    sla = {}
    for r in rows("SkillLineAbility_forever"):
        line = int(r["SkillLine"])
        if line in SKILL_LINES.values() or line == MINING_LINE:
            sla.setdefault(line, {})[int(r["Spell"])] = r
    era = defaultdict(dict)
    for r in rows("SkillLineAbility_era"):
        era[int(r["SkillLine"])][int(r["Spell"])] = int(r["TrivialSkillLineRankLow"])
    names = {int(r["ID"]): r["Name_lang"] for r in rows("SpellName_forever")}

    reagents = {}
    for r in rows("SpellReagents_forever"):
        lst = [(int(r[f"Reagent_{k}"]), int(r[f"ReagentCount_{k}"])) for k in range(8)
               if int(r[f"Reagent_{k}"] or 0) and int(r[f"ReagentCount_{k}"] or 0)]
        reagents[int(r["SpellID"])] = lst
    for spell, fixes in REAGENT_HOTFIXES.items():
        if spell in reagents:
            reagents[spell] = [(i, fixes.get(i, q)) for i, q in reagents[spell]]
    for spell, lst in reagent_changes().items():
        if reagents.get(spell) == lst:
            # El cliente ya lo trae: la fila de reagent_changes.csv sobra
            print(f"reagent_changes.csv: {spell} ya coincide con SpellReagents_forever.csv (se puede quitar)")
        reagents[spell] = lst
    creates = {}
    for r in rows("SpellEffect_forever"):
        if r["Effect"] == "24" and r["EffectItemType"] not in ("", "0"):
            qty = float(r["EffectBasePointsF"] or 1)
            creates[int(r["SpellID"])] = (int(r["EffectItemType"]), qty if qty > 0 else 1.0)

    item_info, item_rep, item_skill, item_quality, item_bop = {}, {}, {}, {}, set()
    item_ability = {}  # [pergamino] = hechizo que pide para aprenderlo (especialización)
    for r in rows("ItemSparse_forever"):
        iid = int(r["ID"])
        if "RequiredAbility" not in r:
            raise SystemExit("ItemSparse_forever.csv sin la columna RequiredAbility: vuelve a lanzar filter_wago.py")
        if r["RequiredAbility"] not in ("", "0"):
            item_ability[iid] = int(r["RequiredAbility"])
        # Calidad: 0 pobre, 1 común, 2 poco común, 3 raro, 4 épico
        item_quality[iid] = int(r.get("OverallQualityID") or 1)
        # Ligado al recogerlo (Bonding 1): lo fabricado no se puede vender en la AH
        if r.get("Bonding") == "1":
            item_bop.add(iid)
        stack = max(1, int(r["VendorStackCount"] or 1))
        item_info[iid] = (r["Display_lang"], int(r["BuyPrice"] or 0) / stack, int(r["SellPrice"] or 0))
        # Reputación para usar el objeto (pergaminos): facción y nivel. ItemSparse cuenta desde 0
        # (0 odiado, 4 amistoso ... 7 exaltado) y el juego desde 1 (FACTION_STANDING_LABEL,
        # GetFactionInfoByID: 5 amistoso ... 8 exaltado): se guarda como el juego
        if r.get("MinFactionID", "0") not in ("", "0"):
            item_rep[iid] = (int(r["MinFactionID"]), int(r["MinReputation"] or 0) + 1)
        if r.get("RequiredSkillRank", "0") not in ("", "0"):
            item_skill[iid] = int(r["RequiredSkillRank"])
    item_skill.update(SCROLL_SKILL_HOTFIXES)
    item_bop -= NOT_BOP_HOTFIXES
    item_class = {int(r["ID"]): (int(r["ClassID"]), int(r["SubclassID"])) for r in rows("Item_forever")}

    # Pergamino de cada receta. Si hay varios (Forever reeditó algunos con ID nuevo,
    # a veces copias sin requisitos), el que vende algún PNJ de Forever; luego el que pide
    # nivel de profesión; luego el más reciente. Los intendentes del Alba Argenta venden los
    # de Classic (Pattern: Argent Boots 19216, a 255), no la copia de SoD (227896, a 290)
    sold = forever_sold_any() or set()
    # Pergaminos que no se consiguen en Forever (FOREVER_UNAVAILABLE): no se usan. Si una
    # receta solo tenía de esos, va a gone_scrolls y sale de los datos si no tiene otra
    # fuente (main). Greater Fire Resistance se queda con el de Kania (20732), no la copia
    # de SoD (229008) que la Hermandad del Torio no vende en Forever
    unavailable = forever_unavailable()
    scrolls, gone_scrolls = {}, defaultdict(set)
    for r in rows("RecipeScrolls_forever"):
        spell, item = int(r["Spell"]), int(r["ItemID"])
        if item in unavailable:
            gone_scrolls[spell].add(item)
            continue
        best = scrolls.get(spell)
        if best is None or (item in sold, item in item_skill, item) > (best in sold, best in item_skill, best):
            scrolls[spell] = item

    # Una receta puede pedir dos herramientas (los cascos de ingeniería: Blacksmith Hammer
    # y Arclight Spanner). Antes solo se leía la primera y la ruta no pedía la llave
    tools, tools2, tool_masks = {}, {}, {}
    for r in rows("SpellTotems_forever"):
        cat = int(r["RequiredTotemCategoryID_0"] or 0)
        if cat in TOOL_ITEMS:
            tools[int(r["SpellID"])] = cat
        cat2 = int(r.get("RequiredTotemCategoryID_1") or 0)
        if cat2 in TOOL_ITEMS:
            tools2[int(r["SpellID"])] = cat2
    for r in rows("TotemCategory_forever"):
        if int(r["ID"]) in TOOL_ITEMS:
            tool_masks[int(r["ID"])] = int(r["TotemCategoryMask"])
    tools.update(TOOL_HOTFIXES)
    stations = {}
    for r in rows("SpellCastingRequirements_forever"):
        focus = int(r["RequiresSpellFocus"] or 0)
        if focus in STATION_ITEMS:
            stations[int(r["SpellID"])] = focus

    # Instructores (CMaNGOS): por receta, el más barato; por línea, los rangos y quién enseña qué
    fees, ranks, trainers = {}, defaultdict(dict), defaultdict(dict)
    levels = {}  # [receta] = nivel de personaje que pide el instructor (el más bajo); solo se usa en LEVEL_CAPPED
    # Quién enseña cada receta: Forever no siempre la deja en el rango que diría su nivel
    # (Green Iron Leggings, de 130, solo la enseñan los de Experto: Bengus Deepforge...);
    # la ruta lleva a uno de estos y no al instructor del rango por nivel
    teachers = defaultdict(set)
    with open(CMANGOS, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            npc, spell, cost, line = int(r["npc"]), int(r["spell"]), int(r["cost"]), int(r["skill"])
            req, level = int(r["reqskill"]), int(r["reqlevel"])
            if r["rank_step"]:
                step = int(r["rank_step"])
                cap = RANK_CAP[step]
                if step > 1 and (cap not in ranks[line] or cost < ranks[line][cap][1]):
                    ranks[line][cap] = (cap, cost, req, level)
                trainers[line][npc] = max(trainers[line].get(npc, 0), cap)
            else:
                teachers[spell].add(npc)
                if spell not in fees or cost < fees[spell][0]:
                    fees[spell] = (cost, req, False)
                if level > 0 and (spell not in levels or level < levels[spell]):
                    levels[spell] = level
    # (lo de CMaNGOS, antes de que lo reemplacen los datos de Forever: ver cm_teachers en
    # build, para no mandar a un instructor que Forever pone de más)
    cm_teachers = {s: set(n) for s, n in teachers.items()}
    # Instructores de Forever (FOREVER_TRAINERS): quién enseña cada receta, a qué nivel y
    # por cuánto. Mandan sobre CMaNGOS (Classic): Forever cambió niveles y movió recetas
    # de rango. Su nivel ya es el de Forever. Precio: el más alto entre sus instructores
    # (en algunos se apuntó con descuento de reputación). Lo que CMaNGOS da de instructor
    # y aquí no enseña nadie (The Shatterer, Troll's Blood Elixir...): no se aprende de
    # instructor
    untaught = set()
    if FOREVER_TRAINERS.exists():
        taught = defaultdict(list)
        with open(FOREVER_TRAINERS, encoding="utf-8") as f:
            for r in csv.DictReader(line for line in f if not line.startswith("#")):
                taught[int(r["spell"])].append((int(r["npc"]), int(r["skill"]), int(r["cost"])))
        untaught = {s for s in fees if s not in taught}
        for spell, rows_ in taught.items():
            fees[spell] = (max(c for _, _, c in rows_), min(k for _, k, _ in rows_), True)
            teachers[spell] = {n for n, _, _ in rows_}
        for spell in untaught:
            del fees[spell]
    # Precios y niveles de Forever vistos en el juego o en guías, con su fuente en el
    # CSV (recetas nuevas o que Forever cobra distinto): mandan sobre todo lo demás, y su
    # nivel ya es el de Forever (True: sin desplazar, ver forever_train)
    with open(FOREVER_FEES, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            fees[int(r["spell"])] = (int(r["cost"]), int(r["reqskill"]), True)
    gone_scrolls = {s: items for s, items in gone_scrolls.items() if s not in scrolls}
    stale = sorted(unavailable - {int(r["ItemID"]) for r in rows("RecipeScrolls_forever")})
    if stale:
        print(f"  aviso: {len(stale)} filas de {FOREVER_UNAVAILABLE.name} no son pergamino de ninguna receta: {stale}")
    return dict(sla=sla, era=era, names=names, reagents=reagents, creates=creates, scrolls=scrolls,
                gone_scrolls=gone_scrolls,
                item_info=item_info, item_rep=item_rep, item_skill=item_skill, item_class=item_class,
                item_ability=item_ability,
                item_quality=item_quality, item_bop=item_bop,
                tools=tools, tools2=tools2, tool_masks=tool_masks, stations=stations, fees=fees, ranks=ranks, trainers=trainers,
                teachers=teachers, cm_teachers=cm_teachers, untaught=untaught, levels=levels)


ALLIANCE_RACES = 1 | 4 | 8 | 64     # humano, enano, elfo de la noche, gnomo
HORDE_RACES = 2 | 16 | 32 | 128     # orco, no-muerto, tauren, trol


def faction_of(r):
    """Bando de una receta según las razas que pueden aprenderla (SkillLineAbility):
    "Alliance", "Horde" o None si es de los dos (máscara 0 = todas)."""
    mask = (int(r.get("RaceMasks_0") or 0) & 0xFFFFFFFF) | ((int(r.get("RaceMasks_1") or 0) & 0xFFFFFFFF) << 32)
    if mask == 0:
        return None
    ally, horde = mask & ALLIANCE_RACES, mask & HORDE_RACES
    if ally and not horde:
        return "Alliance"
    if horde and not ally:
        return "Horde"
    return None


VENDOR_MIN = 10        # vendedores en QuestieDB para tratarlo como de venta ilimitada
VENDOR_MIN_DRINK = 3   # bebidas y comida (clase 0, subclase 5): bastan menos (cerveceros, posaderos)


FOREVER_UNAVAILABLE = HERE / "forever" / "unavailable_scrolls.csv"


def forever_unavailable():
    """Pergaminos que no se consiguen en Forever (Season of Discovery, bandas que no
    están, vendedores de reputación que no los venden...): tools/forever/unavailable_scrolls.csv"""
    if not FOREVER_UNAVAILABLE.exists():
        return set()
    with open(FOREVER_UNAVAILABLE, encoding="utf-8") as f:
        return {int(r["item"]) for r in csv.DictReader(l for l in f if not l.startswith("#"))}


FOREVER_VENDORS = PRIVATE / "forever_scroll_vendors.csv"
FOREVER_NPCS = PRIVATE / "forever_npcs.csv"
# Pergaminos que en Classic vendía un PNJ y en Forever solo suelta una criatura
SCROLL_DROPS = HERE / "forever" / "scroll_drops.csv"
_forever_sold = None


def forever_sold():
    """Pergaminos que vende algún PNJ de Forever con sitio en el mapa (FOREVER_VENDORS),
    sin los que ya solo son botín (SCROLL_DROPS), o None si no están esos datos"""
    global _forever_sold
    if _forever_sold is None and FOREVER_VENDORS.exists() and FOREVER_NPCS.exists():
        with open(FOREVER_NPCS, encoding="utf-8") as f:
            placed = {int(r["npc"]) for r in csv.DictReader(l for l in f if not l.startswith("#"))}
        with open(FOREVER_VENDORS, encoding="utf-8") as f:
            _forever_sold = {int(r["item"]) for r in csv.DictReader(l for l in f if not l.startswith("#"))
                          if int(r["npc"]) in placed}
        with open(SCROLL_DROPS, encoding="utf-8") as f:
            _forever_sold -= {int(r["item"]) for r in csv.DictReader(l for l in f if not l.startswith("#"))}
    return _forever_sold


def sold_by_vendor(item_id):
    """¿Algún PNJ vende este objeto? Los de Forever (FOREVER_VENDORS) si están;
    si no, QuestieDB (que tiene vendedores de Season of Discovery que Forever no tiene)"""
    sold = forever_sold()
    if sold is not None:
        return item_id in sold
    questie.load_store()
    r = questie.row("Item", item_id)
    return bool(r and questie.ids(questie.field("Item", item_id, questie.ITEM["vendors"], r)))


_forever_sold_any = None


def forever_sold_any():
    """Pergaminos que vende cualquier PNJ de Forever (FOREVER_VENDORS), también los de
    mazmorra sin sitio en el mapa, o None si no están esos datos"""
    global _forever_sold_any
    if _forever_sold_any is None and FOREVER_VENDORS.exists():
        with open(FOREVER_VENDORS, encoding="utf-8") as f:
            _forever_sold_any = {int(r["item"]) for r in csv.DictReader(l for l in f if not l.startswith("#"))}
    return _forever_sold_any


def vendor_only_gone(item_id):
    """Pergamino que en Classic solo vendía un PNJ y en Forever no vende nadie (ni sale
    de misiones ni de botín): no se consigue (Spitfire, Ironvine... de Aendel Windspear).
    Cuenta cualquier vendedor de Forever, también los de mazmorra sin sitio en el mapa
    (Lokhtos Darkbargainer, en Blackrock Depths)"""
    sold_any = forever_sold_any()
    if sold_any is None:
        return False
    if item_id in sold_any:
        return False
    questie.load_store()
    r = questie.row("Item", item_id)
    if not r or not questie.ids(questie.field("Item", item_id, questie.ITEM["vendors"], r)):
        return False
    return not any(questie.ids(questie.field("Item", item_id, questie.ITEM[k], r))
                   for k in ("questRewards", "npcDrops", "objectDrops"))


def questie_sourced(scrolls):
    """Pergaminos con alguna fuente conocida en QuestieDB (vendedor, misión, botín u objeto)."""
    questie.load_store()
    out = set()
    for item_id in set(scrolls.values()):
        r = questie.row("Item", item_id)
        if r and any(questie.ids(questie.field("Item", item_id, questie.ITEM[k], r))
                     for k in ("vendors", "questRewards", "npcDrops", "objectDrops")):
            out.add(item_id)
    return out


def vendor_items(candidates, item_class):
    """Objetos que se compran sin límite a un vendedor. QuestieDB no distingue los
    vendedores de existencias limitadas (el herbolario que vende 1-2 Silverleaf de
    vez en cuando), pero esos tienen pocos vendedores; lo de venta ilimitada (hilos,
    tintes, viales...) lo tienen decenas."""
    questie.load_store()
    out = set()
    for iid in candidates:
        r = questie.row("Item", iid)
        n = len(questie.ids(questie.field("Item", iid, questie.ITEM["vendors"], r))) if r else 0
        if n >= VENDOR_MIN or (n >= VENDOR_MIN_DRINK and item_class.get(iid) == (0, 5)):
            out.add(iid)
    return out


def lua_name(s):
    return s.replace("\\", "\\\\").replace('"', '\\"')


def main_mining():
    """Data/Mining.lua: la fundición de Minería. Las recetas de la ventana de Minería
    (TradeSkillCategoryID distinto de 0) que fabrican algo que usa como material alguna
    receta de las profesiones del addon (o de la propia fundición: Iron Bar para Steel).
    Fuera las de campamento (Lodestone, Rock Garden...), que no son materiales. Sin
    instructores ni pergaminos: la ruta solo usa las que el personaje ya sabe"""
    c = load_common()
    sla = c["sla"][MINING_LINE]
    used = set()
    for line in list(SKILL_LINES.values()) + [MINING_LINE]:
        for spell in c["sla"][line]:
            used.update(i for i, _ in c["reagents"].get(spell, []))
    recipes = {}
    for spell, r in sla.items():
        if r.get("TradeSkillCategoryID", "") == "0" or spell not in c["creates"] or not c["reagents"].get(spell):
            continue
        if any(i not in c["item_info"] for i, _ in c["reagents"][spell]):
            continue
        item, qty = c["creates"][spell]
        if item not in used:
            continue
        low, high = int(r["TrivialSkillLineRankLow"]), int(r["TrivialSkillLineRankHigh"])
        recipes[spell] = (c["reagents"][spell], (item, qty), (int(r["MinSkillLineRank"]), low, (low + high) // 2, high))

    def num(x):
        return str(int(x)) if float(x).is_integer() else repr(x)

    item_info = c["item_info"]
    items = set()
    for reagents, output, _ in recipes.values():
        items.update(i for i, _ in reagents)
        items.add(output[0])
    sell = {i: info[2] for i, info in item_info.items() if info[2] > 0}
    with open(FOREVER_SELL, encoding="utf-8") as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            sell[int(r["item"])] = int(r["sell"])
    out = [
        "-- Generado por tools/gen_profession.py (Mining). No editar a mano.",
        "-- Datos: cliente de WoW Forever (wago.tools DB2).",
        "-- Solo la fundición: Minería no es una profesión del addon (no tiene página ni ruta). La",
        "-- ruta de otra profesión funde con estas recetas si el personaje las sabe (Planner, ForeignProducers).",
        "-- t = { naranja, amarilla, verde, gris }; r = { {itemID, cantidad} }; out = { itemID, cantidad }",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "ES.Data.Mining = {",
        f"  skillLine = {MINING_LINE},",
        "  recipes = {",
    ]
    for sid in sorted(recipes, key=lambda s: (recipes[s][2][1], s)):
        reagents, output, t = recipes[sid]
        name = lua_name(c["names"].get(sid, str(sid)))
        out.append(f'    [{sid}] = {{ name = "{name}", t = {{ %d, %d, %d, %d }}, ' % t
                   + "r = { " + ", ".join("{ %d, %d }" % rq for rq in reagents) + " }, "
                   + f"out = {{ {output[0]}, {num(output[1])} }}, oq = {c['item_quality'].get(output[0], 1)} }},")
    out += ["  },", "}", "", "ES.Data.SellPrices = ES.Data.SellPrices or {}"]
    for i in sorted(items):
        if i in sell:
            out.append(f"ES.Data.SellPrices[{i}] = {sell[i]}")
    out += ["", "ES.Data.ItemNames = ES.Data.ItemNames or {}"]
    for i in sorted(items):
        if i in item_info and item_info[i][0]:
            out.append(f'ES.Data.ItemNames[{i}] = "{lua_name(item_info[i][0])}"')
    out.append("")
    dest = ADDON / "Data" / "Mining.lua"
    dest.write_text("\n".join(out), encoding="utf-8")
    print(f"{dest}: {len(recipes)} recetas de fundición: "
          + ", ".join(c["names"].get(s, str(s)) for s in sorted(recipes)))


def main():
    prof = sys.argv[1] if len(sys.argv) > 1 else "Leatherworking"
    if prof == "Mining":
        return main_mining()
    skill_line = SKILL_LINES[prof]
    c = load_common()
    sla = c["sla"][skill_line]

    # Recetas: las de la profesión con materiales que dan puntos (amarilla < gris).
    # Umbrales del cliente: naranja = nivel para aprenderla, amarilla, gris; verde a mitad.
    # Fuera las que piden un material que no existe en el cliente de Forever (restos
    # de Season of Discovery: Flask of Madness, Obsidian Reaver...): no se pueden hacer.
    # El resultado no se comprueba: a ItemSparse de wago le faltan muchos objetos que sí
    # existen (Rune Edge, Demon Forged Breastplate: los manda el servidor)
    # Fuera también las que no están en ninguna categoría de la ventana de la profesión
    # (TradeSkillCategoryID 0): no salen en ella y no se pueden fabricar. El Basic
    # Campfire antiguo (818, amarilla hasta 75) seguía en el cliente, pero en Forever
    # solo se ve el Basic Campfire Kit (1229737, gris a 5): la ruta mandaba hacer
    # 245 hogueras de 5 a 75 que no daban puntos.
    # Fuera también las que solo se aprendían con un pergamino que no se consigue en Forever
    # (tools/forever/unavailable_scrolls.csv: Season of Discovery, Ahn'Qiraj, Hermandad del
    # Torio, Zandalar...) y no tienen instructor ni Merchant's Favor. Discord, 2026-12-20:
    # salían en la lista de recetas de Encantamiento. Antes de quitar repetidas: la copia
    # que no se consigue no debe ganar a la que sí
    favor_names = merchants_favor(prof)
    unobtainable = []
    recipes, thresholds, impossible = {}, {}, []
    for spell, r in sla.items():
        if r.get("TradeSkillCategoryID", "") == "0":
            continue
        if (spell in c["gone_scrolls"] and spell not in c["fees"] and r.get("AcquireMethod") != "1"
                and favor_key(c["names"].get(spell)) not in favor_names):
            unobtainable.append(spell)
            continue
        orange, yellow, grey = int(r["MinSkillLineRank"]), int(r["TrivialSkillLineRankLow"]), int(r["TrivialSkillLineRankHigh"])
        yellow, grey = SKILL_HOTFIXES.get(spell, (yellow, grey))
        camp = spell in CAMP_RECIPES
        if camp:
            # Gris en la antigua amarilla: naranja (punto seguro) hasta ahí y nada después
            # (Planner.PointChance con amarilla == gris). Se quedan aunque no den ningún
            # punto (Camp Tent, Anvil...): siguen en la colección de recetas
            grey = yellow
        if any(i not in c["item_info"] for i, _ in c["reagents"].get(spell, [])):
            impossible.append(spell)
            continue
        # Las de pergamino con amarilla == gris (Black Gloves, Black Cord, Black Slippers y
        # sus otros colores; Gemmed Copper Boots...: recetas nuevas de Forever) también: son
        # naranjas desde que se aprenden hasta ahí, como las de campamento. Se quedaban
        # fuera y no salían en la colección (Discord, 2026-11-29: no encontraba Black Gloves).
        # Las de 0/0 son restos sin umbrales (sin nombre, Cleansing Stew...): fuera
        scroll_flat = yellow == grey > 0 and spell in c["scrolls"]
        if spell in c["reagents"] and c["reagents"][spell] and (yellow < grey or camp or scroll_flat):
            recipes[spell] = (c["reagents"][spell], c["creates"].get(spell))
            thresholds[spell] = (orange, yellow, (yellow + grey) // 2, grey)

    # Recetas repetidas (mismo nombre): copias de Season of Discovery o reediciones con
    # otro número. Se queda la que tiene más datos: instructor > pergamino con fuente
    # conocida o de Merchant's Favor > pergamino sin fuente > nada; a igualdad, la que
    # no es de los rangos de SoD y luego la de número más bajo (la de Classic).
    # No son repetidas las de bandos distintos ni una que fabrica algo con otra que no.
    sourced = questie_sourced(c["scrolls"])

    def score(s):
        sc = c["scrolls"].get(s)
        if s in c["fees"]:
            data = 3
        elif sc and (sc in sourced or favor_key(c["names"].get(s)) in favor_names):
            data = 2
        elif sc:
            data = 1
        else:
            data = 0
        sod = 400000 <= s < 1240000
        return (data, not sod, -s)

    by_name = defaultdict(list)
    for s in recipes:
        by_name[c["names"].get(s, str(s))].append(s)
    dropped_dups = []
    for name, group in by_name.items():
        if len(group) < 2:
            continue
        kinds = {(faction_of(sla[s]), recipes[s][1] is not None) for s in group}
        if len(kinds) > 1:
            continue
        keep = max(group, key=score)
        for s in group:
            if s != keep:
                del recipes[s]
                dropped_dups.append(f"{name} ({s}, se queda {keep})")

    # WoW Forever bajó los umbrales de muchas recetas respecto a Classic (p. ej.
    # Turtle Scale Breastplate: amarilla 230 -> 205), pero el nivel que pide el
    # instructor viene de CMaNGOS (Classic). Desplazamos ese nivel lo mismo que
    # se desplazó la amarilla de cada receta.
    era_y = c["era"].get(skill_line, {})
    shift = {s: era_y[s] - int(r["TrivialSkillLineRankLow"]) for s, r in sla.items()
             if s in era_y and era_y[s] > int(r["TrivialSkillLineRankLow"])}

    ranks = [v for _, v in sorted(c["ranks"][skill_line].items())]
    # (Venenos no tiene rangos: su tope va por nivel, LEVEL_CAPPED)
    ranks += [r for r in EXTRA_RANKS.get(skill_line, []) if not ranks or r[0] > max(x[0] for x in ranks)]
    level_capped = LEVEL_CAPPED.get(skill_line)
    trainers = sorted(quest_trainers()[prof].items())

    tools, tools2 = c["tools"], c["tools2"]
    used_tools = {TOOL_ITEMS[t] for d in (tools, tools2) for s, t in d.items() if s in recipes}

    # Recetas que no dan puntos (amarilla == gris) pero fabrican un material que
    # otra receta necesita, p. ej. Cured Thick Hide (Thick Hide + Deeprock Salt)
    intermediates = {}
    needed = {i for reagents, _ in recipes.values() for i, _ in reagents} | used_tools
    produced = {out[0] for _, out in recipes.values() if out}
    for spell, r in sla.items():
        if spell in recipes or spell in unobtainable or spell not in c["creates"] or not c["reagents"].get(spell):
            continue
        item, qty = c["creates"][spell]
        if item in needed and item not in produced:
            low, high = int(r["TrivialSkillLineRankLow"]), int(r["TrivialSkillLineRankHigh"])
            intermediates[spell] = (c["reagents"][spell], (item, int(qty)), low, high)
            produced.add(item)

    items = set(used_tools)  # herramientas: también necesitan precio de vendedor/AH
    for reagents, _, _, _ in intermediates.values():
        items.update(i for i, _ in reagents)
    for reagents, output in recipes.values():
        items.update(i for i, _ in reagents)
        if output:
            items.add(output[0])

    item_info = c["item_info"]
    sell = {i: info[2] for i, info in item_info.items() if info[2] > 0}
    # Lo que paga de verdad el vendedor de Forever cuando no coincide con el cliente
    # (visto en el juego: tools/forever/sell_prices.csv)
    with open(FOREVER_SELL, encoding="utf-8") as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            sell[int(r["item"])] = int(r["sell"])
    # Precio de compra al vendedor: de los materiales que vende algún PNJ
    reagent_items = {i for reagents, _ in recipes.values() for i, _ in reagents}
    reagent_items |= {i for reagents, _, _, _ in intermediates.values() for i, _ in reagents} | used_tools
    sold = vendor_items(reagent_items, c["item_class"]) | EXTRA_VENDOR
    vendor = {i: int(round(item_info[i][1])) for i in sold if i in item_info and item_info[i][1] > 0}

    # Lo que se recolecta: hierbas, metal/piedra (y los lingotes, que se funden con
    # Minería) y cuero que no fabrica ninguna receta de las profesiones ni se compra
    # sin límite a un vendedor (la sal es "cuero" para el juego, pero se compra)
    produced_any = set()
    for line in SKILL_LINES.values():
        for spell in c["sla"][line]:
            if spell in c["creates"]:
                produced_any.add(c["creates"][spell][0])
    gathered = {}
    for i in items:
        line = GATHER_SUBCLASS.get(c["item_class"].get(i))
        if i in ALSO_GATHERED:
            gathered[i] = ALSO_GATHERED[i]
        elif line and i not in produced_any and i not in sold:
            gathered[i] = line

    def num(x):
        return str(int(x)) if float(x).is_integer() else repr(x)

    out = [
        f"-- Generado por tools/gen_profession.py ({prof}). No editar a mano.",
        "-- Datos: cliente de WoW Forever (wago.tools DB2), instructores de CMaNGOS classic-db, vendedores de QuestieDB.",
        "local _, ES = ...",
        "ES.Data = ES.Data or {}",
        "",
        "-- t = { naranja, amarilla, verde, gris }; fee/train = precio y habilidad del instructor",
        "-- (sin fee = se aprende de pergamino: de dónde sale, en Data/Sources.lua; scrollPrice = su precio si lo vende un PNJ)",
        "-- rep = { facción, nivel } que pide el pergamino para aprenderla (5 amistoso, 6 honorable, 7 venerado, 8 exaltado)",
        "-- r = { {itemID, cantidad} }; out = { itemID, cantidad }",
        "-- sq / oq = calidad del pergamino / de lo fabricado (0 pobre, 1 común, 2 poco común, 3 raro, 4 épico)",
        "-- faction = bando que puede aprenderla, si solo es de uno",
        "-- class = clase que puede aprenderla, si solo es de una (UnitClass, en inglés y mayúsculas)",
        "-- bop = lo fabricado se liga al recogerlo: no se puede vender en la AH (sí al vendedor)",
        "-- favor / favorRep = se compra con Merchant's Favor en el campamento de tu bando, y la reputación que pide",
        "-- train ajustado a Forever: nivel de Classic menos lo que Forever bajó la amarilla de esa receta",
        "-- unlock = { A = { q = misión, name = su nombre, npc = quién la da }, H = {...} }: el instructor solo la",
        "--   enseña tras esa misión (sin q ni name: aún no se sabe qué misión es)",
        "-- basic = se aprende sola al coger la profesión; trainer = de instructor sin precio conocido",
        "--   (receta nueva de Forever que no está en CMaNGOS: se aprende al ponerse amarilla)",
    ]
    if level_capped:
        # (solo aquí: las demás profesiones salen igual que antes, byte a byte)
        out.append("-- lvl = nivel de personaje que pide el instructor (solo en las de tope por nivel: Venenos)")
    out += [
        f"ES.Data.{prof} = {{",
        f"  skillLine = {skill_line},",
    ]
    if level_capped:
        out += [
            "  -- Sin rangos: el tope es el nivel del personaje x levelCap (300 a nivel 60), y cada",
            "  -- receta pide un nivel de personaje (lvl). minLevel = nivel para aprender la profesión",
            f"  levelCap = {level_capped['perLevel']}, minLevel = {level_capped['minLevel']},",
        ]
    out += [
        "  ranks = { -- { tope, precio, habilidad requerida, nivel de personaje }",
    ]
    for r in ranks:
        out.append("    { %d, %d, %d, %d }," % r)
    out.append("  },")
    out.append("  -- { PNJ instructor, rangos que enseña: 1 aprendiz (75), 2 oficial (150), 4 experto (225), 8 artesano (300) }")
    out.append("  trainers = { " + ", ".join("{ %d, %d }" % t for t in trainers) + " },")
    out.append("  recipes = {")
    fees, scrolls = c["fees"], c["scrolls"]
    unlocks = quest_unlocks()
    favor = merchants_favor(prof)
    favor_found = set()
    scroll_items = set()  # pergaminos que salen como `scroll = N`: llevan su nombre en ItemNames
    for sid in sorted(recipes, key=lambda s: (thresholds[s][0], s)):
        reagents, output = recipes[sid]
        t = thresholds[sid]
        name = c["names"].get(sid, str(sid)).replace("\\", "\\\\").replace('"', '\\"')
        parts = [f'name = "{name}"', "t = { %d, %d, %d, %d }" % t]

        def forever_train(classic, is_forever=False):
            # Los niveles de Classic se desplazan a los de Forever; los del CSV de
            # Forever (vistos en el juego) ya lo son
            return classic if is_forever else max(1, classic - shift.get(sid, 0))
        acquire = sla[sid].get("AcquireMethod")
        if acquire == "1":
            # El cliente de Forever dice que se aprende sola al coger la profesión: manda
            # sobre CMaNGOS (Linen Bag era de instructor en Classic y en Forever no)
            parts.append("basic = true")
        elif sid in fees:
            train = forever_train(fees[sid][1], fees[sid][2])
            parts.append(f"fee = {fees[sid][0]}, train = {train}")
            if level_capped and sid in c["levels"]:
                parts.append(f"lvl = {c['levels'][sid]}")
            # Los instructores del rango que le toca por nivel no la enseñan (Forever la
            # dejó en otro rango): tr = quién sí, para que la ruta lleve a uno de ellos
            bit = RANK_BIT[75] if train <= 75 else RANK_BIT[150] if train <= 150 else RANK_BIT[225] if train <= 225 else RANK_BIT[300]
            by_rank = {npc for npc, mask in trainers if mask & bit}
            who = c["teachers"].get(sid, set())
            # Solo la enseñan instructores de una especialización (Goblin, Armorsmith...)
            specs = {npc_spec(n) for n in who}
            spec = specs.pop() if who and len(specs) == 1 and None not in specs else None
            # Si además tiene pergamino con especialización, que diga lo mismo
            paper = scroll_spec(c, scrolls[sid]) if sid in scrolls else None
            if spec and paper and paper != spec:
                raise SystemExit(f"{name}: su instructor es de {spec} y su pergamino pide {paper}")
            if paper and not spec:
                print(f"  aviso: {name} la enseña un instructor normal y su pergamino pide {paper}: sin spec")
            if spec:
                parts.append(f'spec = "{spec}"')
            if who and not (who & by_rank):
                known = sorted(who & {npc for npc, _ in trainers}) or sorted(who)
                parts.append("tr = { " + ", ".join(str(n) for n in known) + " }")
            elif who and sid in FOREVER_TEACHERS:
                parts.append("tr = { " + ", ".join(str(n) for n in sorted(who & by_rank)) + " }")
            elif who:
                # Forever bajó el nivel de muchas recetas a un tramo más bajo que el de sus
                # instructores, pero las siguen enseñando los de Classic. Discord: la flecha
                # de Soft-soled Linen Boots (de 80 a 55) llevaba a Lawrence Schneider
                # (Journeyman Tailor) y la enseña Sellandus (Expert Tailor). Los datos de
                # Forever ponían a Lawrence de más; CMaNGOS no, pero tampoco sabe lo
                # que Forever quitó (Heavy Mithril Breastplate: solo Brikk Keencraft). Un
                # instructor de Classic la enseña si lo dicen los dos; si no tienen ninguno en
                # común, vale lo que haya. Si ninguno es del tramo por nivel, tr = los del
                # tramo más bajo de ellos y los nuevos de Forever (Zephras) de ese tramo
                masks = dict(trainers)
                common = who & c["cm_teachers"].get(sid, set())
                classic = {n for n in (common or who) if n in masks and n < FOREVER_NPC_IDS}
                if classic and not any(masks[n] & bit for n in classic):
                    low = min(b for n in classic for b in RANK_BIT.values() if masks[n] & b)
                    at = {n for n in classic if masks[n] & low}
                    at |= {n for n in who if n >= FOREVER_NPC_IDS and masks.get(n, 0) & low}
                    parts.append("tr = { " + ", ".join(str(n) for n in sorted(at)) + " }")
        elif sid in scrolls:
            scroll = scrolls[sid]
            # Nivel que pide el pergamino; si no lo dice, amarilla - 10 (el umbral
            # "naranja" de Forever es 1 en todas: no sirve como nivel de aprender)
            # El nivel del pergamino ya es el de Forever (ItemSparse de Forever): no se
            # le resta el ajuste de Classic (Dark Leather Tunic salía a 50 y pide 75)
            req = c["item_skill"].get(scroll)
            train = req if req else forever_train(max(1, t[1] - 10 + shift.get(sid, 0)))
            parts.append(f"scroll = {scroll}, train = {train}")
            scroll_items.add(scroll)
            if vendor_only_gone(scroll):
                parts.append("gone = true")
            # Todo objeto trae precio de compra en el cliente, lo venda alguien o no: solo
            # vale si algún vendedor lo vende (QuestieDB) y no es de Merchant's Favor (fichas)
            scroll_buy = item_info.get(scroll, (None, 0, 0))[1]
            mf_name = favor_key(c["names"].get(sid)) in favor
            if scroll_buy > 0 and not mf_name and sold_by_vendor(scroll):
                # Lo que cuesta si lo vende un PNJ (quién lo vende se lee de QuestieDB en el juego)
                parts.append(f"scrollPrice = {int(round(scroll_buy))}")
            if scroll in c["item_rep"]:
                parts.append("rep = { %d, %d }" % c["item_rep"][scroll])
            spec = scroll_spec(c, scroll)
            if spec:
                parts.append(f'spec = "{spec}"')
            parts.append(f"sq = {c['item_quality'].get(scroll, 1)}")
        elif sid in c["untaught"] or sid in NOT_TAUGHT:
            # De instructor en Classic, pero en Forever no la enseña ninguno ni tiene
            # pergamino: la ruta no puede usarla (y los venenos de SoD de NOT_TAUGHT)
            parts.append("gone = true")
        elif acquire == "3":
            # Valor propio de Forever: sin instructor ni pergamino (Basic Campfire), básica
            parts.append("basic = true")
        elif t[1] <= 50:
            # De instructor pero no está en CMaNGOS (receta nueva de Forever: Mana Well,
            # Camp Tent...): se aprende al ponerse amarilla y su precio no se sabe.
            # Solo las de nivel bajo: las altas sin instructor ni pergamino son de misión o
            # reputación (Gordok Ogre Suit, Mooncloth Boots...) y no se pueden dar por instructor
            parts.append(f"trainer = true, train = {t[1]}")
        if sid in unlocks:
            sides = []
            for side in ("A", "H"):
                if side in unlocks[sid]:
                    quest, qname, npc = unlocks[sid][side]
                    qname = qname.replace("\\", "\\\\").replace('"', '\\"') if qname else None
                    sides.append(f"{side} = {{ " + (f"q = {quest}, " if quest else "")
                                 + (f'name = "{qname}", ' if qname else "") + f"npc = {npc} }}")
            parts.append("unlock = { " + ", ".join(sides) + " }")
        mf = favor.get(favor_key(c["names"].get(sid)))
        if mf:
            favor_found.add(favor_key(c["names"][sid]))
            parts.append(f"favor = {mf[0]}" + (f", favorRep = {mf[1]}" if mf[1] else ""))
        faction = faction_of(sla[sid])
        if faction:
            parts.append(f'faction = "{faction}"')
        cls = CLASS_ONLY.get(sid) or CLASS_MASKS.get(int(sla[sid].get("ClassMask") or 0))
        if cls:
            parts.append(f'class = "{cls}"')
        parts.append("r = { " + ", ".join("{ %d, %d }" % rq for rq in reagents) + " }")
        if sid in tools:
            parts.append(f"tool = {tools[sid]}")
        if sid in tools2 and tools2[sid] != tools.get(sid):
            parts.append(f"tool2 = {tools2[sid]}")
        if sid in c["stations"]:
            parts.append(f"station = {c['stations'][sid]}")
        if output:
            parts.append(f"out = {{ {output[0]}, {num(output[1])} }}")
            parts.append(f"oq = {c['item_quality'].get(output[0], 1)}")
            if output[0] in c["item_bop"]:
                parts.append("bop = true")
        out.append(f"    [{sid}] = {{ " + ", ".join(parts) + " },")
    if prof == "Enchanting":
        out.append("    -- Conversión de esencias (clic derecho en la bolsa): no es receta ni da puntos")
        for n, (lesser, greater) in enumerate(ESSENCES):
            out.append(f"    [{-(2 * n + 1)}] = {{ name = \"Convertir 3 en 1 mayor\", intermediate = true, conversion = true, "
                       f"t = {{ 1, 1, 1, 1 }}, train = 1, r = {{ {{ {lesser}, 3 }} }}, out = {{ {greater}, 1 }} }},")
            out.append(f"    [{-(2 * n + 2)}] = {{ name = \"Convertir 1 en 3 menores\", intermediate = true, conversion = true, "
                       f"t = {{ 1, 1, 1, 1 }}, train = 1, r = {{ {{ {greater}, 1 }} }}, out = {{ {lesser}, 3 }} }},")
            items.update((lesser, greater))
    for sid in sorted(intermediates):
        reagents, output, low, high = intermediates[sid]
        iname = item_info.get(output[0], (f"Material {output[0]}",))[0].replace('"', '\\"')
        out.append(
            f"    [{sid}] = {{ name = \"{iname}\", intermediate = true, t = {{ 1, {low}, {low}, {high} }}, "
            f"train = {low}, r = {{ " + ", ".join("{ %d, %d }" % rq for rq in reagents) + " }, "
            f"out = {{ {output[0]}, {output[1]} }} }}, -- no da puntos: solo para fabricar el material"
        )
    out.append("  },")
    out.append("}")
    out.append("")
    out.append("-- Herramientas: [categoría] = { objeto, máscara } (un bastón superior cubre a los inferiores)")
    out.append("ES.Data.Tools = ES.Data.Tools or {}")
    tool_masks = c["tool_masks"]
    for cat in sorted(cc for cc in tool_masks if TOOL_ITEMS[cc] in used_tools or any(t == cc for d in (tools, tools2) for t in d.values())):
        out.append(f"ES.Data.Tools[{cat}] = {{ item = {TOOL_ITEMS[cat]}, mask = {tool_masks[cat]}, family = \"{TOOL_FAMILY[cat]}\" }}")
    out.append("")
    used_stations = sorted({f for s, f in c["stations"].items() if s in recipes})
    if used_stations:
        out.append("-- Estaciones: [foco] = { objeto que la pone, nivel que pide ponerla } (ver STATION_ITEMS)")
        out.append("ES.Data.Stations = ES.Data.Stations or {}")
        for f in used_stations:
            item = STATION_ITEMS[f]
            out.append(f"ES.Data.Stations[{f}] = {{ item = {item}, skill = {c['item_skill'].get(item, 0)} }}")
        out.append("")
    out.append("ES.Data.VendorPrices = ES.Data.VendorPrices or {}")
    out.append("ES.Data.SellPrices = ES.Data.SellPrices or {}")
    for i in sorted(items):
        if i in vendor:
            out.append(f"ES.Data.VendorPrices[{i}] = {vendor[i]}")
    for i in sorted(items):
        if i in sell:
            out.append(f"ES.Data.SellPrices[{i}] = {sell[i]}")
    out.append("")
    out.append("-- Nombre de cada objeto (inglés, del cliente): se muestra mientras el juego no lo ha cargado")
    out.append("ES.Data.ItemNames = ES.Data.ItemNames or {}")
    for i in sorted(items):
        if i in item_info and item_info[i][0]:
            iname = item_info[i][0].replace("\\", "\\\\").replace('"', '\\"')
            out.append(f'ES.Data.ItemNames[{i}] = "{iname}"')
    # Los pergaminos, aparte: no están en `items` porque ese conjunto también decide sus
    # precios de vendedor y de venta. Su nombre no siempre es "Recipe: " + el de la
    # receta (Recipe: Elixir of Detect Lesser Invisibility enseña Draught of Detect
    # Lesser Invisibility; Blueprint: Iron Oven, con otro prefijo): la ruta lo muestra tal cual
    out.append("-- Nombre de cada pergamino de receta (inglés, del cliente): no siempre es \"Recipe: \" + el de la receta")
    for i in sorted(scroll_items - items):
        if i in item_info and item_info[i][0]:
            iname = item_info[i][0].replace("\\", "\\\\").replace('"', '\\"')
            out.append(f'ES.Data.ItemNames[{i}] = "{iname}"')
    out.append("")
    out.append("-- Material -> profesión de recolección que lo consigue (393 Desuello, 182 Herboristería, 186 Minería).")
    out.append("-- Sin uso por ahora: reservado para la vía \"Vender en bruto\" de Ganar dinero (docs/PLAN.md, G1).")
    out.append("ES.Data.GatheredBy = ES.Data.GatheredBy or {}")
    for i in sorted(items):
        if i in gathered:
            out.append(f"ES.Data.GatheredBy[{i}] = {gathered[i]}")
    out.append("")

    dest = ADDON / "Data" / f"{prof}.lua"
    dest.parent.mkdir(exist_ok=True)
    dest.write_text("\n".join(out), encoding="utf-8")
    trained = sum(1 for s in recipes if s in fees)
    print(f"{dest}: {len(recipes)} recetas ({trained} de instructor), {len(intermediates)} intermedias "
          f"{sorted(o[1][0] for o in intermediates.values())}, {len(items)} objetos, rangos {ranks}")
    if dropped_dups:
        print(f"  fuera {len(dropped_dups)} repetidas: " + "; ".join(dropped_dups))
    if favor:
        missing = sorted(set(favor) - favor_found)
        print(f"  Merchant's Favor: {len(favor_found)} de {len(favor)} recetas"
              + (f" (sin encontrar: {', '.join(missing)})" if missing else ""))
    for w in not_taught_warnings(c, recipes):
        print("  aviso: " + w)
    if impossible:
        print(f"  fuera {len(impossible)} con materiales que no existen en Forever: "
              + ", ".join(c["names"].get(s, str(s)) for s in sorted(impossible)))
    if unobtainable:
        print(f"  fuera {len(unobtainable)} con pergamino que no se consigue en Forever: "
              + ", ".join(c["names"].get(s, str(s)) for s in sorted(unobtainable)))


if __name__ == "__main__":
    main()

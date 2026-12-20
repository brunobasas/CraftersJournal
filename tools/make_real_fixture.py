"""Saca los datos reales de las pruebas (categorías sense y perf): tus SavedVariables y los
datos de la app (CraftersJournalData), anonimizados y comprimidos en tools/tests/real/.

    python tools/make_real_fixture.py                 de la carpeta de WoW Forever de siempre
    python tools/make_real_fixture.py --wow "D:/WoW/_forever_"
    python tools/make_real_fixture.py --account NOMBRE   (si hay más de una cuenta)

Solo lee: no toca nada de WoW. Se vuelve a lanzar cuando se quiera poner al día (las
pruebas de rendimiento guardan su referencia: después, --update-snapshots en perf).

Anonimizado:
  - personajes: el alquimista (el que más recetas sabe) pasa a ser "Bruno" con el GUID del
    juego simulado (Player-1-00000001, tests/wow.lua); los demás, "Alta", "Altb"...
  - GUID de los demás: Player-1-0000000N; reino: "Realm"
  - vendedores de las subastas (ES.db.track): S1, S2... (el mismo vendedor, el mismo nombre)
  - jugadores de los farmeos de la comunidad: Player1, Player2...
  - fuera los registros de depuración (ledgerLog, scanLog, errorLog)

tools/tests/real/ no se sube a git (.gitignore): son tus precios y tus ventas.
Ver openspec/changes/release-safety-net y docs/TESTS.md.
"""
import argparse
import gzip
import json
import os
import sys
import time
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
OUT = TOOLS / "tests" / "real"
DEFAULT_WOW = Path(r"C:\Program Files (x86)\World of Warcraft\_forever_")

# Lua: anonimiza y serializa (corre en lupa)
ANON = r"""
local db, community, prices, alchemist = ...

-- Personajes: nombres (de las claves "Nombre-Player-...") y GUID
local guids, names = {}, {}
local function NoteChar(key)
  if type(key) ~= "string" then return end
  local name, guid = key:match("^(.-)%-(Player%-%d+%-%x+)$")
  if name and name ~= "" then names[name] = true end
  if guid then guids[guid] = true end
  if key:match("^Player%-%d+%-%x+$") then guids[key] = true end
end
for _, t in ipairs({ db.known or {}, db.lastFullScan or {}, (db.goldBook or {}).chars or {}, db.characters or {} }) do
  for k in pairs(t) do NoteChar(k) end
end
for k, v in pairs(db.keyMoved or {}) do NoteChar(v) end
for _, c in pairs((db.goldBook or {}).chars or {}) do if type(c.name) == "string" then names[c.name] = true end end
-- (claves de antes del parche: "Nombre-Reino")
local realms = {}
for k, v in pairs(db.keyMoved or {}) do
  local realm = k:match("^(.-)%-Alliance$") or k:match("^(.-)%-Horde$")
  if realm and not realm:find("-", 1, true) then realms[realm] = true end
  local n, r = k:match("^([^%-]+)%-(.+)$")
  if n and r and not r:match("^Alliance$") and not r:match("^Horde$") and not r:match("^Player") then
    names[n] = true
    realms[r] = true
  end
end
for k in pairs((db.invest or {}).chars or {}) do
  local n, r = k:match("^([^%-]+)%-(.+)$")
  if n then names[n] = true realms[r] = true end
end

local guidMap, nameMap = {}, {}
local alchemistName
for k in pairs(db.known or {}) do
  local name, guid = k:match("^(.-)%-(Player%-%d+%-%x+)$")
  if guid == alchemist then alchemistName = name end
end
guidMap[alchemist] = "Player-1-00000001"
local glist = {}
for g in pairs(guids) do if g ~= alchemist then glist[#glist + 1] = g end end
table.sort(glist)
for i, g in ipairs(glist) do guidMap[g] = string.format("Player-1-%08d", i + 1) end
if alchemistName then nameMap[alchemistName] = "Bruno" end
local nlist = {}
for n in pairs(names) do if n ~= alchemistName then nlist[#nlist + 1] = n end end
table.sort(nlist)
for i, n in ipairs(nlist) do nameMap[n] = "Alt" .. string.char(96 + i) end
-- (más largos primero: «Ventuura» antes que «Ventura»)
local nameOrder = {}
for n in pairs(nameMap) do nameOrder[#nameOrder + 1] = n end
table.sort(nameOrder, function(a, b) return #a > #b end)
local realmList = {}
for r in pairs(realms) do realmList[#realmList + 1] = r end
table.sort(realmList, function(a, b) return #a > #b end)

local function Plain(s) return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end

local sellers, nSellers = {}, 0
local function Seller(o)
  if o == "?" or o == "" then return o end
  if nameMap[o] then return nameMap[o] end
  if not sellers[o] then nSellers = nSellers + 1 sellers[o] = "S" .. nSellers end
  return sellers[o]
end

local function Str(s)
  s = s:gsub("Player%-%d+%-%x+", function(g) return guidMap[g] or g end)
  for _, r in ipairs(realmList) do s = s:gsub(Plain(r), "Realm") end
  for _, n in ipairs(nameOrder) do
    -- (palabra entera: antes y después, nada que sea letra)
    s = s:gsub("%f[%w\128-\255]" .. Plain(n) .. "%f[^%w\128-\255]", nameMap[n])
  end
  -- Firmas de subastas: ";objeto:cantidad:precio:vendedor="
  s = s:gsub("(;%d+:%d+:%d+:)([^;=]*)(=)", function(a, o, b) return a .. Seller(o) .. b end)
  return s
end

local function Walk(t, seen)
  if type(t) ~= "table" or seen[t] then return t end
  seen[t] = true
  local out = {}
  for k, v in pairs(t) do
    if type(k) == "string" then k = Str(k) end
    if type(v) == "string" then v = Str(v) elseif type(v) == "table" then v = Walk(v, seen) end
    out[k] = v
  end
  return out
end

db.ledgerLog, db.scanLog, db.errorLog = nil, nil, nil
-- (firmas sueltas de la forma antigua: track.sigs con la firma como clave)
for _, tr in pairs(db.track or {}) do
  if type(tr.sigs) == "table" then
    local new = {}
    for sig, n in pairs(tr.sigs) do
      local a, o = sig:match("^(%d+:%d+:%d+:)(.*)$")
      new[a and (a .. Seller(o)) or sig] = n
    end
    tr.sigs = new
  end
end
local newDB = Walk(db, {})

-- Farmeos de la comunidad: el nombre de cada jugador
local players, nPlayers = {}, 0
local function Anon(t, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  if type(t.name) == "string" and (t.class or t.day or t.level) then
    if not players[t.name] then nPlayers = nPlayers + 1 players[t.name] = "Player" .. nPlayers end
    t.name = players[t.name]
  end
  for _, v in pairs(t) do Anon(v, seen) end
end
if community then Anon(community, {}) end

-- Serializar
local function Key(k)
  if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
  if type(k) == "number" then return "[" .. string.format("%.17g", k) .. "]" end
  return "[" .. string.format("%q", k) .. "]"
end
local function Ser(v, out)
  local tv = type(v)
  if tv == "table" then
    out[#out + 1] = "{"
    local n = #v
    for i = 1, n do Ser(v[i], out) out[#out + 1] = "," end
    for k, x in pairs(v) do
      if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then
        out[#out + 1] = Key(k) out[#out + 1] = "=" Ser(x, out) out[#out + 1] = ",\n"
      end
    end
    out[#out + 1] = "}"
  elseif tv == "string" then out[#out + 1] = string.format("%q", v)
  elseif tv == "number" then
    out[#out + 1] = (v == math.floor(v) and math.abs(v) < 1e15) and string.format("%d", v) or string.format("%.17g", v)
  else out[#out + 1] = tostring(v) end
end
local function Dump(name, v)
  local out = { name, " = " }
  Ser(v, out)
  out[#out + 1] = "\n"
  return table.concat(out)
end
local nNames = 0
for _ in pairs(nameMap) do nNames = nNames + 1 end
return Dump("CraftersJournalDB", newDB),
  (community and Dump("CraftersJournalCommunity", community) or "") .. (prices and Dump("CraftersJournalPrices", prices) or ""),
  nNames, #glist + 1, nSellers, nPlayers
"""


def utf8_stdout():
    for s in (sys.stdout, sys.stderr):
        try:
            s.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass


def main():
    utf8_stdout()
    ap = argparse.ArgumentParser(description="Datos reales anonimizados para las pruebas")
    ap.add_argument("--wow", default=str(DEFAULT_WOW), help="carpeta _forever_ de WoW")
    ap.add_argument("--account", help="la carpeta de la cuenta (WTF/Account/<cuenta>)")
    args = ap.parse_args()
    wow = Path(args.wow)
    accounts = [p for p in (wow / "WTF" / "Account").glob("*") if (p / "SavedVariables" / "CraftersJournal.lua").exists()]
    if args.account:
        accounts = [p for p in accounts if p.name == args.account]
    if len(accounts) != 1:
        print("No encuentro una sola cuenta con SavedVariables de Crafter's Journal en " + str(wow) +
              (": hay " + ", ".join(p.name for p in accounts) + " (elige con --account)" if accounts else ""))
        return 2
    sv = accounts[0] / "SavedVariables" / "CraftersJournal.lua"
    app = wow / "Interface" / "AddOns" / "CraftersJournalData" / "Data.lua"

    from lupa import lua51
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(sv.read_text(encoding="utf-8-sig"))
    if app.exists():
        lua.execute(app.read_text(encoding="utf-8-sig"))
    g = lua.globals()
    db = g.CraftersJournalDB
    # El alquimista: el personaje que más recetas sabe (Bruno: Ventura)
    best, alchemist = -1, None
    for key in db.known.keys():
        guid = key[key.find("Player-"):] if "Player-" in key else None
        n = sum(len(list(t.values())) for t in db.known[key].values())
        if guid and n > best:
            best, alchemist = n, guid
    dbsrc, appsrc, n_names, n_guids, n_sellers, n_players = lua.execute(ANON, db, g.CraftersJournalCommunity, g.CraftersJournalPrices, alchemist)

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "db.lua.gz").write_bytes(gzip.compress(dbsrc.encode("utf-8"), 9))
    if appsrc:
        (OUT / "app.lua.gz").write_bytes(gzip.compress(appsrc.encode("utf-8"), 9))
    meta = {
        "made": time.strftime("%Y-%m-%d %H:%M"),
        "savedVariables": time.strftime("%Y-%m-%d %H:%M", time.localtime(sv.stat().st_mtime)),
        "app": time.strftime("%Y-%m-%d %H:%M", time.localtime(app.stat().st_mtime)) if app.exists() else None,
        "dbBytes": len(dbsrc), "appBytes": len(appsrc),
        "characters": n_names, "guids": n_guids, "sellers": n_sellers, "communityPlayers": n_players,
    }
    (OUT / "meta.json").write_text(json.dumps(meta, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Guardado en {OUT.relative_to(TOOLS.parent)}: lo guardado {len(dbsrc) / 1e6:.1f} MB, la app {len(appsrc) / 1e6:.1f} MB "
          f"({n_names} nombres de personaje, {n_guids} GUID, {n_sellers} vendedores, {n_players} jugadores de farmeos, anonimizados)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

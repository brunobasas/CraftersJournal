"""Simula las rutas de 1 a 300 como un jugador que sigue el asistente y las pinta en una web.

Usa el simulador de recados de las pruebas (tools/tests/trips.lua, SimulateRoute) con el
addon cargado igual que en tools/run_tests.py: 8 profesiones x 2 bandos x 2 modos de
compra (por tramos y ruta entera). Cada vuelta del simulador (un paso del asistente) se
apunta: nivel antes y después, qué pide, a quién y dónde, las yardas, las vueltas atrás y
los viajes de más, y dónde se atasca. La web marca lo raro para verlo de un vistazo.

    python tools/sim_web.py                         todas (unos minutos)
    python tools/sim_web.py --only Alchemy Tailoring
    python tools/sim_web.py --faction Horde --mode whole

Escribe dist/simulacion_rutas.html (con los datos dentro: se abre sin servidor) y
dist/simulacion_rutas.json. dist/ no va a git ni al paquete.
"""
import argparse
import json
import os
import re
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import run_tests  # noqa: E402  (el cargador del addon de las pruebas)

ADDON = TOOLS.parent
OUT = ADDON / "dist"
TEMPLATE = TOOLS / "sim_web.html"
PROFS = ["Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Leatherworking", "Tailoring"]
FACTIONS = ["Alliance", "Horde"]
MODES = {"phase": False, "whole": True}

# Lo que corre dentro del Lua de cada trabajo (como una categoría de pruebas sin pruebas)
JOB_LUA = r"""
function SimJob(prof, faction, whole)
  local events = {}
  local t0 = os.clock()
  local ok, res = pcall(SimulateRoute, prof, 1, 300, { faction = faction, whole = whole,
    record = function(e) events[#events + 1] = e end })
  local out = { ok = ok, events = events, secs = os.clock() - t0 }
  if ok then
    out.summary = TripSummary(res)
    out.pending3 = res.pending3
  else
    out.err = tostring(res)
  end
  local plan = ES:LockedPlan(prof)
  local steps = {}
  for _, st in ipairs(plan and plan.steps or {}) do
    steps[#steps + 1] = { from = st.from, to = st.to, id = st.id, name = st.recipe and st.recipe.name or "?",
      learn = st.learnSource }
  end
  out.steps = steps
  out.net = plan and plan.net
  out.ranks = {}
  for _, rk in ipairs(plan and plan.ranks or {}) do out.ranks[#out.ranks + 1] = { cap = rk.cap, skill = rk.skill } end
  out.errors = RECORDED_ERRORS
  return out
end
"""


def job(prof, faction, mode):
    run_tests.utf8_stdout()
    t0 = time.perf_counter()
    try:
        rt = run_tests.Runtime(JOB_LUA, "sim_web")
        res = run_tests.to_py(rt.lua.eval("SimJob")(prof, faction, MODES[mode]))
    except Exception as e:  # el addon no carga, o el simulador revienta fuera del pcall
        res = {"ok": False, "err": str(e), "events": [], "steps": []}
    res.update(prof=prof, faction=faction, mode=mode, wall=round(time.perf_counter() - t0, 1))
    return res


def zones():
    """Los mapas de zona de tools/tests/maps.lua: { id: [continente, xMin, yMin, xMax, yMax, nombre] }."""
    out = {}
    rx = re.compile(r"\[(\d+)\]\s*=\s*\{\s*(\d+),\s*([-\d.]+),\s*([-\d.]+),\s*([-\d.]+),\s*([-\d.]+)\s*\},\s*--\s*(.+)$")
    for line in (TOOLS / "tests" / "maps.lua").read_text(encoding="utf-8").splitlines():
        m = rx.search(line)
        if m:
            mid = int(m.group(1))
            out[mid] = [int(m.group(2))] + [float(m.group(i)) for i in range(3, 7)] + [m.group(7).strip()]
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", nargs="+", metavar="PROFESIÓN", help="solo estas profesiones (Alchemy, Tailoring...)")
    ap.add_argument("--faction", choices=FACTIONS, help="solo este bando")
    ap.add_argument("--mode", choices=list(MODES), help="solo este modo de compra (phase: por tramos; whole: ruta entera)")
    ap.add_argument("-j", "--jobs", type=int, default=max(2, (os.cpu_count() or 2) - 2), help="simulaciones a la vez")
    ap.add_argument("--html-only", action="store_true", help="rehace la web con el último JSON, sin simular")
    args = ap.parse_args()
    run_tests.utf8_stdout()
    if args.html_only:
        write_html((OUT / "simulacion_rutas.json").read_text(encoding="utf-8"))
        return

    jobs = [(p, f, m) for p in (args.only or PROFS) for f in ([args.faction] if args.faction else FACTIONS)
            for m in ([args.mode] if args.mode else list(MODES))]
    t0 = time.perf_counter()
    results = []
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        futures = {pool.submit(job, *j): j for j in jobs}
        for n, fut in enumerate(as_completed(futures), 1):
            r = fut.result()
            s = r.get("summary") or {}
            flag = r.get("err") or s.get("stuck") or ""
            print(f"[{n}/{len(jobs)}] {r['prof']:<15} {r['faction']:<8} {r['mode']:<5} "
                  f"llega a {s.get('reached', '?'):>3} · {s.get('trips', '?'):>3} viajes · "
                  f"{s.get('back', '?')} vueltas atrás · {s.get('avoidable', '?')} de más · {r['wall']} s"
                  + (f"  ⚠ {flag}" if flag else ""), flush=True)
            results.append(r)
    order = {(p, f, m): i for i, (p, f, m) in enumerate(jobs)}
    results.sort(key=lambda r: order[(r["prof"], r["faction"], r["mode"])])

    data = {"generated": time.strftime("%Y-%m-%d %H:%M"), "zones": zones(), "runs": results}
    OUT.mkdir(exist_ok=True)
    blob = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    (OUT / "simulacion_rutas.json").write_text(blob, encoding="utf-8")
    write_html(blob)
    print(f"\n{len(results)} simulaciones en {time.perf_counter() - t0:.0f} s -> {OUT / 'simulacion_rutas.html'}")


def write_html(blob):
    html = TEMPLATE.read_text(encoding="utf-8").replace("/*__DATA__*/null", blob.replace("</", "<\\/"))
    (OUT / "simulacion_rutas.html").write_text(html, encoding="utf-8")


if __name__ == "__main__":
    main()

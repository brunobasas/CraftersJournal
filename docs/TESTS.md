# Pruebas

Un solo comando lanza todas las pruebas del addon y dice sí o no:

```
python tools/run_tests.py
```

Termina con código 0 si todo pasa y con 1 si falla algo. Al final sale un resumen por categoría y la lista de lo que falla. Solo hace falta Python 3 y `lupa` (`pip install lupa`); no hace falta WoW ni tus SavedVariables.

**Cuándo:** al terminar el desarrollo de cada spec o change se lanzan **todas**, y se dice el resultado antes de poner la etiqueta. Mientras se desarrolla basta con la categoría que se toca. Las pruebas no se lanzan en GitHub: la publicación (`.github/workflows/release.yml`) no depende de ellas. Todo junto tarda ~55 s (16 núcleos; lo más largo es `tools/test_ui.py`).

**Cada desarrollo trae su prueba:** lo nuevo o cambiado se comprueba con una prueba nueva o modificada en su categoría. Cada bug arreglado lleva una prueba que falla sin el arreglo y pasa con él; si ese bug ya tenía una prueba marcada como fallo conocido, se le quita la marca.

## Comandos

| Para | Comando |
| --- | --- |
| Todas | `python tools/run_tests.py` |
| Una o varias categorías | `python tools/run_tests.py --only route earn` |
| Con el detalle de cada prueba | `python tools/run_tests.py --only favor -v` |
| Ver las categorías y sus pruebas | `python tools/run_tests.py --list` |
| Aceptar una instantánea que ha cambiado a propósito | `python tools/run_tests.py --only route --update-snapshots` |
| Solo la prueba antigua | `python tools/test_ui.py` (o `--only test_ui`) |

## Qué hay

- `tools/test_ui.py`: la prueba de siempre (más de cien pasos seguidos sobre la interfaz). Sale en el resumen como la categoría `test_ui`.
- `tools/tests/categories/<categoría>.lua`: una por pestaña o pieza del addon. Las obligatorias están en `REQUIRED` de `tools/run_tests.py`; si falta una o no tiene pruebas, es un fallo.

| Categoría | Qué cubre |
| --- | --- |
| `boot` | Carga con lo guardado vacío, antiguo o roto; todos los eventos sin error |
| `data` | Los archivos de `Data/`: recetas, PNJ, fuentes, cajas |
| `locales` | Nombres y textos en los cuatro idiomas; cambiar de idioma con cada pestaña abierta |
| `route` | Subir profesiones: páginas, rutas válidas de las 8 profesiones e instantánea |
| `shopping` | Lista de compra |
| `earn` | Ganar dinero |
| `calculator` | Calculadora |
| `inventory` | Inventario |
| `favor` | Merchant's Favor |
| `collection` | Colección de recetas |
| `invest` | Inversiones: cartera (precio medio, beneficio, comisión, cartera de la cuenta), historial de Auctionator (simulado) y la pestaña |
| `assistant` | Asistente de ruta |
| `auction` | Casa de Subastas: escaneo, precios, historial, compras, vender |
| `vendors` | Vendedores de materiales e instructores |
| `options` | Opciones |
| `whatsnew` | Novedades |
| `trips` | Viajes del asistente: las rutas 1→300 de las 8 profesiones, con los dos bandos y los dos modos de compra, seguidas paso a paso (ver abajo) |
| `farm` | Farmeo: la grabadora de sesiones (tiempo, actividad por origen del botín, tramos por zona, formato A1), el tope de sesiones, el valor con los precios de ahora, la pestaña, el panel, la vista de detalle de un spot (mapa con dónde salen los bichos, % por despojo) y los farmeos de la comunidad (formato A3) |
| `farmmodule` | Farmeo como módulo aparte (`CraftersJournal_Farming`, LoadOnDemand; split-farming-module): sin usarlo no se carga; la pestaña, `/cj farm` o entrar con una sesión en marcha o el panel abierto lo cargan (una vez); desmarcado o sin instalar no hay pestaña, el resto funciona y lo guardado sigue; los nombres de criaturas llegan al cargarlo. Es la única categoría que empieza con el módulo **sin cargar**; en las demás está cargado desde el principio (`LAZY_FARM_CATEGORIES` en `tools/run_tests.py`; `ADDON_STATE`, `ADDON_LOAD_COUNT` y `LoadAddOn` en `tests/wow.lua`) |
| `gold` | Diario de oro (`GoldBook.lua`): saldo diario, ingresos y gastos por categoría según la ventana o la acción, correo con y sin factura, poda de 120 días y la opción (formato en `docs/GOLD_FORMATS.md`) |
| `parity` | Rutas exportadas iguales en la web: cada profesión en 10 situaciones de un personaje (1-300, 150 con Oficial, bolsas, con recetas, iconos de la ruta, AH neutral, reputación, misiones hechas, Minería...) se exporta y se rehace como la web; tiene que salir idéntica. Su instantánea la usa el servidor (ver «El motor de rutas en la web») |
| `sense` | Sentido común con tus datos reales (ver abajo): Ganar dinero (ninguna línea de menos de 1g ni de más de 10 fabricaciones, tope, lista con precios) y las rutas 1-300 (no compra más de lo que gastan los pasos más el colchón; lo fabricado para vender y el colchón en oro como presupuestos) |
| `perf` | Rendimiento con tus datos reales (ver abajo): entrar, abrir cada pestaña, la ruta en su página, Ganar dinero, eventos frecuentes y la Casa de Subastas |
| `engine` | El motor de rutas fuera del juego (`tools/engine/`, lo que usa la web): las rutas 1→300 de las 8 profesiones salen idénticas a las del addon; la ruta de ejemplo para el servidor y «Exportar a la web» (el código, el botón y su ventana) |

- `tools/tests/wow.lua`: la API de WoW simulada. Como en el juego, un marco se crea mostrado, `IsVisible` mira también a los marcos que lo contienen (una página de la ventana cerrada no se ve) y al abrirse o cerrarse una ventana `OnShow` / `OnHide` llegan también a lo que lleva dentro. Simula marcos, eventos, `C_Timer` con cola, AH clásica, bolsas, hechizos, profesiones). También un Auctionator simulado: `InstallAuctionator()` lo carga y `AUCTIONATOR_DAYS[itemID] = { { ago = días, max = cobre }, ... }` es su historial por día (`AUCTIONATOR_FAIL` y `AUCTIONATOR_ROWS` para que falle o devuelva otra forma), `AUCTIONATOR_LATEST[itemID] = { price, age }` el último mínimo de su API pública, y su escaneo completo (`Auctionator.State.FullScanFrameRef`: `AUCTIONATOR_FULL_SCANS` cuenta los lanzados, `AUCTIONATOR_WAITING = true` es su propia cuenta atrás). Su escaneo completo lleva, como el de verdad, su cuenta de 15 min (`Auctionator.SavedState.TimeOfLastReplicateScan`). Con `InstallAuctionator()`, Escanear lanza el escaneo de Auctionator; sin él, o con `ES:SetOption("noAuctionator", false)` («Escanear con Auctionator» desactivada), lo pide el propio addon (con la AH clásica simulada: `QueryAuctionItems` con getAll, `AH_RESPONDS = false` para que el servidor no conteste). La AH moderna de Forever (`C_AuctionHouse.ReplicateItems`) no está simulada: la prueba que la usa se la monta (`auction`).
- `tools/tests/fixtures.lua`: lo guardado en tres estados (`empty`, `scan`, `full`) y los precios de la AH, fijos. Para escaneos grandes, `Fixtures.RealisticAuctions(n, anterior)` da `n` subastas en la forma de `AUCTIONS` con precios repartidos como en una AH real (unas pocas cerca del mínimo y muchas más caras); con las del escaneo anterior, sigue el 70 % de ellas. Lo usan las pruebas de memoria del escaneo de la categoría `auction` (`python tools/run_tests.py --only auction`).
- `tools/tests/framework.lua`: `test`, `expect`… y ayudas para abrir pestañas y calcular rutas.
- `tools/tests/maps.lua`: dónde está cada mapa de zona en su continente (lo genera `tools/gen_map_rects.py` desde las tablas de wago.tools de Classic Era guardadas en `tools/wago/`). `UseRealMaps()` simula con él `C_Map.GetWorldPosFromMapPos` y la posición del jugador (`SIM_POS = { continente, x, y }`): las distancias entre PNJ salen en yardas, como en el juego.
- `tools/tests/trips.lua`: el simulador de recados. `SimulateRoute(prof, desde, hasta, { faction = "Horde", whole = true, trace = true })` empieza junto a la AH de Stormwind u Orgrimmar, empieza la ruta y hace lo que dice el paso actual del asistente: ir al PNJ (y medir el viaje), comprar (lo de la AH llega al correo), recoger el correo, entrenar, comprar recetas y fabricar con lo esperado de cada nivel. Devuelve yardas, viajes, vueltas atrás (volver a un sitio a por algo que ya se podía hacer allí) y viajes de más; `TripSummary(res)` los resume, y `res.log` lleva cada recado con su sitio. Con `inspect = function(nivel, filas, actual)`, mira las filas del asistente en cada paso. Falla si el asistente se atasca (manda fabricar sin materiales o sin la receta). Con `trace`, `res.moves` lleva cada paso y, si se atasca, las filas del asistente y lo que llevas.
- `tools/tests/snapshots/`: las instantáneas guardadas.

Cada prueba corre con el addon recién cargado (un Lua nuevo por prueba), así que da lo mismo lanzar una categoría sola que todas, y en cualquier orden. La hora es fija (`NOW`).

## Escribir una prueba

En el archivo de su categoría:

```lua
test("Ganar dinero: el beneficio es venta menos coste", function()
  OpenPage("money")
  local idea = ...
  expect_eq(idea.profit, idea.sale - idea.cost, "beneficio")
  note("idea: %s", idea.name)            -- sale con -v
end, { state = "full" })                 -- "empty", "scan" (por defecto) o "full"
```

- `expect(cond, "mensaje %s", ...)`, `expect_eq(sale, esperado, "qué")`, `expect_near(sale, esperado, margen, "qué")`, `expect_finite(x, "qué")`.
- `Boot(db)` con `{ boot = false }`: la prueba arranca el addon ella misma, con lo guardado que quiera.
- `OpenMain()`, `OpenPage("money")`, `ProfessionPage("Leatherworking")`, `PlanRoute("Tailoring", 1, 300)`, `ProfessionKeys()`.
- `snapshot("clave", valor)`: compara `valor` con el guardado en `tools/tests/snapshots/<categoría>.json`.
- `SKILLS[skillLine] = { nivel, tope }`, `KNOWN_SPELLS[id] = true`, `BAGS[itemID] = n`, `IN_COMBAT = true`, `FireEvent(...)`, `RunTimers()`: el estado del juego simulado.
- El cliente simulado es el de Forever desde el parche del 21/11/2026: `REALM = ""` (no da el reino) y `GAME_MODE = 14` (el ruleset, `C_GameRules`). `SetGameMode(id)` cambia de ruleset y avisa como el juego; `GAME_MODE = 0` es un modo que aún no ha llegado. Lo guardado de `Fixtures` va con las claves de antes del parche (`"Realm-Alliance"`, `"Bruno-Realm"`) y cada prueba arranca migrándolo (`Keys.lua`). `BadKeys(ES.db)` lista las claves provisionales o vacías que no deben quedar. `tools/test_ui.py` es un cliente anterior: da el reino y no tiene `C_GameRules`.

Además de lo que compruebe la prueba, falla si el addon da un error de Lua, si apunta un error en su registro (`ES:RecordError`), si escribe una variable global sin querer o si llama a un método de marco que no está en la lista de la API real (`WIDGET_API` en `tools/tests/wow.lua`; si el método existe en el juego, se añade ahí).

## Fallos conocidos

Una prueba que destapa un fallo del addon aún sin arreglar se marca con su motivo:

```lua
test("...", function() ... end, { known = "la calculadora no cuenta la comisión de la AH" })
```

Sale aparte en el resumen y no hace fallar el comando. Si empieza a pasar, el resumen avisa («YA PASA») para quitar la marca. Cada fallo conocido se arregla en su propio change.

## Que las rutas no se vuelvan lentas

Cada ruta 1→300 de `route` mide lo que cuesta calcularla, con dos números que no dependen del equipo ni de lo que esté haciendo (con WoW abierto y las pruebas en paralelo, los segundos llegan a duplicarse sin cambiar nada):

- **pasadas** del planificador (`ES.Planner.passes`): cuántas rutas recorre para elegir la mejor;
- **millones de instrucciones** de Lua que ejecuta (contadas con `debug.sethook`).

Con el mismo código salen siempre iguales. Si cualquiera de las dos pasa de la referencia guardada en `tools/tests/snapshots/route.json` en más de un 15%, la prueba falla y dice cuánto ha crecido. Si el aumento es a propósito (la ruta ahora mira más cosas y compensa), se acepta con `--update-snapshots` y se dice en el commit. Los segundos de CPU salen solo como dato (`-v`).

Para declarar un presupuesto en otra prueba: `budget("clave", valor, 0.15, margen_fijo)`.

## Que el asistente no haga andar de más

La categoría `trips` sigue cada ruta 1→300 con el simulador de recados (8 profesiones × 2 bandos × 2 modos de compra: 32 rutas, ~30 s con las pruebas en paralelo). Cada una tiene que llegar al final sin atascarse y sin ninguna vuelta atrás, y sus yardas, viajes y viajes de más son presupuestos (`tools/tests/snapshots/trips.json`): si suben, la prueba falla; si bajan, se avisa para poner al día la referencia con `--update-snapshots`. Los viajes a una receta de otra ciudad, de misión o de botín se apuntan aparte («nivel 3») y no cuentan como de más. Los casos que reportaron los jugadores (Alquimia 225-275 y 200-300) tienen su prueba, marcada como fallo conocido mientras no estén arreglados.

## Instantáneas

La categoría `route` guarda el resumen de la ruta 1→300 de cada profesión (pasos, recetas en orden, coste y paradas) con los precios de las pruebas. Si un cambio de código lo cambia, la prueba falla y enseña la diferencia. Si el cambio es a propósito (o se han regenerado los `Data/`), se acepta con `--update-snapshots` y se sube el `.json` en el mismo commit.

## El motor de rutas en la web

La web (CraftersJournal-Services) calcula las rutas con los mismos archivos del addon: `tools/engine/load.lua` carga `Data/`, `History.lua`, `Market.lua`, `Waypoints.lua` y `Planner.lua` en un entorno Lua aparte, y `tools/engine/host.lua` hace de juego (bolsas, recetas sabidas, escaneo, bando…) leyendo de una tabla de datos. El servidor los copia con `npm run engine:sync` y los corre con un Lua 5.1 para Node.

La categoría `engine` comprueba que el motor suelto da exactamente la ruta del addon. Si el planificador empieza a pedir algo nuevo al juego (otra función de `ES` que lea la API de WoW), esa prueba falla: se añade al anfitrión (`host.lua`). Si la instantánea `engine.json` cambia a propósito, se acepta con `--update-snapshots` y se vuelve a copiar al servidor (`npm run engine:sync`), cuya prueba la compara.

La categoría `parity` va un paso más allá: calcula la ruta de cada profesión como la página de la profesión, en varias situaciones de un personaje de verdad, la exporta con `Export.Encode` y la rehace como la web (el código leído, el contexto y las opciones de `sharedInputs` en `server/src/routes/routes.tsx`). Tiene que salir idéntica al cobre. Cada caso guarda su código y la ruta del addon en `tools/tests/snapshots/parity.json`; `npm run engine:sync` la copia al servidor y su prueba (`test/route-parity.test.ts`, en `npm test`) la rehace con la web de verdad. Si una ruta cambia a propósito: `--update-snapshots`, `npm run engine:sync` y las pruebas del servidor. Si se añade algo del personaje que cambie la ruta (otra opción, otro dato del juego), hay que llevarlo en el código (`Export.lua`) y leerlo en la web, o esta prueba falla.

## Con tus datos reales: sentido común y rendimiento

Las categorías `sense` y `perf` (openspec `release-safety-net`) usan tus datos de verdad: tus SavedVariables y los de
la app (`CraftersJournalData`: precios de la comunidad y farmeos), anonimizados (sin nombres de personajes, GUID, reino
ni jugadores) y comprimidos en `tools/tests/real/`. **No van a git** (son tus precios y tus ventas): se sacan con

```
python tools/make_real_fixture.py
```

Sin ellos, esas dos categorías fallan diciendo cómo sacarlos. Se vuelven a sacar cuando se quiera poner al día; después,
`python tools/run_tests.py --only sense perf --update-snapshots` (cambian los presupuestos). `tools/tests/realdata.lua`
los carga: `RealData("db")`, `RealData("app")` y `BootReal(opts)` (arranca como el alquimista, con Alquimia y Sastrería
a 300, media hora después del último escaneo).

- **`sense`** comprueba que el resultado tiene sentido para un jugador, con umbrales fijos escritos en la prueba
  (`SENSE` al principio de `sense.lua`), no las constantes del addon: si alguien vuelve a poner 40 fabricaciones o el
  mínimo en %, la prueba no se mueve con él. Falla con el código de la 0.80.0 y la 0.80.4 (Minor Arcane Elixir ×40 por
  0,19g). Cambiar un umbral es decisión de Bruno. Las rutas guardan como presupuesto el oro de lo fabricado para vender
  y el del colchón (`snapshots/sense.json`): si suben más de un 10 %, falla.
- **`perf`** mide por «fotogramas» (cada evento, temporizador o clic, lo que congela la pantalla mientras dura; las
  rutas, troceadas por `Jobs.lua` con el reloj de verdad). Presupuesto de millones de instrucciones de cada fase
  (`snapshots/perf.json`, +15 % falla) y dos topes fijos: ningún fotograma de más de 15 millones de instrucciones ni de
  más de 1,5 s. Con la 0.80.4, abrir la ventana y `BAG_UPDATE_DELAYED` se pasan del presupuesto.

Antes de etiquetar, además, la prueba en el juego de ~10 minutos: `docs/PRUEBA_EN_JUEGO.md`.

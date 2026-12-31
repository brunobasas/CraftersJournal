# Formatos del farmeo (A1 y A3)

Los dos formatos que comparte el addon con la app de Windows de Crafter's Journal. Los fija el addon: si hay que cambiarlos, se cambian aquí primero y con `v` nueva. La app y el servidor (repo `CraftersJournal-Services`) usan este documento como acuerdo.

- **A1** (addon → app): las sesiones de farmeo que guarda el addon. La app las **lee**, nunca las escribe: el juego sobrescribe el archivo al salir.
- **A3** (app → addon): el addon de datos `CraftersJournalData`, que la app **escribe** con los farmeos de la comunidad.

El código: `CraftersJournal_Farming/Farm.lua` (A1) y `CraftersJournal_Farming/FarmData.lua` (A3), en el módulo de Farmeo (otro addon, LoadOnDemand, que va en el mismo zip: split-farming-module). El módulo no tiene SavedVariables propias: A1 sigue en `CraftersJournalDB.farm`, del núcleo, y la app lo lee igual. Con el módulo desmarcado no se graban sesiones nuevas, pero lo guardado se queda. Las pruebas que lo comprueban campo a campo: `tools/tests/categories/farm.lua` («la sesión guardada: todos los campos de A1…» y las de la comunidad).

## A1: sesiones guardadas

Archivo: `WTF\Account\<cuenta>\SavedVariables\CraftersJournal.lua`, dentro de la global `CraftersJournalDB`, en `farm`. Es de la cuenta: lleva las sesiones de todos sus personajes.

```lua
CraftersJournalDB = {
  -- ... lo demás del addon ...
  farm = {
    v = 1,                        -- versión de este formato
    current = <sesión en curso>,  -- o nil. La app NO la sube (ver abajo)
    sessions = { <sesión>, ... }, -- paradas, de la más vieja a la más nueva (500 como mucho)
    totals = { [mapID] = { [actividad] = { time = s, money = cobre, items = { [itemID] = n }, mobs = { [npcID] = n } } } },
  },
}
```

### Una sesión parada

```lua
{
  id = "m3k9x0a2qz7b",   -- 12 caracteres de 0-9 y a-z, al azar. Único y no cambia nunca
  started = 1796000000,  -- hora del servidor (GetServerTime, segundos Unix) al pulsar Start
  ended = 1796003720,    -- al pulsar Stop. Siempre mayor que started
  char = "Nombre-Player-1-0000ABCD", -- LOCAL: solo para las vistas del jugador. La app NO lo sube
  realm = "gm14",        -- el reino; en Forever el juego no lo da y va el modo de juego ("gm" + número)
  faction = "Horde",     -- "Horde" o "Alliance"
  level = 52,            -- nivel del personaje al pulsar Start
  class = "MAGE",        -- classFile (en inglés y mayúsculas, igual en todos los idiomas)
  locale = "esES",       -- idioma del cliente (GetLocale)
  addon = "0.78.0",      -- versión del addon; "dev" en la copia de desarrollo
  noShare = true,        -- OBSOLETO: el addon ya no lo pone (todas se comparten); las viejas pueden llevarlo
  segs = {               -- tramos: uno por zona, en el orden en que se pisaron
    {
      mapID = 1446,      -- uiMapID de la zona (mayor que 0; el mismo en todos los idiomas); en una mazmorra, -instanceID (farm-dungeons)
      zone = "Tanaris",  -- LOCAL: el nombre en el idioma del jugador, solo para mostrar
      time = 3100,       -- segundos en marcha en esta zona (sin el tiempo desconectado; desde remove-farm-pause no hay pausa: las sesiones viejas pueden no contar sus pausas)
      instance = false,  -- la zona es una instancia
      runs = 3,          -- opcional, solo en mazmorras (mapID negativo): veces que se entró (farm-dungeons)
      group = false,     -- hubo grupo en algún botín de este tramo
      acts = {           -- por actividad; solo las que tienen algo
        mobs = { money = 1234, loots = 40, items = { [8150] = 12 }, mobs = { [5419] = 31, [5420] = 9 },
                 kills = { 512, 403, 5419, 518, 410, 5420 } },
        skinning = { money = 0, loots = 18, items = { [8170] = 25 } },
      },
    },
  },
}
```

- **Actividades** (claves de `acts`, siempre en inglés): `mobs`, `skinning`, `pickpocket`, `mining`, `herbalism`, `fishing`, `chests`.
- `money`: cobre despojado en esa actividad. `loots`: ventanas de botín de las que entró algo. `items`: unidades por id de objeto, enteras y mayores que 0.
- **Qué cuenta** (farm-only-own-loot): solo lo que despojas tú en el mundo, que sale de una ventana de botín y el chat confirma como «Recibes botín»: cadáveres, vetas y hierbas, pesca, robar bolsillos y cofres del mundo. No cuenta lo que fabricas («Creas»), lo que compras (vendedor o AH), el correo, el comercio, el banco, las recompensas de misión, ni el botín de lo que abres o desencantas de tus bolsas (GUID `Item-`; y sin GUID, si acabas de usar un objeto con botín de las bolsas o de lanzar Desencantar o Forzar cerradura). Una caja o almeja que despojas sí cuenta, valorada por lo que trae de media; su contenido al abrirla, no (no se cuenta dos veces). El dinero sin ventana de botín solo cuenta si es «Tu parte del botín» en grupo. El panel de admin avisa si una sesión trae algo que solo se fabrica (versiones antiguas o tocadas a mano).
- `mobs` (opcional, solo en `mobs`, `skinning` y `pickpocket`): de qué criaturas salieron esos despojos, `{ [npcID] = despojos }`. El npcID es el sexto campo del GUID de origen del botín (`Creature-0-servidor-instancia-zona-npcID-spawn`, también `Vehicle-`); los objetos del mundo, la pesca y lo que se abre en las bolsas no lo llevan. Cada criatura cuenta una vez por ventana de botín de la que entró algo de esa actividad. Las sesiones de antes de añadirlo no lo tienen. Es un campo nuevo: no sube `v`. La vista de detalle de un spot pinta solo los sitios de estas criaturas.
- `kills` (opcional, farm-run-kill-map, solo en `mobs`, `skinning` y `pickpocket`): dónde se mató cada criatura, `{ x, y, npcID, x, y, npcID, ... }`. `x`, `y` son la posición del jugador al abrir el botín (el juego no da la del cadáver) en milésimas del mapa del tramo, enteros de 0 a 1000; `npcID` como en `mobs`. Una terna por cada criatura que suma en `mobs` (la misma regla). Como mucho 500 ternas por actividad y tramo: al llenarse se queda una de cada dos. Las sesiones de antes no lo tienen. Campo nuevo: no sube `v`. El mapa del detalle (y el de la web) pinta las del farmeo elegido en el visor.
- `sell` (opcional, farm-vendor-value, en cualquier actividad): el precio de venta al vendedor del juego de lo que cayó, `{ [itemID] = cobre }`, solo de objetos de `items` con precio mayor que 0. Lo sube la app tal cual y la web valora cada objeto como el addon (`Farm.ItemValue`): el mayor entre el mínimo de la AH menos el 5 % y este precio; así lo que no está en la AH (verdes y azules de mazmorra, grises) vale lo mismo en el widget, en /farms y en el panel de admin. Las sesiones de antes no lo tienen. Campo nuevo: no sube `v`.
- **No hay valores en oro.** El addon los calcula al mostrarlos con los precios del momento; la app sube cantidades (y `sell`, el precio del vendedor, que no cambia).
- La suma de `time` de los tramos nunca pasa de `ended - started`.
- Solo se guardan sesiones con botín, y solo tramos con tiempo o botín y con `mapID` distinto de 0.
- **Mazmorras** (farm-dungeons): Forever no tiene mapas de mazmorra (dentro, `GetBestMapForUnit` da nil). Un tramo dentro de una mazmorra o banda va con `mapID = -instanceID` (el 8.º valor de `GetInstanceInfo`; Zul'Farrak = 209 → `-209`), `instance = true` y `runs`, las veces que se entró. El tiempo pasado fuera entre dos runs de la misma mazmorra (salir, reiniciar, esperar el límite de 5 por hora) sin botín y en menos de 65 min se suma al tramo de la mazmorra. La entrada de cada mazmorra (zona y x, y) está en `Data/Dungeons.lua` y en `server/src/data/dungeons.json` (`tools/gen_dungeons.py`). Campo nuevo: no sube `v`.
- Campos nuevos que no cambien el significado de los de arriba se pueden añadir sin subir `v`: quien lee ignora los que no conoce.

### Qué sube la app

Solo las sesiones de `sessions` que no tienen `noShare`, y de cada una todo menos `char` y `zone`. `noShare` es obsoleto: el addon ya no deja marcarlo (todas las sesiones se comparten), pero las sesiones antiguas que lo llevan se siguen sin subir, como siempre. La app sube las sesiones paradas en cuanto WoW escribe lo guardado (al recargar la interfaz, salir del juego o desconectarse); hasta entonces se quedan guardadas en local. Las reconoce por `id`: subir dos veces la misma no la duplica. Una sesión borrada por el jugador desaparece de `sessions`.

`current` es la sesión en marcha. Tiene los mismos campos menos `ended`, y además tres internos del addon (`running`, `mark`, `mapID`) que no son parte del acuerdo. No se sube hasta que el jugador la para.

### `totals`

Al pasar de 500 sesiones, la más vieja sale de `sessions` y se suma aquí, por zona y actividad. Salen primero las que la app ya subió (`started` ≤ `uploadedThrough` de A3); sin addon de datos, las más viejas. `time` es la suma del tiempo de los tramos que tenían esa actividad (cada actividad de un tramo cuenta el tiempo entero del tramo, como hace el servidor). `mobs` suma el de las sesiones que salen (si lo tenían). La app no lee `totals`: es solo para «Tus farmeos».

### El recorrido (no es parte de A1)

Por dónde anduvo el jugador en cada sesión, para la línea del mapa de la vista de detalle, se guarda **fuera de `farm`**, en `CraftersJournalDB.farmPaths = { [id de la sesión] = { [mapID] = { x1, y1, x2, y2, ..., every = n } } }` (de 0 a 1, 3 decimales; un punto cada 5 s × `every` si se ha movido; 400 puntos por mapa como mucho). Es solo local: la app no lo lee ni lo sube. Se borra con su sesión.

## A3: addon de datos `CraftersJournalData`

La app escribe la carpeta `Interface\AddOns\CraftersJournalData` con un `.toc` y un `Data.lua`. `CraftersJournal.toc` lo lleva en `OptionalDeps`, así que se carga antes que el addon. La primera vez que se crea la carpeta hay que **reiniciar WoW** (no basta `/reload`): avisarlo es cosa de la app.

`Data.lua` define una sola global:

```lua
CraftersJournalCommunity = {
  v = 1,                         -- versión de este formato
  generated = 1796090000,        -- cuándo lo generó el servidor (segundos Unix)
  sharing = true,                -- la cuenta comparte sus farmeos
  member = false,                -- solo para elegir textos: el addon no enseña ni oculta nada con esto
  uploadedThrough = 1796003720,  -- las sesiones paradas con started <= esto ya están en el servidor
  week = "2026-W49",             -- semana ISO de los farmeos de la semana
  total = 50,                    -- farmeos que hay en total
  farms = {                      -- los que le tocan a esta cuenta (los 3 de la semana o todos)
    {
      mapID = 1446, activity = "skinning",
      weekly = true,             -- es uno de los 3 de la semana
      players = 28, sessions = 61, hours = 74.5,
      minLevel = 44, maxLevel = 60,
      moneyPerHour = 1800,       -- cobre por hora de dinero suelto
      crowd = 0.4,               -- opcional: media de OTROS jugadores de la app en el spot a la vez (saturación)
      lootsPerHour = 52.3,       -- opcional: ventanas de botín por hora (para el % por despojo)
      items = { { 8170, 41.2 }, { 8169, 3.1 } },  -- { id de objeto, unidades por hora }
      mobs = { { 2731, 30.5 }, { 2732, 12 } },     -- opcional: { npcID, despojos por hora }
      also = { "skinning" },                       -- opcional: otras actividades de los mismos tramos
      samples = {                                  -- opcional: las sesiones del farmeo (como mucho 30)
        { day = 1795996800, level = 52, seconds = 7200, moneyPerHour = 1650, money = 3300,
          perHourThen = { ["gm15-Horde"] = 31400 }, items = { { 8170, 50, 100 } } },
      },
      note = "Rodea el lago en sentido horario.",  -- opcional: la nota del admin del spot
      group = "jadefire",        -- opcional: clave del farmeo padre (farm-parent-groups)
      groupName = "Jadefire Satyr", -- opcional: su nombre
      runsPerHour = 4.6,         -- opcional, mazmorras (mapID negativo): runs por hora (farm-dungeons)
      runSeconds = 780,          -- opcional, mazmorras: duración media de un run, con el tiempo fuera
    },
  },
  earn = {                       -- opcional (Services add-sales-ledger-web D5): notas de Ganar dinero con tus ventas
    day = "2026-12-23",          -- día (UTC) en que se calcularon; más de 3 días: el addon no las usa
    when = { d = 3, h = 13 },    -- opcional (D17): cuándo se te vende más en 4 semanas; d: 0 = lunes … 6;
                                 -- h: hora (0-23, de los reinos) en que empiezan las 3 horas con más ventas
    items = {                    -- como mucho 400 objetos
      [2589] = { w = 1.3, p = 950, s = "sells", n = 0 },  -- w: peso del orden (0,3 a 1,5); p: tu precio neto real
    },                                                    -- (cobre, 0 si no hay); s: sells|slow|stuck|loss|ok; n: anunciadas
  },
  cards = { cooldowns = 1799154000, sales = 1799154000, earn = 1799154000 }, -- opcional (gold-sales-card): tarjetas de Mi oro que enciende la app, cada una con la
                                 -- hora en que caduca (segundos Unix, a 35 días como mucho); sin ella, no existe
  rec = {                        -- ya no se usa (gold-sales-card): el addon lo ignora
    day = "2026-12-29",          -- día (UTC) en que se calculó
    expires = 1798635600,        -- segundos Unix: pasada esa hora no se enseña; a más de 3 días, tampoco
    ah = "gm14-Horde",           -- opcional: solo en los personajes de esa subasta
    up = {                       -- el mejor primero; como mucho 10
      { i = 13510, s = "up", n = 2, p = 450000, g = 120000 },  -- i: objeto; s: up|hot|ok; n: cantidad; p: precio por
    },                                                         -- unidad (cobre, 0 si no hay); g: oro previsto al día (cobre)
  },
}
```

`cards` y `rec` no cambian `v`. `cards.sales` enciende «Tus ventas» y `cards.cooldowns`, Enfriamientos (`ES.AppCard`, SalesCard.lua). `cards.earn` enciende «Con Ganar dinero» y, con ella, que Ganar dinero use las notas de `earn`: sin `cards.earn`, `earn` no se lee. `rec` («Qué fabricar hoy») se quitó el 29-12.

`earn` no cambia `v`: es un campo opcional. Sale solo si el servidor tiene ventas de la cuenta (ahora, solo para miembros). El addon es igual para todos: si está, Ganar dinero multiplica la puntuación por `w` y enseña `p`, `n` y la marca de `s`; si no, todo sigue igual.

Cómo lo lee el addon (`FarmData.Read`):

- Sin la global, o si no es una tabla con `v` numérica: como si no hubiera app.
- `v` mayor que la que entiende (1): no enseña nada y pide actualizar Crafter's Journal.
- Un farmeo con `mapID` 0 (negativo: mazmorra, farm-dungeons) o con una `activity` que no es de la lista se salta; lo mismo un objeto que no sea `{ número, número }`. Lo demás se ve.
- Enseña **exactamente** los farmeos de `farms`. Si son menos que `total`, dice cuántos más hay.
- `sharing` no cambia nada (enlazar la app es compartir): con `farms` vacío dice que aún no hay farmeos.
- `generated` de hace más de 7 días: se ven igual, con un aviso de cuántos días tienen.
- El oro por hora de cada farmeo lo calcula el addon con los precios del jugador (`moneyPerHour` más unidades por hora por el valor de cada objeto): el servidor no necesita precios.
- El nombre de la zona sale de `mapID` en el idioma del juego.
- La saturación de cada spot (tarjetas de la pestaña Farmeo) sale de `crowd` si viene (lo calcula el servidor con las sesiones subidas que se solapan: con n(t) jugadores en el spot, ∫n² / ∫n − 1, es decir, con cuántos otros coincides de media mientras farmeas allí; 0 = siempre solo; llega por A4 y la app lo copia a A3); si no, de `hours / 168` (horas de la semana entre las horas que tiene la semana). Las dos cuentan solo a los que usan la app: sirven para comparar spots. Niveles: menos de 0,5 libre, menos de 1,5 tranquila, menos de 3 concurrida y desde 3 saturada (`FarmData.SATURATION`). `crowd` es un campo nuevo que no cambia los de antes: no sube `v`, y un archivo sin él se lee igual.
- `lootsPerHour` (opcional, número mayor o igual que 0): ventanas de botín por hora de las sesiones subidas del spot (la suma de `loots` de A1 entre las horas). La vista de detalle de un spot saca de ahí el % aproximado de cada objeto por despojo: sus unidades por hora entre `lootsPerHour`, × 100, hasta 100. Sin él, o roto, ese % sale como «—» (o con tus sesiones, si las tienes allí). Como `crowd`, es un campo nuevo: no sube `v`.
- `mobs` (opcional, solo spots de bichos, desuello y robo): `{ { npcID, despojos por hora }, ... }`, las criaturas que la comunidad despoja en el spot (el servidor junta los `mobs` de A1 de las sesiones publicadas: media recortada por cuenta, como los objetos, y como mucho 12). Un par que no sea `{ número > 0, número > 0 }` se salta. Si no tienes sesiones tuyas con bichos en ese spot, el detalle enseña estas criaturas con sus pines en el mapa y sus despojos por hora; con las tuyas, mandan las tuyas. Campo nuevo: no sube `v`.
- `also` (opcional, farm-combined-activities / farm-cards-like-web): las otras actividades que se hacen en los mismos tramos que la del farmeo, de la que más horas comparte a la que menos. Una entra si los tramos que la tienen suman al menos el 25 % de las horas del farmeo. Lo que no sea una actividad conocida, la propia o una repetida se salta. La tarjeta pinta un icono por actividad y «Desuello + Bichos». En «Mis farmeos», lo mismo sale de tus tramos. Va igual en A4. Campo nuevo: no sube `v`.
- `samples` (opcional, farm-samples-in-addon): las sesiones que forman el farmeo, las mismas que cuenta el servidor para la media (sin grupo ni instancia, de los últimos 180 días), de la más reciente a la más antigua y **como mucho 30** (las más recientes), para no engordar el archivo. Cada una: `day` (inicio del día UTC en que empezó, sin hora), `level` (nivel del personaje), `seconds` (segundos de los tramos que cuentan), `moneyPerHour` (cobre por hora de dinero suelto), `money` (opcional, farm-run-totals: cobre total de dinero suelto de la sesión, entero ≥ 0) e `items` = `{ { itemID, unidades por hora, cantidad }, ... }` (todos los de la sesión, de los que más salen a los que menos, **como mucho 40**; antes 8). La `cantidad` (opcional, farm-run-totals, entero ≥ 1) es lo que cayó en toda la sesión, el recuento real de A1 (no por hora × horas redondeado). No llevan cuenta, personaje, reino ni clase. Va igual en A4 (JSON `[{ "day", "level", "seconds", "moneyPerHour", "money", "items": [[id, porHora, cantidad]] }]`); la app descarta las que no tengan la forma (día entero ≥ 0, nivel entero ≥ 1, segundos enteros > 0, dinero ≥ 0) y los objetos que no sean `{ entero > 0, número > 0 }`; una cantidad o un `money` sin forma no se escriben (el objeto o la muestra, sí). El addon hace lo mismo al leer; sin cantidad (app anterior a 0.1.4) la saca de por hora × duración, y sin `money`, de `moneyPerHour` × duración. El detalle de un spot de la comunidad las enseña en el visor de farmeos (farm-detail-runs): día, nivel, duración, oro por hora (dinero más objetos con tus precios, sin los raros del farmeo, como la media) y la tabla Objeto · Cantidad · /h · Valor (lo que vale esa cantidad) con el dinero suelto; por oro por hora o por fecha, con «Lo normal» (con 4 o más, las que se salen 1,5 veces el rango intercuartílico van marcadas y no cuentan en el rango; como la web). Sin muestras, no sale. `perHourThen` (opcional, farm-best-run-then): `{ ["gm15-Horde"] = cobre/h, … }`, el oro por hora de aquel día en cada Casa de Subastas con precios esos días, que calcula el servidor al agregar con su historial por día (`price_daily`: la mediana del último escaneo del día o el mínimo; si ese día no hay, el anterior más cercano, como mucho 7 días antes; sin los raros del farmeo). La app solo copia claves `gm<n>-Alliance|Horde` con números ≥ 0. El addon usa el de su AH: la casilla «Mejor farmeo» es el farmeo que más ganó su día (sin él, el de hoy), con su fecha, lo que ganó su día y «hoy valdría X/h»; el visor añade «ese día X/h». Campos nuevos: no suben `v`.
- `kills` en cada muestra (opcional, farm-run-kill-map): las muertes de esa sesión en el spot, `{ x, y, npcID, ... }` como en A1, repartidas por el servidor hasta **60 ternas**. Va igual en A4 (`"kills": [x, y, npc, ...]`); la app solo lo copia si es una lista de enteros de largo múltiplo de 3 (x, y de 0 a 1000, npc > 0), con el mismo tope, y el addon salta las ternas sin forma. El visor del detalle pinta en el mapa las del farmeo elegido; sin ellas (sesiones de antes), los sitios de aparición con una nota. Campo nuevo: no sube `v`.
- `killed` en cada muestra (opcional, farm-kill-counts, solo en los farmeos de `mobs`): los bichos matados en esa sesión, un entero ≥ 0, la suma de A1 `acts.mobs.mobs` (o `acts.mobs.loots` en las sesiones que no lo apuntan). Va igual en A4 (`"killed": 40`); la app solo lo copia si es un entero ≥ 0 y el addon salta lo que no lo sea. El visor lo enseña en la línea del farmeo, «40 bichos (53/h)». Campo nuevo: no sube `v`.
- `class` y `name` en cada muestra (opcionales, farm-filters): la clase (`"PRIEST"`, una de las 9) y el nombre del personaje que firma el farmeo (solo letras, de 2 a 12; sin reino ni GUID). Y en el farmeo, `classes = { { "ROGUE", 12 }, { "MAGE", 3 } }` (opcional): cuántas sesiones de cada clase, de la que más a la que menos (todas las del farmeo, no solo las 30 muestras); sin él, el addon las cuenta de las muestras. Van igual en A4 (`"class"`, `"name"`, `"classes"`); la app solo copia lo que tiene la forma. Sin ellos (app de antes), el filtro de clase no quita nada. El nombre sale de la clave del personaje de A1 (`char`, «Nombre-GUID»), que la app ya lee. Campos nuevos: no suben `v`.
- `mapID` del farmeo: un entero distinto de 0; negativo = mazmorra (farm-dungeons). Hasta farm-filters el addon tiraba los negativos al leer A3.
- `note` (opcional, farm-spot-note): la nota que el admin escribe en /admin para ese spot (mapa + actividad), un comentario corto sobre cómo farmearlo. Texto sin espacios de más, **como mucho 300 caracteres** y **sin enlaces** (el servidor no los deja guardar y la app no escribe una nota con `http`, `://` o `www.`: en el juego no puede haberlos). Va igual en A4 (`"note": "…"`); sin nota, no va el campo. El addon la lee sin espacios de más (vacía o que no es texto, nada) y el detalle del spot la pinta bajo las cifras, a la derecha del mapa, con la misma cita entre comillas que la ruta (`line.quote`); sin nombre de quien la escribe. Campo nuevo: no sube `v`.
- `group` y `groupName` (opcionales, farm-parent-groups): el **farmeo padre** del spot, para no mezclar en la misma zona y actividad farmeos distintos (en Felwood, los sátiros con los mocos). `group` es la clave (`[a-z0-9][a-z0-9-]{0,39}`, p. ej. `jadefire`) y `groupName` su nombre (como mucho 40 caracteres, sin enlaces). El servidor lo calcula solo (la familia del bicho con más botines en bichos, desuello y robo; la recolección es toda la zona) y el admin lo puede cambiar en /admin. Sin padre (toda la zona) no van los campos. Van igual en A4. El addon hace **un spot por mapa + actividad + `group`** y pinta `groupName` tras la actividad («Bichos · Jadefire Satyr»); tus propios farmeos de esa zona y actividad se juntan con el spot de la comunidad solo si la zona tiene uno. Campos nuevos: no sube `v`.
- **Un spot por mazmorra y por bicho** (one-spot-per-dungeon, 2026-12-23): una mazmorra (`mapID` negativo) es un solo farmeo, sin `group`, y en el mundo abierto matar y desollar a la misma familia es el mismo. En los dos casos la `activity` es `mobs`, y lo que se hizo de verdad (robar, desuello, hierbas...) va en `also`: la actividad principal de cada sesión sale siempre, aunque no llegue al 25 % de las horas. `lootsPerHour` y `killed` son solo de la actividad `mobs`: desollar o robar no es otra muerte, y una sesión que no apuntó `mobs` no lleva `killed`. Los campos y su forma no cambian, así que no sube `v`. Un archivo de antes, con la mazmorra partida, lo junta el addon al leerlo (`FarmData.Read`). Filtrar por una actividad encuentra también los spots juntos que la llevan en `also`.

Ningún texto de esta parte lleva enlaces, precios ni peticiones de pago (política de addons de Blizzard).

## Por comprobar en el juego

Los ids de los hechizos de recolección (`Farm.GATHER_SPELLS`) y los tipos de GUID del origen del botín son los de Classic. En Forever están por comprobar con `/cj sonda` (change `add-farming-tab`, tarea 1.1). No cambian el formato: solo en qué actividad cae cada botín.

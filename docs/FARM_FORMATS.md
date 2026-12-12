# Formatos del farmeo (A1 y A3)

Los dos formatos que comparte el addon con la app de Windows de Crafter's Journal. Los fija el addon: si hay que cambiarlos, se cambian aquí primero y con `v` nueva. La app y el servidor (repo `CraftersJournal-Services`) usan este documento como acuerdo.

- **A1** (addon → app): las sesiones de farmeo que guarda el addon. La app las **lee**, nunca las escribe: el juego sobrescribe el archivo al salir.
- **A3** (app → addon): el addon de datos `CraftersJournalData`, que la app **escribe** con los farmeos de la comunidad.

El código: `Farm.lua` (A1) y `FarmData.lua` (A3). Las pruebas que lo comprueban campo a campo: `tools/tests/categories/farm.lua` («la sesión guardada: todos los campos de A1…» y las de la comunidad).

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
      mapID = 1446,      -- uiMapID de la zona (mayor que 0; el mismo en todos los idiomas)
      zone = "Tanaris",  -- LOCAL: el nombre en el idioma del jugador, solo para mostrar
      time = 3100,       -- segundos en marcha en esta zona (sin pausas ni tiempo desconectado)
      instance = false,  -- la zona es una instancia
      group = false,     -- hubo grupo en algún botín de este tramo
      acts = {           -- por actividad; solo las que tienen algo
        mobs = { money = 1234, loots = 40, items = { [8150] = 12 }, mobs = { [5419] = 31, [5420] = 9 } },
        skinning = { money = 0, loots = 18, items = { [8170] = 25 } },
      },
    },
  },
}
```

- **Actividades** (claves de `acts`, siempre en inglés): `mobs`, `skinning`, `pickpocket`, `mining`, `herbalism`, `fishing`, `chests`.
- `money`: cobre despojado en esa actividad. `loots`: ventanas de botín de las que entró algo. `items`: unidades por id de objeto, enteras y mayores que 0.
- `mobs` (opcional, solo en `mobs`, `skinning` y `pickpocket`): de qué criaturas salieron esos despojos, `{ [npcID] = despojos }`. El npcID es el sexto campo del GUID de origen del botín (`Creature-0-servidor-instancia-zona-npcID-spawn`, también `Vehicle-`); los objetos del mundo, la pesca y lo que se abre en las bolsas no lo llevan. Cada criatura cuenta una vez por ventana de botín de la que entró algo de esa actividad. Las sesiones de antes de añadirlo no lo tienen. Es un campo nuevo: no sube `v`. La vista de detalle de un spot pinta solo los sitios de estas criaturas.
- **No hay valores en oro.** El addon los calcula al mostrarlos con los precios del momento; la app sube cantidades.
- La suma de `time` de los tramos nunca pasa de `ended - started`.
- Solo se guardan sesiones con botín, y solo tramos con tiempo o botín y con `mapID` mayor que 0.
- Campos nuevos que no cambien el significado de los de arriba se pueden añadir sin subir `v`: quien lee ignora los que no conoce.

### Qué sube la app

Solo las sesiones de `sessions` que no tienen `noShare`, y de cada una todo menos `char` y `zone`. `noShare` es obsoleto: el addon ya no deja marcarlo (todas las sesiones se comparten), pero las sesiones antiguas que lo llevan se siguen sin subir, como siempre. La app sube las sesiones paradas en cuanto WoW escribe lo guardado (al recargar la interfaz, salir del juego o desconectarse); hasta entonces se quedan guardadas en local. Las reconoce por `id`: subir dos veces la misma no la duplica. Una sesión borrada por el jugador desaparece de `sessions`.

`current` es la sesión en marcha o en pausa. Tiene los mismos campos menos `ended`, y además tres internos del addon (`running`, `mark`, `mapID`) que no son parte del acuerdo. No se sube hasta que el jugador la para.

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
        { day = 1795996800, level = 52, seconds = 3600, moneyPerHour = 1650, items = { { 8170, 40 } } },
      },
    },
  },
}
```

Cómo lo lee el addon (`FarmData.Read`):

- Sin la global, o si no es una tabla con `v` numérica: como si no hubiera app.
- `v` mayor que la que entiende (1): no enseña nada y pide actualizar Crafter's Journal.
- Un farmeo sin `mapID` mayor que 0 o con una `activity` que no es de la lista se salta; lo mismo un objeto que no sea `{ número, número }`. Lo demás se ve.
- Enseña **exactamente** los farmeos de `farms`. Si son menos que `total`, dice cuántos más hay.
- `sharing` no cambia nada (enlazar la app es compartir): con `farms` vacío dice que aún no hay farmeos.
- `generated` de hace más de 7 días: se ven igual, con un aviso de cuántos días tienen.
- El oro por hora de cada farmeo lo calcula el addon con los precios del jugador (`moneyPerHour` más unidades por hora por el valor de cada objeto): el servidor no necesita precios.
- El nombre de la zona sale de `mapID` en el idioma del juego.
- La saturación de cada spot (tarjetas de la pestaña Farmeo) sale de `crowd` si viene (lo calcula el servidor con las sesiones subidas que se solapan: con n(t) jugadores en el spot, ∫n² / ∫n − 1, es decir, con cuántos otros coincides de media mientras farmeas allí; 0 = siempre solo; llega por A4 y la app lo copia a A3); si no, de `hours / 168` (horas de la semana entre las horas que tiene la semana). Las dos cuentan solo a los que usan la app: sirven para comparar spots. Niveles: menos de 0,5 libre, menos de 1,5 tranquila, menos de 3 concurrida y desde 3 saturada (`FarmData.SATURATION`). `crowd` es un campo nuevo que no cambia los de antes: no sube `v`, y un archivo sin él se lee igual.
- `lootsPerHour` (opcional, número mayor o igual que 0): ventanas de botín por hora de las sesiones subidas del spot (la suma de `loots` de A1 entre las horas). La vista de detalle de un spot saca de ahí el % aproximado de cada objeto por despojo: sus unidades por hora entre `lootsPerHour`, × 100, hasta 100. Sin él, o roto, ese % sale como «—» (o con tus sesiones, si las tienes allí). Como `crowd`, es un campo nuevo: no sube `v`.
- `mobs` (opcional, solo spots de bichos, desuello y robo): `{ { npcID, despojos por hora }, ... }`, las criaturas que la comunidad despoja en el spot (el servidor junta los `mobs` de A1 de las sesiones publicadas: media recortada por cuenta, como los objetos, y como mucho 12). Un par que no sea `{ número > 0, número > 0 }` se salta. Si no tienes sesiones tuyas con bichos en ese spot, el detalle enseña estas criaturas con sus pines en el mapa y sus despojos por hora; con las tuyas, mandan las tuyas. Campo nuevo: no sube `v`.
- `also` (opcional, farm-combined-activities / farm-cards-like-web): las otras actividades que se hacen en los mismos tramos que la del farmeo, de la que más horas comparte a la que menos. Una entra si los tramos que la tienen suman al menos el 25 % de las horas del farmeo. Lo que no sea una actividad conocida, la propia o una repetida se salta. La tarjeta pinta un icono por actividad y «Desuello + Bichos». En «Mis farmeos», lo mismo sale de tus tramos. Va igual en A4. Campo nuevo: no sube `v`.
- `samples` (opcional, farm-samples-in-addon): las sesiones que forman el farmeo, las mismas que cuenta el servidor para la media (sin grupo ni instancia, de los últimos 180 días), de la más reciente a la más antigua y **como mucho 30** (las más recientes), para no engordar el archivo. Cada una: `day` (inicio del día UTC en que empezó, sin hora), `level` (nivel del personaje), `seconds` (segundos de los tramos que cuentan), `moneyPerHour` (cobre por hora de dinero suelto) e `items` = `{ { itemID, unidades por hora }, ... }` (los que más salen, **como mucho 8**). No llevan cuenta, personaje, reino ni clase. Va igual en A4 (JSON `[{ "day", "level", "seconds", "moneyPerHour", "items": [[id, porHora]] }]`); la app descarta las que no tengan la forma (día entero ≥ 0, nivel entero ≥ 1, segundos enteros > 0, dinero ≥ 0) y los objetos que no sean `{ entero > 0, número > 0 }`. El addon hace lo mismo al leer. El detalle de un spot de la comunidad las enseña en «Muestras (N)»: día, nivel, duración, oro por hora (dinero más objetos con tus precios, sin los raros del farmeo, como la media) y lo que más cayó; por oro por hora o por fecha, de 10 en 10, con «Lo normal: de X a Y por hora» (con 4 o más, las que se salen 1,5 veces el rango intercuartílico van marcadas y no cuentan en el rango; como la web). Sin muestras, no sale la sección. Campo nuevo: no sube `v`.

Ningún texto de esta parte lleva enlaces, precios ni peticiones de pago (política de addons de Blizzard).

## Por comprobar en el juego

Los ids de los hechizos de recolección (`Farm.GATHER_SPELLS`) y los tipos de GUID del origen del botín son los de Classic. En Forever están por comprobar con `/cj sonda` (change `add-farming-tab`, tarea 1.1). No cambian el formato: solo en qué actividad cae cada botín.

# Escaneos de la AH que lee la app

La app de Windows de Crafter's Journal (repositorio Services, change `add-auction-scans`) lee del archivo de SavedVariables el último escaneo de cada Casa de Subastas y lo sube al servidor (formato A5). Si cambias lo de abajo, la app deja de entenderlo: avisa y cambia antes la app.

## Qué lee

`CraftersJournalDB.scans[clave]`, lo que escribe `Scanner:WriteScan` (Scanner.lua) al acabar cada escaneo, en los dos modos de escaneo:

```lua
CraftersJournalDB.scans["gm15-Horde"] = {
  time = 1796000000,   -- hora del escaneo (time())
  total = 12345,       -- subastas
  unique = 3456,       -- objetos distintos
  ownerPct = 80,
  items = {
    [2589] = { listings = 12, quantity = 200, minUnit = 45, avgUnit = 58, median = 60,
               sellers = 7, topShare = 0.4, ladder = { 45, 30, 50, 20 } },
  },
}
```

- **Clave**: `ES:RealmKey()` (Keys.lua), `gm<modo>-<bando>`. La app solo sube claves con esa forma: las provisionales (`pending-…`) y las antiguas (`<reino>-<bando>`) no.
- **Lo que se sube de cada objeto**: `itemID` (la clave de `items`), `minUnit`, `quantity`, `listings`, `median`, `avgUnit` (redondeados; `0` si falta). Un objeto sin `minUnit`, `quantity` o `listings` no se sube.
- **Escalera de precios** (`community-price-ladder`, 2026-12-08): `ladder` (`{ p1, q1, p2, q2, ... }`, precio por unidad y unidades, de menor a mayor) se sube detrás de las seis columnas de cada objeto (A5: `[itemID, mínimo, unidades, subastas, mediana, media, p1, q1, ...]`, como mucho 40 escalones). Así la web y los precios de la comunidad cuestan comprar muchas unidades como tu propio escaneo.
- **No se sube**: `sellers`, `topShare`, `ownerPct`, ni `history`, `track` o nombres de vendedores.
- **Región**: no está en los SavedVariables; la app la lee de `WTF\Config.wtf` (`SET portal "eu"`).

## Qué puede cambiar sin avisar

Añadir campos nuevos a un escaneo o a un objeto (la app los ignora). Lo que no: cambiar el nombre o el significado de `time`, `total`, `items` o de los cinco campos de arriba, o la forma de la clave.

## Las Casas de Subastas que juegas (`seenHouses`)

Para pedir solo los precios de la comunidad que te sirven (change `community-prices-source`; `free-community-prices` en Services), el addon apunta la clave de la Casa de Subastas de cada personaje al entrar (`Keys.NoteSeen`, Keys.lua):

```lua
CraftersJournalDB.seenHouses = { ["gm15-Horde"] = 1796000000, ["gm14-Alliance"] = 1795000000 } -- clave = última vez que se vio (time())
```

- Solo claves `gm<modo>-<bando>` de las que da el cliente: nunca las provisionales (`pending-…`), la última buena guardada ni las antiguas (`<reino>-<bando>`).
- Se borra la que lleva más de 60 días sin verse (`Keys.SEEN_DAYS`).
- La app junta las de todas las cuentas de WoW del PC y pide `GET /api/v1/prices?houses=…` (hasta 12, las vistas más tarde primero). Sin `seenHouses` (addon viejo), las claves de `CraftersJournalDB.scans`; si tampoco, toda la región.
- No cambiar el nombre ni la forma (clave → hora) sin cambiar antes la app.

# Precios de la comunidad que escribe la app

A todo el que tiene la app enlazada (sea miembro o no), la app escribe en `CraftersJournalData\Data.lua`, después de `CraftersJournalCommunity`, el último escaneo de la comunidad de cada Casa de Subastas que juega (`seenHouses`):

```lua
CraftersJournalPrices = { v = 1, region = "eu", generated = 1796090000,
  houses = { ["gm15-Horde"] = { time = 1796089000, total = 120,
    items = ";2589:45:200:12:60:58;2772:1500:40:5:0:0;",
    history = ";2589=20781:40,20785:44,20787:45;",
    ladder = ";2589=45,30,50,20;" } } }
```

- `items`: `;itemID:mínimo:unidades:subastas:mediana:media;`, cobre por unidad, `0` = no se sabe.
- Lo lee `CommunityPrices.lua`: `ES:CurrentScan()` da tu escaneo o, si es al menos 1 h más nuevo (o no tienes) y tiene menos de 72 h (`CP.MAX_AGE`), el de la comunidad, con la forma de `CraftersJournalDB.scans[clave]` y `community = true` (sin `sellers` ni `topShare`; con `ladder` si la casa la trae).
- `ladder` (opcional, `community-price-ladder`): la escalera de precios, `;itemID=p1,q1,p2,q2;`. `CP.ReadLadders` la pone en `items[id].ladder` de los objetos de `items`, solo con un número par de valores mayores que 0; `scan.ladders` = cuántos la llevan (con alguno, el tooltip ya no dice que falta la escalera). Campo nuevo: `v` sigue en 1 para que los addons de antes sigan leyendo `items`. Nunca se guarda en `CraftersJournalDB`.
- La cabecera dice de dónde salen y cuánto tienen («Precios: comunidad · hace 25 min» / «Precios: tu escaneo · hace 3 h», `CP.SourceText`), con tooltip; el tooltip del Total de las rutas también.
- Con otra `v`, el addon no lo usa. Sin la app, la global no está.
- `history` (opcional, free-community-prices 3.4): los 7 días de la comunidad, solo de la Casa de Subastas que juegas ahora (la de `seenHouses` vista más tarde). `;itemID=día:precio,día:precio;` con los días desde 1970 (como `Invest.Day()`) y el precio, el último mínimo de cada día (`price_daily.last_min` del servidor); solo objetos con 2 días o más. Lo lee `CP.HistoryDays(itemID)`: Inversiones (`PriceHistory:Get`, modo Crafter's Journal) lo usa solo si no tienes días tuyos del objeto, con `source = "community"` («De la comunidad, hoy»). No se guarda en `CraftersJournalDB`. En el modo Auctionator no se usa.
- La app pide los precios en cada sincronización, al ver arrancar WoW y cada 60 min con WoW abierto (nunca más de una vez cada 10 min), y al pedirlos sin sincronizar cambia solo la parte `CraftersJournalPrices` de `Data.lua` (siempre al final). El addon lo lee al cargar: hace falta `/reload`. Comprobado en el juego (2026-12-08, WoW Forever, QA-07 de CraftersJournal-Services): `/reload` relee un `CraftersJournalData\Data.lua` cambiado con WoW abierto; no hace falta reiniciar el cliente.

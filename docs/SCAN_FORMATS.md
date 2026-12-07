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
- **No se sube**: `sellers`, `topShare`, `ladder`, `ownerPct`, ni `history`, `track` o nombres de vendedores.
- **Región**: no está en los SavedVariables; la app la lee de `WTF\Config.wtf` (`SET portal "eu"`).

## Qué puede cambiar sin avisar

Añadir campos nuevos a un escaneo o a un objeto (la app los ignora). Lo que no: cambiar el nombre o el significado de `time`, `total`, `items` o de los cinco campos de arriba, o la forma de la clave.

# Precios de la comunidad que escribe la app

Para los miembros, la app escribe en `CraftersJournalData\Data.lua`, después de `CraftersJournalCommunity`, el último escaneo de la comunidad de cada Casa de Subastas de su región:

```lua
CraftersJournalPrices = { v = 1, region = "eu", generated = 1796090000,
  houses = { ["gm15-Horde"] = { time = 1796089000, total = 120,
    items = ";2589:45:200:12:60:58;2772:1500:40:5:0:0;" } } }
```

- `items`: `;itemID:mínimo:unidades:subastas:mediana:media;`, cobre por unidad, `0` = no se sabe.
- Lo lee `CommunityPrices.lua`: `ES:CurrentScan()` da tu escaneo o, si es al menos 1 h más nuevo (o no tienes), el de la comunidad, con la forma de `CraftersJournalDB.scans[clave]` y `community = true` (sin `ladder`, `sellers` ni `topShare`). Nunca se guarda en `CraftersJournalDB`.
- Con otra `v`, el addon no lo usa. Sin membresía, la global no está.

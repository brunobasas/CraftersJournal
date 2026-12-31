# Formato del diario de oro

El diario de oro que guarda el addon (`GoldBook.lua`, openspec `add-gold-book`) para un futuro libro de oro con gráficas en la web. La app de Windows de Crafter's Journal lo **lee** de los SavedVariables y lo sube al servidor (formato A6, documentado en `CraftersJournal-Services`). La app nunca lo escribe: el juego sobrescribe el archivo al salir. Lo fija el addon: si hay que cambiarlo, se cambia aquí primero y con `v` nueva.

Las pruebas que lo comprueban: `tools/tests/categories/gold.lua`.

## Dónde

Archivo: `WTF\Account\<cuenta>\SavedVariables\CraftersJournal.lua`, dentro de la global `CraftersJournalDB`, en `goldBook`. Es de la cuenta: lleva los personajes de todos los reinos que hayan entrado con el addon.

```lua
CraftersJournalDB = {
  -- ... lo demás del addon ...
  noGoldBook = true,           -- (solo si el jugador desactivó «Guardar el historial de oro»)
  goldBook = {
    v = 1,                     -- versión de este formato
    chars = {
      ["Bruno-Player-5826-0A1B2C3D"] = {   -- ES:CharKey(): "<nombre>-<GUID>"
        name = "Bruno",
        realmKey = "gm14-Horde",           -- la AH: "gm<modo>-<bando>" (puede faltar)
        class = "WARRIOR",                 -- token de UnitClass, en inglés (puede faltar)
        level = 60,                        -- el último visto
        days = {
          ["2026-12-13"] = {               -- fecha del PC (hora local), "AAAA-MM-DD"
            gold = 1234567,                -- cobre: el último GetMoney() visto ese día
            inc = { vendor = 5300, ah = 120000 },  -- cobre ganado por categoría
            out = { repair = 2200, taxi = 300 },   -- cobre gastado por categoría (positivo)
          },
        },
        -- (add-gold-statement) cada cambio de dinero, para el extracto; 90 días y 5.000 por personaje (20.000 en la cuenta); después, a `old`
        moves = {
          { t = 1766570000, d = 95000, c = "ah", g = 1329567,     -- hora Unix, cobre (+/-), categoría, oro después
            k = "sale", i = 2589, n = 20, nm = "Linen Cloth" },   -- si se supo: tipo (sale, buy, post, vsale, vbuy), objeto
          { t = 1766570100, d = 185, c = "loot", g = 1329752,
            z = "Tanaris", x = 5 },                               -- botín y misiones: zona y veces (sumados)
          { t = 1766570200, d = -2000, c = "mail", g = 1327752,
            p = "Ana" },                                          -- correo y comercio: con quién
        },
        -- (gold-history-forever, 0.80.10) los movimientos viejos, sumados por día; no se borra
        old = {
          ["2026-12-13"] = "vendor,vsale,2589,,,+,5300,20,2;loot,,,Tanaris,,+,925,0,25",
        },
      },
    },
  },
}
```

- `inc` y `out` pueden faltar (día sin movimientos) y sus categorías solo salen si hubo algo.
- `gold` puede faltar en un día raro (lo guardado roto se limpia, pero la app no debe fallar). Sin `gold`, la app no sube ese día.
- Los días **no se borran** (hasta la 0.80.9, solo 120), tampoco los de un personaje que no entra. La app sube los que cambian; el servidor guarda 730.
- `old` (gold-history-forever): un texto por día; filas separadas por `;` y campos por `,`: categoría, tipo, objeto, zona, persona, signo (`+`/`-`), cobre, unidades, veces. Un campo vacío es «no se sabe»; dentro de un campo, `% , ; " \` y los de control van como `%XX`. Un movimiento está en `moves` o sumado en `old`, nunca en los dos: el detalle de un día es la suma de ambos. Una app vieja lo ignora.
- Por qué un texto: el juego no carga un archivo con más de 262.143 valores distintos. Entonces el addon arranca vacío y al salir pisa el archivo.
- La clave de `chars` (`ES:CharKey()`) no debe cambiar: el servidor identifica al personaje por ella (nombre y `realmKey` van como datos).
- `moves` (add-gold-statement) es para el extracto de Mi oro y de la app: la app lo lee en el PC y **no lo sube**. La versión sigue en 1: una app vieja lo ignora. Σ `d` de un día = ganado − gastado de ese día.
- (24-12) `z`, `x` y `p` son opcionales: el botín y las misiones seguidos de la misma zona y día van en un solo movimiento con `x` veces (un contador, no una fila por bicho); el correo y el comercio guardan con quién (`p`). Los movimientos viejos no los tienen.
- (25-12, gold-log-truth) `k = "buy"`: compra de la subasta, con su objeto al recogerla del correo. Vender varios objetos a la vez deja un movimiento por objeto. `goldBook.logFix = 1`: ya se corrigió, una vez, lo que la 0.80.9 guardó con otra categoría u otro objeto; puede cambiar las categorías de días pasados, nunca su neto.
- Los totales del día son **absolutos**: la app puede subir el mismo día varias veces (el servidor lo sustituye).

## Categorías

| Clave | Qué |
| --- | --- |
| `ah` | Con la Casa de Subastas abierta (depósitos, compras, anuncios cancelados) y el dinero cobrado del correo con factura de la AH (`GetInboxInvoiceInfo`: ventas, pujas devueltas) |
| `mail` | Otro dinero del correo, franqueo al mandar (`SendMail`), contra reembolso y cualquier cambio con el buzón abierto |
| `vendor` | Con un vendedor abierto: vender y comprar |
| `repair` | Reparar todo (`RepairAllItems`) o reparar un objeto con el vendedor en modo reparar |
| `trainer` | Con un instructor abierto |
| `taxi` | Con el mapa de vuelos abierto |
| `trade` | Comercio con otro jugador |
| `loot` | Botín: hasta 10 s después de abrir el botín (`LOOT_OPENED`) o recoger algo (`LOOT_SLOT_CLEARED`) |
| `quest` | Recompensa de misión (`QUEST_COMPLETE`/`QUEST_TURNED_IN`) |
| `other` | Todo lo demás: mejor «otro» que un motivo equivocado |

Cómo se decide: primero la acción reciente (cobrar un correo, mandar uno, reparar todo: vale 5 s y solo para el primer cambio de dinero), después la ventana abierta o cerrada hace menos de 2 s, en este orden: comercio, AH, vuelos, instructor, buzón, vendedor, misión, botín. Del chat no se escucha nada (ni `LOOT_CLOSED`): fuera de una sesión de farmeo el addon no oye el botín ni el chat.

Abrir otra ventana, despojar a una criatura o una pantalla de carga dan por cerradas las que siguieran abiertas (el juego no siempre avisa; el comercio con otro jugador aguanta). Una venta al vendedor de importe exacto que cayó en otra categoría pasa a `vendor`.

Al entrar al juego solo se apunta `gold`: la diferencia con la sesión anterior no se sabe de qué es y no se cuenta.

## Lo que te ha dado Ganar dinero (add-earn-tally)

`CraftersJournalDB.earnTally = { v = 1, pool = { [itemID] = { { t, n, coste por unidad } } }, items = { [itemID] = { u, g, c, nc, last, nm } }, months = { ["AAAA-MM"] = { u, g, c, it = { [itemID] = unidades } } } }`

- `c`: lo que costaron los materiales de lo vendido y, desde el 27-12 (link-earn-gold), los depósitos de la AH que perdieron esas unidades antes de venderse, en cobre (sin él, 0); `nc`: unidades vendidas sin el coste apuntado. Lo que se enseña es `g - c` (link-batch-invest).
- `pool`: unidades fabricadas con un lote de Ganar dinero aún sin vender; caduca a los 30 días de fabricarlas o de volver de la AH. Además del coste: `p` previsto por unidad, `d` depósitos perdidos, `k` cuándo volvió, `r` subasta (`ES:RealmKey`), `l` lote.
- `items` lleva también `d` (los depósitos, ya dentro de `c`), `p` (lo previsto de lo vendido), `pg` (lo ganado de esas mismas) y `np` (vendidas sin previsto apuntado).
- `lots = { [segundo en que empezó] = { t, r, n, u, g, c, p, sp, x, w, d, it = { [itemID] = { n, u, g, c, p, sp, x, w, d } } } }`: cada lote, completo y sin borrarse. `n` fabricadas, `u` vendidas, `g` cobrado sin la comisión, `c` materiales y depósitos de lo vendido, `p` beneficio previsto de todas, `sp` el de las vendidas, `x` caducadas, `w` retiradas, `d` depósitos perdidos (también de lo que sigue sin vender). Beneficio real: `g - c`. Una unidad puede caducar varias veces.
- Cada venta (sale, vsale) saca del bote hasta lo que haya; `g` es la parte de lo cobrado (después de la comisión) de esas unidades.
- La app lo lee en el PC para «Tu oro, al detalle» y sube los 3 últimos meses (`u`, `g` y los objetos de `it`) con el oro, para el marcador del mes de la web (Services unify-earn-marker).

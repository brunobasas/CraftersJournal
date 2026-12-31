# Libro de ventas (`CraftersJournalDB.sales`)

Lo escribe `Sales.lua` (openspec `add-sales-ledger`) y lo lee la app de Windows, que lo sube al servidor (formato A7 de Services, change `add-sales-ledger-web`) para «Mis ventas» y para las notas de Ganar dinero (`earn`, ver A3 en `FARM_FORMATS.md`). El addon es igual para todos: apunta siempre y no mira si eres miembro.

```lua
CraftersJournalDB.sales = {
  v = 1,
  chars = {
    ["Ventura-Player-4746-0A1B2C3D"] = {   -- ES:CharKey(): nombre y GUID (un renombrado sigue siendo el mismo)
      name = "Ventura", realmKey = "gm14-Horde",
      days = {
        ["2026-12-23"] = {                -- día del PC de la hora de la línea
          { 1796090000, "sale", 2589, 20, 50, 50 },  -- { t, tipo, itemID, unidades, precio por unidad, comisión }
        },
      },
    },
  },
}
```

| tipo | de dónde | precio | comisión |
|---|---|---|---|
| `sale` | factura del correo «Subasta completada» al cobrarlo | bruto por unidad | la de la factura |
| `buy` | factura del correo «Subasta ganada» al recoger el objeto | por unidad | 0 |
| `expire` | asunto «Subasta caducada» y el objeto adjunto | 0 | 0 |
| `cancel` | asunto «Subasta cancelada» y el objeto adjunto | 0 | 0 |
| `post` | `C_AuctionHouse.PostItem` / `PostCommodity` | por unidad anunciada | 0 |
| `vsale` | vendedor abierto: menos objetos en las bolsas y más dinero | por unidad | 0 |
| `vbuy` | vendedor abierto: un objeto más en las bolsas y menos dinero | por unidad | 0 |

- `t`: segundos Unix. En lo del correo, cuando llegó el correo: los de la subasta duran 30 días, así que es ahora − (30 − días que le quedan). Nunca en el futuro.
- Sin nombres de compradores ni vendedores.
- Línea a línea se guardan 130 días y 2000 líneas por día. Después (o lo que pase de 2000 en un día) se suma en `chars[..].old["AAAA-MM-DD"]` y **no se borra** (gold-history-forever, 0.80.10): filas separadas por `;`, campos por `,`: tipo, objeto, unidades, cobre (unidades × precio), comisión, líneas. Ejemplo: `"sale,2589,40,2000,100,2;post,2589,60,3300,0,3"`.
- Un día está entero en `days` o en `old` (salvo lo que pase de 2000 líneas). Lo que llega tarde a un día ya sumado va a `old`: la app no vuelve a subir ese día a medias.
- Topes: 30.000 líneas por personaje y 60.000 en la cuenta. Pasados, se suman en `old` los días más viejos **enteros** (nunca se recorta un día, para que la app no suba un día recortado encima del completo del servidor) y nunca los de los últimos 14 días.
- Cada correo cuenta una vez, aunque se cobre dos veces o una compra llegue en varios (gold-details, 27-12). Lo doble de antes se quita una vez (`sales.doubles = 1`) si el diario de oro lo demuestra, y no se borra: queda en `chars[..].doubled` (la app no lo lee).
- **La hora de `sale` no es la de la venta.** En Forever el correo de una venta tiene la hora a la que lo cobras (visto el 25-12 y el 27-12; TSM apunta la misma), pero no siempre: el 28-12 tres ventas cobradas a las 12:42 llevan la suya, 01:37, 01:47 y 01:50. No dar por hecha ni una ni otra. La de `expire`, `cancel`, `buy` y `post` sí es la suya.
- `chars[..].low["AAAA-MM-DD"] = { { t, itemID, precio, de cuándo } }` (27-12): el más barato que había al anunciar, por unidad (0: nadie más). Va con la línea `post` de la misma `t` y el mismo objeto. «De cuándo» es `t` si se miró al anunciar, o la hora del último escaneo. Sin precio conocido no hay fila. Dura lo que las líneas de su día. La app aún no lo lee.
- Vendedor: si cambian varias cosas a la vez sin cuadrar con el dinero (recompra, fichas, tirar algo), no se apunta.

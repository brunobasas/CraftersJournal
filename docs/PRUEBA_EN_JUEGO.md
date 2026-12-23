# Prueba en el juego antes de cada versión (~10 minutos)

Las pruebas (`python tools/run_tests.py`) no pueden simular el juego de verdad: Auctionator, el servidor de la Casa de
Subastas de Forever, comprar y recibir el correo. Esto se mira a mano, con el personaje de siempre (el alquimista),
**antes de poner la etiqueta**. Si algo falla, no se etiqueta: se apunta qué pasó (captura y, si hay, el error de
`/cj errors` o BugSack) y se arregla primero.

Antes de empezar: `python tools/run_tests.py` en verde (incluidas `sense` y `perf`, con tus datos de
`tools/make_real_fixture.py`) y el addon copiado a `Interface\AddOns` (o `tools/package.py`).

| # | Qué | Cómo | Está bien si | Min |
| - | --- | --- | --- | --- |
| 1 | Entrar | Entra con el personaje (o `/reload`). | Sin errores de Lua, sin congelarse más de un segundo al entrar. Novedades sale una vez si es versión nueva. | 1 |
| 2 | Pestañas | `/cj`, pasa por todas las pestañas y una página de profesión. | Cada una se pinta al momento; nada cortado ni vacío sin explicación. Ningún tirón al cambiar de pestaña. | 1 |
| 3 | Ganar dinero | Pestaña Ganar dinero, con los ajustes que tengas. | Ninguna línea deja menos de tu mínimo; ninguna pasa de 10 fabricaciones; lo invertido no pasa de tu tope. Mira 2 líneas contra Auctionator: el precio de venta y el beneficio tienen sentido. | 2 |
| 4 | Casa de Subastas | Abre la AH. Ve a la pestaña Vender de Auctionator y espera 30 s sin tocar nada. Luego Escanear desde el addon. | El botón de publicar de Auctionator no parpadea ni se pone gris solo. El escaneo acaba y la cabecera dice «Precios de hace X · tu escaneo». | 3 |
| 5 | Vender | Ventana «Vender en la AH» del addon: un clic en un objeto barato de tus bolsas, luego publicarlo. | El primer clic dice el precio de ahora en el chat; el segundo publica a ese precio. | 1 |
| 6 | Ruta | Página de una profesión con ruta empezada: Materiales y el asistente. Compra en la AH un material que pida. | Las cantidades tienen sentido (nada pide el doble de lo que gastan los pasos). Lo comprado llega al correo y el asistente pasa al paso siguiente al recogerlo. | 2 |
| 7 | Farmeo (módulo) | En la lista de addons sale «Crafter's Journal - Farmeo», activado. Entra sin abrir Farmeo: `/dump C_AddOns.IsAddOnLoaded("CraftersJournal_Farming")` dice false; pulsa la pestaña Farmeo, luego `/cj farm`. Después desmárcalo en la lista y `/reload`. | Al pulsar la pestaña se carga al momento y se ve; el panel se abre. Desmarcado: no hay pestaña ni errores y el resto funciona igual. Vuelve a marcarlo. | 2 |
| 8 | Cerrar | Cierra la AH, `/reload`. | Tus ajustes y el lote siguen igual. Sin errores. | — |

Total: ~12 minutos. Apunta el resultado en la línea de la versión de `docs/CHECKLIST.md` (CraftersJournal-Services):
«prueba en el juego hecha, todo bien» o qué falló.

Si en la prueba aparece algo que las pruebas automáticas deberían haber parado, se añade una regla a
`tools/tests/categories/sense.lua` (sentido común) o un fotograma a `perf.lua` (rendimiento) para que no vuelva.

# Prueba en el juego antes de cada versión (~10 minutos)

Las pruebas (`python tools/run_tests.py`) no pueden simular el juego de verdad: Auctionator, el servidor de la Casa de
Subastas de Forever, comprar y recibir el correo. Esto se mira a mano, con el personaje de siempre (el alquimista),
**antes de poner la etiqueta**. Si algo falla, no se etiqueta: se apunta qué pasó (captura y, si hay, el error de
`/cj errors` o BugSack) y se arregla primero.

Antes de empezar: `python tools/run_tests.py` en verde (incluidas `sense` y `perf`, con tus datos de
`tools/make_real_fixture.py`) y el addon copiado a `Interface\AddOns` (o `tools/package.py`).

## La 0.81.0, paso a paso

Todo lo que cambia desde la 0.80.11 y lo que no puede romperse. Se puede hacer por partes. Si algo no sale como dice
«Tienes que ver», basta una captura.

### A. Tarjetas de miembro (con la app abierta y tu cuenta de miembro)

| # | Haz | Tienes que ver |
| - | --- | --- |
| A1 | Espera a que la app sincronice, `/reload` y abre Mi oro. | Enfriamientos con borde dorado y una estrella, sin escribir ningún comando. A su lado, «Tus ventas» y «Con Ganar dinero», llenas con lo que ya has vendido. |
| A2 | Mira Enfriamientos y compáralo con la ventana de la profesión. | Los tuyos de verdad, los listos primero, con el tiempo que falta. |
| A3 | Pulsa «Tus ventas» y, dentro, un objeto. | Cuánto tarda en venderse cada cosa, cuántas se vendieron de las que pusiste y el beneficio si se sabe lo que costó. Un «<» delante dice que tardó menos que eso. |
| A3b | Entra con un personaje que no haya vendido nada, con «Este personaje». | Las dos tarjetas siguen ahí. «Tus ventas» dice cómo empezar, nunca en blanco. |
| A3c | Pasa el ratón por «Con Ganar dinero». | Cómo van tus lotes y qué recetas suben (+) o bajan (-) por tus ventas. En Ganar dinero, esas llevan una estrella. |
| A3d | Abre Ganar dinero y estrecha la ventana con la esquina. | La racha, entre el título y el calendario: se acorta y, si no cabe, desaparece. Nunca encima de otra cosa. |
| A4 | Editar, oculta una de las dos, Hecho y `/reload`. | Sigue oculta. En Editar la vuelves a poner. |
| A5 | En la lista de addons desmarca CraftersJournalData y `/reload`. Es lo que ve quien no tiene la app. | Ninguna de las dos, ni en Editar, y ningún hueco ni candado. Vuelve a marcarlo y `/reload`: vuelven. |

### B. Mi oro

| # | Haz | Tienes que ver |
| - | --- | --- |
| B1 | `/cj whatsnew 0.81.0` | La imagen de Mi oro, grande, y «¡Entendido!» la cierra. |
| B1b | Abre el addon antes de entrar en Mi oro. | Mi oro, la primera pestaña, con «NUEVO» y un globo que la señala. Al abrirla, se van. |
| B2 | Vende algo a un vendedor y abre Mi oro. | «Hoy» sube justo eso y el oro de ahora es el del juego. |
| B3 | Pulsa Ganado y Gastado. | Lo más nuevo arriba, con su día y su hora. |
| B4 | Pulsa cada tarjeta y vuelve con Volver. | Cada una abre su detalle, con la misma cifra arriba. Volver, siempre arriba a la izquierda. |
| B5 | Cambia entre 7 días, 30 días, 90 días y 1 año, y entre este personaje y toda la cuenta. | Las cifras cambian sin tirones y nada queda en blanco. |
| B6 | Editar: oculta una, arrastra otra encima de otra, Hecho y `/reload`. | Al editar no se mueve nada. Después queda como lo dejaste. |
| B7 | `/cj opciones`, Pestañas: oculta Mi oro y vuelve a ponerla. | La pestaña se va y vuelve. Las demás siguen en tu orden. |

### C. Ganar dinero e Inversiones

| # | Haz | Tienes que ver |
| - | --- | --- |
| C1 | Abre Ganar dinero con un sastre que sepa Mooncloth. | Mooncloth, una, con «en un Moonwell», si está lista y da beneficio. Si no, su sitio en Enfriamientos. |
| C2 | Empieza un lote pequeño, termínalo y anúncialo. | El avance sube al fabricar. Al terminar, «Vendidas X de Y» lleva a Mi oro. |
| C3 | Cobra del correo una venta de ese lote. | A los pocos segundos, una sola línea con el beneficio y lo previsto. Inversiones no pregunta por ella. |
| C4 | En Mi oro pulsa «Con Ganar dinero». | Dos barras por lote, lo previsto y lo ganado. Lo que queda por vender, en claro. |
| C5 | Abre Inversiones y cobra algo que sí sea una inversión. | Tus inversiones siguen todas, y esa sí te la pregunta. |

### D. Lo que ya funcionaba

| # | Haz | Tienes que ver |
| - | --- | --- |
| D1 | `/reload` y pasa por todas las pestañas. | Sin errores ni congelarse. Tus pestañas y ajustes, como estaban. |
| D2 | Abre la subasta y pulsa Escanear. | Acaba, y la cabecera dice «Precios de hace X · tu escaneo». |
| D3 | Anuncia algo desde la ventana de vender y desde Inventario. | Se anuncia al precio de la fila. Si ha cambiado, lo dice y espera otro clic. |
| D4 | Abre una ruta, compra un material y recoge el correo. | Las cantidades tienen sentido y el asistente pasa al paso siguiente. |
| D5 | Abre Farmeo y recoge algo. | Se carga al pulsar la pestaña y cuenta lo recogido. |

Las notas de la app en Ganar dinero (la estrella, «se te vende» y «tu precio») están apagadas en esta versión (`Earn.SALES_NOTES`): no salen.

## La prueba completa

| # | Qué | Cómo | Está bien si | Min |
| - | --- | --- | --- | --- |
| 1 | Entrar | Entra con el personaje (o `/reload`). | Sin errores de Lua, sin congelarse más de un segundo al entrar. Novedades sale una vez si es versión nueva. | 1 |
| 2 | Pestañas | `/cj`, pasa por todas las pestañas y una página de profesión. | Cada una se pinta al momento; nada cortado ni vacío sin explicación. Ningún tirón al cambiar de pestaña. | 1 |
| 3 | Ganar dinero | Pestaña Ganar dinero, con los ajustes que tengas. | Ninguna línea deja menos de tu mínimo; ninguna pasa de 10 fabricaciones; lo invertido no pasa de tu tope. Mira 2 líneas contra Auctionator: el precio de venta y el beneficio tienen sentido. | 2 |
| 4 | Casa de Subastas | Abre la AH. Ve a la pestaña Vender de Auctionator y espera 30 s sin tocar nada. Luego Escanear desde el addon. | El botón de publicar de Auctionator no parpadea ni se pone gris solo. El escaneo acaba y la cabecera dice «Precios de hace X · tu escaneo». | 3 |
| 5 | Vender | Ventana «Vender en la AH» del addon: abre la AH y espera sin tocar; pulsa un objeto barato; publica varios seguidos sin mover el ratón; y pulsa uno desde la pestaña Inventario con la AH abierta. | Al abrir, las filas no parpadean y los precios cambian una sola vez. Al pulsar: se publica al precio de la fila, o la fila dice «comprobando…» y «Ahora está a X · pulsa para vender», y el segundo clic publica a ese precio. Sin pulsar, el aviso se va a los 10 s. | 4 |
| 6 | Ruta | Página de una profesión con ruta empezada: Materiales y el asistente. Compra en la AH un material que pida. | Las cantidades tienen sentido (nada pide el doble de lo que gastan los pasos). Lo comprado llega al correo y el asistente pasa al paso siguiente al recogerlo. | 2 |
| 7 | Farmeo (módulo) | En la lista de addons sale «Crafter's Journal - Farmeo», activado. Entra sin abrir Farmeo: `/dump C_AddOns.IsAddOnLoaded("CraftersJournal_Farming")` dice false; pulsa la pestaña Farmeo, luego `/cj farm`. Después desmárcalo en la lista y `/reload`. | Al pulsar la pestaña se carga al momento y se ve; el panel se abre. Desmarcado: no hay pestaña ni errores y el resto funciona igual. Vuelve a marcarlo. | 2 |
| 8 | Mi oro y el registro | Pestaña Mi oro tras un rato de juego: vende al vendedor varias cosas seguidas, mata algo y recoge el botín justo después de un comercio, cobra el correo de la subasta. | El oro de ahora cuadra con el del juego. Cada cosa en su categoría: vendedor, botín (no comercio), subasta. En «Otros» casi nada. El extracto no repite filas. | 2 |
| 8b | Pestañas y un año | Mira los iconos de la derecha: Mi oro e Inversiones, cada uno el suyo. En Mi oro pulsa «1 año» y después Movimientos de oro; abre un mes y un día. | Tus pestañas ordenadas u ocultas siguen como las tenías. La gráfica y las tablas salen sin tirón. Los meses se abren en días y los días en su detalle. | 1 |
| 8c | Editar Mi oro | Pulsa Editar: no se mueve nada. Oculta una tarjeta (se queda en su sitio), arrastra otra encima de otra (se cambian) y pulsa la rueda de Enfriamientos (si la app te la enciende): oculta uno y pulsa Hecho dos veces. Vuelve a Editar y a los de inicio. | Lo de arriba se apaga sin moverse y las tarjetas toman un tono dorado. Lo oculto se ve oscuro con OCULTA encima. La tarjeta sale sin el que quitaste, y con los de inicio vuelve. | 1 |
| 8d | Ganar dinero y Mi oro | Termina un lote pequeño, anúncialo y cobra el correo cuando venda algo. Abre Mi oro, pulsa «Con Ganar dinero» y pasa el ratón por la receta. | La tarjeta dice lo ganado, lo previsto y lo que queda por vender. En la receta: cobrado − materiales − depósitos perdidos = beneficio. En Ganar dinero, «Vendidas X de Y» bajo el lote terminado lleva a Mi oro. | 2 |
| 8e | Detalles de Mi oro | Pulsa cada tarjeta. En Tu ritmo pulsa tu mejor día y, dentro, un objeto. Vuelve con Volver hasta la portada. En una lista larga, baja, entra en un objeto y vuelve. | Volver siempre arriba a la izquierda y un paso cada vez. La lista queda donde estaba. La cifra de arriba de cada detalle es la de su tarjeta. | 2 |
| 8f | Lotes que se venden | Cobra del correo una venta de un lote. Abre Mi oro y pulsa «Con Ganar dinero». Pasa el ratón por un lote del gráfico. | Unos segundos después de cobrar, una sola línea arriba y en el chat con el beneficio y lo previsto. Dos barras por lote; lo que queda por vender, en claro. | 1 |
| 9 | Ganar dinero aprende | Con la app y una receta que vendas por debajo de la subasta. Anuncia algo del lote y vuelve. | La fila dice «tu precio …/u» en dorado con la estrella, y el tooltip explica por qué. Tras anunciar, propone fabricar menos. Ninguna fila se corta. | 2 |
| 10 | Inversiones | Apunta una fabricación con un material comprado en la subasta. Cobra el correo de algo de una inversión que caducó. | El material propone «Lo que pagaste». El detalle pone «depósitos perdidos» y el realizado baja en esa cantidad. | 2 |
| 11 | Vender y ventana | Pon en la ventana de vender un objeto caro que no venda nadie más y anúncialo. Tira de la esquina de la ventana, y otra vez con Mayús. | La fila dice «sin comparar» y pide otro clic; sin él no se anuncia nada. La esquina agranda con la misma letra; con Mayús, lo amplía todo. Clic derecho en la esquina: tamaño normal. | 2 |
| 12 | Cerrar | Cierra la AH, `/reload`. | Tus ajustes y el lote siguen igual. Sin errores. | — |

Total: ~27 minutos. Apunta el resultado en la línea de la versión de `docs/CHECKLIST.md` (CraftersJournal-Services):
«prueba en el juego hecha, todo bien» o qué falló.

Si en la prueba aparece algo que las pruebas automáticas deberían haber parado, se añade una regla a
`tools/tests/categories/sense.lua` (sentido común) o un fotograma a `perf.lua` (rendimiento) para que no vuelva.

# Asistente de ruta (modo mini): diseño

**Siempre activo.** Ya no hay casilla para activarlo (`A.Enabled` solo mira que haya
`ES.db`; un `ES.db.assistant.enabled` guardado de antes se ignora).

Estado: **en curso, solo en la copia de desarrollo.** `Assistant.lua` va dentro de
`#@do-not-package@` en el .toc y, con `Media/Assistant`, está excluido en `.pkgmeta` y
`tools/package.py`: no se publica. Para publicarlo, quitar esas tres cosas (y la prueba
que lo comprueba en `tools/test_ui.py`). Las filas de compra solo existen en el asistente, así
que tampoco se publican. Sí va en la ruta grande publicada: entrenar el rango al llegar
al tope y `RouteBuy` (la vista Materiales, igual que antes). Hechos los pasos 1 y 2 del orden de trabajo (sección 8):
`Assistant.lua`, sin probar aún en el juego.

Un banner flotante y pequeño que te va guiando por la ruta empezada de una profesión
sin abrir la ventana del addon: enseña **el paso actual**, al pulsarlo hace lo que
haría esa fila en la ventana grande y una flecha propia te lleva al sitio.

---

## 0. Principio que manda sobre todo lo demás

**El asistente no tiene lógica de ruta propia.** Lo que enseña es la fila marcada
como actual (`current`) de la misma lista que pinta la vista Ruta de la ventana grande,
con los mismos datos, el mismo texto y el mismo clic.

- Si el asistente necesita algo que la ruta grande no enseña (las filas de banco y de
  compra, sección 3), **se calcula con lo mismo que ya usa la ventana** (las compras, con
  `RouteBuy`, lo mismo que la vista Materiales y la Lista de compra) y solo se **enseña**
  en el asistente: `ES:RouteLines(profKey, { buy = true })`. La ventana tiene esas cosas
  en sus pestañas; el asistente, un solo paso a la vista, las necesita como pasos.
  Nunca hay un cálculo propio del asistente.
- Puede **ayudar más** (flecha, yardas, minimapa, progreso), pero solo con
  presentación y navegación, nunca decidiendo qué paso toca, cuánto fabricar o qué comprar.
- Prueba que lo garantiza: para una ruta dada, la fila del asistente y la fila `current`
  de la vista Ruta tienen el mismo título, subtítulo, valor y acción.

### Cambio previo necesario (refactor)

Hoy las filas salen de `RouteLines(plan, page)` (local en `ProfessionUI.lua:2198`), que
lee de `page` (nivel, tope detectado, ajustes, datos de la profesión).

- [x] `ES:RouteLines(profKey)`: las filas de la ruta empezada sin la ventana abierta,
  con la misma función local que pinta la vista Ruta y tu nivel de ahora.
- [x] Las acciones de la fila (`onClick`, `go`, `useItem`, `ahItem`) viajan en la
  línea: el clic del banner es `ES.UI.RowClick`, el mismo de las filas. La estrella usa
  `WP.HoverRow` (con `hoverInset` para no tapar los botones de la esquina); el pergamino,
  un botón seguro propio suelto en UIParent que se suelta al entrar en combate.
- [x] Prueba (`tools/test_ui.py`): la fila del asistente es la fila `current` de la vista
  Ruta (mismo título, subtítulo, nivel y clic).
- [x] Mejora en la ruta grande (y por tanto en el asistente): en el tope de tu rango sin
  haber entrenado el siguiente, el paso actual es **entrenar el rango**, no fabricar
  (antes se quedaba en el paso de fabricar, que ya no sube puntos).
- [x] Los pasos de fabricar llevan `bannerTitle` ("Fabrica 3× ..."): el mismo dato que
  la fila, con verbo, para el asistente.

---

## 1. Cuándo aparece y qué ruta sigue

- **Un solo asistente**, que sigue la ruta de **una sola profesión**.
- **De momento sale siempre que haya una ruta empezada.** Sigue la última empezada.
- Abrirlo desde la ventana grande lo pone en la profesión de esa ventana (sustituye a la anterior).
  - Dónde va ese botón en la ventana grande: se decide al final.
- Comando: `/cj mini` (abre o cierra el de la última ruta empezada).
- **Cerrar (×):** se queda cerrado **para esa ruta** (se guarda con `lock.started`, como
  `shopHidden`). Al empezar otra ruta vuelve a salir.
- Si la ruta que sigue se para, pasa a la última empezada de las que queden; sin
  ninguna, se cierra.
- **Ruta terminada:** muestra "¡Ruta completada!" y **no se cierra solo**.

### El lote de Ganar dinero

También sigue el **lote empezado** de Ganar dinero (botón «Empezar lote»; openspec
`start-money-batch`). Lo que sigue lo decide `A.Following()`: **lo último que
empezaste** (o abriste con `/cj mini`), una ruta (`lock.started` o `assistantPicked`) o
el lote (`batch.started` o `batch.assistantPicked`). Devuelve `{ kind = "route", profKey }`
o `{ kind = "batch", profKey = A.BATCH }`; el lote va en `state.profKey` con la clave
`A.BATCH` (`"batch"`). Al dejar o terminar el lote vuelve a la ruta, si hay una.

- `A.Update` pide las filas con `ES:RouteLines` (ruta) o `ES:BatchLines({ buy = true })`
  (lote, `ProfessionUI.lua`). Como con la ruta, el asistente no decide nada: enseña esas
  filas.
- La ✕ se guarda en el lote (`batch.assistantHidden = batch.started`).
- Sin modo de compra (la bolsa y la caja de la pestaña de arriba no salen): el lote se
  compra entero, desde la ciudad.
- La franja de nivel enseña el avance de la línea («3/15»: fabricaciones hechas de las del
  lote, contadas con `UNIT_SPELLCAST_SUCCEEDED`, `Earn.BatchCrafted`).

Las filas del lote, en este orden:

1. **Comprar, sacar del banco y recoger el correo**: las mismas filas que la ruta
   (`AddBuyLines`, `AddMailLine`, sección 3), con lo que falta para las fabricaciones
   que quedan (`Shopping.BatchList` y `BuyNeed`; lo que llevas de un intermedio cuenta
   como su material). Sus visitas van en `ES.routeBuyVisits.batch`, con la clave
   `"batch:" .. started`.
2. **Fabricar**: por cada línea con fabricaciones pendientes, «Fabrica N× producto» (antes,
   los intermedios que te falten para ella, como Bolt of Runecloth). El clic fabrica las
   que quedan (`ES:CraftRecipe`).
3. **Anunciar o vender**, con todo fabricado: por cada línea, lo que llevas de más de lo
   que tenías al empezar. Con la AH abierta, «Anunciar N en la AH a X»; con el vendedor
   abierto, «Vender N al vendedor»; si no, al subastador o al vendedor más cercano (la
   regla de `SaleAction` de la vista Profit). El precio de anunciar es el del último
   escaneo (`Earn.BatchPostPrice`: `Market:FairPrice` + `Market.ListPrice`, como la venta
   de la ruta), no el guardado al empezar: un lote dura horas o días. Sin el objeto en el
   escaneo, el de cuando empezaste. Si ha bajado desde entonces, la fila lo dice en
   naranja con el precio de entonces (y se puede anunciar igual). Las cifras del lote en
   Ganar dinero siguen siendo las de cuando lo empezaste.

`ArrangeTrip` ordena los recados de la ciudad (AH, buzón, vendedor, banco) como en la
ruta. El lote termina (y el asistente lo deja) cuando todo está fabricado y lo
fabricado ya no está en tus bolsas, o al pulsar «Dejar lote».

---

## 2. Aspecto (variante A)

De arriba abajo, en un solo bloque que se mueve junto:

```
          ▲  (flecha 3D)
        142 yd
  ┌──────────────────────────────────┐
  │ [icono]  Fabrica 20×          ⇱ ×│
  │  52px    Bolt of Runecloth       │
  │          Clic para fabricar      │
  └──────────────────────────────────┘
   ◀ 226 ▬▬▬▬▬▬▬▬░░░░░ 12/20 ▶          (tira fina)
```

- **Banner grande = solo el paso actual.** Icono grande, título en una o dos
  líneas grandes y una frase corta de qué hace el clic. Nada que no sea del paso.
- **Marco como la ventana del addon** (roca oscura, borde de diálogo) con margen alrededor:
  respira y se arrastra por el margen. La X es la de la ventana, más pequeña.
- **Columna de nivel** a la izquierda del banner, como en las filas ("226–230").
- **Textos cortos:** en fabricar, "Fabrica 4× ..." y debajo solo "4 fabricaciones · ~4 min"
  (`bannerTitle` / `bannerSub` de la fila). Sin precios: eso está en la ventana.
- **Tira debajo: solo ◀ ▬▬▬ ▶, sin textos.** Las flechas tienen el aspecto y el tamaño
  de la X (texturas propias en `Media/Assistant`, generadas con
  `tools/gen_assistant_buttons.py`). La barra: puntos del paso en fabricar; si no, la ruta.
  - ◀ ▶ ojean los pasos anteriores y siguientes **solo para mirar**: el clic en un paso
    que no es el actual no hace nada (o lo indica). Vuelve solo al actual a los pocos segundos
    o al cambiar de paso.
- **Sin línea de "siguiente paso"** ni ningún otro texto que compita con el actual.
- **Esquina superior derecha**, iconos discretos (apagados hasta pasar el ratón):
  - ⇱ abrir la ventana completa en la ruta de esa profesión;
  - × cerrar.
- **Sin ✕ de quitar de la ruta:** eso solo en la ventana grande.
- Mismo estilo que las filas de la ventana grande (marco, tipografía, colores).
- **Animaciones suaves:** fundido al cambiar de paso; brillo dorado y ✓ en el icono al
  completar un paso.
- **Mover, bloquear, escalar.** Se arrastra si está desbloqueado. Bloqueo y escala en
  las opciones del addon y en un menú con clic derecho sobre el banner. Posición y escala
  se guardan (por cuenta).
- **Clic izquierdo:** la acción de la fila. **Tooltip:** el de la fila.

---

## 3. Pasos de banco y de compra (solo en el asistente)

**Decisión (16/11/2026):** estas filas solo salen en el asistente, no en la vista Ruta de
la ventana, que ya tiene Materiales, la Lista de compra y el panel de la AH. Se calculan
con `RouteBuy`, lo mismo que Materiales: no hay lógica propia. Cuando son el paso actual,
el asistente marca "Compra" mientras la ventana sigue marcando el paso de fabricar; la
ruta (recetas, cantidades, orden) es la misma.

Hoy la ruta grande avisa de que faltan materiales con avisos en el chat
(`ES:PhaseNotices`: tramo nuevo y "te has quedado sin materiales", sacados de las filas
del asistente). Pero no hay ningún paso de la ruta que diga "ve a comprar". El asistente
añade esas filas, calculadas con **lo mismo que ya usan esos avisos y la vista
Materiales**: `Planner.RouteNeed` (vía `RouteBuy`). No hay cálculo nuevo.

Objetivo: **seguir el asistente sin pensar** durante toda la ruta, incluidas las tandas. **Nunca te deja en un callejón sin salida.**

### Cuándo aparece una fila de compra

1. **Al empezar un tramo**, si le falta algo hasta el colchón (lo de la Lista de compra
   del tramo). **Siempre por tramos y tandas**, aunque la Lista de compra esté en "Ruta
   entera" (`Planner.RouteNeed` con `opts.phase`): la ruta te guía tanda a tanda.
   En el asistente, sin subtítulo (la lista de materiales va en el tooltip).
2. **Comprado, a fabricar** (`Planner.Stocked`): al tener todo lo de la tanda (o del
   tramo), se apunta en la partida hasta qué nivel llega (`db.prof[x].stocked`, con
   la ruta). Desde ahí, mientras puedas fabricar el paso, ni el asistente, ni la Lista
   de compra, ni el vendedor piden nada: lo que gastas es lo comprado. Sin apunte
   (rutas de antes) vale lo mismo una vez subido un punto en el paso.
3. **Reponer** (`phase.refill`): lo gastaste todo y no puedes seguir. Se pide la tanda
   siguiente desde tu nivel, en una sola compra (pedir solo lo justo para el nivel
   apuntado eran dos viajes seguidos). La fila dice "Para seguir fabricando, compra
   más". **Nunca se habla de "mala suerte"**: en verde es lo normal.
4. **Siguiente tanda**: al llegar al nivel apuntado se olvida y, cuando haga falta, se
   pide la tanda siguiente (punto 1).

Los avisos del chat (`ES:PhaseNotices`) salen de estas mismas filas: "Tramo nuevo" al
cambiar de tramo y, cuando el paso pasa de fabricar a comprar, "Para seguir
fabricando, compra N X. Está en la Lista de compra.", con lo mismo que pide la fila.
Nunca a mitad de un paso de fabricar.

**No depende de la Lista de compra:** si la quitaste (`RouteListHidden`), las filas salen
igual, porque lo que falta para la ruta sigue faltando. Quitar la lista solo la quita de
la pestaña Lista de compra.

### Cuándo bloquea y cuándo solo avisa

Para no obligarte a ir a la AH cuando aún puedes subir puntos, ni dejarte sin saber qué
hacer cuando ya no puedes:

| Situación | Paso actual | El paso de fabricar |
|---|---|---|
| Empieza el tramo y falta algo | **Banco / compra** | Después |
| Vas por el tramo y te faltará (mala suerte o tanda), pero aún puedes fabricar | **Fabricar** | Subtítulo en naranja: `Luego compra ~8 Runecloth más` |
| No puedes fabricar ni una vez | **Banco / compra** | Después |
| Has ido al sitio y no había (la AH sin existencias, o no quisiste comprar) y puedes fabricar algo | **Fabricar** | Subtítulo en naranja: `Faltan 8 Runecloth (no había en la AH)` |
| No hay de dónde sacarlo y no puedes fabricar | **Compra**, con `No hay Runecloth en la AH ahora` | Clic: abre la ventana completa, donde puedes quitar la receta o recalcular |

"Has ido al sitio" significa que abriste y cerraste la AH o el vendedor con esa fila
pendiente. A partir de ahí deja de bloquear hasta que vuelva a hacer falta (punto 3 de
arriba o tramo nuevo).

**Por eso no hace falta un gesto para fabricar con materiales a medias:** el asistente
siempre te enseña lo que toca, y si faltan materiales lo dice.

### Orden de un tramo

**entrenar el rango / aprender la receta → banco → AH → vendedor → fabricar**

(Cambiado el 16/11/2026: antes comprar iba primero. Entrenar y aprender no necesitan los
materiales; con Alquimia a 225 sin Artesano, el asistente mandaba a la AH antes que al
instructor. Las compras van delante de la primera fila de fabricar y solo paran la ruta
cuando lo que toca es fabricar.)

Cada fila es `current` hasta que se completa o deja de bloquear (tabla de arriba);
entonces queda hecha (✓, gris) y pasa a la siguiente. Los contadores se actualizan solos
al comprar o sacar del banco.

Nunca se manda fabricar un paso sin lo que pide:

- **Herramienta que fabrica la ruta** (la Runed Truesilver Rod de Encantamiento a 220,
  cuando la compra pide sus materiales): si el paso la pide y no la llevas, antes va
  aprender su receta en el instructor (si no la sabes) y luego su fila "Herramienta:",
  que pasa a ser "Fabrica 1×". Solo en ese momento: antes, con la receta del paso aún
  por conseguir, la fila solo informa (si no, el orden de los recados la tomaba por el
  sitio donde se empieza a fabricar y dejaba detrás ir a por la receta).
- **Receta usada en dos pasos** (la Mithril Gyro-Shot de Ingeniería en 246-250 y
  256-260): la fila de aprenderla va con el primero; si ese paso queda atrás sin
  aprenderla (lo que sobraba de otro paso te subió por encima), pasa al siguiente.

### El viaje: por sitios y sin volver atrás

(03/12/2026, openspec `fewer-route-trips`.) Ese orden es el de las filas. Qué recado es el
**paso actual** se decide por sitios (`ArrangeTrip`, `FirstSite` y `StayHere` en
`ProfessionUI.lua`):

- **Sitio:** los PNJ a menos de `WP.PLACE_YARDS` (300 yd) unos de otros. Por ejemplo, la
  AH, su buzón y el vendedor de reactivos de una capital; o un instructor y lo que tiene
  al lado.
- **Vendedor junto al instructor, solo si lo hay:** la compra al vendedor va detrás del
  instructor (y al vendedor de su lado) solo si a menos de `WP.NEAR_YARDS` (100 yd) del
  instructor hay uno que vende esos materiales. Por ejemplo, Rogvar en Stonard. Si no lo
  hay (Shurome, en Felwood), es un recado de la ciudad y va antes que el instructor: así
  no hay que volver de Felwood a por los viales.
- **Buzón y vendedor de la ciudad:** no tienen sitio fijo, porque el más cercano a ti
  cambia según andas. Van con otro recado si tienen uno a su lado, y la fila lleva
  entonces a ese buzón o vendedor. El buzón va primero con la AH, porque lo que compras
  en ella llega ahí.
- **El orden que menos camina:** entre los sitios con recados pendientes antes de
  fabricar, se va primero al del orden que menos yardas suma desde donde estás.
  `WP.Yards` cuenta `WP.CROSS_YARDS` (5000) por cruzar de continente. El buzón va
  siempre después de la AH. Con dos órdenes iguales, gana el de las filas. Empezando en
  la capital, primero van sus recados y después el instructor de otra zona; empezando
  junto al instructor, se entrena ahí y luego se va a la AH.
- **No irse con algo pendiente:** antes de mandarte a otro sitio, si donde estás queda un
  recado que ya se puede hacer, ese va primero, aunque sea de un paso de más adelante.
  Por ejemplo, los manuales de 180 y 210 que vende Deneb Walker cuando entrenas Experto
  con él a 150.
- **Acabar cerca de lo siguiente:** el orden también cuenta lo que queda hasta el
  siguiente recado de después de fabricar (el instructor de la receta de 230). Así se
  acaba cerca de él y no hay que volver.
- **Rangos que aún no hacen falta:** un rango por debajo de tu tope (Artesano a 203, con
  el tope de Experto en 225) no hace un viaje solo para él. Se entrena si queda en el
  sitio de otro recado; si no, el paso es fabricar y se entrena en el viaje que haga
  falta de todos modos. La compra al lado de ese instructor espera con él si no te falta
  para fabricar ya; si te falta y está lejos, se compra en la ciudad.
- **El buzón donde estás:** si no hay uno al lado de la AH a la que vas, el de donde
  estás, no el de otro sitio lejano.
- **Recetas agotadas:** si abres el vendedor de una receta de la ruta y no la tiene, se
  apunta al cerrarlo. Su fila deja de adelantarse y lleva a otro vendedor si lo hay.
- **Recetas de vendedor de donde estás:** en los dos modos de compra, la receta de un
  paso de más adelante que vende alguien del sitio donde estás (o de un recado de ahora)
  se compra ya, antes que la AH. La de Elixir of Superior Defense, de Kor'geld al lado de
  la AH de Orgrimmar: si no, a 265 había que volver de Felwood a por ella.
- **Fabrica aquí:** junto a un instructor lejos de la AH (Shurome, en Felwood), si toca
  fabricar y lo siguiente es volver a él (otra receta, un rango) sin otro recado por
  medio, el banner dice «Fabrica aquí: a 230 aprendes Draught of Detect Undead aquí
  mismo». No en Herrería, Minería ni Cocina: no se sabe qué recetas piden yunque, forja o
  fuego (`STAY_UNKNOWN_SITE`).
- **Recetas de intermedios más adelante:** con la ruta entera parada en una receta por
  conseguir, la receta de instructor de un intermedio de después (Stonescale Oil) tiene
  ya su fila «Entrenar». Así se aprende al dejar a Shurome, no volviendo luego a por ella.

### Comprar por viajes

Por tramos, si el tramo te lleva a un instructor lejos de la AH (`WP.IsFar`: Shurome,
Rogvar...), se compra de una vez lo que se fabrica hasta la última vez que vuelves a él
(`Planner.Phase`, con `Planner.TrainerEvents`: los rangos y recetas de instructor que la
ruta aún tiene que aprender y con quién). Alquimia 225-275 de la Alianza compra de 225 a
275 antes de salir de la ciudad. El viaje se corta antes de una receta que hay que ir a
buscar a otro sitio, en un entrenamiento con otro instructor y en un rango duro. Lleva un
solo margen (menor que la suma de los de sus tramos) y no hay tandas en verde antes de la
última visita. La fila del modo de Materiales y la Lista de compra dicen «Viaje», hasta
qué nivel y qué instructor está lejos. Con instructores de capital, nada cambia.

Se calcula al rehacer las filas (con cada cambio de las bolsas, una vez), no al pintar
el asistente. Las pruebas de `trips` siguen el asistente en las rutas 1-300 y miden los
viajes; ninguna ruta puede tener vueltas atrás (`docs/TESTS.md`).

### Una fila por sitio, no por material

| Caso | Título | Subtítulo |
|---|---|---|
| Banco | `Ve al banco: 3 materiales` | `Runecloth 20 · Thread 5 · +1` |
| AH, 1 material | `Compra 40× Runecloth` | `12/40 · en la AH · ~12g` |
| AH, varios | `Compra en la AH: 3 materiales` | `Runecloth 12/40 · Thread 2/10 · +1 · ~18g` |
| Vendedor, varios | `Compra al vendedor: 2 materiales` | `Rune Thread 0/20 · Dye 0/5 · ~1g` |

El tooltip da la lista completa con lo que tienes y lo que falta de cada uno.

### Al pulsar

- **AH abierta:** compra el siguiente material con el panel de compra que ya existe
  (`Shopping.NextToBuy`, `ES:OpenAuctionBuy`). Cada clic, el siguiente.
- **Vendedor abierto que los vende:** los compra (`ES.VendorShop`).
- **Banco abierto:** saca a las bolsas **solo lo que hace falta**, en la cantidad
  justa: divide los montones (`C_Container.SplitContainerItem`) y los deja en huecos
  libres de las bolsas. Si no caben, saca lo que quepa y lo dice ("Bolsas llenas: faltan
  8 Runecloth por sacar"). Mover objetos del banco no es una acción protegida, pero hay que
  probarlo en el juego (el orden de los movimientos y esperar a que cada uno acabe).
- **Si no:** destino al banquero, al subastador o al vendedor más cercano que los vende.
- El addon nunca compra solo: siempre es tu clic (principio de `docs/PLAN.md`).

### Banco

> **Apagado desde la 0.60.0** (`A.BANK = false` en Assistant.lua): daba inseguridad de
> fallos. Sin foto ni eventos, `BankCount` da 0, no hay filas "Saca del banco" y la ayuda
> del asistente no lo menciona. El código y sus pruebas siguen; para volver, `true`.

- El juego solo da el contenido del banco con el banco abierto. Se guarda una **foto
  por personaje** en `BANKFRAME_OPENED` y `PLAYERBANKSLOTS_CHANGED` / `BAG_UPDATE` de las
  bolsas del banco.
- Lo que hay en el banco **se resta de lo que hay que comprar**.
- Si nunca has abierto el banco con ese personaje, no se sabe qué hay: todo lo que
  falta se trata como compra.
- `ES:ItemCount` sigue siendo **solo bolsas** (Core.lua: el banco no se puede usar
  ya). La foto del banco es aparte y solo la usan estas filas.
- Datos nuevos: lista de banqueros por bando (`ES.Data.Bankers`), igual que
  `ES.Data.Auctioneers`, generada con `tools/gen_sources.py`.

---

## 4. Navegación propia

Un solo sistema para el destino, el de la ventana y el asistente: `WP.Mark`
(`Waypoints.lua`). Lo marca con lo mejor que haya: la ruta de Shortest Path Forever;
si no, la flecha de TomTom (quitando el punto anterior); si no, el waypoint de
Blizzard en seguimiento. Eso lo pinta en el mapa grande y en el minimapa.

- El asistente lo llama solo a cada destino nuevo, sin chat (siempre; ya no hay opción).
- Pulsar un PNJ en la ventana (`WP.SetWaypoint`) lo marca igual y la flecha del
  asistente pasa a apuntar a él hasta que cambie el paso (`A.SetTarget`).
- La flecha 3D es siempre la propia.

### Destino

- **Se activa solo:** cuando el paso actual tiene un PNJ (instructor, vendedor,
  subastador, banquero, el de una misión), la flecha apunta sin pulsar nada.
- **Se fija al empezar el paso:** el más cercano en ese momento (`WP.Nearest`), y no
  cambia aunque otro pase a estar más cerca. Pulsar el banner vuelve a calcularlo.
- Pasos sin destino (fabricar, convertir esencias): no hay flecha.

### Flecha 3D

- Propia (sin el dibujo de TomTom): una tira de imágenes de una flecha dorada con
  volumen y sombra, renderizada en ~100 ángulos con un script del repo
  (`tools/`), en un archivo de textura del addon. Se enseña la imagen del ángulo que toca.
- Color: dorado normal; verde cuando vas bien orientado; rojo cuando vas al revés.
- Debajo: yardas, nombre del PNJ y tiempo estimado (a pie o en montura, según tu velocidad).
- **Al llegar (~10 yd):** imagen de llegada y "Has llegado". **No desaparece.** Si te
  alejas, vuelve a contar yardas. Se quita cuando cambia el paso.
- Va pegada al banner. Opción para separarla y moverla aparte.
- Cálculo: `UnitPosition("player")` (yardas del mundo) y la posición del PNJ con
  `C_Map.GetWorldPosFromMapPos` (como `Distance` en `Waypoints.lua`). Orientación:
  `GetPlayerFacing()`. Se actualiza en `OnUpdate`, limitado (~20 veces por segundo).
- **Otro continente:** sin flecha. Un texto: "Está en Kalimdor: toma el zepelín en
  Orgrimmar". Lista propia, a mano, de barcos y zepelines por bando y continente.
- **Mazmorras e instancias** (sin posición): sin flecha, solo el nombre y la zona.

### Minimapa (respaldo)

Solo si `WP.Mark` no pudo marcar el destino (sin Shortest Path, TomTom ni waypoint del
juego). El pin propio del mapa del mundo se quitó: lo pinta quien marca el destino.

- Icono del destino en el minimapa. Si queda fuera, icono en el borde apuntando hacia él.
- Línea de puntos dorada del jugador al destino, en línea recta (no hay cálculo de caminos).
- Tener en cuenta el zoom, interior y exterior, y el minimapa que gira.

### Lo que no se hace

- Cálculo de caminos que esquiven montañas o usen rutas de vuelo: es lo que hace Shortest
  Path y sería un proyecto entero.

---

## 5. Combate y acciones protegidas

- Marcar la estrella sobre el PNJ y usar un pergamino son protegidas: se hacen como hoy,
  con un botón seguro encima al pasar el ratón (`WP.HoverRow`, `SetUseItem`), y no en combate.
- El banner **no** puede ser un marco seguro, para poder moverlo, ocultarlo y cambiarlo
  en combate. En combate solo informa: el clic no hace nada protegido.
- **No se atenúa ni se oculta** en combate ni en mazmorras (de momento).

---

## 6. Guardado

- `ES.db.assistant` (cuenta): posición, escala, bloqueado, flecha separada y su posición.
- Por profesión (`ES.db.prof[profKey]`): cerrado para la ruta empezada (`assistantHidden = lock.started`).
- Por personaje: foto del banco.

---

## 7. Textos

Todo texto visible como `L["..."]` con su traducción en `Locales/` (enUS, deDE, frFR).

---

## 8. Orden de trabajo propuesto

1. [x] Refactor: `ES:RouteLines(profKey)` público.
2. [x] Banner y tira (variante A) leyendo la fila `current`; mover, bloquear, escalar
   (clic derecho), cerrar, abrir ventana; ruta completada. **Falta probarlo en el juego.**
   Pendiente: bloqueo y escala también en las opciones del addon; brillo y ✓ al completar
   un paso (de momento, solo el fundido al cambiar).
3. [x] Filas de compra (AH y vendedor), solo en el asistente (`AddBuyLines` en
   ProfessionUI.lua, con `ES:RouteLines(profKey, { buy = true })`). Lo que falta sale de `RouteBuy`, que ahora comparten la vista Ruta y
   la vista Materiales (una sola regla). Paran la ruta al empezar el tramo (aún sin puntos
   en él) o cuando no puedes fabricar ni una vez; si puedes, el paso avisa ("luego compra
   8 Runecloth"). Cerrar la AH o el vendedor con compras pendientes cuenta como "ya fuiste"
   (`ES.routeBuyVisits`, solo esta sesión): dejan de parar mientras puedas fabricar.
   **Sin probar en el juego.**
4. [x] Banco. Foto por personaje (`ES.charData.bank`) al abrirlo y cuando cambia; las
   filas de compra restan lo que hay y piden antes "Ve al banco" / "Saca 20× X del
   banco", con camino al banquero más cercano (`Data/Bankers.lua`, de
   `tools/gen_bankers.py`: aparte de Sources.lua y, como el asistente, sin publicar).
   Con el banco abierto, su clic saca justo lo que falta: montones enteros o partidos,
   a huecos libres de tus bolsas; si no cabe, lo dice. **Sin probar en el juego.**
5. [x] Flecha 3D con yardas, tiempo, llegada y colores. Textura propia de 64 ángulos
   (`Media/Assistant/Arrow.tga`, blanca para teñirla) y "has llegado" (`Arrived.tga`),
   generadas con `tools/gen_assistant_arrow.py`. Va en un panel que cuelga por encima del
   asistente, con su mismo marco. Las cuentas, en el mapa del continente donde estás
   (`C_Map.GetPlayerMapPosition`, `GetMapPosFromWorldPos` y su tamaño en yardas). El
   destino se fija al empezar el paso; pulsar el banner lo vuelve a buscar. En otro
   continente o sin posición (mazmorra), sin flecha y lo dice. **Sin probar en el juego.**
6. [x] Minimapa y mapa del mundo. En el minimapa, solo si ni Shortest Path ni TomTom
   pintan el camino: icono del destino y flecha en el borde si queda fuera (tamaño del
   minimapa por zoom, dentro o fuera de edificios, y si gira). Sin opción propia. La
   línea de puntos desde ti se quitó: se solapaba con el camino de Shortest Path. En el
   mapa del mundo abierto: el icono del destino si cae en el mapa que miras. Iconos
   propios (`Pin`, `Edge`). **Sin probar en el juego.**
7. [x] Otro continente: "Está en Kalimdor" y "Barco en Humedales" / "Zepelín en Durotar",
   según tu bando (`CROSSINGS` en Assistant.lua; nombres de zona del juego, en tu idioma).
   La Alianza a Kalimdor, según el destino: hacia Auberdine y Darnassus, "Barco en Ventormenta
   o Humedales" (el de Ventormenta es nuevo en Forever); hacia Theramore, "Barco en Humedales".
8. [x] Opciones en la ventana de opciones (categoría "Asistente de ruta", la añade
   Assistant.lua; "Route Assistant" en inglés): sacarlo solo al empezar una ruta (si
   no, solo con el botón o /cj mini), bloquearlo, mostrar la flecha GPS (con ella van
   los iconos del minimapa y del mapa) y "Controles siempre visibles" (sin ella, las
   pestañas de alrededor se despliegan al pasar el ratón). El tamaño, con clic derecho.
9. [x] Paso completado: brillo dorado y ✓ en el icono al avanzar.

**Primera versión completa.** Falta probarla en el juego y, después, publicarla: quitar
los bloques `#@do-not-package@` de `Assistant.lua` y `Data/Bankers.lua` en el .toc, sus
exclusiones en `.pkgmeta` y `tools/package.py` (con `Media/Assistant`) y la prueba que
lo comprueba.

## 9. Pendiente

- [x] Botón para abrir el asistente desde la ventana grande: junto a "Dejar ruta", con
  la ruta empezada (icono de catalejo). Abre el asistente con esa ruta (sustituye a la
  que siguiera: `settings.assistantPicked`) o lo cierra si ya la sigue. Solo existe si
  el asistente está cargado.
- **Probar en el juego**, sobre todo lo que las pruebas solo pueden simular:
  - la flecha apunta bien al girar y las yardas son razonables (también en capitales);
  - el minimapa (icono, borde, puntos; con el minimapa que gira) y el mapa del mundo;
  - sacar del banco partiendo montones (y con bolsas de profesión);
  - que el asistente no tape avisos del juego (va en la capa de diálogos).

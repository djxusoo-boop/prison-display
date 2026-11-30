## 0.4.58 · Medir cuánto tarda cada movimiento

- Cada movimiento del ratón del mando lleva la hora del móvil y el registro del Mac anota cuánto más tarda en llegar que el más rápido. Con esto se vio que los tirones venían de la wifi del iMac: se quedaba parada unos 400 ms cada medio segundo (la wifi directa entre Mac que usan AirDrop y Handoff, saltando de canal). Con esa función apagada en el iMac mejora mucho; con cable de red al iMac se quita del todo.

## Mando mejorado con DeepSeek (página, sobre la 0.4.59)
- Hecho por los agentes investigador-mando y constructor-mando (~/Desktop/mando-deepseek), revisado por Claude.
- VoiceOver ya no repite cada 2 s lo que no cambia; barra del vídeo grande y arrastrable; respuesta inmediata al tocar.
- Mando: fila «Ahora» con volver, silencio, play y ±10 s; teclas del Mac en un desplegable.
- Silencio, «Saltar intro» y «Volver» a la vista; buscar arriba; secciones en rejilla.
- Ratón con cruceta, botones de página, velocidad y reintento; más contraste; apaisado; código que entra solo.

## 0.4.59
- Volumen del vídeo (YouTube y Netflix) desde el mando: botones − y + con el porcentaje, y el del iMac al lado en la pestaña Vídeo.
- Incluye el mando rediseñado, la luz de conexión y el botón «Empezar la corrección».

## Mando rediseñado (página, sobre la 0.4.58)
- Cuatro pestañas: Mando, Vídeo, Ratón y Ajustes (Imagen, Tele, YouTube y Netflix, Tamaño).
- Letras y botones más grandes, más contraste, botones con texto además del icono.
- Botones grandes de YouTube y Netflix en el Mando: lo ponen en la tele y saltan a la pestaña Vídeo.
- Línea de conexión arriba: «Conectado con el iMac · va bien (X ms)», «va lento» o «Sin conexión» con qué mirar.
- Si la corrección está parada, botón grande «Empezar la corrección» en el Mando.
- Avisos cortos abajo al pulsar ("Poniendo YouTube en la tele…"), lectura por VoiceOver y zoom con los dedos.

## 0.4.57 · Medir el ratón del mando

- El registro del Mac anota, mientras se usa el ratón del mando, cuántos movimientos llegan cada 2 segundos, la espera más larga entre dos y cuántas imágenes recibe la tele; y cuándo se abre la línea directa. El mando dice debajo del panel si el ratón va por la conexión directa.

## 0.4.56 · Imagen con botones y pantalla completa que se quita

- Ajustes finos de imagen con botones − y + en vez de deslizadores: cada toque es un punto, y dejándolo pulsado sigue subiendo o bajando.
- Pantalla completa (YouTube y Netflix): si ya está en pantalla completa, el mismo botón la quita (la del vídeo y la del navegador).
- Los cambios que son solo de la página del mando ya no necesitan reinstalar la app: Tools/mando-al-imac.sh deja la página nueva junto a la app (~/Library/Application Support/PRISON DISPLAY/mando-<versión>.html) y basta con recargar en el móvil. Al actualizar la app se usa otra vez la página que trae dentro.

## 0.4.55 · Ratón del mando fluido

- El ratón del mando va por una línea que se queda abierta (WebSocket): cada movimiento del dedo sale al momento, sin esperar respuesta ni abrir conexiones nuevas. Solo la abre un móvil con el código y desde la propia página.
- En el Mac el puntero se desliza a través de cada movimiento (un poco cada 8 ms) en vez de saltar, aunque la wifi entregue los movimientos a golpes.
- Arreglado: las miniaturas de la lista de vídeos de YouTube no se veían (la página no dejaba cargar imágenes de YouTube).

## 0.4.54 · Flechas y OK para YouTube y Netflix, ratón sin retraso

- Cruceta con **OK** en la pestaña Vídeo: las flechas mueven un marco morado entre los vídeos que enseña el navegador (YouTube o Netflix), bajando la página cuando hace falta; OK abre el marcado; la flecha curva vuelve a la página anterior.
- El ratón del mando ya no se retrasa: el móvil manda un solo movimiento cada vez (los que llegan mientras tanto se suman) y el Mac lo mueve al momento, sin esperar a la app. Antes los movimientos se amontonaban y algunos se perdían.

## 0.4.53 · Pantalla completa y elegir navegador

- Botón grande **Pantalla completa** para YouTube y Netflix (pestaña Vídeo, y en la pestaña Mando junto a «En la tele»): en un vídeo pone el vídeo a toda la pantalla; en el resto de páginas, el navegador entero. Pulsarlo otra vez lo quita.
- **Navegador**: Automático, Brave o Chrome, por separado para YouTube y para Netflix. Lo guarda el Mac.

## 0.4.52 · Elegir vídeo de YouTube desde el mando, sin cuelgues

- Arreglado: la app se quedaba colgada mientras macOS pedía permiso para controlar Brave o Chrome. Ahora todo lo del navegador va aparte (osascript con tiempo límite) y la app y el mando siguen respondiendo; si el Mac espera ese permiso, el mando lo avisa.
- Lista de vídeos en la pestaña Vídeo (YouTube): con miniatura, título y canal, de lo que enseñe YouTube (búsqueda, inicio, suscripciones, historial, ver más tarde, o «A continuación» mientras ves un vídeo). Tocar uno lo pone en la tele a pantalla completa. Necesita «Permitir JavaScript de eventos de Apple» en el navegador.

## 0.4.51 · Netflix desde el mando

- La pestaña YouTube pasa a llamarse **Vídeo** y tiene arriba YouTube o Netflix. Con Netflix: título y capítulo, barra de tiempo, pausa, 10 segundos atrás y adelante (con el reproductor de Netflix, sin romperlo), siguiente capítulo, silencio, **Saltar intro**, buscar y abrir Netflix.
- Botón **«Netflix en la tele»** (también en la pestaña Mando, junto a YouTube): si no hay Netflix abierto lo abre en el perfil de Chrome elegido (por defecto el principal), entra solo en el perfil de Netflix elegido (por defecto «Vanessa»), lleva la ventana al escritorio de la tele y la pone en pantalla completa. Los dos perfiles se cambian en la pestaña Vídeo y cada móvil recuerda los suyos.

## 0.4.50 · YouTube en la tele con un botón

- Botón «YouTube en la tele» en el mando (pestañas Mando y YouTube): busca la pestaña de YouTube en Brave o Chrome (si no hay, abre una ventana con YouTube; si el navegador está cerrado, lo abre), lleva la ventana al escritorio de la tele y la pone en pantalla completa: el vídeo con la F de YouTube y, si no hay vídeo, la pantalla completa del navegador.

## 0.4.49 · YouTube desde el mando y mando más grande

- Pestaña nueva **YouTube** en el mando del iPhone: maneja el vídeo de YouTube abierto en Brave o en Google Chrome del Mac. Título del vídeo, barra de tiempo (tocarla salta a ese punto), reproducir/pausa, 10 segundos atrás y adelante, vídeo anterior y siguiente, pantalla completa, silenciar el vídeo, subtítulos, velocidad, buscar en YouTube y abrir YouTube. Busca sola la pestaña de YouTube aunque no esté delante. La primera vez macOS pregunta si PRISON DISPLAY puede controlar el navegador. Si en el navegador está activado «Permitir JavaScript de eventos de Apple» va mejor (tiempo, velocidad, saltar); si no, usa las teclas de YouTube.
- El mando del iPhone se puede ampliar: botón «Aa» arriba (cambia entre Normal, Grande, Muy grande y Enorme) y apartado «Tamaño del mando» en la pestaña Tele. Empieza en Grande y recuerda el tamaño elegido.

## 0.4.48 · Mando del iPhone rehecho

- El mando tiene ahora cuatro pestañas, como una app. **Mando**: botón grande para poner la tele en negro o encenderla, reproducir/pausa, anterior y siguiente (YouTube en el navegador, Música, Spotify…), volumen del Mac con su barra y silencio, ajustes de imagen y brillo. **Ratón**: panel táctil (deslizar mueve el puntero, tocar hace clic, dos dedos desplazan y tocar con dos dedos es clic derecho), clic, doble clic y clic derecho, teclado para escribir en el Mac y teclas Espacio, Intro, Borrar, Esc, Tab, flechas y pantalla completa. **Imagen**: los ajustes y los seis deslizadores (brillo, contraste, color, nitidez, gamma, temperatura) con imagen original. **Tele**: la señal, cuidar el plasma completo (mover la imagen, negro tras X minutos, bandas, duración de la limpieza) y empezar o detener la corrección.
- Ya no parpadea ni pierde toques: los botones no se rehacen cada pocos segundos, solo cambian de estado. Recuerda la última pestaña y trae su propio icono para «Añadir a pantalla de inicio».
- El ratón, el teclado y la reproducción usan el permiso de Accesibilidad del Mac (el mismo que el ratón compartido); si falta, el mando lo dice.

## 0.4.47 · La tele no vuelve a duplicar el iMac

- Arreglado del todo: macOS podía volver a duplicar la pantalla del iMac con la tele en cualquier momento (no solo al arrancar), con la tele como principal y el iMac bajado a 1440 × 900. Ahora la corrección lo vigila cada segundo y con cada cambio de pantallas: lo deshace al momento, devuelve el iMac a su resolución como pantalla principal, coloca la tele como escritorio extendido a su derecha y hace que macOS recuerde esa colocación.

## 0.4.46 · El mapa enseña también las pantallas del otro Mac

- Mapa de pantallas: además de las tuyas, salen en gris las del otro Mac conectado, con su nombre (en el MacBook Air, la pantalla del iMac y la tele; en el iMac, las del Air). Son solo para verlas: cada Mac coloca las suyas. Los Mac se mandan su colocación por la conexión cada 15 s y al cambiar algo; si uno se desconecta, sus pantallas desaparecen del mapa en menos de un minuto. Las versiones anteriores ignoran este mensaje sin cortar la conexión.

## 0.4.45 · La tele extiende el iMac (sin duplicarlo)

- Arreglado: al crear el escritorio de la corrección, macOS podía recuperar una colocación antigua de esas pantallas y duplicar la pantalla del iMac con la tele (la tele como principal y el iMac a 1440 × 900). Ahora la corrección lo deshace al momento, deja la pantalla del Mac como principal con su resolución, pone la tele como escritorio extendido a su derecha, y hace que macOS lo recuerde así.

## 0.4.44 · Mando en el iPhone y la BeoVision fija a su resolución propia

- Nuevo apartado «6 · MANDO EN EL IPHONE» en Corregir monitor: la tele no tiene mando y el iPhone hace de mando. Al activarlo, el Mac sirve una página (dirección y código QR en la tarjeta) solo para aparatos de la misma red, con un código de 6 cifras que se pide una vez por iPhone (tras 5 fallos hay que esperar un minuto; «Código nuevo» echa a los que ya entraban). Desde el iPhone: apagar la tele a negro y encenderla, ajustes de imagen, brillo, señal, limpiar marcas y empezar o detener la corrección. El código también sale en el menú del icono de arriba.
- Escritorio de 1366 × 768, igual que la BeoVision: con la corrección puesta la imagen va píxel a píxel, igual de nítida que sin ella.
- Al elegir la resolución propia de la tele (o empezar la corrección con ella), la primera vez se ponen solos los márgenes a cero y el escritorio a juego. Cada señal guarda además sus propios ajustes mientras se usa.
- Después de reiniciar, la corrección ya no se rinde: durante los primeros minutos lo reintenta cada pocos segundos y, si macOS dejó la tele duplicada o como pantalla principal, la vuelve a poner como pantalla ampliada (solo si dejaste la corrección encendida).

## 0.4.43 · Cuidar la tele de plasma y su resolución propia con un botón

- Nuevo apartado «5 · CUIDAR LA TELE DE PLASMA» en Corregir monitor. La BeoVision 4-50 es de plasma y se marca con imágenes fijas; su menú tenía protecciones y, sin la caja BeoSystem, ahora las hace la app: mueve la imagen 1 o 2 píxeles cada minuto y medio (no se nota), pone la tele en negro poco a poco si la imagen se queda quieta el rato elegido (nadie toca el ratón ni el teclado y no se mueve nada; un vídeo en marcha no la apaga) y vuelve en cuanto algo se mueve. «Limpiar marcas» pasa una barra blanca por toda la tele el tiempo elegido. Las bandas de los lados pueden ser negras o grises. En una tele de plasma conocida viene puesto; en otros monitores, quitado.
- «Poner la tele en negro» (en la página y en el icono de arriba): lo más parecido a apagar una tele sin botón; en negro un plasma casi no gasta.
- «Resolución propia» (solo con la BeoVision): un botón instala el archivo de pantalla que le da a macOS su resolución de verdad (1366 × 768). macOS pide la contraseña en su propia ventana; luego el Mac vuelve a detectar la tele sin desenchufarla, ofrece probarla sin márgenes con un escritorio 16:9 que ocupa toda la tele, y si no se pulsa «Se ve bien» vuelve sola a la señal de antes en 20 segundos. El mismo botón lo quita.
- Cada señal al monitor guarda sus propios márgenes, escala y escritorio: al cambiar de señal vuelven los que tenía (solo en este Mac).

## 0.4.42 · Reconexión sin ventanas vacías y ajustes en el icono

- Al abrir la app con una conexión guardada (después de reiniciar o actualizar), el Mac que recibe sigue reintentando en silencio hasta que el otro está listo y abre el visor cuando llega la imagen. Antes abría enseguida una ventana «Reconectando» vacía y, al cerrarla, la reconexión se detenía para siempre.
- Nota: la conexión guardada vive en el Llavero y la app no tiene identificador de desarrollador de Apple, así que después de cada actualización macOS pide una vez «Permitir siempre» en cada Mac (la app muestra el aviso sola al abrirse).
- Icono de la barra de arriba: submenús «Imagen» (Normal, Vivo, Cine, Ordenador · texto nítido, Más luz, Noche · suave) y «Señal al monitor», para cambiarlos sin abrir la ventana.
- Tools/BeoVision: crea el archivo de pantalla que enseña a macOS los modos reales de una BeoVision 4-50 (1360/1366 × 768 a 48,4 kHz, 1280 × 1024, 1024 × 768, y 1920 × 1080 y 1280 × 720 de reserva) en vez del EDID de fábrica, que viene mal escrito.

## 0.4.41 · Icono en la barra de arriba

- PRISON DISPLAY pone su logo en la barra de arriba, junto al reloj, en todos los Mac (también en el iMac, donde macOS 12 no enseña nada mientras la app trabaja). Su menú abre la ventana aunque esté minimizada, muestra si Corregir monitor está activo y en qué monitor, lo empieza o lo detiene, lleva a sus ajustes y cierra la app. El icono es una pantallita con el logo dentro (Prison Launchpad pone el logo solo, así no se confunden), y macOS lo pinta en negro o en blanco según la barra.

## 0.4.40 · Menú de imagen para la TV y cambio de Escritorio en macOS 26

- Nuevo apartado «4 · IMAGEN» en Corregir monitor, el menú de una TV que no tiene: Brillo, Contraste, Color, Nitidez (más suave o más marcada), Gamma (sombras) y Temperatura (cálida o fría), con los ajustes Normal, Vivo, Cine, Ordenador · texto nítido, Más luz y Noche · suave, y el botón «Imagen original». Se aplica solo a la imagen dibujada (los bordes negros siguen negros), lo hace la tarjeta gráfica y, con «Normal», no hay ningún filtro. Se guarda y se comparte con los otros Mac como el resto de ajustes del monitor.
- Arreglo (MacBook Air, macOS 26): con la 0.4.39 Corregir monitor podía no arrancar, porque macOS 26, si el escritorio virtual ofrece varios tamaños, escoge él uno (y no deja ver la lista). Ahora el ayudante que crea el escritorio le da solo el tamaño pedido, y cambiar el Escritorio lo hace ese mismo ayudante sobre la misma pantalla, en menos de medio segundo. En macOS 12 (el iMac) sigue el cambio de resolución normal.
- Si un cambio de Escritorio no se completa, la app vuelve sola al método anterior (crear el escritorio de nuevo) en vez de quedarse a medias.
- Pruebas: en el Air con un monitor de prueba (26 comprobaciones: cambios de Escritorio con la imagen viva, filtros que cambian de verdad los píxeles que recibe el monitor, cambio de resolución del monitor) y en el iMac con la TV (brillo, ajustes, suavizado, Normal y cambio de Escritorio, sin fallos).

## 0.4.39 · Corregir monitor sin parpadeos y con la señal a elegir

- Cambiar el Escritorio ya no hace parpadear las pantallas: el escritorio virtual se crea una sola vez con todos sus tamaños y cambiar de tamaño es un cambio de resolución de esa pantalla, sin quitarla ni ponerla. Antes se borraba y se creaba otra, y macOS reorganizaba todas las pantallas durante unos segundos. Comprobado en el iMac: ninguna pantalla real cambia de señal (solo llegan 3 avisos ligeros en vez de 9 con pantallas quitadas y añadidas).
- Nuevo «Señal al monitor»: la resolución que el monitor recibe de verdad por el cable, a elegir desde Corregir monitor. En los Mac Intel macOS mezcla en su lista tamaños que la tarjeta gráfica escala dentro de otra señal (por el adaptador HDMI del iMac todo menos 1920 × 1080, 1280 × 720 y 720 × 480 llega a la TV como 1920 × 1080); esos no salen, porque a la TV le llega lo mismo. Si una TV coloca mal una señal (la corre o la corta), se puede probar otra.
- Marco de ajuste: al mover Escala, Anchura, Mover o Márgenes, el monitor enseña unos segundos un marco naranja alrededor de la imagen y un círculo en el centro, para ver dónde corta la TV y si la imagen se ve aplastada.
- Los márgenes izquierdo y derecho llegan hasta 600 px (antes 400), para TV que recortan mucho por un lado.

## 0.4.38 · Corregir monitor funciona en el iMac

- Arreglo (iMac, macOS 12): la tele se quedaba en negro y parpadeaba. En ese macOS la captura moderna (ScreenCaptureKit) arranca sin error pero no entrega ninguna imagen; ahora el iMac usa la captura clásica (CGDisplayStream), comprobada en el propio iMac. En cualquier otro Mac, si la captura moderna no da nada en 3 segundos, se cambia sola a la clásica.
- macOS 12 devolvía las pantallas a su sitio un segundo después de colocar el escritorio corregido (la tele quedaba delante y el lienzo en el sitio equivocado). La app lo detecta y vuelve a colocarlas.
- Arreglo (iMac): al abrir la app, la corrección no llegaba a ver encendido el escritorio virtual (macOS no podía avisar a la app mientras esperaba) y se rendía; ahora arranca desde un temporizador y lo ve al momento.
- Si la corrección se detiene sola tres veces en dos minutos, deja de arrancar sola hasta que pulses Empezar: se acabó el parpadeo en bucle.

## 0.4.37 · Monitor HDMI y Corregir monitor sin pisarse

- Monitor HDMI (iMac): macOS aceptaba duplicar el monitor sobre el escritorio grande y lo deshacía al momento, dejando una pantalla invisible al lado («parpadean las dos pantallas y no cambia nada»). Ahora la app comprueba que la duplicación se mantiene, lo intenta otra vez y, si no, lo deshace todo y lo explica.
- Corregir monitor no arranca sobre un monitor que está usando Monitor HDMI (ni a mano ni solo); lo dice.
- La resolución de salida de un monitor ya no se comparte entre Macs: depende del cable de cada uno (VGA en el MacBook Air, Thunderbolt en el iMac). Forma, escala, anchura y márgenes sí se siguen compartiendo.

## 0.4.36 · Actualizaciones sin permiso de administrador

- Arreglo (iMac): la actualización automática fallaba con «couldn't be moved because you don't have permission to access Applications» cuando la app de Aplicaciones la había instalado un administrador. Ahora, si no puede sustituirse ahí, se instala en la carpeta Aplicaciones del propio usuario (que siempre puede escribir) y se abre desde allí; las siguientes actualizaciones ya se hacen en ese sitio.

## 0.4.35 · Corregir monitor en el iMac

- Corregir monitor llega a los Mac Intel con macOS 12.3 o posterior (el iMac): escritorio virtual de la resolución que elijas, dibujado en el monitor (por ejemplo el de Thunderbolt) con escala, anchura, desplazamiento y márgenes. Antes la versión Intel lo dejaba fuera entero. El MacBook Pro con 10.13 sigue abriendo la app: la captura de pantalla se enlaza solo si existe.
- Más tamaños de escritorio: 2048 × 1152, 3200 × 1800, 3840 × 2160, 1440 × 900 y 2560 × 1600.
- En macOS 12 y 13 la captura se hace con la forma del escritorio (esas versiones añadían bandas negras) y se estira después al rectángulo corregido.
- Si falta el permiso de Grabación de pantalla, al pulsar Empezar macOS lo pide y se abre el ajuste correcto (antes solo decía que faltaba).
- Antes de la primera corrección se guarda el tamaño de la pantalla del Mac, para devolverlo si macOS lo cambia.
- Pruebas: la prueba de imagen de Corregir monitor (102 comprobaciones píxel a píxel) pasa con el código Intel en un monitor de prueba.

## 0.4.34 · Revisión para todos los Mac

- Monitor HDMI (iMac y Mac Intel): funcionaba solo «por hardware», algo que en los Mac Intel no existe, así que siempre se deshacía y pedía «un tamaño menor». Ahora en Intel se usa por software (con un aviso por si el ratón no va fluido).
- Monitor HDMI: si algo falla al crear el escritorio grande, el monitor vuelve a su sitio y a su resolución (antes se quedaba cambiado de tamaño). Si la app se cierra de golpe con el escritorio grande puesto, al abrirla de nuevo le devuelve al monitor su resolución.
- Monitor HDMI: sin monitor conectado no propone tamaños (antes salía 3840 × 2160); sin datos del monitor empieza por el más pequeño; los textos hablan de HDMI, Thunderbolt o USB-C y de cómo va en Mac Intel.
- Pantallas: la fila «Monitor HDMI ampliado» sale también en los Mac que reciben (el iMac), y el monitor que lo muestra lo dice.
- El visor de la pantalla recibida tampoco puede abrirse fuera de la vista (por ejemplo tras cambiar o quitar un monitor).
- Pruebas: la ventana completa se prueba también en la versión Intel (iMac y MacBook Pro) con Rosetta; arregladas las pruebas de presentación, seguridad, interacción y captura temporal, y las de auditoría Intel.

## 0.4.33 · Monitor HDMI con tamaños razonables

- Monitor HDMI: los tamaños se calculan desde lo que el monitor aparenta ahora (un 4K usado «como 1920 × 1080» parte de 1920 × 1080, no de sus 3840 × 2160 píxeles). Antes salían escritorios enormes con letra diminuta.
- Nuevos tamaños pequeños (×1,1 y ×1,2) y, si no hay uno guardado, se propone el más pequeño.
- Cambiar «Escritorio» se aplica al momento si el escritorio grande está activo; si no, avisa de que hay que pulsar Crear y mostrar (antes no hacía nada visible).

## 0.4.32 · Las pantallas de otros equipos no se tocan

- Arreglo (iMac): la app ya no cambia por su cuenta ningún monitor (por ejemplo el conectado por Thunderbolt). Un monitor que quedó «apagado» desde Pantallas vuelve a la normalidad al abrir la app, en vez de apagarse otra vez (duplicar + negro, lo que le cambiaba la resolución).
- La pantalla principal (la de la barra de menús) ya no se puede apagar desde Pantallas.
- El guardián de tamaños de la 0.4.31 solo actúa mientras hay conectada una TV con «Corregir monitor», y no existe en los Mac Intel (iMac, MacBook Pro).
- Si la ventana se guardó en un monitor que ya no está o ha cambiado, al abrir aparece en el centro de la pantalla principal (antes podía abrirse fuera de la vista y parecía que la app no se abría).
- La barra lateral muestra los pasos breves para elegir Enviar o Recibir.
- La prueba de Layout incluye Startup.swift, que necesita la interfaz actual.
- README sincronizado con las versiones Mac y Windows.

## 0.4.31 · Revisión de Herramientas

- Pantalla del Mac: ya no se queda pequeña (1280 × 828) después de encender, apagar o duplicar la TV. Solo se recuerda el tamaño que eliges tú con las pantallas quietas; el que pone macOS al cambiar de pantallas se deshace solo.
- Pantallas: al apagar la TV desde la lista, la corrección queda en pausa y vuelve sola al activarla otra vez. Si Monitor HDMI estaba usando ese monitor, se detiene antes.
- Monitor HDMI: la lista se actualiza sola al conectar o encender un monitor (antes decía que no había ninguno). Si la TV la está usando Corregir monitor, lo explica en vez de fallar.
- Mapa de pantallas: el escritorio corregido aparece con el nombre de la TV («… corregida») y no como «HDMI ampliado»; ya no se dibuja la TV de debajo ni los monitores que duplican. Al moverlo, la TV va con él. El PC dice si está sin conectar.
- Brillo: «Todo este Mac» muestra su porcentaje y se mueve con «Todas»; la barra de abajo enseña el mismo brillo que la página.
- PC con Windows: si falta la clave del PC en este Mac lo dice claramente (antes ponía «Guardada en el Llavero» y no hacía nada) y avisa si macOS no deja guardarla.
- Pantalla completa (barra de abajo): funciona también con un solo Mac conectado.
- Corregir monitor: al cerrar la app, la TV vuelve a su sitio antes de salir.
- Corregir monitor: «Escala» y «Mover» ya no tienen recorrido muerto. Cada barra acaba donde la imagen deja de cambiar (sin cortarla); si no hay hueco para moverla, la barra se apaga y dice «sin hueco» y por qué.
- Corregir monitor: al empezar a mano, la TV vuelve primero a su tamaño guardado, y ya no se guarda por error un tamaño que haya dejado Monitor HDMI.
- Corregir monitor: las ventanas que quedaban en la TV debajo de la imagen corregida (invisibles e inalcanzables con el ratón, también la de PRISON DISPLAY) pasan solas al escritorio corregido, en el mismo sitio.
- Corregir monitor: «Anchura» se pega a 100 % y «Mover» a 0 al pasar cerca, para dejarlas exactas.
- Monitor HDMI: «Detener» tardaba 15 s con la TV duplicando la pantalla del Mac y la app congelada; ahora vuelve al instante. El escritorio grande ocupa el sitio del monitor (el ratón sale por el mismo borde), el monitor mantiene su nombre y los errores de «Crear y mostrar» ya no se borran al momento.
- Mapa de pantallas: más grande y legible (sin espacio vacío salvo el lado del PC); el PC siempre se lee.
- Monitor HDMI: los tamaños se calculan desde el tamaño que usa ahora el monitor (una TV por VGA dice 1920 × 1080 aunque solo se ve bien a 1280 × 1024), y al detenerlo el monitor vuelve a su tamaño de antes.

## 0.4.30

- Corregir monitor: si macOS deja la TV en negro al conectarla (pasa con «Preguntar qué mostrar»), la app la enciende sola creando el escritorio corregido y pone tus ajustes guardados.
- Recuerda la resolución de la TV y de la pantalla del Mac mientras corriges, y las vuelve a poner al encender la TV sola (evita 1920 × 1080 descuadrado por VGA).
- Los ajustes de cada monitor se copian a los demás Macs conectados con PRISON DISPLAY; gana siempre el cambio más reciente.

## 0.4.29 · Corregir monitor (VGA / TV)
- Nuevo apartado Herramientas → Corregir monitor: el escritorio del Mac (16:9 o 16:10) se dibuja dentro de la señal del monitor (p. ej. 1280 × 1024) sin deformarlo ni cortarlo, con bordes negros donde sobre.
- Escala global, desplazamiento horizontal y vertical, márgenes izquierdo/derecho/superior/inferior, «Centrar y ajustar» y forma real de la pantalla (para TV que estiran la señal). Ajustes guardados por monitor.
- La pantalla del Mac no cambia; se detiene con el botón o con ⌃⌥⌘D.
- Prueba real en el monitor: `--correction-self-test <carpeta>` comprueba píxel a píxel lo que sale por el cable.
- Copia de prueba separada (`Packaging/make-test-app.sh`): no se actualiza, no actualiza a otros equipos, no se abre al iniciar sesión y no toca la app instalada.

## 0.4.28 · Brillo de cada pantalla y una sola copia
- Nuevo apartado Herramientas → Brillo: todas las pantallas a la vez, todas las de un Mac o cada una por separado, desde cualquier Mac conectado.
- Los monitores que no aceptan brillo por el cable (como el HDMI del Air) se oscurecen desde la app conservando su perfil de color.
- «Abrir al iniciar sesión» funciona también en macOS anteriores a Ventura (MacBook Pro 2014, iMac con Monterey).
- Al abrirse, la app ofrece quitar las versiones antiguas y quedarse sola en Aplicaciones.

## 0.4.27 · Todo en su sitio · Windows 0.3.0
- Arreglo: las apps no abrían en el iMac (macOS 12) ni en el MacBook Pro (10.13) al compilar con Xcode 27; las llamadas a CoreMedia del binario Intel se enlazan ahora directamente a CoreMedia.
- Barra lateral por apartados: PANTALLAS (Enviar, Añadir, Recibir), HERRAMIENTAS (Mapa de pantallas, Monitor HDMI, PC con Windows) y OPCIONES. Cada herramienta tiene su propia página con instrucciones de 1-2-3.
- Monitor HDMI: se usa el modo nativo real del monitor y solo se ofrecen escritorios hasta 3840 × 2160, que el Mac reduce por hardware (el ratón va fluido). Si un tamaño no va por hardware, se deshace y se avisa.
- PC con Windows: «Buscar y emparejar» primero; la conexión manual queda como alternativa.
- Windows 0.3.0: interfaz como la del Mac (Inicio, Conectar con el Mac, Opciones), interruptores de ratón, teclado y portapapeles, abrir al iniciar Windows, bandeja del sistema con avisos, copiar o renovar la clave e icono propio.

## 0.4.26 · Emparejar el PC y mapa de pantallas
- PC con Windows (0.2.2): «Buscar y emparejar» lo encuentra en la red; los dos equipos muestran el mismo código de 6 cifras y la clave llega cifrada. Ya no hay que escribir la dirección ni la clave.
- Mapa de pantallas y equipos: el Air, las pantallas del Pro y del iMac, el HDMI y el PC en un dibujo; arrastra una pantalla para colocarla (se ajusta al borde de otra) o el PC al lado por el que cruzar.

## 0.4.25 · Actualización automática y portapapeles compartido
- Actualización automática: si dos equipos tienen versiones distintas, el más nuevo envía su versión al otro. El Mac que la recibe comprueba que está firmada con la misma identidad, la instala y se reinicia; la copia anterior queda oculta junto a la app. El Air lleva dentro la app del iMac y la de Windows, y actualiza también el PC.
- Portapapeles compartido entre Air, Pro, iMac y PC: copia en uno y pega en otro (texto; imágenes entre Mac). Las contraseñas marcadas por gestores no se comparten. Interruptor en la barra lateral.
- Si queda abierta una copia antigua de la app desde otra carpeta, la nueva la cierra al arrancar.
- Protocolo revisión 12. Esta es la última versión que hay que instalar a mano en cada equipo.

## 0.4.24 · Más resolución que la pantalla, por HDMI y por Wi-Fi
- Corregido: macOS activaba 1920 × 1080 en las pantallas virtuales aunque se pidiera 2560 × 1440 o 4K. Ahora se selecciona el modo exacto (y se crea en 0,5 s en lugar de esperar 6 s).
- Monitor HDMI: escritorios de 2560 × 1440 a 5120 × 2880 (5K) mostrados reducidos en el monitor; sin la superficie 2× oculta, que cuadruplicaba el trabajo sin ganar nitidez.
- Wi-Fi: escritorio de hasta 3840 × 2160 y nuevo ajuste «Imagen enviada» para mandar el escritorio grande reducido (automática hasta 2560 × 1440, máxima, 1080p o 720p).
- Rendimiento: menos copias y sin volver a analizar cada fotograma en la cola de ratón y teclado.
- Ratón continuo: desde el visor del iMac o del Pro, empuja el ratón contra el borde y mueve el cursor real del Air por todas sus pantallas (la suya y la del otro receptor). Al volver a su pantalla, el control regresa al visor en el mismo punto. ⌃⌥Esc vuelve al instante.
- El teclado sigue al clic y viene activado por defecto en los receptores.
- Botón central del ratón transmitido; arrastrar para seleccionar funciona también en modo continuo.
- El Air informa a cada receptor de qué bordes continúan en otra pantalla.
- Protocolo revisión 11: los tres Mac deben tener la misma versión.
- PC con Windows: nueva tarjeta en Enviar pantalla. El ratón y el teclado del Air pasan al PC por el borde elegido (⌘C → Ctrl+C, ⌥2 → @) y vuelven por el mismo borde o con ⌃⌥Esc. Requiere PRISON DISPLAY Windows 0.2.0 en el PC.

## 0.4.23 · Pantalla virtual 4K y monitor HDMI
- Resolución virtual 3840 × 2160 añadida sin cambiar las tres opciones anteriores ni sus preferencias guardadas.
- Un monitor HDMI ampliado puede mostrar un escritorio virtual de 2560 × 1440, 3200 × 1800 o 3840 × 2160, reducido al panel físico.
- Botones para detectar monitores, crear la pantalla y detenerla restaurando la colocación ampliada anterior.
- Tercer identificador virtual aislado para que el monitor local no choque con las dos pantallas remotas de PRISON DISPLAY.
- El panel físico no gana píxeles: la función prioriza espacio de escritorio y escala la imagen para mostrarla.
- Coordenadas de ratón renovadas al cambiar de resolución; los clics alinean primero el cursor de Quartz y conservan el último desplazamiento físico al cruzar entre los dos Mac.

## 0.4.22 · Ratón y teclado independientes
- Dos controles visibles en modo sencillo: Compartir ratón y Compartir teclado.
- En recibir, controlan lo que transmite este Mac; en enviar, lo que acepta esa pantalla desde el otro Mac.
- Estados guardados por función y por pantalla enviada. El teclado del receptor conserva su elección anterior.
- Al apagar un control se liberan los botones o teclas que la app mantenía pulsados. Ratón apagado evita nuevos cruces; teclado apagado no envía modificadores mediante el ratón.
- Solo cambia el enrutamiento de entrada de PRISON DISPLAY; no modifica ajustes ni permisos del sistema.

## 0.4.21 · Trabajo reducido en el visor
- Cursor remoto evita consultas al ratón local cuando no necesita suprimir su eco.
- Formato de imagen reutilizado con validación de resolución y metadatos de CoreMedia.
- Visibilidad del cursor sin animación implícita y diagrama sin redibujados redundantes.
- Conserva límites de calidad, protocolo, enlaces y disposición de las pantallas.

## 0.4.20 · Apariencia grafito
- Fondos grafito, tarjetas con bordes suaves y acciones moradas en enviar y recibir.
- Diagrama nativo de los equipos y distintivo de estado conectado a la fase real.
- Conserva controles, conexiones guardadas, ratón, teclado, brillo y pantalla completa.
- Instalada y verificada en los tres Mac; reconexión y pantalla completa comprobadas con ambas pantallas.

## 0.4.19 · Teclado y receptor
- Opción de teclado visible en modo sencillo. Escribir requiere activarla y hacer clic en la imagen recibida.
- Atajos de copiar y pegar se reenvían desde el visor antes de los menús locales; salir, ocultar y cambiar de app permanecen locales.
- Se exige que el visor conserve el foco; desactivar, desconectar o perder la ventana libera las teclas.
- Distintivo de versión más discreto en el visor. Conserva la reorganización visual de 0.4.18 en ambas apps.

## 0.4.18 · Interfaz reorganizada
- Navegación separada de los controles conjuntos. Brillo y presentación permanecen accesibles en una barra inferior.
- Cabecera compacta sin banner de marca duplicado. Contenido centrado con ancho máximo para evitar formularios estirados.
- Texto de botones limitado a sus bordes; nombres largos se truncan dentro del control. Acción corta «Pantalla completa».
- Visor accesible desde la barra inferior del receptor; se elimina la tarjeta duplicada.
- Misma distribución y versión para MacBook e iMac, en modo simple y experto.

## 0.4.17 · Reconexión y revisión general
- Reconectar automáticamente activado tras el primer enlace aprobado; elección conservada por pantalla y función.
- Nombres del equipo actualizados tras cada conexión autenticada, incluidas las conexiones guardadas anteriores.
- Estado identifica al equipo conectado y explica la causa y el plazo del próximo reintento.
- Al olvidar una conexión, vuelve la búsqueda de equipos y se cierra el visor retirado.
- Coordenadas de ratón y cursor corregidas al rellenar la pantalla completa: imagen, clics, arrastres y flecha comparten la misma escala.
- Registro del inicio automático corregido: «servicio no encontrado» no significa que falte la app en Aplicaciones; la casilla refleja el resultado real.
- Pruebas de preferencias conservan sus verificaciones en compilaciones optimizadas; prueba de interfaz ejecuta la suite completa.
- Protocolo 10: nombre validado dentro del saludo cifrado. Actualizar los tres Mac a 0.4.17; se conservan claves y certificado.

## 0.4.15 (nombres recordados por pantalla)
- Cada conexión aprobada guarda el nombre del Mac receptor asociado a Pantalla 1 o Pantalla 2.
- El nombre aparece en el selector, el resumen y las instrucciones del modo experto; antes del primer enlace se mantiene Pantalla 1/2.
- Los nombres quedan guardados localmente por separado y no alteran llaveros, permisos ni perfiles de conexión.
- Pruebas de regresión para nombres iniciales, persistencia independiente y etiquetas.

## 0.4.14 (pantalla completa por monitor conectado)
- El botón del Mac principal manda la orden a cada receptor que esté transmitiendo, aunque el otro monitor aún no se haya conectado.
- El botón solo queda desactivado cuando no hay ningún receptor en directo e indica a qué pantallas envió la orden.
- Pruebas cubren primera pantalla, segunda pantalla, ambas y pantalla 2 desactivada.

## 0.4.12 (pantalla completa remota desde el Mac principal)
- Añadido junto al brillo un botón para poner a pantalla completa, con un clic, los dos visores conectados en Pantalla 1 y Pantalla 2.
- La orden viaja por cada conexión cifrada ya aprobada; el receptor abre su visor y entra a pantalla completa sin cambiar el control local del ratón.
- El botón indica cuándo faltan conexiones y solo se activa cuando las dos pantallas están transmitiendo.
- Revisión de versión y protocolo: actualiza las tres apps a la misma versión para usar este control.

## 0.4.11 (visor a pantalla completa y relleno de imagen)
- El pie «PRISON DISPLAY · versión» es un acceso directo: en modo Recibir abre la imagen a pantalla completa; en modo Enviar amplía la ventana de la app.
- El visor receptor rellena la pantalla completa sin deformar el vídeo; si las proporciones difieren, recorta ligeramente los laterales en lugar de dejar bandas negras.
- Al salir de pantalla completa vuelve al ajuste original, que muestra la imagen completa sin recortes.
- Comprobaciones de interfaz cubren el acceso directo y los dos modos de encuadre.

## 0.4.9 (puntero visible durante el cruce)
- El visor mantiene visible el puntero recibido mientras el control cruza entre escritorios; macOS podía aceptar el movimiento y ocultar a la vez la flecha superpuesta.
- Prueba de presentación para el puntero durante el cruce de escritorio.
- Firma persistente restaurada en un llavero dedicado; apps y paquetes universal Intel/Apple Silicon verificados.
- La prueba visual y la instalación en los tres Mac siguen pendientes; ver límites en PRUEBAS.txt.

## 0.4.8 (inicio fiable y ratón más ágil)
- Añadido inicio de sesión configurable para que la app pueda recuperar conexiones guardadas después de reiniciar el Mac; disponible en High Sierra, Catalina y versiones recientes.
- El primer movimiento espera hasta 120 ms a que esté listo el canal rápido, conserva el orden de clics y teclado, y elige una única ruta segura si ese canal tarda más.
- La adaptación de calidad también reacciona a congestión sostenida y jitter medido en el percentil alto, sin bajar por un pico aislado.
- Pruebas sintéticas del canal rápido y de respaldo: 0 fallos en Apple Silicon y x86_64; validación física y paquetes firmados pendientes.

## 0.4.6 (revisión de detección y conexión)
- Lista visible de Mac disponibles con botón Conectar por equipo; conexión recordada separada, con recuperación directa usando el Llavero existente.
- Búsqueda recuperable tras errores, limpieza de resultados antiguos y explicación cuando no aparecen equipos.
- Controles antiguos rechazados después de actualizar la lista; solicitudes duplicadas deshabilitadas.
- Cancelación del emparejamiento y respuestas tardías protegidas frente a desconexión y cambio de función.
- Cierre del visor comparte la limpieza de ratón, teclado, cruce y presentación con Desconectar.
- Conexión antes de diagnóstico en la vista sencilla, cabecera más compacta y controles avanzados conservados en experto.
- Preparada y probada de forma aislada; instalación principal y conexión real 0.4.6 pendientes de la revisión previa.

## 0.4.5 (vista sencilla y modo experto)
- Vista sencilla por defecto, centrada en elegir un Mac, conectar y ver el estado.
- Modo experto en la barra lateral muestra imagen, cursor, teclado, cruce entre equipos y métricas. Cambiar la vista conserva ajustes, dirección y sesiones.
- Acciones Enviar pantalla, Añadir pantalla y Recibir pantalla; instrucciones cortas para conectar.
- Brillo conjunto, pantalla completa y colocación siguen accesibles en la vista sencilla.
- Conexión manual por enlace desplegable mediante ¿No aparece el Mac?
- Preferencia de modo experto guardada por equipo. Las pruebas de distribución aíslan las lecturas del Llavero para no solicitar acceso a las conexiones del usuario.

## 0.4.4 (brillo conjunto)
- Deslizador y botones −/+ en las tres apps para el brillo físico de los Mac conectados.
- Confirmación individual con porcentaje leído de cada pantalla; accesible desde enviar y recibir.
- Distribución desde un receptor a través del emisor al otro receptor, con la conexión cifrada existente.
- Control fuera de las colas de captura e imagen; mínimo 5 % para evitar apagar el panel.
- Barra lateral desplazable para mantener accesibles los ajustes en ventanas pequeñas.

## 0.4.3 (instalada en los tres Mac; reconexión pendiente del Llavero)
- Restaura ambas pantallas en una sola transacción y conserva sus bordes al cambiar la resolución del monitor central.
- Los auxiliares procesan los eventos gráficos necesarios para guardar colocaciones externas.
- Evita sustituir la colocación elegida por la recolocación automática de macOS durante una desconexión temporal; sigue guardando cambios manuales posteriores.
- Recupera coordenadas del cursor en segundo plano cuando se pierde una notificación, manteniendo las consultas fuera del muestreo del ratón.
- Validación real simultánea con High Sierra y Catalina; conservados certificado, identificadores y protocolo de emparejamiento.

## 0.4.2
- Corrige el cierre de Catalina al iniciar el envío: evita enlazar directamente CGPreflightScreenCaptureAccess, ausente en ese sistema aunque el SDK lo declara compatible.
- Consulta dinámica en macOS 11 y posterior; el capturador antiguo mantiene la comprobación de permisos propia de macOS.
- Conserva identidad de firma, identificadores, ajustes y funcionamiento de dos pantallas remotas.

## 0.4.1 — Dos receptores simultáneos
- Pantalla 1 y Pantalla 2 en el mismo emisor, con captura, codificación, canal de cursor, ajustes, recuperación y cuentas del Llavero independientes.
- Identidades de monitor y colocación separadas; conserva la identidad y los ajustes originales de Pantalla 1.
- Indicadores de las dos conexiones en la barra lateral; cambiar de panel no detiene el otro envío.
- Flecha concreta rasterizada y situada por encima del vídeo para evitar depender de imágenes de cursor de AppKit en High Sierra.
- Un solo receptor puede controlar el escritorio principal a la vez; las concesiones se liberan al terminar o expirar.
- Pruebas reales del M4 a High Sierra y Catalina al mismo tiempo, incluyendo cambio de resolución y retiro de un monitor.

# PRISON DISPLAY

## 0.4.0 — 12 de octubre de 2026

- Ambas distribuciones incluyen Enviar pantalla y Recibir pantalla en una ventana común con barra lateral. Conservan los identificadores de MacBook/iMac para actualizar sin sustituir su identidad.
- Logo completo dentro de cada panel, icono de la O grande y centrado, controles espaciados, selectores legibles y desplazamiento en pantallas pequeñas. Función elegida, versión, conexión, permisos de entrada y ajustes aplicados visibles.
- Compatibilidad Intel desde High Sierra 10.13, con runtime Swift incluido, captura CGDisplayStream y transporte TLS-PSK OpenSSL. Apple silicon desde macOS 11, con ScreenCaptureKit cuando está disponible y captura anterior como alternativa.
- High Sierra puede enviar duplicación y recibir duplicación/extensión de otro Mac. La extensión al enviar se deshabilita cuando faltan las clases de pantalla virtual. Sus instalaciones nuevas empiezan a 720p/30; los ajustes guardados se conservan.
- High Sierra utiliza el compresor compatible de Apple en su propia cola, con una entrada acotada; el hardware queda como alternativa si no puede prepararse. Los demás sistemas mantienen el compresor por hardware.
- Captura antigua en una cola separada, con entrega del último fotograma. No acumula una cola de imágenes antiguas mientras se procesa vídeo o entrada.
- Se conserva la primera imagen que llegue durante la preparación. Cambiar resolución con un escritorio quieto ya no descarta su único fotograma. Callbacks de capturas retiradas no alimentan otra captura.
- El envío TLS anterior progresa hasta que el socket pide esperar, con un presupuesto por turno para ceder a otros mensajes. No depende del siguiente ping para terminar un paquete grande.
- Metadatos por fotograma para compresión asíncrona Intel, arranque acotado, finalización de la última imagen inactiva y drenaje antes de cambiar configuración.
- La calidad se ajusta según transporte/decodificación; el retraso del compresor local no se confunde con congestión de la red.
- Misma firma local persistente, identificadores, preferencias y cuentas existentes del Llavero. La función añadida de cada app tiene su propia cuenta de confianza.

Pruebas y límites actuales: TEST-STATUS.md y PRUEBAS.txt del instalador. Las cifras simuladas de controles no sustituyen una comprobación física del ratón/teclado. La fluidez de envío de High Sierra es inferior a la del M4.

## 0.3.20 — 9 de octubre de 2026
- El cruce espera a que la app del iMac tenga el foco antes de ocultar el cursor. Un fallo de activación cancela el cruce sin bloquear entrada local.
- Durante el control del MacBook, separa el ratón físico de la posición del cursor local y usa sus desplazamientos relativos; oculta el cursor con una única llamada equilibrada de AppKit.
- Restituye asociación y visibilidad al regresar, desconectar, detener, salir o cambiar de app. Cancela aprobaciones tardías y conserva el retorno de emergencia ⌃⌥Esc.
- Suprime la copia del cursor en el visor durante ese control y restaura la posición más reciente al volver. El cursor integrado en el vídeo en modo Original/duplicación no se puede borrar mediante esta superposición.
- Conserva firma, identificadores, permisos y preferencias; ambas apps e instaladores muestran 0.3.20.

Instalada y verificada en ambos equipos. Captura real de 180 s (7.944 imágenes) y ocho ajustes en directo completados, sin interrupciones ni perfiles nuevos. La app canónica del iMac está abierta y pendiente de confirmar su estado; falta observación física del cursor por el usuario. Evidencia: build/review-0.3.20/.

## 0.3.19 — 9 de octubre de 2026 · en validación
- Estado visible de disponibilidad, conexión, preparación, imagen activa, aplicación de ajustes, reconexión y error; se sitúa debajo del logo en ambos equipos. Permisos de entrada y ajustes aplicados tienen avisos independientes. Los botones impiden solicitudes duplicadas durante conexión/reconexión y mantienen disponible la desconexión; los avisos de inicio fallido y emparejamiento respetan el orden de las operaciones.
- La conexión activa requiere que el visor acepte una imagen. Decodificar, descartar por acumulación o devolver un resultado tardío ya no confirma imagen; la confirmación de transporte sigue sin esperar al visor. Protocolo 8, misma versión necesaria en ambos equipos.
- Recuperación inicial del Llavero después de crear la ventana y fuera de la interfaz, sin una lectura pasiva previa. Un único intento pendiente; cancelar o parar invalida respuestas tardías. Guardar y olvidar también se realizan fuera de la interfaz y solo confirman éxito real.
- La conexión se guarda al llegar una imagen, y el receptor conserva teclado, cruce y borde. El cruce se rearma al recibir imagen si tiene el permiso existente. Si macOS desactiva el capturador de entrada, la casilla y el aviso lo reflejan y se devuelve el control.
- El permiso de entrada comunicado al iMac se actualiza durante la sesión; un cambio ya no exige reconectar para que se refleje. El canal rápido y su alternativa muestran su estado.
- La indisponibilidad temporal de la pantalla conserva la autorización y la pantalla virtual; el receptor conserva su espera progresiva hasta recibir imagen. Un permiso denegado sigue siendo definitivo y no se solicita repetidamente.
- Bonjour, vídeo y control usan la red compartida sin activar Wi-Fi directo adicional. La detección automática continúa; ambos Mac deben compartir Wi-Fi o LAN. La repetición sin compilaciones mejoró fluidez y pausas de cursor, aunque persisten picos aislados.
- Respuestas tardías de conexiones y listeners retirados no afectan a otra sesión. Conserva certificado, identificadores, preferencias, logo e icono.

Ambas apps 0.3.19 fueron instaladas y verificadas durante la investigación. El MacBook ya está desbloqueado y se han completado las comparaciones de captura real entre ambos equipos. ACK rápido y cursor16 no mejoraron de forma consistente; siguen siendo exclusivamente diagnósticos. La repetición de red compartida sin compilaciones simultáneas terminó; se incorpora a la candidata y se está verificando la regresión final. Comprobaciones sintéticas y compilación no sustituyen las pruebas reales de imagen y ratón. Evidencia: build/review-0.3.19/PROGRESO.md.

## 0.3.18 — 8 de octubre de 2026
- Recuperación explícita de la conexión guardada cuando el Llavero requiere autorización. La lectura se realiza fuera de la interfaz, permite cancelar y no borra credenciales ni altera el acceso del Llavero.
- Una parada invalida resultados tardíos; no se generan solicitudes de autorización automáticas repetidas.
- Conserva sin cambios las mejoras de vídeo/entrada de0.3.17 y el certificado persistente.

## 0.3.17 — 8 de octubre de 2026
- Los perfiles de 20/40 Mb/s empiezan con el presupuesto seleccionado, en vez de quedar limitados inicialmente a 12. Se mantiene la reducción ante congestión y su pausa de recuperación.
- A 60 FPS, el límite de cuantificación pasa de 32 a 36 en esos perfiles: conserva el límite de degradación de texto y evita omitir la mayoría de las imágenes de escenas complejas. A 30 FPS se conserva 32.
- La entrada recibida del iMac agrupa movimientos consecutivos obsoletos antes de aplicarlos, conservando clics, teclas, arrastres y cambios de control en orden. Cancelación por sesión, límite de acumulación y turnos acotados.
- Actividad de baja latencia solo durante sesiones autenticadas, liberada al cortar o parar; se permite el reposo del equipo.
- Conserva dos imágenes como máximo en tránsito con canal de control independiente, firma persistente, identificadores, preferencias y protección gráfica de 0.3.16.

Comparación de captura real con texto en movimiento en M4→Catalina: referencia anterior 8 FPS frente a 40–48 con el nuevo perfil máximo en muestras de 20 s. Prueba final de 90 s: 43,87 FPS, sin caída durante la prueba y cero perfiles nuevos. Entrada generada por el canal real: mediana de ida/vuelta de 10,11 ms; no es una medición óptica ni del ratón físico. Persisten pausas aisladas de Wi-Fi. Core 313, funciones 400, canal independiente 20 y Catalina 224 comprobaciones sin fallos. Se conservan ensayos fallidos y variantes descartadas en build/tuning-0.3.17; no se afirma lag cero.

## 0.3.16 — 8 de octubre de 2026
- Identidad estable de pantalla virtual por resolución, evitando generar nuevos perfiles de color en cada conexión. Exclusión de una segunda copia y arranque/parada del auxiliar con límites de tiempo.
- Creación y retirada de pantalla fuera de la interfaz y de las colas de vídeo/entrada. Guarda la posición solo al cambiar la configuración y conserva los bordes al cambiar resolución.
- Protección ante sobrecarga sostenida de color: retira únicamente su propio auxiliar y detiene la extensión con un aviso, incluso si la cola de entrada está bloqueada. La app no reinicia servicios del sistema.
- Retirada de la pantalla aunque ScreenCaptureKit no complete la parada; salir tiene una espera limitada de la cola de entrada.
- Incorpora el máximo de 40 Mb/s, caché de geometría y mejoras adaptativas de la candidata 0.3.15. Conserva firma, identificadores, preferencias, logo e icono.

366 comprobaciones de funciones y 209 en Catalina sin fallos. Captura real con movimiento durante 90 s y ocho configuraciones en directo completadas; cero perfiles nuevos. Ambas apps instaladas y verificadas en 0.3.16. Se realizó, con autorización específica y respaldo, una limpieza selectiva de 297 ICC y sus registros antiguos; la carga de color se mantiene en 0 % en las muestras posteriores. La limpieza no forma parte del instalador. Hay pausas de Wi-Fi observadas y falta valorar el ratón físico; no se afirma lag cero ni ausencia de futuros bloqueos. La revisión visual final espera desbloqueo manual del MacBook.

## 0.3.15 — 8 de octubre de 2026 · en validación
- Nuevo máximo de 40 Mb/s, conservando los índices de los perfiles anteriores y los ajustes guardados.
- Límites de pantallas almacenados e invalidados al recolocarlas o cambiar su configuración; evita consultarlos al servidor gráfico en cada movimiento de ratón.
- Arranque a 12 Mb/s en los perfiles de 20/40, recuperación más rápida en enlaces estables y pausa de recuperación tras congestión para reducir oscilaciones de calidad.
- Cambiar únicamente la calidad actualiza el codificador, conserva la captura, la pantalla virtual y el canal de control.
- Indicador separado de datos de vídeo generados, objetivo adaptativo y máximo seleccionado.
- Mismo certificado persistente, identificadores, logo e icono.

Los paquetes se han preparado y comprobado internamente. No se distribuye ni instala esta versión mientras quede pendiente la prueba completa de extensión y cambios en directo: la sesión gráfica del MacBook ha dejado de responder a consultas de pantalla y a la apertura de la app instalada 0.3.14. Se conservan los fallos de las pruebas; no se declara resuelto el lag.

## 0.3.14 — 8 de octubre de 2026
- Cursor en ambos sentidos y entrada del iMac por un canal TLS independiente, activado de forma predeterminada.
- Decodificación en una cola separada de la entrada. Se mantienen clics, teclas, arrastres y cambios de sesión en orden; se agrupan únicamente movimientos consecutivos obsoletos.
- Búsqueda entre pares detenida mientras se conecta y transmite. Se prioriza la red compartida, con IPv4 y alternativa IPv6, conservando AWDL como último recurso automático.
- Dirección autenticada del canal de control para evitar «No route to host» de Catalina. Protocolo 7; ambas apps deben actualizarse juntas.
- Hasta dos imágenes en tránsito cuando el canal de control independiente está autenticado; una mientras se inicia o se utiliza la alternativa de vídeo. Cambiar el límite conserva las confirmaciones pendientes.
- El perfil «Más calidad» limita la degradación del texto en el codificador Apple. Con poco ancho de banda puede omitir imágenes para conservar detalle.
- Al fallar un canal de entrada utilizado se reconecta sin repetir clics. Se vuelve a anunciar disponibilidad tras un corte.
- Se conserva el certificado persistente, identificadores, preferencias, logo e icono.

Pruebas con la escena repetible y el motor/visor en el M4 y Catalina: 20,50–22,98 FPS en 0.3.13 frente a 24,97–26,40 FPS en esta versión. La mejora media de estas cuatro muestras fue del 18 %. Aún se registraron pausas del cursor cercanas a 200 ms. Estas medidas y la prueba de transporte con movimientos simulados no prueban la latencia óptica ni confirman que el ratón físico ya se sienta bien.


## 0.3.10 — 5 de octubre de 2026
- Ventana de envío de una imagen en el emisor para limitar acumulación delante del cursor.
- Ida/vuelta mostrada como media del intervalo, con reinicio al cambiar captura.
- Comparación física de dos muestras de 30 s por variante: 28,93→38,81 FPS y p95 de imágenes 149,81→88,36 ms. No es latencia óptica del ratón.
- Captura real y recuperación tras pausa de proceso de 15 s comprobadas en M4→Catalina.
- Firma y recursos originales conservados.

## 0.3.9 — 5 de octubre de 2026
• El MacBook se anuncia al abrir la app para facilitar que el iMac lo encuentre.
• Si macOS tarda en preparar la pantalla, se reintenta la captura de forma limitada.
• Se recuperan interrupciones temporales de captura conservando conexión y pantalla virtual; los errores de permisos no provocan reintentos infinitos.
• La lectura inicial del Llavero ya no deja el arranque esperando una autorización oculta. Si no puede leer la conexión guardada, muestra el problema y permite conectar manualmente.
• Se limpia la información de rendimiento antigua al parar o reiniciar la captura.
• Más tiempo para iniciar la pantalla virtual y retirada segura si falla el inicio.

Se conserva la firma local, los identificadores, logo, icono y formato universal.
Esta versión mejora estabilidad. No se ha medido una reducción de la latencia física del ratón.


## 0.3.8 — 4 de octubre de 2026
- Cursor separado: intervalo de consulta reducido de 16 a 8 ms, manteniendo cola acotada y prioridad.
- Cursor Original opcional dentro del vídeo para conservar formas de las apps; Rápido sigue predeterminado.
- Teclado del iMac opcional, limitado al visor enfocado; liberación de teclas y modificadores al perder foco o desconectar.
- Rueda horizontal y modificadores del ratón.
- Recordar conexión voluntariamente en el Llavero y recuperar el servicio Bonjour al volver a abrir ambas apps; olvidar en el emisor revoca la clave anterior.
- Comprobación temprana de grabación de pantalla y errores remotos legibles sin reconexión infinita por fallo de captura.
- Se conserva certificado, identificadores, logo, icono, ajustes y distribución universal.

## 0.3.0 — 2 de octubre de 2026
- Nombre público PRISON DISPLAY en ambas apps, menús, visor y pantalla virtual.
- Logo PRISON original integrado en cabeceras; icono nativo únicamente con la O del logo sobre negro.
- Interfaz oscura con tarjetas de pantalla/conexión/estado, acento violeta y botón principal destacado.
- Versión visible y desplazamiento automático en pantallas pequeñas.
- Se conservan identificadores internos, cifrado, enlaces y controles de la versión anterior.

## 0.2.7 — 2 de octubre de 2026
- Cursor separado del vídeo: puntero local inmediato y posición del MacBook por mensajes pequeños cifrados. La representación remota usa flecha estándar.
- Ratón del iMac: movimiento, clic, doble clic, arrastre, botón derecho y rueda vertical. Requiere Accesibilidad del emisor; el teclado permanece en el MacBook.
- Movimientos pendientes agrupados; clics y liberaciones mantienen orden. Liberación de botones al cambiar ajustes, perder foco o desconectar.
- Búsqueda breve de interfaz Wi-Fi entre pares antes de abrir vídeo; alternativa por red local si no está disponible.
- Imágenes completas H.264 cada tres segundos para reducir picos periódicos de datos en la conexión fiable.

## 0.2.6 — 1 de octubre de 2026
- Descubrimiento y vídeo admiten Wi-Fi entre pares mediante Bonjour, con alternativa al nombre local si el servicio no conecta.
- Calidad automática: arranque a un máximo de 6 Mb/s, reducción rápida ante congestión y recuperación gradual hasta el límite elegido, sin reiniciar el codificador.
- Se conserva únicamente la última captura pendiente; al liberarse el envío se transmite esa imagen.
- Reloj del vídeo basado en tiempo real, con duración conforme a los FPS seleccionados.
- Confirmación tras decodificar, sin esperar a la interfaz. Presentación con buzón de una imagen reciente.
- Medición separada del tiempo de decodificación y bitrate actual. Tráfico marcado como vídeo interactivo.

## 0.2.5 — 1 de octubre de 2026
- El visor descarta una imagen ya decodificada si su capa aún no admite otra, conservando la conexión y el estado H.264. Evita desconexiones al arrancar con varias imágenes en tránsito.

## 0.2.4 — 1 de octubre de 2026
- Ajustes de modo, resolución, FPS y calidad aplicados durante la conexión, sin nuevo emparejamiento.
- Se vacía la ventana de transporte antes de cambiar el codificador y la captura; se mantiene el orden de los fotogramas.
- Los cambios de FPS/calidad conservan la pantalla virtual; cambiar resolución recrea la pantalla para evitar que macOS la retenga al desconectar.

## 0.2.3 — 1 de octubre de 2026
- Hasta tres fotogramas en tránsito para evitar que cada envío espere una ida y vuelta completa. Cola limitada y confirmaciones verificadas.
- El receptor admite esa ventana sin interrumpir la transmisión.

## 0.2.2 — 1 de octubre de 2026
- La conexión de vídeo utiliza el nombre Bonjour enviado en las credenciales cifradas, en lugar de reutilizar una dirección IPv6 local resuelta. Corrige el error de ruta reproducido en Catalina.
- El visor muestra el estado o el error de conexión mientras no recibe imagen.
- Nombre de conexión común para detección automática y enlace manual.

## 0.2.1 — 1 de octubre de 2026
- El anuncio de disponibilidad se retira al iniciar una transmisión.
- Caducidad de las solicitudes de emparejamiento a los dos minutos.
- El receptor exige su aprobación local antes de aceptar credenciales.
- Pruebas de descubrimiento Bonjour, rechazo, enlace y emparejamiento cifrado.

## 0.2.0 — 1 de octubre de 2026
- Conexión entre equipos detectados sin introducir IP ni clave.
- Aprobación en ambos Mac con código de verificación de seis cifras.
- Intercambio P-256 y transferencia de credenciales cifrada con AES-GCM.
- Enlace airedisplay como recurso manual, con botones copiar/pegar.
- Eliminados los campos de dirección y clave del flujo normal.

## 0.1.1 — 1 de octubre de 2026
- Corregido el cierre de captura durante el arranque.
- Una clave incorrecta no cierra la escucha del MacBook.
- Visible la dirección manual y el puerto junto al estado de espera.
- Conservadas las proporciones en macOS 14 o posterior.
- Corregida la detección del codificador RTVC de baja latencia de Apple.
- Número de versión compartido entre ventanas, menús, visor, metadatos y protocolo.

## 0.1.0 — 1 de octubre de 2026
- Implementación inicial de emisor arm64 y receptor Intel para Catalina.
- H.264, conexión TLS con clave de 128 bits, búsqueda Bonjour.
- Duplicación y creación de escritorio extendido mediante pantalla virtual.
- 720p, 1080p y 1440p; 30/60 FPS; 6, 12 y 20 Mb/s.
- Confirmación de cada fotograma; sin cola de vídeo acumulada.


## 0.3.4
- Certificado local persistente para conservar identidad entre compilaciones y requisito ligado a certificado más identificador.
- Compilación falla si falta la clave persistente; sin regeneración o firma ad hoc automática.
- Accesibilidad sin solicitudes automáticas repetidas; abre Ajustes cuando falta.
- Preflight de captura evita iniciar solicitudes de pantalla repetidamente.
- Comparación de firmas entre 0.3.3 y 0.3.4; actualización real en el MacBook conserva pantalla y Accesibilidad sin volver a concederlos, también después de cerrar y reabrir ambas apps.


## 0.3.5

- Cursor del MacBook: se recalcula su posición con los límites actuales de la pantalla, incluso después de moverla en Ajustes. Se evita ocultarlo indefinidamente junto a una posición antigua del ratón del iMac.
- Reconexión automática después de un corte de una sesión ya aceptada, con espera progresiva de 1 a 10 segundos. Conserva en memoria la misma clave de esa sesión y la pantalla virtual. Detener, Desconectar o cerrar las apps cancela los reintentos; un nuevo inicio del emisor necesita emparejar de nuevo.
- Modo, resolución, FPS y calidad se guardan al cambiarlos y se recuperan al abrir la app.
- Posición de la pantalla guardada durante el uso y al detener. Se restaura al recrearla y se mantienen los lados al cambiar resolución.
- Ventana del visor con posición y tamaño guardados.
- La pantalla virtual tiene un proceso auxiliar dentro de la misma app para retirarla correctamente después de que macOS haya cambiado su colocación. No instala servicios ni necesita permisos nuevos.
- Misma firma persistente de 0.3.3 y 0.3.4. No se reinician ni se amplían permisos de pantalla o Accesibilidad.

Instala 0.3.5 en ambos Mac y abre las copias de Aplicaciones. La reconexión cubre cortes de la sesión mientras el emisor sigue abierto; no guarda credenciales de conexión en disco ni empareja automáticamente otro ordenador.


## 0.4.7
- Lista de equipos disponibles y guardados más directa, con conexión desde cada fila.
- Protección frente a selecciones obsoletas, dobles intentos y respuestas tardías de sesiones anteriores.
- Estado de búsqueda y reconexión más claro.
- Lectura de conexiones guardadas sin abrir diálogos de autenticación automáticamente al iniciar.
- Cerrar el visor libera también los recursos del cruce de ratón y teclado.

Validación, límites y estado de instalación: outputs/PRISON-DISPLAY-v0.4.7/PRUEBAS.txt.
## 0.4.8 (inicio automático, ratón y estabilidad)
- PRISON DISPLAY se abre con el inicio de sesión y recupera conexiones previamente guardadas; el usuario puede desactivar la opción desde la ventana principal.
- El primer movimiento espera brevemente al canal rápido de ratón; si no llega a tiempo, mantiene el canal de vídeo para no alterar el orden de clics y teclas.
- La calidad adapta la carga de vídeo también a la congestión sostenida en la cola de latencia, no sólo a una mediana alta.
- El estado identifica cuándo el canal rápido se está preparando.
- El número de versión permanece visible y sincronizado en ambas apps.

## 0.4.10 (arreglo de cierre al iniciar en High Sierra y Catalina)
- Evita consultar y modificar LSSharedFileList durante el inicio en macOS 10.13–12; la llamada provocaba un cierre inmediato en Intel al preparar «Abrir al iniciar sesión».
- Mantiene el inicio administrado por macOS 13 y posterior. En versiones anteriores el control se desactiva y explica cómo añadir la app desde Ítems de inicio.
- Validación en equipos físicos: instalada y abierta en un MacBook Pro Intel con High Sierra 10.13.6 y en un iMac Intel con Catalina 10.15.8; ambos procesos permanecieron activos sin generar nuevos informes de cierre.

## 0.4.13 (reconexión guardada automática)

- Si macOS rechaza la primera lectura silenciosa del Llavero, la app reintenta una sola vez con la autorización normal de macOS y conecta el Mac ya enlazado al recuperar el perfil.
- Si la autorización sigue pendiente o se rechaza, mantiene disponible «Recuperar conexión guardada» y no elimina el emparejamiento.

## 0.4.16 (estabilidad del codificador compatible)
- Evita enviar la opción RTVC, exclusiva del codificador hardware de Apple silicon, cuando se fuerza el modo software compatible. Esta combinación podía devolver `kVTParameterErr (-12902)`.
- Añade una prueba real de creación y codificación de un fotograma en el modo software compatible; el envío normal conserva el codificador acelerado por hardware.


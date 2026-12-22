# GOXION Evolution · Ayuda y Mi Espacio

**Estado vigente · 22 de diciembre de 2026 · PUBLICADO EN LA OFICIAL.** Henry autorizó la promoción del conjunto después de la revisión. [Integración 8191d45](https://github.com/henrygonzalezestrada-cyber/goxion/commit/8191d4589432e888633ca8c447ce20a9e4d414cd) por avance directo de main desde 0f54d52, sin PR ni fusión de ramas antiguas. [Publicación HTTPS verificada](https://github.com/henrygonzalezestrada-cyber/goxion/actions/runs/51136400653). Se contrastaron la ruta oficial con y sin parámetro, espejo, manifiesto y dependencias publicadas con el código revisado. La tarjeta mantiene sus SVG originales y altura mínima de 198 px. Experimento 3D del resumen descartado.

Ajuste de cierre en esta revisión: se recupera la medida compartida de 34 px para los cierres cyan de acceso y lectores, manteniendo la excepción de bienvenida. Se actualizan las comprobaciones del banco receptor ya configurado y del acceso a Goxy para invitados. En Chromium pasaron las comprobaciones de cierres, navegación y barrera de sesión. El ejemplo público lleva a acceso y el cliente simulado ve el control privado. No se modificaron cuentas, importes ni configuración bancaria. Safari físico y transacciones con datos reales no se certifican. Los estados de revisión y las solicitudes de aprobación que siguen corresponden al histórico previo al lanzamiento.

## E1 · Inicio del trabajo · 19 de diciembre de 2026
- Base oficial b61b041772e6cacb888f6a49df5cd490bc0bba8d; único candidato `ayuda-espejo-feed-v2.html`, con su manifiesto, noindex e identidad/gates piloto conservados. El dashboard y los controladores ajenos a E1 no se modifican.
- Inicio: composición de logotipos del repositorio, franja de lectura con blur 11.75px, apertura/cierre anclados a la tarjeta con WAAPI/reduced-motion y fallback directo a catálogo. Se ordena elegir → recibir acceso → pagar. Se mantienen alta, ingreso, recuperación, soporte, garantía, términos, lealtad y referidos. Sin datos de oferta nuevos.
- Combos: filtro público de marcas que contienen un plan combo (no pretende ocultar los restantes planes de cada marca). Los datos, stock, carrito y órdenes quedan intactos.
- Acceso: estado confirmado translúcido verde y check ligero, autofill neutral; se conserva validación remota y su tiempo/configuración. Las dos copias de controladores son temporales exclusivamente candidato; tras aceptación, portar el delta al dueño canónico y retirar candidatos.
- Verificación inicial: sintaxis JS, IDs únicos, igualdad del bloque dashboard y del número de scripts externos, logotipos verificados en repo (Spotify antiguo ausente; se usó YouTube disponible). El Chromium local no estaba instalado correctamente: no se obtuvo comprobación visual local, no se ejecutaron operaciones reales ni se repitieron pruebas históricas. Revisión visual/responsive y Safari físico pendientes.
- Resto de ruta aprobada: E2 Radar, E3 adopción, E4 inteligencia comercial. Pagos con tarjeta y correo descartados por ahora; no pendientes activos.

## Publicación de candidato (sin promoción)
PR #272, merge e7375b308b755db0179acfe06137cd655c970064; Pages 50567842723 SUCCESS. Chrome remoto: portada nueva visible, imágenes visibles, expansión de Combos y CTA hacia filtro real, retorno a Inicio y filtro Todos correctos. Catálogo público real sin planes de tipo combo en ese momento; se ajustó el vacío a un mensaje veraz, sin cambiar inventario. No se probó autenticación real, autofill iOS ni Safari físico. Aceptación Henry pendiente. URL noindex (no es privada por autenticación): https://henrygonzalezestrada-cyber.github.io/goxion/ayuda-espejo-feed-v2.html?v=e7375b3

## E1b — revisión solicitada por Henry (19/dic/2026)
**La propuesta visual E1a fue rechazada por Henry. No promoverla.** Se retira la composición de tarjetas ampliables; se restaura el Inicio original completo, incluyendo título, rotador, oferta rosa/morada con shimmer, secciones, números 01/02/03 translúcidos, movimiento de logos y secuencias de combinación. Se conserva navegación directa y filtro público de combos, con estado vacío veraz. E1b refina cristal neutro 11.75 px, intensidad de luces, legibilidad, animación de combinación y profundidad, conserva CTA promocional distintivo. La corrección visual del login y autofill de E1a permanece aislada y pendiente de aceptación. No cambia flujo de negocio, HTML oficial, Admin, Index ni backend.
Commit espejo b3ff9db7128c0682e5ce7a4f76b51dfca540b18f. IDs únicos, sintaxis del pequeño enrutador y bloque dashboard idéntico verificados; no se repiten certificaciones históricas. Pendiente de revisión visual Henry en iPhone.


## E1c — pulido de la portada pública (19/dic/2026)
Estado: candidato pendiente de aprobación, no promoción. Referencias investigadas: Motion (https://motion.dev/docs/react-layout-animations), Motion Primitives (https://github.com/ibelick/motion-primitives), Animate UI (https://github.com/animate-ui/animate-ui) y Carbon (https://carbondesignsystem.com/guidelines/motion/overview/). Se aplica movimiento expresivo sólo a promoción y cambio real de logos, sin incorporar dependencias ni copiar interfaces externas. Combos ahora muestra dos logos completos con signo +, entrada escalonada al cargar, sin colisiones, rotación ni explosiones; se conservan rotación de pares, IDs, rutas y filtros. Catálogo conserva su rotador sin emoji flotante; ambas tarjetas completas son accionables y muestran una señal discreta de navegación. Se corrigen ritmo vertical, radios por jerarquía, textos repetidos y tarjeta Mi Espacio sin borde luminoso antiguo. Se conserva CTA promocional morado/rosa, condiciones, recuperación, números 01/02/03, accesos, garantía, soporte, reglas de beneficios y términos; se retira únicamente CTA de catálogo redundante tras los pasos. El bloque dashboard se verificó idéntico, estilos de login/autofill E1b intactos, sintaxis del runtime válida y los IDs de logos existentes preservados. Sin cambios a datos, dependencias, oficial, Index, Admin, backend o controladores compartidos. Commit espejo 40e0f12c4533afd255d1a6f29845fdd576d03e7b. Revisión iPhone pendiente de Henry.


## E1d — composición inmersiva (19/dic/2026)
Henry considera E1c más limpio pero genérico; no promover. E1d conserva el título, promoción, rotadores originales, dos rutas y secciones de E1c. Se reinterpretan referencias de materiales de Apple (https://developer.apple.com/design/human-interface-guidelines/materials) y transición compartida de Motion (https://motion.dev/examples/js-lightbox): portadas con arte vivo a partir de logos reales, degradado progresivo de lectura, ampliación en el encabezado contextual del catálogo al tocar, sin diálogo ni segundo CTA; el encabezado es temporal y se elimina al salir o entrar desde la navegación. Los dos logos de combos no se solapan, se conservan sus IDs, filtro real y estado vacío. Movimiento nativo WAAPI, sin CDN ni framework nuevos; reduced-motion. Se usan trazos y recetas PulsoIcon del paquete ya integrado (CityPulso ISC; licencia en preview/mi-espacio-v2/pulsoicon-LICENSE.txt) para los pasos, sin modificar su controlador oficial. Jerarquía editorial: proceso continuo con cifras originales, garantías con menos cajas y separación clara, Mi Espacio con cristal de acento y lealtad con porcentajes protagonistas. Se conservaron condiciones, alta/recuperación, soporte, términos, lealtad/referidos, reseñas y datos. No se toca oficial, Index, Admin, controladores ni dashboard; bloque dashboard idéntico, IDs únicos y sintaxis runtime válida. Commit espejo eb7bd90ac9b62bda6e70670a8564a0aa6af74ef6. Pendiente aprobación Henry y validación Safari físico.

## E1e · 20 de diciembre · Exploración de servicios
Candidato de revisión en el único espejo. E1d no fue aprobado. Mantener la oficial sin cambios. Commit f364b01112354f4eac125e0fa0168ae89fa142ee.
- La portada usa los grupos de marcas ya renderizados en el catálogo público. Las combinaciones se deducen con la misma regla de nombres que el filtro de prueba. Sin pares prefabricados, nueva consulta, escritura, cambio de precios o inventario. Los nombres ambiguos requieren revisión si se publica un combo sin identificador reconocible.
- La selección táctil sincroniza la luz, las dos órbitas de GOXION, la perspectiva, el nombre y el precio disponible. Movimiento sólo durante el gesto y los cambios de estado. Desplazamiento nativo con ajuste al centro, teclas, apertura en el mismo lugar y acceso directo al catálogo. Sin nuevas librerías. Referencias de diseño consultadas [YouTube Ambient](https://blog.youtube/news-and-events/an-updated-look-and-feel-for-youtube/), [Embla](https://github.com/davidjerleke/embla-carousel/issues/184), [Chrome](https://developer.chrome.com/docs/modern-web-guidance/guides/ui-components/carousel).
- Mantiene promoción y condiciones, números, trazos PulsoIcon, acceso y opiniones. Se condensan secciones comerciales en accesos a los modales, sin cambios a Mi Espacio autenticado. Sintaxis e IDs revisados, bloque de dashboard y controladores externos intactos. Pendiente conformidad visual de Henry en Safari. 

### Ajuste E1e durante la revisión
Tras corregir la cadena del formato de pesos (808a6ff), Chrome mostró nueve plataformas, el cambio de selección, la expansión y la apertura de la ficha elegida en catálogo. El filtro “Con combos” del catálogo de planes no refleja promociones como HBO Max + Prime Video. En d6f2f0a91ee81d436f0cca465cf4ee54bea84fa8 el explorador incorpora también las fichas combinadas que publica el módulo de promociones, con sus propios importes y acceso al carrusel oficial. Los planes únicos muestran el cupo en vez de repetir el precio al ampliar. No se cambia el filtro general ni la elegibilidad. El espejo queda en revisión, sin autorización de promoción a oficial.

## E1f · 20 de diciembre · Portadas y propuesta de valor
Henry pidió retirar las órbitas y recuperar los motivos para elegir GOXION. Candidato 2f7dd5fe52b67e1963b842e9c741b1a9fbff4a0b solo en el espejo, en revisión. Portada de ancho completo con imágenes existentes, base desenfocada, apertura en el mismo sitio y controles de deslizamiento. Combos conserva la entrada desde Promociones. Se elimina la etiqueta reiterada de catálogo y se conservan la navegación principal y los destinos de cada plan. Elegibilidad visible y exclusiones desplegables, recuperación junto al acceso. Proceso con columna propia para las cifras tabulares. Lealtad con metas 4/9 y descuentos 3/6, referidos según bases v2, posventa, garantía y motivos para elegir GOXION vuelven a la portada. No hay cambios de negocio ni de documentos oficiales. Se verificaron sintaxis, IDs y bloque privado sin diferencias. Pendiente revisión de Henry en Safari antes de cualquier promoción.

## E1g · 20 de diciembre · Plataformas y promociones
Candidato dd20114a52b7e06933dab0d0246e17a5a9cbe4d4 únicamente en el espejo de Ayuda, en revisión. Dos filas independientes, con desplazamiento nativo y puntos seleccionables, sin avance automático para permitir la lectura de precios. Promociones reúne combos y campañas individuales del catálogo, se oculta al quedar vacía y conserva el destino de cada oferta. Se suaviza el fondo de las portadas, se refuerza el contraste inferior y se retira el zoom al desplazar. Se mantienen lealtad, referidos, posventa y las reglas del descuento de bienvenida. Sintaxis del bloque, identificadores y coincidencia del bloque privado verificados. Pendiente valoración en iPhone. Sin cambios en oficial.

Ajuste visual del candidato E1g en 0c14121e7a8cb17a043f3dfb6aaa4666f0dfa549. Se aisló la composición de los logos para evitar que la diagonal del combo cubriera su etiqueta y el precio. Fondo más tenue y centavos completos en el ahorro. Continúa exclusivamente en el espejo.

## E1h · 20 de diciembre · Inicio y catálogo
Espejo en revisión de Henry. Versión dabc89a4830d2090fc20a4818e6eda5aa5911bef con ajuste de la unión inferior del combo en 17e61c636042617465b046e67f2d84e1e2123118. Se toma la base neutra de .gxc-surface con blur de 11.75 px y se añade una luz blanca interior uniforme de 4.6% para separar las superficies del fondo negro. Sin tintes locales en pasos, lealtad, posventa o acceso. Una imagen por servicio, recorte al cerrar, pie y detalle sincronizados al abrir, sin movimiento si así se configura el dispositivo. Se muestran hasta cuatro plataformas con cupo, por prioridad editorial y con precio inicial. Ver todas lleva al catálogo y cada tarjeta abre allí la plataforma para elegir plan. Promociones mantiene su fila. Revisión de imágenes cuadradas, cristal y enlace a Netflix en Chrome. Sin medición de conversión y sin prueba en Safari físico. Bloque privado idéntico. Ninguna modificación en la oficial.

## E1i · 20 de diciembre · Utilidad de la apertura y confianza
Solo espejo en revisión, 2de55841528e1d73ed779c0273998f593f9d1f73 y ajuste de redundancias d5b73becac3ba3442edd7194605e3b2b4f6e7aa2. Se corrige la variable CSS de transición ausente en E1h y se añade un valor de respaldo. En los pasos se eliminan los bordes heredados de cada fila y la segunda línea superior del cristal. Las ofertas consultan las condiciones de la campaña para mostrar duración, precio habitual, importe promocional de los descuentos, ahorro y disponibilidad. Se omiten los nombres idénticos y los precios fijos ya visibles. El catálogo conserva la contratación.
Después de los pasos se integran pago, seguimiento, posventa y garantía en preguntas desplegables. Lealtad conserva las metas de 4 y 9 pagos con un trazo animado sobre cristal tintado. Se mantienen referidos y acceso. Se observaron la transición de 580 ms, las tres campañas y el despliegue de garantía en Chrome. Pendiente valoración en Safari físico. Sin cambios en el bloque privado ni en la oficial.

## E1j · 20 de diciembre · Valor del perfil, respaldo y simulación de lealtad
Solo espejo de Ayuda, en revisión de Henry. Candidato edb53b0c1a9391a3806aad03e5957106ef09661e con pulido 981eeade18cfef7d247be320610158e6a46566cb. En Plataformas el plan con cupo del precio mostrado determina descripción y destino del catálogo. Se reutilizan las referencias de Mi Espacio con su filtro de vigencia de 45 días y el cálculo de diferencia mensual. Se identifica por separado la suscripción completa y se muestra la fecha de la referencia. Sin referencia vigente se conserva la ficha sin comparativa. Acceso, Recibos y Garantía usan pestañas con ilustraciones y navegación por teclado. Simulación local de 1 a 9 pagos sin persistencia ni operaciones de cliente. Revisión en Chrome de cuatro plataformas, garantía, recibos y umbrales de la racha. Sin cambio en promociones, registro, inicio de sesión, sesión privada ni oficial. Falta valoración de Henry en Safari.

## E1k · 20 de diciembre · Iconos 3D en la portada sin sesión
Espejo en revisión de Henry. Recursos 37f3c6d8afbc4a87fa3091e2edb59799be2a0418 y vista 9cd37ddb1266a24032e3ca37f3bd09474a169e89. Al integrar en el futuro, incluir preview/mi-espacio-v2/e1k-3dicons.css junto con la vista. Siete renders CC0 de 3dicons V1 Dynamic Gradient de Vijay Verma (https://3dicons.co/about, distribución PNG https://github.com/LanzeG/3D-ICONS), optimizados en WebP de 360 px. El filtro de la portada ajusta la paleta a cian y violeta. Ninguna descarga de terceros en tiempo de ejecución.
¿Por qué elegir GOXION? conserva Acceso, Recibos y Garantía. La presentación pública de Mi Espacio mantiene el identificador guest-action-card y las acciones de registro y acceso. Sustituye el rotador automático por Servicios, Fechas, Cupones y Soporte. Secciones independientes, sin fondos de tarjeta, con toque, gesto horizontal, teclado y respeto a movimiento reducido. Verificados en Chrome los renders, las selecciones independientes y la navegación de teclado. Pendiente valoración táctil en Safari físico. Sin cambios en las tarjetas de plataformas, sesión privada ni portal oficial.

## E1l · 20 de diciembre · Beneficios a la vista (en revisión)

Candidato c70c8c06285ef3d9e4827541fc3d1bf238ce8734 en ayuda-espejo-feed-v2.html. Las dos listas con iconos 3D reemplazan las pestañas de E1k. Entrada única al desplazarse, sin rotación automática y con movimiento reducido. Lealtad compara 4 y 9 pagos (3 % y 6 %) sin simulador. Se recupera el número grueso de referidos. Comprobadas sintaxis del bloque, unicidad de identificadores e integridad del bloque privado. Pendiente valoración en iPhone. Sin cambios en la oficial.

## E1m · 20 de diciembre · Lectura y movimiento (en revisión)

Solo ayuda-espejo-feed-v2.html, candidato 550d2e58a16d6108dab90dbae58fa68d7c3489f0. Se conservan los tres motivos visibles. Desenfoque con máscara gradual bajo el texto de motivos y referidos. Lealtad mantiene ambos descuentos, sin líneas y con reflejos animados. Mi Espacio recupera una tarjeta de cristal con cuatro escenas en una cuadrícula común, temporizador de 6.5 s, pausa, gestos y teclado. La navegación manual detiene el avance. Se respeta movimiento reducido y visibilidad. Sin dependencias nuevas. Bloque privado idéntico. Pendiente valoración en Safari físico. Sin publicación en la oficial.

Referencias consultadas y decisiones de diseño
- [60fps](https://60fps.design/shots/google-photos-feature-intro-swipe-interaction) y el ejemplo SwiftUI Card Back Flip. Separar la transición del objeto y la lectura, evitando un giro completo.
- [MotionSites](https://motionsites.co/blog/3d-website-prompts). Limitar movimiento por sección y suspenderlo fuera de pantalla.
- [Design Spells](https://designspells.com/spells/contributors-carousel-in-spotify-songdna). Agrupar elementos relacionados dentro de un espacio estable.
- [Prompt Motion](https://prompt-motion.com/mengto-a7f4679) y [StepWindow](https://github.com/MengTo/Skills/blob/main/agent-skills/web-design/html-demo/scripts/StepWindow.jsx). Un solo reloj para el contenido y pausa explícita. Implementación propia sin React.

## E1n · 20 de diciembre · Revisión del espejo público

Candidato 4078645a81f19adf35e900c22e5322c06917c455 en ayuda-espejo-feed-v2.html. Plataformas y promociones salen de la regla de cristal compartido. Sin contornos, radios ni sombras del contenedor. Se conserva el foco de teclado. Lealtad usa un campo de color deformado en un canvas de 196 × 108 con frecuencia limitada y Referidos lleva el reflejo dentro del número. Mi Espacio avanza cada 5 s, sin control visible de reproducción. Gesto e indicadores siguen disponibles. Pausa por foco de teclado, puntero sobre el contenido, pestaña oculta o movimiento reducido. Pendiente valoración en Safari físico. Sin cambios en la oficial.

## E1o · 20 de diciembre · Portada sin sesión, solo espejo

Candidato ca37ba59df4e35577edadb7d9bb9dbe8e1d468c9. Recupera el radio original de 19 px sin borde ni sombra en plataformas y promociones. Degradados lineales en Lealtad y el 1 de referidos. La rotación de Mi Espacio se separa de Lealtad y Referidos, admite gesto, cancela capturas interrumpidas y vuelve a avanzar después de 5 s. Con teclado se pausa al enfocar los indicadores. Con movimiento reducido se conserva navegación manual.

La bienvenida sigue al cierre del splash. El selector público tiene respuesta elástica. El descuento ilumina la zona de contacto y comparte el color con la apertura. La imagen, precio y detalle de planes tienen tiempos coordinados. El acceso inferior se abre desde el botón pulsado con confirmación de éxito actualizada.
Para integrar, portar solamente los cambios de origen, marcador y retorno de preview/mi-espacio-v2/e1o-interactions.js respecto a assets/js/ayuda/07-production-interactions-js.js. El primero es copia exclusiva de este espejo. Conservar el motor único de autenticación y el resto del JS vigente. Sin modificación en la oficial. Pendiente Safari físico y validación con credenciales.

## E1p · 20 de diciembre · Navegación, promoción y referidos

Candidato 1e56ba3dbb5c8d248e02f5403e779d7db34f1a1a en ayuda-espejo-feed-v2.html. Se eliminan las dos reglas elásticas y el observador de navegación de E1o. Vuelve a regir el movimiento original de la cápsula. Se retira la capa estática que anulaba el brillo de 4.8 s en la promoción. Se conserva la respuesta al toque.
En Referidos, el 1 utiliza tres degradados radiales con posiciones y tamaños independientes y una iluminación difusa local. Movimiento reducido conserva la composición fija. Lealtad y el temporizador de Mi Espacio no cambian. Pendiente valoración en iPhone. Solo espejo.

## E1q · 20 de diciembre · Portada en evaluación

Solo ayuda-espejo-feed-v2.html, candidato 8f318b13cb01281ffe2b05534587bdd758aeb5be. Carruseles con anclaje al inicio de la imagen y cierre del gesto por posición real. El cambio de altura entre un combo y una plataforma espera el fin del desplazamiento. Corrección de posición residual al finalizar, con alternativa por inactividad. Se probó la lógica con desvíos en ambos sentidos a 360 px de ancho. Pendiente comprobar la inercia en Safari de iPhone.
La sección abierta usa cristal neutro de mayor opacidad con desenfoque de 11.75 px. Lealtad conserva los dos descuentos y suma el isotipo original con luz difusa en cian y violeta. Sin cambios en el tamaño de los carruseles, la sesión privada ni la oficial.

## E1r · 20 de diciembre · Portada en evaluación

Solo ayuda-espejo-feed-v2.html, candidato 5517be55667923dec196467fae1bc3a9be0e3c23. A 360 px de ancho la tarjeta cerrada de plataforma pasa de 306 a 223 px, la promoción individual queda en 266 px y el combo sigue en 232 px. Se amplían los laterales con el color de la imagen, sin deformar el logo. Detalle con imagen completa y cristal compartido con Mi Espacio, radio de 19 px y sin borde. Se retira el isotipo de Lealtad. Mayor recorrido y contraste de color en el fondo, con dos acentos de texto en Lealtad y Mi Espacio. Sin cambios en reglas comerciales ni en la oficial. Pendiente revisión con Safari físico.

## E1s · 20 de diciembre · Desenfoque de las bases

Espejo de Ayuda, ab10362. La zona inferior se extiende con una muestra desenfocada de la imagen de cada servicio, incluidos los dos lados del combo. Se retiran los fundidos a negro opaco. Se conserva una sombra neutra gradual para la lectura. Sin cambios de tamaño ni en el cristal abierto. En evaluación.

## E1t · 21 de diciembre · Pulido del inicio público

Espejo 9ba05b5. El destino solicitado por botón o teclado prevalece sobre la posición intermedia al abrir o ir al catálogo. Un gesto táctil o rueda horizontal devuelve el control al desplazamiento. Se ajusta el tiempo de expansión y se cancelan animaciones superpuestas. Se actualizan titular e icono de bienvenida, se sustituye la repetición del pago por información de renovación y se quitan los avatares predeterminados de reseñas. Sin cambios de precios, condiciones, opiniones originales ni versión oficial. Simulación de tres aperturas interrumpidas correcta. Falta validar en Safari físico antes de integrar.

## E2 · 21 de diciembre · Confianza y atención pública en evaluación

Solo ayuda-espejo-feed-v2.html. Soporte conserva el indicador de bloqueo y presenta preguntas y contacto por WhatsApp sin enviar mensajes automáticamente. Horario de referencia de Ciudad de México. Vista previa local de Goxy con ejemplos ficticios, independiente del cliente privado. Contacto desplegable al pie de Inicio. Selector del lector con documentos existentes y garantía vertical, sin editar fuentes legales ni consentimiento. Comprobar Safari físico y cambio de sesión antes de migrar. Sin publicación en la oficial.

## E2a · 21 de diciembre · Presentación de Goxy y navegación pública

Espejo 4962212. Goxy fuera de la lista de iconos, con espacio para la antena. Conversación ficticia automática solo en pantalla, con pausa al ocultar la pestaña y modo estático con movimiento reducido. Contacto compacto sin flechas y horario sin duplicar. La cápsula pública conserva el controlador y ajusta el ancho del botón activo de forma continua. Pendiente verificar la fluidez en Safari físico. Sin cambios en la oficial.

## E2b · 21 de diciembre · Contacto y jerarquía de Soporte

Espejo 5332a57. Inicio despliega el contacto desde la cabecera con cierre en X y acciones en una fila. Soporte ofrece WhatsApp y salto a respuestas antes de la demostración. Goxy comparte la animación de Lealtad con tonos azul e índigo y se pausa fuera de vista. Sin cambios de sesión ni versión oficial. En evaluación.

## E2c · 21 de diciembre · Goxy en Soporte público

Espejo 9587c17. El degradado se recorta por separado para que Goxy sobresalga del borde superior. Presentación en primera persona, ejemplo identificado y acceso a la sesión integrado al pie. Se conserva openAuthSheet y el ciclo de conversación. En evaluación, sin cambios en la oficial.

## E3 · 21 de diciembre · Registro, acceso y activación en evaluación

Espejo d99d9ae con preview/mi-espacio-v2/e3-access.js. La oficial y los servicios del servidor permanecen sin cambios. Esta adaptación sustituye únicamente en el espejo las cargas 01b, 08 y 12. Evitar duplicarlas al integrar.

- Inicio y Crear cuenta → registro-goxion. Solo new sin already dispara el aviso de pedidos. existing ofrece acceso, review conserva revisión y already_requested evita repetir el aviso. La aprobación requiere intervención de GOXION.
- Mi Espacio y Goxy → login-goxion → mi-espacio. Recuperación abre el panel de ayuda por WhatsApp.
- Ya tengo mi código y Activa tu cuenta → activar-cuenta-goxion con validar_codigo, constelación, PIN y activar. Se muestra la cuenta activada sin garantizar un descuento que la respuesta no confirma.
- Chrome sin sesión para promoción, condiciones, código, regreso y recuperación. Simulación aislada de solicitudes, error de red, código incompleto, discrepancia de PIN y activación. Quedan por comprobar Safari físico y ciclo real autorizado. La prueba de igualdad N4 con la oficial ya fallaba antes de E3. Conservar la comprobación al integrar.

## E4 · 21 de diciembre · Propuesta de continuidad y profundidad

Espejo 9ef8f1f. El botón, la superficie de transición y el formulario del 10% comparten el mismo degradado. El acceso conserva la forma en reposo, validación, error y éxito. Sin cambios en las reglas de alta, autenticación o cobro.

La tarjeta inteligente del espejo usa preview/mi-espacio-v2/e4-status.js. El estado lo sigue determinando el controlador existente. Se reutiliza el calendario de 3dicons V1 CC0 y se añaden piezas modeladas en Blender. El SVG original queda de respaldo durante la carga. Se conserva el panel de avisos y el movimiento se limita a la entrada y la interacción. La página e4-estados.html sirve únicamente para comparar estados con texto ficticio. No se debe enlazar en la oficial. Pendientes de valoración el resultado en iPhone y la convivencia con los avisos de una sesión real.


## E5 · 21 de diciembre · Composición interior en evaluación

Espejo 070e42f. El icono vuelve al centro de la segunda columna original, dentro del cristal. La pieza 3D entra en 640 ms y responde al toque. Sin cambios al controlador de estado, al tamaño de la tarjeta ni a los importes. La muestra e4-estados.html permite comparar ocho escenarios ficticios. Se recupera la etiqueta sobre el contorno únicamente en nombre o ID, PIN de acceso, nombre y WhatsApp de bienvenida. Se mantienen el degradado promocional y la silueta de Validar acceso. Pendiente de valoración en iPhone antes de cualquier migración.


## E6 · 22 de diciembre · Ayuda en espejo

76e8bc7. Se retiró la capa 3D de la tarjeta de Mi Espacio y se recuperó el controlador visual original. Se restablecieron los cierres cyan en acceso y lectores, con círculo marfil y X ciruela para el registro del 10%. La muestra preview/mi-espacio-v2/e6-fluent.html contiene ocho escenarios ficticios con Microsoft Fluent Emoji y licencia MIT incluida. Es independiente de Ayuda y no se incorpora al flujo del cliente. Sin cambios en la oficial.


## E8 · 22 de diciembre de 2026 · Proporciones 3D en el espejo de Ayuda

[2c5b3e5](https://github.com/henrygonzalezestrada-cyber/goxion/commit/2c5b3e564fd82ec4866ee4bb61d4fb1c97542a17) · Candidato visual en ayuda-espejo-feed-v2.html, bloque gx-e8-hero. E7 queda como referencia independiente. Sin nueva página ni cambios en ayuda.html, estilos compartidos, datos o controlador. Tarjeta adaptable de 198 px mínimos, figuras 3dicons V1 CC0 a escala óptica y reloj con relieve CSS sobre las manecillas originales. Se mantienen burbujas y seguimiento.

Comprobación local en Chromium con el marcado de tarjeta del espejo y datos de ejemplo a 320, 390 y 430 px. Ocho estados, desbordamiento de textos y acciones, apertura de avisos adicionales, detalle y retorno. El titular descartó los iconos 3D de la tarjeta el 22 de diciembre de 2026. Prueba cerrada sin migración a la oficial.

### Cierre de E8 · 6f9ff69

Se retiraron las ilustraciones, el relieve del reloj y los efectos 3D del resumen de Mi Espacio en el espejo. Vuelven los iconos SVG y las manecillas originales. Se conserva la altura mínima adaptable de 198 px solo en el espejo para valoración independiente. Las muestras 3D anteriores quedan como histórico, sin trabajo pendiente de integración.

## Ajuste óptico de SVG · 22 de diciembre de 2026 · Solo espejo

466a69b · En el espejo existente de Ayuda, palomita +32 %, capas de cancelación +5 % y bienvenida +10 %, con compensación de trazo. Se mantienen la altura mínima de 198 px, la columna de iconos, las burbujas y el controlador. Sin cambios en la oficial.

Prueba local en Chromium con datos ficticios a 320, 390 y 430 px. Se revisaron ocho estados, avisos adicionales, acción de seguimiento simulada y retorno. A 390 px se comprobó la contracción automática, la reapertura de un aviso largo con desplazamiento interno y la transición del título. Pendiente de valoración en Safari con sesión.

## Revisión de integración · 22 de diciembre de 2026

**Preparada para revisión. Sin despliegue ni aceptación en Safari físico.** Base 0f54d5241cd65b8c974ca4e16b02e35cdd6312f5. Las páginas públicas consultadas coincidían con los originales de la base (oficial e3e4c48 y espejo af969b9). Esta revisión conserva las entradas existentes. No se editan Index, Admin, Supabase ni datos de clientes.

- El espejo en la base tiene el cambio visual integrado en HTML y difiere del producto. N4 lo detectó correctamente. El candidato extrae el CSS y los dos bloques de comportamiento a ayuda-evolution.css y 25-evolution.js. Conserva el rescate de arranque, la separación de identidades de notificaciones y PWA, Novedades, incidencias de Goxy, misiones y transición a Index. El acceso E3 sustituye las tres cargas antiguas. El SVG del resumen conserva escala óptica y altura mínima de 198 px. Los iconos 3D descartados de la tarjeta no se reintroducen.
- Se mantiene la comparación N4 intacta. Las comprobaciones de acceso, catálogo y capa de cliente apuntan a los scripts activos, con control de cargas duplicadas. En el simulador de acceso la clase Element representa también HTMLElement.
- Verificación de integridad y contrato visual correctos. 37 pruebas Node superadas sobre sesión, acceso, legal, avisos, rendimiento, continuidad, promociones, Goxy e integración de notificaciones. Chromium con servicios simulados: apertura normal y fallos de animación, navegación y aislamiento de sesión, carrito mixto con stock, error y reintento, notificaciones y cierre, rutas mensual y B2 desde la oficial preparada y el espejo, doble toque, retorno y manejo de caída B2.
- Consultas públicas sin token, solo lectura: mi-espacio público, inventario-publico y promociones-catalogo respondieron HTTP 200 y ok. Se usaron esos resultados en una prueba local de portada a 320, 390, 430 y 1024 px, expansión, catálogo y soporte. Prueba de registro con respuestas existing, review, already_requested y new, validación de código, activación, acceso fallido y correcto, incidencia, contracción y reapertura, Lealtad, Referidos, Misiones, detalle de servicio y filtro de historial con datos simulados.
- La prueba de octubre b2-proximo-pago-smoke.mjs falla antes de ejecutar sus escenarios porque busca un comentario en preview/integracion-b2/index-adapter.js. No se modificó esa prueba. El Index activo usa assets/js/index/index3-b2.js y su prueba b2-renovaciones-periodos-smoke.mjs pasó. No se reabre el motor financiero.
- Límites: no se usaron credenciales reales ni se enviaron mensajes, pedidos, pagos, notificaciones o solicitudes al servidor. La entrega push real, las operaciones autenticadas en producción y Safari físico no se certifican con esta comprobación. Antes de la promoción, confirmar aceptación y revisar si avanzó main. Publicar el conjunto, nunca copiar el HTML piloto directamente.

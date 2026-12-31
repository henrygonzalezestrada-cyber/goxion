# GOXION · Registro del laboratorio Open UI

28 de diciembre de 2026 · Mi Espacio e Index

[Entrar en el laboratorio](https://henrygonzalezestrada-cyber.github.io/goxion/laboratorio-open-ui/ayuda.html?v=17) · [Versión V10 de referencia](https://github.com/henrygonzalezestrada-cyber/goxion/blob/688626beec55b345460e252d06c488af2b7b50f0/laboratorio-open-ui/ayuda.html)

Este directorio queda excluido de la paridad, los pendientes generales y los despliegues de las interfaces oficiales. Comparte la sesión y los servicios reales. Usar datos simulados para pruebas de escritura. El visto bueno al diseño no autoriza la migración.

## Aprobación explícita para conservar

| Elemento | Comportamiento que se debe mantener |
| --- | --- |
| Navegación | Cápsula inferior compacta de cristal neutro, contorno tenue e iconos lineales que se rellenan al activarse. Inicio, Catálogo y Soporte en ese orden. Sin subrayado. |
| Interacción | Tocar o deslizar entre iconos. Elasticidad horizontal. Salida por abajo, retorno al invertir el gesto desde donde se encuentre, sin rebote vertical ni restos visibles. Respetar movimiento reducido. |
| Controles laterales | Conservar proporciones aprobadas de lupa y flecha. La flecha sube y cambia de dirección para regresar al punto anterior. Sin otra fila flotante. |
| Comparación | Conservar el acceso con dos logotipos y el comparador de dos planes independientes con precios, diferencia, beneficios y acceso al plan. Mantenerlo también en el catálogo con sesión. |

## V10 · Conjunto bien recibido, pendiente de validar al trasladar

- Mantener la posición por pestaña dentro de la sesión y los atajos de la pestaña activa. Probar Historial → Catálogo → Historial con y sin sesión donde corresponda.
- Una fila con Comparar planes y Filtros. Mostrar solo las opciones disponibles para el visitante o cliente. Orden original, menor precio disponible y alfabético. Restablecer y aplicar, con contador de filtros.
- Mantener una sola lupa que se expande hacia arriba. Probar teclado, resultados, cierre y restauración del desplazamiento en Safari. Buscar por nombre o precio máximo, por ejemplo $90.
- Recordar hasta seis planes en memoria. Limpiar al cambiar de sesión. En Catálogo, iniciar la comparación con los dos últimos disponibles. En portada, partir de la plataforma destacada.
- Ocultar Descubre más cuando está vacío. Calcular el precio inicial exclusivamente a partir de planes disponibles.

## Descartado

Luces añadidas, barra de ubicación, doble lupa, botón flotante de retorno con texto, icono de pausa, fijar un plan con estrella y Armar un dúo. No recuperar estas variantes de versiones antiguas.

## V11 · Index descartado el 28 de diciembre de 2026

Henry indicó que el recorrido es corto y un menú de secciones añade pasos. Se retiró el bloque experimental completo. La descripción siguiente es histórica y queda fuera del traslado.

Entrar desde Mi Espacio → Ver cuenta. El botón Ir a sección abre los apartados disponibles. Mis pagos permite pasar entre periodos registrados con flechas o deslizando sobre los movimientos. El enlace del periodo abre Documentos y selecciona el mes si existe. El cliente decide cuándo preparar y descargar el PDF.

La navegación local usa cuenta.js con el contrato de transición B y una marca de retorno separada. index.html y preview/integracion-b2/index.html conservan las dos rutas que valida index3-live.js. Ambas usan la misma interfaz y los controladores oficiales. Mantener sincronizados los cambios en las dos entradas. No alterar permisos, consultas de saldo, importes, prórrogas o acreditaciones.

## Traslado futuro

1. Partir de la última versión oficial y separar las mejoras visuales aprobadas del enrutamiento de este laboratorio. Evitar copiar HTML completos o bases de rutas del experimento.
2. Integrar primero navegación y catálogo en el espejo habitual tras autorización. Comprobar gestos, foco, teclado, carrito, planes agotados y cambio de sesión. Revisar Index por separado solo si se aprueba.
3. Antes de publicar, guardar referencia de reversión y obtener autorización expresa. Registrar versión y fecha de cierre en el histórico oficial. Hasta entonces, conservar este registro dentro del laboratorio.

### Comprobación de V11

Pruebas locales con sesiones simuladas y respuestas interceptadas. Se probó consultar noviembre desde diciembre en ambas rutas, volver de multifecha a Mi Espacio y recorrer dos meses mediante gestos. Ante un octubre ausente del listado, se verificó que el selector quedara sin periodo y Preparar PDF se desactivara. El navegador de pruebas omitió la transición visual entre páginas y completó la navegación. Falta evaluar la sensación en Safari con un iPhone. No se hicieron pagos, solicitudes reales ni descargas de documentos de clientes.

## V12 · Index en evaluación

La prueba se abre desde Ver cuenta. Solo afecta las dos entradas del laboratorio y comparte el controlador local index-interacciones.js, derivado de assets/js/index/index3-ui.js (blob ec9e582842ebbf4b201d118f8b0cf78721c42ecf). Conservar las validaciones del controlador vigente al extraer estas interacciones. No sustituir el controlador oficial por esta copia.

- En Mis pagos, buscar por importe, estado o mes entre los movimientos ya cargados. Tocar una coincidencia lleva al periodo completo. El total mensual se oculta durante la búsqueda.
- Con un pago disponible, copiar el importe con dos decimales desde Transferencia o Comprobante. La copia de CLABE sigue siendo una acción independiente.
- Conservar el comprobante al consultar Transferencia y regresar. La marca junto a Comprobante significa imagen adjunta, nunca acreditación. Volver a la tarjeta elegida durante la visita. Mantener las comprobaciones de cliente, periodo, importe y cargos. Ante un cambio de pago, cerrar y volver a consultar.
- Cambiar permite elegir otra imagen sin borrar la anterior al abrir el selector. La X de la imagen permite quitarla. Cerrar el flujo descarta la selección. La imagen no se guarda en almacenamiento persistente.
- Evaluar en iPhone con movimiento reducido, selección de fotos y copia del importe. No usar Enviar para probar. Ninguna de estas funciones está aprobada para la versión oficial.

## V13 · Transferencias y desglose en evaluación

- En la cartera, elegir el banco por nombre o deslizar la tarjeta. Copiar la CLABE del banco activo sin girar la tarjeta. El reverso conserva la consulta completa. La copia se desactiva durante el desplazamiento.
- Cambiar entre Transferencia y Comprobante tocando o deslizando la banda de pestañas. El carrusel bancario sigue respondiendo a su propio gesto. Conservar la imagen durante el mismo pago y respetar movimiento reducido.
- Desglose muestra cuántos descuentos, abonos y cargos hay antes de abrir. Diferenciar importes y mostrar el total oficial cuando falta la línea de cierre y hay un pago disponible. Sin cambios en los importes del motor.
- El envío de una imagen desde el laboratorio crea una revisión real. Advertir al adjuntar y pedir confirmación al enviar. Cancelar conserva el adjunto y no registra un pago. No trasladar la advertencia específica del laboratorio a producción.
- Pruebas con cuentas ficticias mensuales y multifecha, portapapeles simulado y envío cancelado. Pendiente de valoración de Henry en iPhone. Sin aprobación de migración.

## 31 de diciembre · Evaluación de Index V13 frente a la oficial

Henry valoró la fluidez y la copia directa de CLABE. Las siguientes decisiones son recomendaciones para el siguiente espejo, pendientes de aprobación. No se modificaron las interfaces durante la auditoría.

### Prueba de la cartera

Se contrastaron las entradas vigentes en el repositorio con datos ficticios y portapapeles simulado en Chromium móvil. La variante compacta solo se aplicó de forma temporal en el navegador. La altura es la del panel de transferencia completo en píxeles CSS. Las alturas pueden variar en Safari.

| Variante | 390 × 844 | 375 × 667 | Franja inferior | Toques para copiar desde el frente activo |
| --- | ---: | ---: | ---: | ---: |
| Oficial | 497 | 492 | 38 | 2 |
| Experimental V13 | 571 | 567 | 105 | 1 |
| Compacta local | 510 | 506 | 44 | 1 |

El selector con nombres y el gesto eligen la misma tarjeta. Los botones permiten cambiar sin deslizar, pero los nombres repiten el frente. La oficial ya ofrece dos indicadores interactivos. Recuperar esa presentación en la misma fila que la acción de copia, con nombres accesibles, foco visible, área táctil amplia y estado seleccionado. Mantener el banco en la acción de copiar para identificar el destino. Al girar la tarjeta, el control frontal se oculta y el reverso mantiene la copia junto a los datos.

Se verificó que Nu y Revolut copiaran los 18 dígitos correspondientes a la tarjeta elegida en oficial y V13. La variante compacta conservó la copia al regresar a Nu. No se midieron preferencias de clientes ni cuadros por segundo.

### Criterio de traslado

- Conservar el gesto horizontal de las pestañas, el ajuste de altura desde la posición anterior, la entrada lateral del contenido y el movimiento reducido. Estos efectos son independientes de los nombres de los bancos. Revisar beginSwitch, finishSwitch y las reglas ix-switch junto con el indicador nativo de index3-motion.js. No superponer una segunda transición de apertura.
- Conservar el importe con centavos y la CLABE como acciones separadas. Confirmar qué dato se copió. Probar que al cambiar banco rápidamente se bloquee la copia hasta que la tarjeta se detenga.
- Conservar el comprobante al cambiar de pestaña dentro del mismo pago. Mantener Cambiar y Quitar como acciones distintas. Conservar el control de cliente, periodo, importe y cargos antes de enviar. El aviso de prueba y su confirmación pertenecen solo al laboratorio.
- Conservar Mis pagos por mes. La búsqueda cruza periodos y sirve para localizar movimientos sin recordar el mes. Evaluar mostrar el campo bajo demanda en historiales cortos.
- Mantener el resumen de ajustes cerrado y los importes al expandir. Conservar una sola línea de total en el detalle y comprobar mensual, multifecha y paquetes con datos representativos.
- No trasladar íntegramente index-interacciones.js. Extraer cambios acotados sobre el controlador oficial vigente y conservar sus validaciones. Comprobar por separado en iPhone antes de solicitar publicación.

## 31 de diciembre · Comparación de Mi Espacio

La oficial y el laboratorio comparten el controlador de campañas de Catálogo y la consulta promociones-catalogo. Se verificaron los archivos publicados en el repositorio. El catálogo público respondió correctamente con cero ofertas. Las tres campañas publicadas vencieron el 31 de diciembre de 2026 en horario de Ciudad de México. El combo HBO Max + Prime Video terminó a las 07:03, Disney+ a las 07:06 y Prime Video de tres meses a las 13:00. El filtro exige que la fecha final sea posterior al momento de la consulta, aunque el interruptor siga activo. Cualquier renovación es una decisión comercial aparte.

| Tarea | Oficial | Laboratorio y recomendación |
| --- | --- | --- |
| Cambiar de sección | Navegación superior | Conservar la cápsula inferior y la memoria por sección. En el ejemplo móvil el carrusel empieza 92 px más arriba. |
| Regresar al punto de lectura | Desplazamiento normal | Conservar la flecha reversible. Evaluar retirar el retorno textual del menú de atajos solo cuando lleva al mismo destino. |
| Buscar | Lupa en la barra de filtros | Conservar una sola lupa flotante, con búsqueda por presupuesto y recientes. Mantener acceso por teclado y validar con teclado de Safari. |
| Precio de entrada | Mínimo de todos los planes de la tarjeta | Conservar el menor precio con cupo y Agotado si no hay disponibilidad. |
| Decidir entre planes | En portada, comparación de un perfil con la suscripción directa | El comparador de dos planes propios sirve a otra decisión. Mantener ambos, con una entrada contextual por pantalla. Ocultar el atajo redundante cuando el botón ya se ve. |
| Filtrar | Opciones visibles | Conservar la fila Comparar planes y Filtros. Aplicar un filtro requiere más toques. Mantener contador y restablecimiento. Mostrar Con combos solo si hay coincidencias o si el filtro está activo para permitir desactivarlo. |
| Descubrir | Puede mostrar un aviso sin productos | Conservar la ocultación de Descubre más vacío. Aplicar el mismo criterio a recomendaciones sin datos, respetando las demás categorías con contenido. |

Las propuestas de depuración están pendientes de decisión. El análisis no implica autorización para modificar campañas, precios o interfaces oficiales.

Prueba local a 390 × 844 px con datos simulados, como visitante y con sesión simulada, en ambas versiones. Con cero campañas se ocultó el carrusel. Con tres, las tarjetas midieron 360 × 438.5 px, avanzaron automáticamente de 1/3 a 2/3 y permitieron pasar manualmente a 3/3. No se usaron cuentas de clientes ni se reactivaron campañas. Henry validó el teclado en Safari físico el 31 de diciembre.

## 31 de diciembre · Saludo del Inicio privado · V14

El saludo previo comenzaba con Hola detrás del logo y rotaba frases genéricas cada 13 segundos salvo estados urgentes o movimiento reducido. En el espejo ahora se usa la hora local al abrir o volver a la página y el estado de la tarjeta principal. Hay frases específicas de bienvenida, revisión, prórroga y cuenta al corriente por la tarde. Las alertas mantienen un saludo neutro por horario. Se evita repetir el aviso de la tarjeta o cambiar el texto mientras se lee.

La entrada por bloques espera a que desaparezca el logo, respeta movimiento reducido y limpia el nombre al salir. En Chromium móvil local con sesión simulada se comprobó el orden de entrada para alta, revisión y cuenta al corriente, y la ausencia de animación con pago vencido y movimiento reducido. Se acortó después la bienvenida a «Un gusto» y se verificaron las frases por horario. Henry confirmó la lupa y el teclado en Safari físico.

Para migrar, trasladar únicamente las diferencias de saludo de feed-saludo.js frente a official-feed-runtime-k3.js (base 09d86f5592b0745558c00694919f1b481da73a35). Conservar cambios posteriores del controlador oficial. Sin publicación oficial autorizada.

## 31 de diciembre · Continuidad y nombres largos · V15

Reproducción en Chromium móvil local con sesión simulada. En V14 al abrir Soporte desde un servicio y volver por la casa, el feed recuperó 385 px y la memoria adicional de la cápsula impuso 0. La restauración también activaba la ocultación automática. En V15 solo los visitantes utilizan la memoria adicional. Se conserva la del feed privado y se excluye el desplazamiento de restauración del gesto de ocultar. El recorrido de prueba regresó a 400 px desde Soporte y desde Catálogo sin ocultar la barra.

El saludo conserva la reserva de dos líneas. Puede crecer si el primer nombre necesita más espacio. Se comprobó un nombre continuo de 28 caracteres a 320, 375, 390 y 430 px y la altura habitual con Henry a 320 px. Henry confirmó el buen comportamiento de la navegación en V15. Oficial intacta.

## V16 · 31 de diciembre de 2026

Henry confirmó la continuidad en V15 y el funcionamiento de la lupa y el teclado en Safari físico. Verificación cerrada. El saludo se anima en conjunto durante 380 ms, con 4 px de recorrido y sin retrasar el nombre. Se conserva el contexto, el ajuste de altura, el fin de la entrada del logo y movimiento reducido. Prueba móvil local con sesión simulada, una sola entrada tras el logo. Cambio de Mi Espacio acotado al laboratorio.

Index tiene su propio [registro de publicación](../docs/INDEX_INTERACCIONES_2026-12-31.md). Las notas de V11 a V13 describen prototipos anteriores.

## V17 · 31 de diciembre de 2026 · Saludo sin parpadeo

El vídeo mostró que la página ya había revelado el texto al terminar el viaje del logo. V16 reiniciaba después la opacidad en 0.38 y el desplazamiento en 4 px. Se retiró esa segunda animación y el saludo comparte el fundido del contenido. Se conservan la frase contextual, la adaptación del nombre, el reloj y el logo. En una carga local con sesión simulada en Chromium móvil se registraron 54 muestras desde la salida de la cubierta, con opacidad propia de 1 y variación vertical de 0 px. Solo laboratorio.

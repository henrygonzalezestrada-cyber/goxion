# GOXION · Sistema de diseño y movimiento
**Manual operativo v1.1 · 04/dic/2026 · Estándar de trabajo vigente**

Este manual consolida las decisiones aprobadas del laboratorio de Mi Espacio y su espejo real. Es lectura obligatoria antes de diseñar, cambiar o revisar una tarjeta, módulo, botón, icono, estado o animación. No autoriza rediseños ni publicación oficial.

> **ACTUALIZACIÓN OBLIGATORIA — 04/DIC/2026.** [Contrato vivo Ayuda + Index 3.0](GOXION_INDEX3_CONTINUIDAD_2026-12-04.md) registra R13/R14, dueños de estilos/controladores, comportamientos, historial, pruebas y gates. Ayuda oficial está activa; Index 3.0 es candidato privado, todavía no productivo. El cristal neutro, cierre X, reloj semántico y criterios de interacción son **estándares compartidos Ayuda/Index 3.0**. No homogenizar estructura, fondos o propósito; Admin conserva su identidad. Esta actualización prevalece sobre notas de laboratorio/variantes antiguas que se contradigan. No autoriza promoción.

## 1. Fuentes canónicas y alcance

- Referencia visual de laboratorio: [morph-v2.html](../preview/experiencia-mi-espacio-inteligente/morph-v2.html); conservar los contratos de cada componente.
- **Ayuda oficial activa:** [ayuda.html](../ayuda.html); CSS [official-feed.css](../preview/mi-espacio-v2/official-feed.css), runtime realmente cargado [official-feed-runtime-k3.js](../preview/mi-espacio-v2/official-feed-runtime-k3.js), host, estados e intro del mismo directorio. El espejo Ayuda histórico conserva valor de referencia; confirmar imports del HTML oficial y la cascada efectiva. No reconstruir desde capturas.
- [Commit inmutable de promoción aprobada](https://github.com/henrygonzalezestrada-cyber/goxion/commit/c7f96a9bc1d6d9db8b2042ce1c608bb3de724124). Usuario: «A eso me refería, que bien se ve ✨». Aprobación visual de esa composición; no equivale a aprobación de toda la integración ni a QA completo.
- [Hero aprobado](GOXION_MI_ESPACIO_HERO_APROBADA_2026-11-22.md), [contrato por componente](GOXION_FEED_CONTRATO_VISUAL_POR_COMPONENTE_2026-11-22.md), [interacciones oficiales](GOXION_MI_ESPACIO_CONTRATO_INTERACCIONES_OFICIALES_2026-11-22.md), [aceptación del candidato](GOXION_MI_ESPACIO_V2_ACEPTACION_AISLADA_2026-11-23.md), [contrato transversal](GOXION_VISUAL_CONTRACT.md).
- **Valores de referencia compartidos por Ayuda e Index 3.0 candidato:** cristal neutro, sombra y borde, X 35/16/44 y reloj continuo de una sola manecilla. Los demás tamaños, composición y controladores se conservan según cada experiencia. El Index oficial anterior y los diálogos legados pueden tener otras reglas; no sustituirlos directamente. Admin mantiene identidad propia. No importar hojas globales ajenas; reutilizar estándares, no copiar plantillas.
- Si un documento histórico contradice una aprobación posterior, prevalece la decisión más reciente confirmada y su código. Los contratos financieros/seguridad prevalecen sobre cualquier preferencia estética.

## 2. Principios no negociables

1. Limpieza ≠ monotonía. Una experiencia sobria en el día a día, expresiva en recompensas, hitos y cambios reales. Contraste dirigido, no arcoíris.
2. Una superficie por propósito. No encapsular todos los textos, ni anidar tarjetas de cristal por reflejo. Separadores solo cuando organizan información.
3. Una jerarquía de lectura: objetivo → dato protagonista → contexto necesario → acción. No colocar un kicker que repite el título. No eliminar un título que sí aporta significado. No mostrar estado/título/aviso duplicado.
4. Divulgación progresiva: mostrar lo indispensable primero, detalles bajo demanda; si el usuario inicia otro flujo, transformar el contenido en el mismo contenedor en lugar de apilar formularios.
5. Mantener encabezado, identidad y referencias espaciales al cambiar de etapa. Permitir volver/cerrar. No perder scroll ni foco por sincronización.
6. No reducir tipografía ni deformar botones para forzar una fila; usar ancho real disponible, wrapping razonable y crecimiento natural. Si cabe, alinear acciones relacionadas en una sola fila.
7. No eliminar efectos aprobados por buscar limpieza. No introducir efectos porque sí. Cada recurso cumple una función, tiene un dueño y una referencia.
8. Datos reales y controles reales; nunca presentar una simulación, un estado pendiente o un cálculo no confirmado como éxito.
9. Diseñar y probar sobre la base existente antes de proponer otra interfaz. No rediseñar lo aprobado ni abrir prototipos paralelos innecesarios.
10. Integrar funciones reutilizando controles existentes: no duplicar acciones, títulos (pequeño/grande), información, subtítulos ni explicaciones. Un CTA puede reunir mecanismos equivalentes (compartir/copiar vía menú nativo y alternativa de portapapeles). Las filas de misión conservan su estado visual y pueden activar su acción sin añadir un botón por fila. Si se necesita un control o estado nuevo, justificarlo y mantener el sistema aprobado.

## 3. Tokens y componentes base de Mi Espacio (ADN compartido con Index 3.0 según §1)

Valores leídos del CSS del candidato aprobado y contrastados con el laboratorio. Reusar clases/tokens existentes; esta tabla es referencia, no un nuevo stylesheet global.

| Elemento | Contrato |
| --- | --- |
| Tipografía | Poppins; fallback system-ui |
| Fondo | #030305; onda y haz existentes, detrás del contenido |
| Texto principal / secundario | #f5f8ff / #a8b5c9; secundarios legibles, nunca bajar opacidad indiscriminadamente |
| Cristal neutro | rgba(8,8,12,.371), blur 11.75px, saturate(1), borde rgba(255,255,255,.035); el regulador 15% NO es alfa CSS 15% |
| Sombra del cristal | 0 15px 36px rgba(0,0,0,.23), inset 0 1px rgba(255,255,255,.05) |
| Tarjeta servicio | radio 22px; encabezado min-height 78px; padding 12px 13px; gap 12px; logo 47×47px/radio 13px |
| Servicio <=380px | logo 43×43px, encabezado min-height 75px/padding 11px/gap 10px; cuerpo padding 0 13px 15px |
| Nombre / estado de servicio | 14px/700 y 10.5px/600; estado con texto y punto, no solo color |
| Cuerpo de servicio | padding 3px 16px 17px; altura flexible |
| CTA cápsula | min-height 38px, padding 8px 15px (gxs-pill 9px 15px), radio 999px, blanco rgba(255,255,255,.08), border:0, box-shadow:none, sin blur adicional ni gradiente |
| CTA texto | 11px/600, line-height 1.15; cian #7ee1e7 o acento semántico del beneficio; ancho por contenido |
| Secundario ghost | min-height 38px, padding 8px 4px, fondo transparente, sin borde, #c1cfe0, 11px/600 |
| Cierre X | disco cian #79e6fc de 35px; glifo oscuro #071c29 de 16px, trazo 2.5px redondeado; objetivo táctil 44×44px |
| Info/acciones de icono | 44×44px, sin recuadro adicional por defecto; etiqueta accesible |
| Foco | contorno cian visible para teclado; no suprimir focus-visible |
| Logo header | 132px ancho / 36px alto, 118px <=355px, 108px <=320px; misma escala antes y después del login |
| Cápsula nav | una sola instancia pública/privada; Inicio/Mi Espacio según sesión; compacta 160×56px (158px <=320px); círculos 44px, activo expandido 14.5px/700, borde cian .42/.25 según estado |

**X:** en el feed oficial el disco es #79e6fc, al presionar #5bd4ed; path SVG `M6 6l12 12M18 6L6 18`. Index 3.0 usa la variante radial de notificaciones (17.5px, stops 97/100%) para los tres cierres. No tomar el archivo histórico de modales (34px #00f2fe) como canon de este componente. Compartir el contrato visual, no obligar a mover la ubicación ya aprobada de cada módulo. La flecha de expansión se transforma en X en su misma posición. No usar X como filtro ni crear cierres duplicados. No confundir área táctil con disco visible. Las cápsulas visuales de 38px pueden crecer con texto y deberán tener objetivos táctiles suficientemente separados (preferir zona de interacción de 44px si no cambia el aspecto).

**Jerarquía de acciones:** un CTA dominante por etapa; secundario más silencioso. Si ambas decisiones son relevantes, ambas visibles y legibles, sin obstáculos ni falsa urgencia. En cancelación no heredar rojo de la interfaz antigua; rojo reservado para errores/alertas críticas reales. No añadir bordes, sombras o píldoras a cada elemento. El borde cian de selección en navegación es una excepción explícita y funcional. No usar reglas genéricas que afecten al morph de operación.

## 4. Color, contraste y tipografía

| Acento | Propósito |
| --- | --- |
| Cian #36dbe8 / #7ee1e7 | Interacción, selección, CTA, información contextual |
| Morado #8067f5, #a78bfa, #ded2ff | Beneficios, recompensas, expresión artística localizada |
| Verde #65d3a2 / #8ee2b9 | Activo, éxito confirmado, ahorro cuantificado |
| Ámbar #e7bd7f | Revisión, espera, aviso no crítico |
| Rojo/rosa de error | Fallo confirmado o alerta crítica, no simple navegación o cancelación |
| Blanco #f5f8ff | Títulos, dato principal, precio final |
| Gris azulado | Contexto secundario y precio previo tachado |

No tintar toda la tarjeta neutra para aplicar un acento. Contraste en el elemento protagonista (texto, icono, barra, luz localizada), con fondo lo bastante oscuro para leer. Mantener contraste WCAG AA (4.5:1 texto normal, 3:1 texto grande y controles relevantes según criterio aplicable); verificar sobre el fondo real animado, no solo colores planos. Color nunca como único indicador. No reducir opacidad del texto para resolver una superficie de lectura; usar una microsuperficie más oscura cuando haga falta, sin mover el emoji ni encerrar todo. Una sola tipografía jerárquica y un título significativo, sin rótulos pequeños repetidos.

## 5. Contrato de movimiento

Los rangos son pautas para nuevos componentes, no instrucciones para retocar animaciones aprobadas. Microinteracciones 120–220ms, transformación local 240–320ms, expansión de tarjeta existente ~460ms, celebraciones/revelación 500–900ms según secuencia. Curvas naturales (p. ej. cubic-bezier(.22,.82,.24,1)); rebote moderado solo cuando aporta significado. Priorizar transform/opacity y medir coste de layout, máscaras y background-position; los cambios de altura se limitan al contenedor afectado. No introducir dependencias si CSS/WAAPI y controladores actuales resuelven el caso. No presentar tiempos de animación como progreso de red.

| Tipo | Cuándo | Regla |
| --- | --- | --- |
| Estado | Activo→revisión→confirmado | Transformar icono/contenido cuando cambie el dato real |
| Apertura/cierre | Detalle, acceso, módulo | Mantener ancla, animar altura con límites, evitar saltos y scroll forzado |
| Acción remota | Solicitud, reclamo, pago | Feedback inmediato; bloqueo de doble envío; barra→palomita solo cuando la operación real lo merece y el servidor confirma; error recuperable |
| Oferta/logro | Beneficio elegible confirmado | Revelación escalonada; énfasis visual localizado; sin retrasar la acción |
| Movimiento continuo | Reloj, progreso abierto, iluminación promocional aprobada | Solo cuando aporta significado/identidad; discreto, pausable cuando corresponda y sin bucles de iconos generales |
| Movimiento por evento | Campana, checkbox, lealtad, referidos | Animar en cambio real, no constantemente |
| Mascota Goxy | Interacción contextual | Conservar comportamiento expresivo aprobado, sin clonar controlador |

**Morphicons — referencia prioritaria de iconografía dinámica:** [sitio](https://www.morphicons.com/), [documentación](https://www.morphicons.com/docs), [repositorio](https://github.com/guillermolg00/morphicons). Estudiar interpolación SVG, continuidad de forma, alineación, resorte y manejo de interrupciones. Aplicar a pares semánticos como flecha↔X, play↔pause, campana al recibir novedades, estado→check, estrella→corazón roto si la racha se rompe. Mantener caja óptica, stroke, color, accesibilidad y tamaño común; no animar logos de marcas ni todos los iconos en bucle. El reloj es la excepción habitual de icono continuamente animado. Evaluar SVG nativo/WAAPI primero; si una librería aporta valor medible, revisar licencia, peso, compatibilidad Safari, teardown, rendimiento y versión fijada antes de introducirla. **Referencia de aprendizaje, no dependencia instalada ni autorización de alterar iconos aprobados.**

**Implementación:** estados explícitos; una animación por evento confirmado; cancelar/revertir al interrumpir; reusar nodo/estado cuando llegan datos; detener loops cuando el componente no está visible y limpiar al cerrar sesión; no reiniciar por cada refresh. No usar timers artificiales para hacer parecer que se procesó una operación. Fallback estático si WAAPI o CSS avanzado no está disponible. Respetar prefers-reduced-motion tanto en CSS como JS; controles de pausa para movimiento ambiental persistente y lectura equivalente sin animación. Mantener acciones accesibles durante la apertura, excepto las bloqueadas por operación real. No mostrar éxito sin servidor.

**Estándar reloj:** círculo y manecilla fija `M12 7v5`; manecilla independiente `M12 12l3 2` rota 360° cada 6s, origen `12px 12px`, `transform-box:view-box`. Fuente real `ayuda.html` + `official-feed.css` (`.gx-focus-clock-hand`, `.gxs-clock-hand`). No usar spin del reloj Pulso completo. Los demás iconos se animan por evento/cambio real. En Index medir el rectángulo fraccional del título antes de copiar, conservar línea única si cabe; no redondear a la baja ni envolver por la copia. Ver [contrato vivo](GOXION_INDEX3_CONTINUIDAD_2026-12-04.md).

## 6. Patrón aprobado: promoción de retención

La referencia es el commit c7f96a9bc1d6d9db8b2042ce1c608bb3de724124, aprobado visualmente por el usuario. No reconstruirlo ni añadir decoración por inercia.
- Un título principal «¡Tenemos algo para ti!», luego porcentaje grande iridiscente (51–78px según ancho), contexto «en tu próximo pago», precio anterior tachado cuando verificable, precio final blanco (25–33px), ahorro verde con microsuperficie .09; condiciones claras y dos acciones con cápsula/ghost.
- Reveal desde el centro en capas; expansión moderada del porcentaje, destellos cian/morado transitorios, precio escalonado, microentrada del ahorro. La secuencia termina aproximadamente a los 910ms (último destello).
- Luz localizada ambiental 6s, reflejo iridiscente 7s, pausa común, reduced-motion; no repetir reveal por actualización. El reflejo usa background-position y exige medir rendimiento en Safari, no afirmar que todo es compositor.
- No confeti permanente, borde luminoso alrededor de toda la tarjeta, falsas cuentas regresivas, ruido de texto, ni degradados en todos los botones.
- La oferta no modifica el derecho a cancelar. Rechazar/continuar es visible, sin obstáculos; términos esenciales visibles antes de aceptar. Importes y elegibilidad de fuente oficial, sin incentivos inventados.

## 7. Contratos por módulo (no homogenizar)

- Hero/saludo: congelados según contrato específico. Mantener estados, animación por palabras, rotación contextual, reserva para dos líneas, CTA al 8%.
- Lealtad/referidos/misiones: tres compactas en una fila si caben; emojis a color al 100% en compactas, watermark grande abajo en ampliada; contraste tipográfico; barra animada cuando aporta avance real, checkbox animado y confeti al confirmar; microsuperficie de info sin mover emoji. Mantener altura 300px aprobada de ampliadas. No celebrar estados ficticios.
- Ahorro: logos flotantes, profundidad y contador animado; cifra protagonista, una frase explicativa; datos verificados.
- Servicios: nombre/logo/estado; evitar raya ornamental bajo logo; accesos, opciones y cancelación son etapas excluyentes. Accesos múltiples, novedades simultáneas, PIN/contraseña protegidos. Solicitud, revisión, aprobación y baja efectiva distintas. Al hacerse efectiva, retirar servicio activo, conservar historial.
- Historial: una superficie con filas, separadores funcionales, filtro cápsula sin flecha/X, filas flecha→X; tres entradas iniciales y expansión a demanda. Solo hechos confirmados.
- Navegación: misma cápsula en inicio y sesión, compacto/expandido según scroll; logo sin cambio de escala. Mantener notificaciones, badge real y Goxy.
- Admin e Index: leer contrato transversal y fuente vigente; aplicar principios sin transferir geometrías de cliente. Mantener funciones originales, no clonar flujos.

## 8. Biblioteca de aprendizaje obligatoria según tarea

Consultar referencias primarias antes de inventar una interacción nueva; estudiar patrón y adaptar al ADN GOXION, no copiar interfaz completa ni instalar todos los paquetes.

| Fuente | Qué aprender |
| --- | --- |
| [Apple HIG — Design principles](https://developer.apple.com/design/human-interface-guidelines/design-principles/) y [Layout](https://developer.apple.com/design/human-interface-guidelines/layout) | Jerarquía, familiaridad, márgenes, safe areas |
| [Apple HIG — Motion](https://developer.apple.com/design/human-interface-guidelines/motion) y [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) | Movimiento con intención, accesibilidad, reducción |
| [Nielsen Norman Group — Progressive Disclosure](https://www.nngroup.com/articles/progressive-disclosure/) | Detalle bajo demanda, menos carga cognitiva |
| [Morphicons](https://www.morphicons.com/docs) / [GitHub](https://github.com/guillermolg00/morphicons) | Morphing SVG semántico y continuidad |
| [Motion](https://motion.dev/docs/animate), [stagger](https://motion.dev/docs/stagger), [timeline](https://motion.dev/docs/timeline-sequences), [view animations](https://motion.dev/docs/animate-view) | Resorte, secuencias, interrupciones, layout transitions |
| [Motion Primitives](https://github.com/ibelick/motion-primitives) | Grupos animados, texto, revelación y microinteracciones |
| [Animate UI — Collapsible](https://animate-ui.com/docs/primitives/radix/collapsible) y [Radix UI](https://www.radix-ui.com/primitives/docs/components/collapsible) | Expansión coordinada y primitivas accesibles |
| [Material Motion](https://developer.android.com/codelabs/material-motion-android) | Continuidad de contenedor y transición entre estados |
| [GitHub Primer — Motion and animation](https://primer-docs-preview.github.com/accessibility/design-guidance/motion-and-animation/) | Distinguir movimiento informativo de decorativo |
| [web.dev — High-performance CSS animations](https://web.dev/articles/animations-guide) | Renderizado, transform/opacity y medición |
| [WCAG 2.2](https://www.w3.org/TR/WCAG22/) | Contraste, teclado, targets, pausa y accesibilidad |
| [PulsoIcon](https://github.com/CityPulso/PulsoIcon) | Iconos semánticos con movimiento propio: confirmaciones, estados y acciones puntuales; reutilizar adaptación local ya instalada, no duplicar Morphicons |
| [Baymard — Product Lists & Filtering](https://baymard.com/research/ecommerce-product-lists) y [Mobile E-Commerce](https://baymard.com/research/mcommerce-usability) | Exploración y comparación de productos: precio, disponibilidad y variante legibles; filtros comprensibles y lista escaneable en móvil |

Estas fuentes son referencias técnicas externas, no pruebas de que GOXION las importe. Si se incorpora una nueva técnica, anotar URL, principio aprendido, aplicación concreta y resultado de prueba. No citar repositorios por popularidad sin estudiar su código/documentación.

## 9. Puerta de calidad antes de entregar una tarjeta o módulo

- [ ] Leí AGENTS, este manual y contrato del componente; identifiqué versión aprobada y propietarios de datos/handlers.
- [ ] Definí propósito, jerarquía, estados y qué queda intacto; reutilicé clases/tokens en vez de aproximarlos.
- [ ] Revisé X 35/16/44, cápsulas 38/.08/sin borde, secundario, márgenes, alineación y texto.
- [ ] Hay un título útil, sin duplicados, superficies anidadas sin propósito ni botones deformados; contraste medido con fondo real.
- [ ] Animación con propósito, interrupción, fallback, pausa/reduced-motion, sin bucles innecesarios; no pierde scroll, foco, datos ni controles al sincronizar.
- [ ] Probé 280/320/360/375/390/430/768px y Safari iOS; sin overflow, recortes, superposición, saltos de altura, scroll bloqueado o pulsaciones inertes.
- [ ] Probé cerrado/abierto, texto largo, vacío, carga, éxito real, error/reintento, doble toque, reconexión, sesión expirada, actualización realtime. Revisé teclado/VoiceOver y contraste.
- [ ] No modifiqué otra experiencia ni reglas financieras/seguridad para resolver apariencia; sin fixtures visibles ni archivos basura.
- [ ] Informé qué se verificó realmente (código, navegador, usuario, backend, CI); no equiparé comprobación estática con aceptación integral.
- [ ] Registré commit, referencia visual, cambios aprobados y pendientes; si es Mi Espacio, actualicé el mismo espejo, no creé otro candidato.

**Publicación:** el espejo es el único candidato; tras autorización explícita y QA relevante, promover esa implementación exacta a ayuda.html con respaldo y limpieza documentada. No reintegrar desde cero. Ningún cambio en producción por este manual.

## 10. Mantenimiento

Este manual evoluciona mediante decisiones aprobadas. Ante una excepción, documentar qué componente, por qué, medida exacta y evidencia; no convertir una excepción local en regla global. Registrar cambios en un solo documento canónico y enlazar desde AGENTS y contratos existentes. Evitar manuales paralelos. Estado inicial: promoción y geometría visual aprobadas por el usuario; pruebas generales y promoción oficial siguen pendientes según el expediente de aceptación.


### En revisión visual · 24/nov/2026 — centavos y carga

En Ahorro, representar siempre dos decimales mediante Intl.NumberFormat es-MX/MXN; pesos, punto y centavos con el mismo tamaño, peso y línea base, siguiendo la jerarquía uniforme de los importes en Index. Decisión posterior del usuario: se descartan los centavos elevados; conservar la tipografía propia de la tarjeta, su contraste y contador. La promoción conserva revelación aprobada y elimina play/pausa visual; los efectos ambientales y reflejo se reproducen una vez durante 4.6s y se estabilizan (sin movimiento permanente sin control). Carga indeterminada de acciones remotas del feed: cápsula pasa a círculo 38px con aro cian de 24px, aria-busy, etiqueta accesible, bloqueo de duplicados y salida al resolver o fallar. No usar aro para acciones instantáneas ni afirmar éxito antes de respuesta. Reduced-motion estático. Pendiente validación visual del usuario; no extender a otros módulos hasta aprobar.

### Información contextual de beneficios · 24 nov 2026
Una sola zona de texto secundario con altura reservada: estado actual por defecto, condiciones al tocar información, niveles al tocar Mis niveles. Sin recuadro adicional ni desplazamiento de botones o emoji. No mostrar recompensas de campañas inactivas como disponibles.

### Carga y confirmación de acciones · 24 nov 2026
Un único controlador de carga para el feed: texto → cápsula que se contrae de su ancho medido a 38 px → aro giratorio centrado. El estado normal y los pseudoelementos legacy nunca compiten con el ocupado. Carga perceptible de 320 ms como mínimo (petición inmediata), confirmación de cancelación/retención de 820 ms con trazo PulsoIcon tras respuesta positiva. Sin desplazamientos por texto transitorio; errores restauran el control. Movimiento reducido sin esperas decorativas. No añadir palomitas a acciones cuyo resultado existente es un formulario, acceso o recompensa distinta.


### Excepción de Catálogo · 24 nov 2026
Las tarjetas de plataformas conservan el chevron SVG y su giro originales, sin disco cian ni X: son acordeones, no cierres de diálogos. Promociones: cristal cromático B, sin borde ornamental; conservar levitación y morph. CTA ampliado usa cápsula de cristal común (38px, .08, sin borde/halo). Encabezados únicos sin kicker ni separadores decorativos; conservar información comercial necesaria. Pendiente aprobación visual de la implementación final.


### Continuidad visual de promociones · 24 nov 2026
Tras validación del usuario de B, unificar Ver detalles / Contratar ahora y retorno del morph: 38px, 11px/600, cian, relleno blanco .08, sin borde ni sombra del botón. Mantener habilitación y foco accesible. Eliminar trazo perimetral real, pseudo-borde y reflejos inset de sombras (incluido keyframe de levitación); borde transparente de 1px únicamente para conservar geometría. Gradiente B termina en #030305 para integrarse al fondo, sin aplicar máscara/opacidad al texto; mantener acentos cromáticos, sombras exteriores y movimiento original. Chevrons de plataformas intactos. Revisión visual pendiente en Safari.


### Acciones sin flechas redundantes y carrito · 24 nov 2026
Evitar texto + flecha en CTA cuando la etiqueta ya explica la acción. Excepción: navegación direccional, chevrons de expansión, carruseles u otros indicadores funcionales. No suprimir flechas necesarias ni convertir excepción de catálogo en regla global. Carrito conserva modal y morph desde barra flotante; superficie única neutra sin contornos, logo y nombre/precio, cantidades +/- con área táctil 44px, total protagonista, texto de acceso antes de pago y contacto invitado legible. Botón primario 44px por acción de compra móvil, cristal .08 y texto cian; sin flecha, carga cápsula→círculo 44px con aro 24px, aria-busy y reduced-motion. Reutilizar Morphicons existente en transiciones de icono y PulsoIcon local en confirmación tras respuesta real; no instalar otro paquete ni simular éxito. Referencias: https://baymard.com/mcommerce-usability/benchmark/mobile-page-types/cart ; https://baymard.com/research-articles/auto-update-users-quantity-changes ; https://motion.dev/docs/layout-animations ; https://www.morphicons.com/docs ; https://github.com/CityPulso/PulsoIcon. Pendiente validación visual.

### Goxy · experiencia inmersiva, en validación visual
Chat a pantalla completa sin tarjetas anidadas; avatar animado real en círculo 84px (76px ancho estrecho, 48px con teclado), encabezado fijo y conversación desplazable; ocultar navegación sólo mientras chat abierto. Morph medido del hero a viewport y del robot al avatar, 440ms, respetar movimiento reducido. Respuestas IA sin fondo blancas; respuestas locales/predeterminadas sin fondo lavanda #d8d0f3; usuario en burbuja violeta. Acciones rápidas usan cápsula estándar 38px, blanco .08, texto #7ee1e7, sin borde ni flecha; mantener controles especiales de fecha. Campo de escritura 16px mínimo por Safari, compositor flotante, conservar el motor de estados y avisos de privacidad/cuota. No introducir nueva mascota ni reimplementar el enrutador de soporte. Pendiente validación por usuario; no aplicar esta composición a Opiniones.


## Anexo vigente · Opiniones y Goxy (25 nov 2026)
- Opiniones aprobada visualmente por el usuario: [08998a75](https://github.com/henrygonzalezestrada-cyber/goxion/commit/08998a75ecf9d9d8afc88b8ff4036584699e1455). Una tarjeta, estrella original, 1–2 gesto finito; 3–5 pulso creciente, cinco +12%, sin destellos; flotación exclusiva en reposo. Campo/CTA blanco 8% compartido. X y CTA reutilizan reglas canónicas de Soporte.
- Identidad Goxy, candidato pendiente de aprobación: paleta de carcasa acotada, motor original robot-heads, sin cambiar gestos ni pantalla LED. Una presencia animada visible: avatar en Mi Espacio/Catálogo; silueta estática y Goxy principal en Soporte; chat conserva su morph. No duplicar personajes ni añadir animaciones de tránsito largas. Pausar renders no visibles, respetar movimiento reducido. Preferencia de prueba por cliente/dispositivo, aún sin sincronización entre dispositivos. No activa IA.


## Tarjeta inteligente · estados secundarios (candidato, 25 nov 2026)
La tarjeta comunica estados y procesos importantes, la campana acontecimientos. Conservar el hero aprobado, prioridad financiera y controladores; aviso global nuevo/modificado temporal (~5s), contracción hacia círculo de 38px (36px móvil estrecho), máximo dos burbujas + contador. Logos originales sin deformación; punto rojo estático. Consulta manual permanece abierta; cierre confirmado retira burbuja. Cancelación secundaria usa seguimiento real. No avisos ordinarios ni duplicar reportes personales. Sin cambios de altura ni tarjeta exterior. Validación pendiente.

- Refinamiento aprobado del hero (prueba del usuario en espejo, 25 nov): disposición y seguimiento validados. F2 conserva burbujas; transición compartida de logo con viaje de 460ms y fundido independiente, círculo-menos PulsoIcon de Historial, gesto sólo al abrir/tocar. No mostrar banner global fuera de sesión; fuente de estado permanece Admin. Validación de F2 pendiente.


## Cierre visual aprobado · 25 nov 2026, 19:33 (México)
Referencia inmutable: [b4052d1b](https://github.com/henrygonzalezestrada-cyber/goxion/commit/b4052d1b835dd6663f1a09549b7f189f03464467). El usuario aprobó expresamente contracción, composición, burbujas, seguimiento, iconografía y ocultación del aviso público. Identidad Goxy (paleta, silueta, presencia única) aprobada 18:42; no reabrir. Opiniones aprobada. Las aprobaciones visuales no equivalen a certificación técnica.
- Hero = estados/procesos vigentes que necesitan atención. Campana = acontecimientos y novedades; no duplicar avisos persistentes ni hacer competir ambas superficies. Mantener estado principal y CTA canónicos (cuenta, pago, prórroga, cancelación cuando sea principal, etc.). Sólo incidencias globales activas y cancelaciones pendientes secundarias son burbujas conectadas hoy. Máximo dos + contador; círculo a altura CTA, 38/36px, cristal 8%, logo original sin deformar, punto rojo discreto, icono cancelación circle-minus PulsoIcon. No incorporar credenciales, reportes individuales, entregas, promociones, misiones o referidos como burbujas sin nueva decisión.
- Incidencia global nueva/modificada: presentación temporal 5s, contracción de elemento compartido 460ms y fundido independiente; consulta manual sin cierre automático; cierre confirmado temporal, sin burbuja residual. No inferir resolución de error de red. Sólo dentro de sesión; jamás banner público. No cambiar altura, ni desplazar beneficios. Prioridad y rutas financieras originales intactas.
- Goxy: carcasa azul original/violeta/menta/rosa/grafito, misma identidad en avatar, Soporte y chat, silueta estática en avatar durante Soporte, animaciones no visibles pausadas, gestos originales. Preferencia por cliente y dispositivo; sincronización de cuenta pendiente. IA experimental separada del cierre visual.
- A partir de este cierre, revisión visual directamente en el espejo único, pruebas automatizadas aisladas sin escrituras de negocio; no más laboratorios visuales paralelos. No publicar oficial ni rediseñar aprobados sin autorización. [Control de salida](GOXION_CIERRE_VISUAL_Y_ACEPTACION_FINAL_2026-11-25.md).


## Presentación editorial de lanzamiento — excepción piloto 26/11/2026
El recorrido de Novedades conserva los tokens de CTA (38/44, blanco .08, texto 11/600, cian), capítulos manuales, encabezado de segmentos centrados, superficie e iluminación continua. Por decisión explícita de Henry, **sin X ni play/pausa solamente en este recorrido**, que se completa por CTA final; no extrapolar a términos, retención, servicios, beneficios ni diálogos ordinarios. No bloquear navegador, logout ni recuperación de errores; respetar reduced-motion, sesión y visibilidad. Movimiento editorial de apertura único, mismo logo desde carga; al acoplar, flotación sutil visible de 7px/5s. Goxy conserva pose viva al interpolar carcasa (no reiniciar loop por cambio de color), paleta real y preferencia intacta, mismo vuelo/impacto final. Prioridad exclusivamente de presentación frente a oferta automática de términos aún pendientes y sin restricciones; espera 1.8s después del aterrizaje, revalidación legal y controlador único. Restricciones/rechazo y lectura ya abierta prevalecen, recordatorio elegido se respeta. Cualquier extensión de la excepción exige autorización. Véase [Bloque F](GOXION_BLOQUE_F_PRESENTACION_2026-11-26.md); aprobación iPhone v4 de entrada, v5 pendiente.

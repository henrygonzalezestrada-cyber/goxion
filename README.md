# GOXION

Aplicación web de GOXION para clientes, soporte y administración.

## Producción

- `index.html` — entrada principal / router de cliente.
- `ayuda.html` — Mi Espacio, catálogo, soporte, pagos, registro y activación.
- `admin.html` — panel administrativo.

Sitio oficial: https://henrygonzalezestrada-cyber.github.io/goxion/

## Estado vigente · 19 de diciembre de 2026

[Inventario único de cierre](docs/GOXION_INVENTARIO_CIERRE_VIGENTE_2026-12-19.md): seis puntos Admin, B2 y transición Ayuda→Index publicados; estabilización cerrada. Los 31 PR antiguos fueron archivados sin fusionar, y dos incidencias históricas cerradas. Las ideas de innovación sin ejecución y restricciones se distinguen expresamente de los pendientes. No repetir QA aprobada ni reabrir por documentos antiguos.

## Qué está en producción y dónde probar

Referencia revisada el 18 de diciembre de 2026 sobre `cd62b38` (PR #259). La oficial es la versión **publicada** de `main`. Para decidir si un cambio ya llegó, comprobar el commit de la publicación de Pages y la aceptación de ese recorrido. Un PR antiguo abierto, un nombre con «preview» o un documento de una entrega anterior no determina ese estado.

| Página | Entrada oficial y dependencias que hay que preservar | Lugar de trabajo |
|---|---|---|
| Admin | `admin.html` carga `panel-admin/app.js`, sus estilos y módulos de `panel-admin/official/`. La ficha construye rutas bajo esa última base para el calendario (`preview/calendario-financiero/index.html`), comunicaciones y el controlador de operaciones. Finanzas usa `panel-admin/documents-verifier.js`. | Trabajar sobre el mismo `admin.html` de la revisión publicada en la rama del cambio. Usar sus pruebas de fecha real y promociones. Los prototipos visuales antiguos no son el punto de partida. |
| Ayuda / Mi Espacio | `ayuda.html` carga la tarjeta inteligente desde `preview/mi-espacio-v2/` (datos, `hero-states-k3.js`, `official-feed-prorroga.js` y runtime). Goxy utiliza `preview/goxion-ai/` y recursos de identidad y cabezas en `preview/mi-espacio-v2/`. La prórroga también usa estilos de `preview/ayuda-prorroga/` y `preview/integracion-b2/`. | Reutilizar `ayuda-espejo-feed-v2.html` para el trabajo visual. Comparte recursos con la oficial: ensayar cambios a esos recursos en la rama, antes de integrarlos en main. Para aceptación con datos de prueba usar `ayuda-aceptacion-v2.html` y verificar el entorno conectado. |
| Index | `index.html`, `assets/js/index/`, `assets/js/core/`, estilos y logos. `index3-b2.js` carga el adaptador de `preview/integracion-b2/` en ejecución. El control de publicación también verifica la entrada B2. | Trabajar sobre el Index vigente de la rama. Las rutas existentes `index-aceptacion-v2.html` e `index-b2-aceptacion-v2.html` sirven para aceptación mensual y B2. Comprobar su paridad en el recorrido afectado antes de usar el resultado como evidencia de la oficial. |

**Un solo candidato por cambio.** Reutilizar el espejo o la rama en curso y estas mismas entradas. Registrar juntos el PR, el commit publicado, qué pasó en QA y qué comprobó el titular. Los respaldos y demos anteriores quedan como histórico. Mantener la regla de una interfaz adaptable y un solo motor por procedimiento de Admin.

**Cómo retirar un archivo.** Partir de las tres entradas y seguir scripts, CSS, imports cargados bajo demanda, iframes y sus rutas base, trabajadores push, manifiestos y enlaces. Revisar también aceptación, CI, licencias y accesos externos antes de retirarlo. Esta tabla identifica dependencias críticas, no acredita desuso de archivos omitidos. En un cambio de rutas, verificar tarjeta y Goxy en Ayuda, los dos calendarios en Index y las herramientas de la ficha en Admin antes de retirar la ruta anterior.

**Aceptación del 18 de diciembre.** El titular probó multifechas con un cliente y confirmó que Admin finaliza más rápido. Ambos puntos están cerrados. La elección de fecha al agregar un servicio se publicó el 19 de diciembre (ver cierre conjunto).

Para el historial B2, consultar [el cierre de octubre](docs/GOXION_ESTADO_Y_LECCIONES_2026-10-14.md). La [entrega adaptable de diciembre](docs/GOXION_ADMIN_ACREDITACION_ADAPTABLE_2026-12-18.md) documenta el flujo actual.

## Admin · cierre y mejoras acordadas el 18 de diciembre de 2026

La entrega financiera tiene [cierre definitivo el 17 de diciembre](docs/GOXION_CIERRE_FINANCIERO_ADMIN_2026-12-16.md). La actualización posterior de [rendimiento](docs/GOXION_ADMIN_RENDIMIENTO_2026-12-18.md) y la [acreditación adaptable](docs/GOXION_ADMIN_ACREDITACION_ADAPTABLE_2026-12-18.md) llegaron a la oficial. El titular confirmó multifechas con un cliente y la mejora de velocidad. La revisión del calendario en la tarjeta inteligente también quedó cerrada con su comportamiento actual.

| Referencia histórica | Estado comprobado de la entrega |
|---|---|
| A4 · Promociones, paquetes y prepagos | Implementados. Prepago y comprobantes mixtos activados en el cierre financiero. |
| A5–A6 · Gestión y restricciones | La acreditación permite elegir fecha, periodo y conceptos cuando corresponde. Existe retiro individual de servicio. Los rótulos generales no identifican una incidencia adicional. La cancelación total solicitada externamente quedó publicada en #264. |
| A7–A8 · Recuperación y rendimiento | Pruebas de reintento, saldo obsoleto y respuestas tardías documentadas en el flujo de cobros. Mejora de velocidad aceptada por el titular. |
| A9 · Automatizaciones | El [recordatorio manual](docs/GOXION_ADMIN_RECORDATORIO_MANUAL_2026-12-04.md) tiene corrección de espera y reintento. Copiar el texto sin teléfono quedó publicado en #262. |
| A10 · Coherencia | Flujo de envío de comprobante y acreditación aceptado. Recorrido Lealtad y cupón de Misión juntos en multifecha certificado e instalado el 19/dic; [registro](docs/GOXION_B2_LEALTAD_MISIONES_QA_2026-12-19.md). |
| A11–A12 · Certificación y publicación | Cierre financiero documentado. Para la versión con el cobro adaptable pasaron [Integridad](https://github.com/henrygonzalezestrada-cyber/goxion/actions/runs/50354006461), [publicación de Index](https://github.com/henrygonzalezestrada-cyber/goxion/actions/runs/50354006385) y [Pages](https://github.com/henrygonzalezestrada-cyber/goxion/actions/runs/50354004101). |

El cierre corresponde a los flujos citados. Los títulos A5, A6, A7, A9 y A10 abarcan más funciones que las pruebas disponibles. Para abrir una incidencia, registrar el recorrido y la diferencia observada.

**Histórico de mejoras de Admin acordadas el 18/dic.** Lista original de requisitos; no interpretar automáticamente como pendientes.

1. Lista de clientes: mostrar $0 después de liquidar y sumar únicamente saldos vencidos y los que vencen dentro de siete días, con la mora del motor. Aplicar por cargo también en multifecha.
2. Cancelación desde Admin, incluida la recibida por WhatsApp: al hacerse efectiva liberar los servicios, dejar el próximo cobro en $0 y conservar el historial. La suspensión mantiene su función de pausa. **Publicado #264, confirmado por Henry.**
3. Prioridad de la lista: vencidos, vencen hoy, próximos siete días y después los demás.
4. Recordatorios: copiar mensaje incluso sin teléfono y ofrecer textos según el estado. WhatsApp disponible con número.
5. Costos: calcular costo mensual por cantidad de cuentas madre, costo y periodicidad. La fecha de renovación del proveedor es opcional para esta estimación. Distinguir egreso registrado y costo estimado. **Publicado #267.**
6. Alta de servicio: elegir entre usar la fecha de alta o indicar otra fecha de pago. **Cerrado y publicado 19/dic**, [PR #268 y registro](docs/GOXION_ADMIN_ALTA_FECHA_2026-12-19.md).

**Puntos 1, 3 y 4 · publicados en PR #262.** Solo la lista muestra vencidos y cargos hasta el día +7. Ordena vencidos, hoy, próximos siete días y el resto. Usa importes, mora y acuerdos del motor; no cambia Inicio, la ficha, el selector de pagos ni el estado de cuenta. En recordatorios, copiar está disponible aun sin teléfono; WhatsApp requiere un número válido. Pruebas focales: `node scripts/admin-feed-siete-dias.test.mjs` y `node scripts/admin-recordatorio-copiar.test.mjs`.

La ventana de siete días corresponde únicamente a la lista de Admin. Consultar los registros individuales y las publicaciones antes de reabrir una tarea.

**Cierre conjunto 19/dic/2026:** conciliación de cupones y saldo a favor B2 (punto 2 financiero/A10, distinto de la cancelación de la lista original) y fecha de alta (punto 6) cerrados con autorización de Henry. Supabase migración `20261220002022`, PR #269 y #268 integrados, sin cambios de Ayuda/Index. [Registro de instalación y QA](docs/GOXION_B2_LEALTAD_MISIONES_QA_2026-12-19.md). No repetir pruebas ni reinstalar. Casos excepcionales sólo se revisan por incidencia reproducible.

## Contratos de continuidad visual y financiera

Antes de cualquier nueva tarea en Admin, Ayuda o Index, leer [AGENTS.md](AGENTS.md) y el [contrato visual GOXION](docs/GOXION_VISUAL_CONTRACT.md). Para fechas independientes, leer también la [hoja de ruta financiera](docs/GOXION_MULTI_DATE_ROADMAP.md). Estos documentos hacen explícitos los criterios acordados y evitan depender del contexto de un chat anterior; el autor debe consultar los archivos reales antes de editar.

## Estructura

```text
/
├─ index.html
├─ ayuda.html
├─ admin.html
├─ assets/
│  ├─ css/                 estilos externalizados por superficie
│  └─ js/
│     ├─ core/             runtime y utilidades compartidas
│     ├─ index/
│     ├─ ayuda/
│     └─ admin/
├─ logos/                  recursos de plataformas
├─ docs/                   arquitectura y documentación
├─ scripts/                validación, smoke tests y servidor preview
├─ types/                  contratos estáticos de dominio
├─ package.json
└─ jsconfig.json
```

## Flujo de trabajo

- `main` es producción.
- Los cambios se desarrollan en una rama separada y entran a `main` mediante Pull Request.
- Cada PR a `main` ejecuta la validación de integridad y smoke tests en Chromium + WebKit.
- `goxion-modern-v2` se conserva mientras siga siendo la fuente del preview de Railway.
- `backup-main-pre-modernization-2026-09-22` conserva el oficial anterior a la modernización.

## Comandos

```bash
npm run verify
npm run test:smoke
npm run serve:preview
```

## Nota de mantenimiento

La raíz contiene entradas oficiales, el espejo de Ayuda y páginas de aceptación. Sus funciones están identificadas en la tabla anterior. Para recuperar versiones anteriores, consultar el historial y las ramas de respaldo.

## Mapa de funciones (obligatorio antes de desarrollar)

Antes de añadir una función a Admin, Ayuda, Index o Supabase, consultar [el registro canónico de funciones y dependencias](docs/ADMIN_FUNCTION_REGISTRY.md). Se conserva la navegación e interfaz aprobadas; evitar módulos que dupliquen operaciones ya activas.

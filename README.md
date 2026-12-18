# GOXION

Aplicación web de GOXION para clientes, soporte y administración.

## Producción

- `index.html` — entrada principal / router de cliente.
- `ayuda.html` — Mi Espacio, catálogo, soporte, pagos, registro y activación.
- `admin.html` — panel administrativo.

Sitio oficial: https://henrygonzalezestrada-cyber.github.io/goxion/

## Qué está en producción y dónde probar

Referencia revisada el 18 de diciembre de 2026 sobre `cd62b38` (PR #259). La oficial es la versión **publicada** de `main`. Para decidir si un cambio ya llegó, comprobar el commit de la publicación de Pages y la aceptación de ese recorrido. Un PR antiguo abierto, un nombre con «preview» o un documento de una entrega anterior no determina ese estado.

| Página | Entrada oficial y dependencias que hay que preservar | Lugar de trabajo |
|---|---|---|
| Admin | `admin.html` carga `panel-admin/app.js`, sus estilos y módulos de `panel-admin/official/`. La ficha construye rutas bajo esa última base para el calendario (`preview/calendario-financiero/index.html`), comunicaciones y el controlador de operaciones. Finanzas usa `panel-admin/documents-verifier.js`. | Trabajar sobre el mismo `admin.html` de la revisión publicada en la rama del cambio. Usar sus pruebas de fecha real y promociones. Los prototipos visuales antiguos no son el punto de partida. |
| Ayuda / Mi Espacio | `ayuda.html` carga la tarjeta inteligente desde `preview/mi-espacio-v2/` (datos, `hero-states-k3.js`, `official-feed-prorroga.js` y runtime). Goxy utiliza `preview/goxion-ai/` y recursos de identidad y cabezas en `preview/mi-espacio-v2/`. La prórroga también usa estilos de `preview/ayuda-prorroga/` y `preview/integracion-b2/`. | Reutilizar `ayuda-espejo-feed-v2.html` para el trabajo visual. Comparte recursos con la oficial: ensayar cambios a esos recursos en la rama, antes de integrarlos en main. Para aceptación con datos de prueba usar `ayuda-aceptacion-v2.html` y verificar el entorno conectado. |
| Index | `index.html`, `assets/js/index/`, `assets/js/core/`, estilos y logos. `index3-b2.js` carga el adaptador de `preview/integracion-b2/` en ejecución. El control de publicación también verifica la entrada B2. | Trabajar sobre el Index vigente de la rama. Las rutas existentes `index-aceptacion-v2.html` e `index-b2-aceptacion-v2.html` sirven para aceptación mensual y B2. Comprobar su paridad en el recorrido afectado antes de usar el resultado como evidencia de la oficial. |

**Un solo candidato por cambio.** Reutilizar el espejo o la rama en curso y estas mismas entradas. Registrar juntos el PR, el commit publicado, qué pasó en QA y qué comprobó el titular. Los respaldos y demos anteriores quedan como histórico. Mantener la regla de una interfaz adaptable y un solo motor por procedimiento de Admin.

**Cómo retirar un archivo.** Partir de las tres entradas y seguir scripts, CSS, imports cargados bajo demanda, iframes y sus rutas base, trabajadores push, manifiestos y enlaces. Revisar también aceptación, CI, licencias y accesos externos antes de retirarlo. Esta tabla identifica dependencias críticas, no acredita desuso de archivos omitidos. En un cambio de rutas, verificar tarjeta y Goxy en Ayuda, los dos calendarios en Index y las herramientas de la ficha en Admin antes de retirar la ruta anterior.

**Aceptación del 18 de diciembre.** El titular probó multifechas con un cliente y confirmó que Admin finaliza más rápido. Ambos puntos están cerrados. Se difiere para otro cambio la elección de fecha al agregar un servicio (usar la fecha de alta o seleccionar otra).

Para el historial B2, consultar [el cierre de octubre](docs/GOXION_ESTADO_Y_LECCIONES_2026-10-14.md). La [entrega adaptable de diciembre](docs/GOXION_ADMIN_ACREDITACION_ADAPTABLE_2026-12-18.md) documenta el flujo actual.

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

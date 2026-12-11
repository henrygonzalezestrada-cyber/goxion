# GOXION · Promotions Studio v2

## Estado actual

Promotions Studio es la consola administrativa de campañas que alimenta el motor real de promociones de GOXION. Ya no es sólo una maqueta de Bloque A: el formulario de Admin está alineado con el contrato vigente de Supabase y con el catálogo promocional consumido por Ayuda.

## Mecánicas soportadas

- `precio_fijo`: una plataforma por un **precio total de campaña** durante N periodos. Ejemplo: $45 × 3 = $135 normal; promoción de 3 periodos por $99.
- `porcentaje`: una plataforma con descuento porcentual aplicado en cada periodo.
- `combo`: dos o más plataformas por un **precio total de campaña** durante N periodos.
- `addon`: una plataforma disparadora permite sumar uno o más complementos con precio especial por periodo.

## Flujo de escritura

Admin no escribe tablas directamente.

`Promotions Studio`
→ `GOXION_FINANCIAL_ACTIONS.savePromotion()`
→ `acciones-financieras`
→ `promociones-admin-beta`
→ `goxion_guardar_promocion_v2()`.

La RPC guarda cabecera e items de forma atómica y aumenta `revision` cuando se edita una campaña.

## Paquetes de pago anticipado

En una promoción de precio fijo o combo con duración en meses, el precio del catálogo es el importe íntegro que el cliente paga al contratar. El Admin candidato usa la misma regla para cualquier plataforma, precio y duración de 1 a 24 meses. La validación comercial compara el total con `precio base × duracion_periodos`.

Cada adquisición conserva el precio, la duración pactada y la fecha de activación indicada en Admin. Los meses se cuentan desde esa fecha, incluso si el cliente termina de pagar después. Al acreditar el total, el paquete queda cubierto y su importe exigible permanece en $0 hasta la fecha de renovación. Los demás servicios que tenga la cuenta conservan su propio calendario. Un alta pendiente de pago no acredita un ingreso ni otorga cobertura pagada.

Prime Video cuesta $99 al inicio por tres meses. Si el servicio se activa el 10 de diciembre y el cliente paga el 13, el próximo cobro vence el 10 de marzo. Un combo de $247.85 por cinco meses sigue el mismo calendario con sus propios importes y fechas. Al renovar se cobra el siguiente paquete completo una sola vez.

Si una captura incluye un paquete y otros servicios, el recibo detalla cuánto se aplicó a cada concepto. El estado de cuenta registra el importe una sola vez.

Las promociones por porcentaje, los complementos y los precios hasta el fin de campaña mantienen sus condiciones por periodo. El despliegue del nuevo cobro anticipado está pendiente en el PR #257.

## Duración de la promoción

GOXION maneja dos modalidades distintas:

- `periodos`: el beneficio dura una cantidad fija de periodos. En precio fijo/combo, el valor capturado es el total de todo el paquete. Ejemplo: 3 meses por $99.
- `hasta_fin_campana`: el precio promocional se cobra **en cada periodo** hasta el mes en que termina la campaña. Ejemplo: combo $99 al mes hasta el 31 de diciembre.

La fecha `Disponible hasta` sigue controlando hasta cuándo se puede adquirir la campaña; en `hasta_fin_campana` también determina el último periodo cubierto por el beneficio.

## Publicación y adquisición

Son controles distintos:

- `publicada=true`: permite que la campaña sea visible para el catálogo promocional cuando además está activa y dentro de vigencia.
- `adquisicion_habilitada=true`: permite que una campaña publicada pueda ofrecer contratación a clientes elegibles.
- Admin no puede enviar adquisición habilitada si la campaña no está publicada.
- Al quitar Publicada desde el Studio, el control de adquisición se desactiva y se limpia en el formulario.
- El backend vuelve a validar esta dependencia y rechaza adquisiciones abiertas sobre campañas no publicadas.

Esto permite preparar una campaña en tres estados prácticos: borrador privado, publicada sólo para mostrar, o publicada y contratable.

## Datos del dominio

1. `promociones_catalogo` guarda la campaña, audiencia, vigencia y reglas comerciales.
2. `promocion_items` guarda las plataformas y su rol dentro de la oferta.
3. `promocion_adquisiciones` congela la fotografía comercial aceptada por un cliente.
4. `promocion_adquisicion_items` congela precios efectivos y ahorro por plataforma.
5. `cliente_servicio_promociones` conserva compatibilidad con promociones heredadas.
6. `servicios.precio` permanece como precio base y no se reescribe por una campaña.

## Audiencia

`audiencia` soporta:

- todos;
- nuevos;
- actuales;
- con una plataforma;
- sin una plataforma;
- Lealtad Nivel 1 o superior;
- Lealtad Nivel 2.

Las condiciones adicionales viven en `segmentacion`.

## Compatibilidad

`acumulacion` controla la convivencia con:

- lealtad;
- Trato Justo;
- beneficios programados;
- bienvenida.

La adquisición guarda una fotografía inmutable de estas reglas para que una edición posterior de la campaña no altere contratos ya aceptados.

## Catálogo / Ayuda

`promociones-catalogo` sólo entrega campañas publicadas, activas y dentro de vigencia. Para clientes autenticados también calcula elegibilidad y devuelve adquisiciones existentes.

Ayuda consume, entre otros:

- título y descripción pública;
- badge;
- mecánica;
- precio normal y promocional;
- ahorro;
- duración;
- items incluidos;
- prioridad y destacada;
- precio anterior;
- oferta flash;
- contador;
- elegibilidad;
- adquisición habilitada.

## Protecciones comprobadas

- El precio base de `servicios` no cambia al crear una promoción.
- Guardar, pausar y eliminar pasan por el gateway financiero.
- Una campaña no publicada no puede habilitar adquisición.
- La prueba de navegador valida las cuatro mecánicas y el payload real del formulario.
- El smoke test comprueba que Admin envía `publicada=true` y `adquisicion_habilitada=true` al gateway cuando ambos controles están habilitados.
- Las pruebas reales de integración han validado precio fijo, porcentaje, combo, publicación en Ayuda y adquisición con snapshot financiero.

## Criterio de integración

Promotions Studio se considera listo para integrarse a `main` cuando:

1. `npm run verify` termina correctamente.
2. Chromium y WebKit completan el smoke test.
3. El formulario expone Publicada y Adquisición habilitada con dependencia explícita.
4. El payload usa `audiencia` correctamente.
5. La rama no modifica precios base ni crea datos persistentes de prueba.

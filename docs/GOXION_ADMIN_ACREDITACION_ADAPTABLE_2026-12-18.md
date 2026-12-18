# Acreditación adaptable de Admin

18 de diciembre de 2026 · Base `e1cfa29eb2455e50d8222ac7c9059b3bed78acd9` · Versión `20261218-pago-adaptativo`

## Regla de producto

Una acción tiene una sola interfaz. El formulario de acreditación se adapta a los conceptos que el motor autoriza para cada comprobante. Dos servicios con un vencimiento mensual común se presentan como un saldo. Los accesos independientes se seleccionan por identificador y vencimiento. La fecha del depósito determina la cotización y el importe antes de confirmar.

El importe y la mora se ajustan bajo demanda cuando la cotización lo permite. La nota es opcional. Una decisión manual de mora necesita un motivo. Confirmar el depósito deja constancia en el registro. Se conserva el importe único de los paquetes y el alcance original de un comprobante mixto. Para captura manual con varios periodos abiertos, cambiar de periodo borra la selección anterior.

## Implementación y validación

- `gxAcreditacion` es el componente compartido en `panel-admin/app.js`. Admite la revisión mensual, por acceso, mixta y el registro manual. Conserva la referencia al reintentar y descarta cotizaciones tardías.
- La migración `admin_revision_mensual_adaptativa` asocia un reporte mensual confirmado a su cliente y periodo. La consulta revierte la reserva temporal. Al confirmar, el motor vuelve a validar los saldos y registra la operación en una transacción. Se mantienen las reglas de las promociones, los descuentos y la mora.
- El adaptador de `acciones-financieras` se conserva como inserción sobre la versión 24 en `docs/edge/admin-revision-mensual-adaptativa-v1.json`. Requiere una sesión de administrador. El procedimiento nuevo queda limitado al rol del servidor.
- En QA aislado se probaron la fecha, la mora, el abono, una referencia errónea, un saldo obsoleto, la exclusión de paquetes y un reintento. Los datos sintéticos se revierten. La prueba del servidor es `node scripts/admin-revision-mensual-edge.test.mjs`. El recorrido de Admin se ejecuta con `node scripts/admin-pago-fecha-browser.mjs` en Chromium y con `INDEX3_BROWSER=webkit` en WebKit. Los resultados finales se registran en los controles del PR.
- Comprobar la publicación exacta en Pages y la interacción en Safari físico sin acreditar pagos de prueba. Para revertir la presentación, restaurar los archivos de Admin de la base. Mantener la compatibilidad del servidor para intentos en curso. No borrar operaciones ni reabrir reportes ya acreditados.

// La misma hora rige los datos, el formulario y los marcos del navegador.
// A ambos lados de medianoche en CDMX, el dispositivo puede tener otro día.
export const financialInstant = process.env.INDEX3_BROWSER === 'webkit'
  ? new Date('2026-12-13T06:00:01Z')
  : new Date('2026-12-13T05:59:59Z');
export const financialDay = process.env.INDEX3_BROWSER === 'webkit' ? '2026-12-13' : '2026-12-12';

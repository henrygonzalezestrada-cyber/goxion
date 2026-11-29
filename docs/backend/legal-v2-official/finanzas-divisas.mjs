// Cotizaciones de referencia; no se envían identificadores ni importes de GOXION.
export const DIVISAS = Object.freeze(["TRY", "INR", "ARS"]);
export const URL_DIVISAS = "https://api.frankfurter.dev/v2/rates?base=MXN&quotes=TRY,INR,ARS";
export function normalizarDivisas(rows, now = new Date()) {
  if (!Array.isArray(rows)) throw Error("FX_FORMATO");
  const hoy = now.toISOString().slice(0, 10);
  const minimo = new Date(now.getTime() - 7 * 86400000).toISOString().slice(0, 10);
  return DIVISAS.flatMap(moneda => {
    const matches = rows.filter(r => r?.base === "MXN" && r?.quote === moneda);
    if (matches.length !== 1) return [];
    const { date, rate } = matches[0];
    if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date) || date < minimo || date > hoy ||
        !Number.isFinite(Date.parse(date)) || new Date(date).toISOString().slice(0, 10) !== date ||
        typeof rate !== "number" || !Number.isFinite(rate) || rate <= 0) return [];
    const mxn = Number((1 / rate).toFixed(8));
    if (!Number.isFinite(mxn) || mxn <= 0 || mxn > 1000) return [];
    return [{ moneda, tipo_cambio_mxn: mxn, fecha_fuente: date }];
  });
}
export async function consultarDivisas(fetcher = fetch, now = new Date()) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 5000);
  try {
    const response = await fetcher(URL_DIVISAS, {
      method: "GET", headers: { Accept: "application/json" }, signal: controller.signal,
      redirect: "error", cache: "no-store"
    });
    if (!response.ok) throw Error("FX_HTTP");
    const quotes = normalizarDivisas(await response.json(), now);
    if (!quotes.length) throw Error("FX_NO_VALIDAS");
    return quotes;
  } finally { clearTimeout(timer); }
}
export async function actualizarDivisas(sb, fetcher = fetch) {
  const prior = await sb.rpc("goxion_finanzas_leer_divisas_v1");
  if (prior.error || prior.data?.ok !== true) throw Error("FX_CACHE_NO_DISPONIBLE");
  const cached = prior.data;
  if (cached.cache_usable) return { ...cached, estado: "cache" };
  let quotes;
  try { quotes = await consultarDivisas(fetcher); }
  catch { return { ...cached, estado: cached.tasas?.length ? "respaldo" : "sin_datos" }; }
  const saved = await sb.rpc("goxion_finanzas_guardar_divisas_v1", { p_cotizaciones: quotes });
  if (saved.error || saved.data?.ok !== true) return { ...cached, estado: cached.tasas?.length ? "respaldo" : "sin_datos" };
  return { ...saved.data, estado: saved.data.guardadas === DIVISAS.length ? "actualizado" : "parcial" };
}

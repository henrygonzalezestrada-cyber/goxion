import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
const require=createRequire(import.meta.url);
const { chromium, webkit }=require("playwright");
const html=fs.readFileSync("admin.html","utf8");
const shell=html.match(/<section id="gx-finanzas-panel"[\s\S]*?<\/section>/)?.[0];
assert(shell);
const source=path.resolve("assets/js/admin/38-admin-finanzas.js");
const style=path.resolve("assets/css/admin-finanzas.css");
const id="11111111-1111-4111-8111-111111111111",service="22222222-2222-4222-8222-222222222222";
for(const [engine,driver] of [["Chromium",chromium],["WebKit",webkit]]) {
 const exe=driver.executablePath();
 let launch={headless:true};
 if(!fs.existsSync(exe)){
   if(engine==="Chromium"&&fs.existsSync("/usr/lib/chromium/chromium"))launch={...launch,executablePath:"/usr/bin/chromium",args:["--no-sandbox"]};
   else if(process.env.GX_ALLOW_MISSING_BROWSER==="1"){console.warn(engine+" no disponible localmente");continue;}
   else throw Error(engine+" navegador no instalado");
 }
 const browser=await driver.launch(launch);
 try {
  const page=await browser.newPage({viewport:{width:375,height:812}});
  const failures=[];page.on("pageerror",e=>failures.push(e.message));
  await page.route("https://goxion.test/**",route=>route.fulfill({contentType:"text/html",body:"<html><body>"+shell+"</body></html>"}));
  await page.goto("https://goxion.test/");
  await page.addStyleTag({path:style});
  await page.evaluate(({id,service})=>{
    window.calls=[];window.failPayment=true;window.token="";window.fxFailure=false;
    window.clientesDict={sample:{_id:id,nombre:"Cliente sintético",periodo_pendiente:"2026-11-01",estado:"pendiente"}};
    const taxas=[{moneda:"TRY",tipo_cambio_mxn:.4,fecha_fuente:"2026-11-28",desactualizada:false},{moneda:"INR",tipo_cambio_mxn:.2,fecha_fuente:"2026-11-28",desactualizada:false},{moneda:"ARS",tipo_cambio_mxn:.01,fecha_fuente:"2026-11-28",desactualizada:false}];
    const report={ok:true,divisas:taxas,fecha_snapshot:"2026-11-28",ingresos_registrados_centavos:20000,egresos_registrados_centavos:1500,flujo_registrado_centavos:18500,mora_identificada_centavos:300,incobrables_registrados_centavos:0,saldo_actual_centavos:10000,saldo_vencido_actual_centavos:3000,
      clientes_no_cotizados:0,costo_mensual_proyectado_mxn:8.33,margen_bruto_proyectado_mxn:50,plataformas:[{id:service,nombre:"Plataforma sintética",cuentas:0,costo_mensual_mxn:8.33,costo_total_mxn:0,moneda:"MXN",importe_original:100,periodicidad_meses:12,tipo_cambio_mxn:1,tipo_cambio_fecha:"2026-11-01",vencimiento:"2027-10-01",vencimiento_confirmado:true}],movimientos:[]};
    const quote={ok:true,periodo:"2026-11-01",modo:"multifecha",total_pendiente_centavos:12345,obligaciones:[{origen_id:id,vencimiento:"2026-11-12",saldo_pendiente_centavos:9000,liquidado:false},{origen_id:service,vencimiento:"2026-11-20",saldo_pendiente_centavos:3345,liquidado:false}]};
    // No request leaves this fixture. All datos are synthetic.
    window.GOXION_CORE={getAdminToken:()=>window.token,request:async(endpoint,options)=>{
      if(options.tokenHeader!=="X-Admin-Token")throw Error("sesion omitida");
      const {accion,datos}=JSON.parse(options.body);window.calls.push({endpoint,accion,datos});
      if(accion==="finanzas_actualizar_divisas")return {ok:true,json:{ok:true,resultado:{ok:true,tasas:taxas,estado:window.fxFailure?"respaldo":"actualizado"}}};
      if(accion==="admin_registrar_pago_externo"&&window.failPayment){window.failPayment=false;return {ok:false,json:{ok:false,error:"Pérdida simulada"}};}
      return {ok:true,json:{ok:true,resultado:accion==="finanzas_resumen"?report:accion==="admin_cotizar_pago_externo"?quote:{ok:true}}};
    },parseJSON:async response=>({json:response.json})};
    window.gxReloadAdminClient=async()=>true;
  },{id,service});
  await page.addScriptTag({path:source});
  await page.getByText("Sin dato validado").first().waitFor();
  assert.equal(await page.evaluate(()=>window.calls.length),0);
  await page.evaluate(()=>{window.token="fixture";window.dispatchEvent(new Event("goxion:admin:session-ready"));});
  await page.getByText("Cobros registrados",{exact:true}).waitFor();
  await page.getByText(/Cotizaciones consultadas/).waitFor();
  assert(await page.getByText("ARS → MXN",{exact:true}).isVisible());
  assert(await page.getByText("$0.0100",{exact:true}).isVisible());
  await page.evaluate(()=>{window.dispatchEvent(new Event("goxion:admin:updated"));window.dispatchEvent(new Event("goxion:admin:session-ready"));});
  assert.equal(await page.evaluate(()=>window.calls.filter(x=>x.accion==="finanzas_actualizar_divisas").length),1);
  await page.evaluate(()=>{window.fxFailure=true;});
  await page.getByRole("button",{name:"Actualizar divisas"}).click();
  await page.getByText(/Proveedor no disponible/).waitFor();
  assert(await page.getByText("$0.0100",{exact:true}).isVisible());
  await page.evaluate(()=>{window.fxFailure=false;window.token="fixture2";window.dispatchEvent(new Event("goxion:admin:session-ready"));});
  await page.getByText(/Cotizaciones consultadas/).waitFor();
  assert.equal(await page.evaluate(()=>window.calls.filter(x=>x.accion==="finanzas_actualizar_divisas").length),3);
  assert(await page.getByText("0 contratada(s)",{exact:false}).isVisible());
  await page.evaluate(()=>window.gxFinOpenPayment("sample"));
  const d=page.locator("dialog");
  await d.getByText("Vence 2026-11-12").waitFor();
  assert(await d.getByText("Vence 2026-11-20").isVisible());
  await d.getByLabel("Importe recibido (MXN)").fill("123.44");
  await d.getByLabel("Origen o referencia del comprobante").fill("Pago externo sintético");
  await d.getByLabel("Confirmo que revisé el comprobante y recibí el importe completo.").check();
  assert(await d.getByRole("button",{name:/Acreditar/}).isDisabled());
  await d.getByLabel("Importe recibido (MXN)").fill("123.45");
  assert(await d.getByRole("button",{name:/Acreditar/}).isEnabled());
  await d.getByRole("button",{name:/Acreditar/}).click();
  await d.getByText(/Pérdida simulada/).waitFor();
  await d.getByRole("button",{name:/Acreditar/}).click();
  await d.waitFor({state:"detached"});
  const calls=await page.evaluate(()=>window.calls.filter(x=>x.accion==="admin_registrar_pago_externo"));
  assert.equal(calls.length,2);assert.equal(calls[0].datos.operation_id,calls[1].datos.operation_id);assert.equal(calls[1].datos.monto_centavos,12345);
  await page.evaluate(()=>window.gxFinOpenState("sample","suspendido"));
  await d.getByLabel("Motivo").fill("Prueba operativa");
  await d.getByLabel("Confirmo este cambio operativo.").check();
  await d.getByRole("button",{name:"Confirmar",exact:true}).click();await d.waitFor({state:"detached"});
  const state=await page.evaluate(()=>window.calls.find(x=>x.accion==="estado_operativo_admin"));
  assert.equal(state.datos.estado,"suspendido");assert.equal(state.datos.periodo,"2026-11-01");assert(!("ciclo_cobro_manual" in state.datos));
  await page.getByRole("button",{name:"Registrar egreso"}).click();
  await d.getByLabel("Plataforma (opcional)").selectOption(service);
  await d.getByLabel("Importe (MXN)").fill("120.50");await d.getByLabel("Concepto / referencia").fill("Gasto sintético");
  await d.getByLabel("Confirmo que realicé este pago.").check();
  await d.getByRole("button",{name:"Confirmar",exact:true}).click();await d.waitFor({state:"detached"});
  const expense=await page.evaluate(()=>window.calls.find(x=>x.accion==="finanzas_registrar_movimiento"));
  assert.equal(expense.datos.monto_centavos,12050);assert.equal(expense.datos.tipo,"egreso");
  await page.getByRole("button",{name:"Editar costo"}).click();
  await d.getByLabel("Moneda",{exact:true}).selectOption("ARS");
  assert.equal(await d.getByLabel("Moneda",{exact:true}).inputValue(),"ARS");
  await d.getByLabel("Moneda",{exact:true}).selectOption("TRY");
  await d.getByLabel("Importe por cuenta (moneda original)").fill("300");
  await d.getByLabel("Tipo de cambio (pesos por unidad)").fill(".4");
  await d.getByLabel("Confirmo estos parámetros de adquisición.").check();
  assert(await d.getByText(/Costo mensual equivalente por cuenta:.*10.00/).isVisible());
  await d.getByRole("button",{name:"Confirmar",exact:true}).click();await d.waitFor({state:"detached"});
  const cost=await page.evaluate(()=>window.calls.find(x=>x.accion==="finanzas_configurar_costo"));
  assert.equal(cost.datos.moneda,"TRY");assert.equal(cost.datos.periodicidad_meses,12);assert.equal(cost.datos.importe_original,300);
  assert.deepEqual(failures,[]);
  console.log(engine+" · pagos, reintento, estado, egreso, costo, cero madres, divisas al iniciar sesión y respaldo PASS");
 } finally {await browser.close();}
}

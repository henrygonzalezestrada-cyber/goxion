import assert from "node:assert/strict";
import {readFileSync} from "node:fs";

// Chequeo de límites entre superficies. NO sustituye capturas,
// Safari real ni validación funcional/autenticada.
const read=path=>readFileSync(path,"utf8");
for(const path of [
  "AGENTS.md",
  "docs/GOXION_VISUAL_CONTRACT.md",
  "docs/GOXION_MULTI_DATE_ROADMAP.md",
  "docs/ADMIN_FUNCTION_REGISTRY.md"
]) assert(read(path).length>400,"Falta documento de continuidad: "+path);

const shell=read("admin.html");
assert(shell.includes("./panel-admin/styles.css") && shell.includes("data-panel-bundle") &&
       shell.includes('aria-label="Principal"') && shell.includes('id="main"') &&
       shell.includes("assets/js/core/financial-engine.js"), "Entrada, navegación y motor del panel oficial");
const areas=[
  {name:"Admin",html:"panel-admin/official/admin.html",css:"admin.css",font:"Rajdhani",selector:"gx-client-focus"},
  {name:"Ayuda",html:"ayuda.html",css:"ayuda.css",font:"Poppins",selector:"view-dashboard"},
  {name:"Index",html:"index.html",css:"index.css",font:"Poppins",selector:"app"}
];
for(const area of areas){
 const html=read(area.html);
 const css=read((area.name==="Admin"?"panel-admin/official/":"")+"assets/css/"+area.css);
 assert(html.includes("assets/css/"+area.css),area.name+": falta CSS propio");
 assert(html.includes("assets/js/core/financial-engine.js"),area.name+": falta motor financiero compartido");
 assert(html.includes('id="'+area.selector+'"'),area.name+": cambió identificador esencial");
 assert(css.includes("font-family: '"+area.font+"'")||
        css.includes("font-family:'"+area.font+"'"),
        area.name+": verificar tipografía original");
 for(const other of areas.filter(x=>x.name!==area.name)){
  assert(!html.includes("assets/css/"+other.css),
   area.name+": se importó CSS ajeno ("+other.name+")");
 }
}
const indexHtml=read("index.html"),indexCss=read("assets/css/index.css"),
      indexJS=read("assets/js/index/02-02-inline.js");
assert(indexHtml.includes('id="payment-modal"'),"Index: conservar comprobantes");
for(const sel of [".balance-hero",".total-amount",".glass-card"]){
 assert(indexCss.includes(sel),"Index: falta estructura "+sel);
}
assert(indexJS.includes("function cargarEstadoCuenta()"),"Index: conservar estado de cuenta");
assert(indexJS.includes("pagoActualInfo"),"Index: conservar contexto del pago");

const ayuda=read("ayuda.html");
assert(ayuda.includes('id="gx-promo-showcase"'),"Ayuda: conservar escaparate");
assert(ayuda.includes('id="gx-catalog-curated"'),"Ayuda: conservar catálogo");
assert(ayuda.includes('id="header-action-btn"'),"Ayuda: conservar Mi Espacio");

const edge=read("docs/edge/estado-financiero/index.ts");
const clientAction=edge.indexOf('if(accion==="mi_estado")');
const adminGuard=edge.indexOf('const admin=await verify(');
const simulation=edge.indexOf('if(accion==="simular_calendario_beta")');
assert(clientAction>=0&&adminGuard>clientAction&&simulation>adminGuard,
 "El calendario simulado debe seguir protegido por token Admin");

console.log("GOXION visual contract: identidades aisladas, motor compartido y calendario Admin protegido PASS");


// ADN canónico de Ayuda: regresión de código fuente (no screenshot).
// No confundir con el antiguo estándar modal de 34px ni con spin de todo el reloj de PulsoIcon.
const feed=read("preview/mi-espacio-v2/official-feed.css");
const rule=selector=>{
 const from=feed.indexOf(selector+"{");
 assert(from>=0,"ADN: falta regla "+selector);
 return feed.slice(from+selector.length+1,feed.indexOf("}",from)).replace(/\s+/g,"");
};
const glass=rule(".gxc-surface");
for(const declaration of [
 "background:rgba(8,8,12,.371)",
 "backdrop-filter:blur(11.75px)saturate(1)",
 "-webkit-backdrop-filter:blur(11.75px)saturate(1)",
 "border:1pxsolidrgba(255,255,255,.035)",
 "box-shadow:015px36pxrgba(0,0,0,.23),inset01pxrgba(255,255,255,.05)"
]) assert(glass.includes(declaration),"ADN: material canónico cambió: "+declaration);
assert(feed.includes("--gx-close-disc:35px")&&feed.includes("--gx-close-x:16px"),"ADN: geometría cierre");
const dismiss=rule(".gxb-dismiss");
assert(dismiss.includes("width:44px")&&dismiss.includes("height:44px")&&dismiss.includes("color:#071c29"),"ADN: hit/tinta cierre");
assert(rule(".gxb-dismiss::before").includes("background:#79e6fc"),"ADN: disco cian");
assert(rule(".gxb-dismiss svg").includes("stroke-width:2.5"),"ADN: trazo X");
assert(ayuda.includes('d="M6 6l12 12M18 6L6 18"'),"ADN: SVG canónico X");
const hand=rule('.focus-icon[data-icon="clock"] .gx-focus-clock-hand');
assert(hand.includes("transform-box:view-box")&&hand.includes("transform-origin:12px12px")&&hand.includes("animation:gx-focus-clock6slinearinfinite"),"ADN: manecilla separada de 6s");
assert(ayuda.includes('class="gx-focus-detail gx-focus-clock-fixed" d="M12 7v5"')&&ayuda.includes('class="gx-focus-detail gx-focus-clock-hand" d="M12 12l3 2"'),"ADN: paths independientes del reloj");
assert(ayuda.includes("preview/mi-espacio-v2/official-feed.css")&&ayuda.includes("preview/mi-espacio-v2/official-feed-runtime-k3.js")&&ayuda.includes("pulsoicon-preview-k3.js"),"ADN: verificar propietarios cargados");
assert(read("docs/GOXION_INDEX3_CONTINUIDAD_2026-12-04.md").includes("R14"),"ADN: falta continuidad del candidato");
console.log("GOXION ADN Ayuda: material, X, reloj y propietarios canónicos PASS");

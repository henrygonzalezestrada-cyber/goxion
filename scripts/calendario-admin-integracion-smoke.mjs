import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
import vm from "node:vm";

const admin=readFileSync("panel-admin/official/admin.html","utf8");
const css=readFileSync("panel-admin/official/assets/css/admin.css","utf8");
const module=readFileSync("panel-admin/official/assets/js/admin/32-admin-calendario-beta.js","utf8");
const page=readFileSync("panel-admin/official/preview/calendario-financiero/index.html","utf8");
assert(admin.includes("32-admin-calendario-beta.js"),"El acceso contextual no está conectado a Admin");
assert(css.includes(".gx-calendar-entry")&&css.includes(".gx-calendar-dialog"),"La interfaz debe utilizar las superficies de Admin");
assert(!page.includes("1. Selecciona")&&!page.includes("2. Fechas")&&!page.includes("3. ¿Qué"),"No mostrar un formulario por pasos");
assert(page.includes("html.embedded header")&&page.includes("html.embedded #clientPanel"),"En el expediente no se repiten encabezados ni selector");
assert(page.includes('initialClient=param?.get("cliente")'),"El iframe debe recibir el cliente del expediente");
new vm.Script(module);
new vm.Script(page.match(/<script>([\s\S]*?)<\/script>/)[1]);

const UUID="11111111-1111-4111-8111-111111111111";
const events={};
const element=(tag)=>({
 tagName:tag.toUpperCase(),dataset:{},children:[],open:false,src:"",
 append(...nodes){this.children.push(...nodes)},
 appendChild(node){this.children.push(node)},
 addEventListener(name,fn){(this.events||= {})[name]=fn},
 setAttribute(name,value){this[name]=value},removeAttribute(name){delete this[name]},
 showModal(){this.open=true},close(){this.open=false;this.events?.close?.()}
});
const focus=element("div");
focus.dataset.gxClientKey="key";
focus.classList={contains(x){return x==="show"}};
const body=element("div");
const section=element("div");
section.querySelector=(selector)=>selector==="[data-gx-calendar-entry]"?
  section.children.find(c=>c.dataset?.gxCalendarEntry==="1"):null;
let modal;
const fakeDocument={
 readyState:"complete",body:element("body"),
 getElementById(id){return id==="gx-client-focus"?focus:id==="gx-focus-body"?body:null},
 querySelector(sel){return sel.includes('data-gx-section="services"')?section:null},
 createElement(tag){
  const e=element(tag);
  if(tag==="dialog"){
    modal=e;
    const content=element("div"),close=element("button"),name=element("span");
    e.querySelector=s=>s===".gx-calendar-dialog-content"?content:
      s===".gx-calendar-dialog-close"?close:s==="#gx-calendar-client-name"?name:null;
    e.content=content;e.closeButton=close;e.name=name;
  }
  return e;
 }
};
class FakeMutationObserver{constructor(callback){this.callback=callback}observe(){events.observed=(events.observed||0)+1}}
const clients={key:{_id:UUID,nombre:"Cliente X2"}};
vm.runInNewContext(module,{
 document:fakeDocument,MutationObserver:FakeMutationObserver,clientesDict:clients,
 location:{href:"https://example.org/admin.html"},URL
},{timeout:1000});
assert.equal(events.observed,2,"Observar actualizaciones del expediente y apertura");
assert.equal(section.children.length,1,"Insertar solo acceso contextual en Servicios");
const row=section.children[0];
assert.equal(row.dataset.gxCalendarEntry,"1");
assert.equal(row.children.length,2);
const button=row.children[1];
button.events.click();
assert.equal(modal.open,true,"Debe abrir el panel dentro de Admin");
assert.equal(modal.name.textContent,"Cliente X2");
assert.equal(modal.content.children.length,1);
const iframe=modal.content.children[0];
const url=new URL(iframe.src);
assert.equal(url.pathname,"/preview/calendario-financiero/index.html");
assert.equal(url.searchParams.get("embedded"),"1");
assert.equal(url.searchParams.get("cliente"),UUID,"Abrir el cliente correcto");
modal.closeButton.events.click();
assert.equal(modal.open,false);
assert.equal(iframe.src,undefined,"Quitar fuente del iframe al cerrar");

// Regresión visual: detalle técnico de X2 oculto hasta abrir la plataforma.
const accessController=readFileSync("panel-admin/official/assets/js/admin/23-admin-beta-13-access-controller.js","utf8");
const serviceTemplate=readFileSync("panel-admin/official/assets/js/admin/01-01-inline.js","utf8");
assert(serviceTemplate.includes('class="gx-service-title-toggle"'),"El título del servicio debe abrir el detalle");
assert(serviceTemplate.includes('<details class="gx-service-access-details">'),"Conservar desplegable técnico nativo");
assert(serviceTemplate.indexOf('gx-smart-access-box')>serviceTemplate.indexOf('gx-service-access-details'),"Editor dentro de details");
assert(accessController.includes("box.insertAdjacentHTML('beforebegin',"),"Resumen MÚLTIPLE dentro del desplegable, no en la lista");
assert(!accessController.includes("details?.insertAdjacentHTML('beforebegin',"),"No mostrar resumen fuera de details");

assert(accessController.includes("showArchitectureSummary && p.kind!=='multiplicador'"),
  "X2 no debe repetir el recuadro MÚLTIPLE ni chips dentro de Editar acceso");
assert(accessController.includes("p.items.length>1?"),
  "Un acceso sencillo no debe mostrar una cabecera de conteo redundante");
assert(accessController.includes("gx-tech-invite-help"),
  "Información de privacidad compacta, no otra sección");
assert(!accessController.includes("ID técnico listo ·"),
  "Eliminar subtítulos técnicos repetidos");
assert(!accessController.includes("Cada acceso es independiente: en un x2"),
  "No duplicar explicaciones debajo de los accesos");
const accessStyles=css.slice(css.indexOf("Octubre 2026 · Servicios / Editar acceso"));
assert(accessStyles.length>3000,"Bloque de estilo de accesos existente");
for(const needle of [".gx-tech-invite-grid input",".gx-tech-invite-grid select",
  ".gx-tech-credential-grid input",".gx-technical-account-select",
  "height:46px!important","font-size:14px!important",
  ".gx-tech-invite-help","grid-template-columns:minmax(0,1fr)!important"]){
 assert(accessStyles.includes(needle),"Falta norma visual: "+needle);

assert(accessController.includes('gxUpdateTechnicalAccess('),
 "La edición de correo/estado conserva su acción existente");
assert(accessController.includes('gxAssignTechnicalAccess('),
 "La asignación de grupo o licencia conserva su acción existente");
assert(accessController.includes('gxOpenTechnicalPassword('),
 "La gestión de contraseña compartida conserva su acceso");

}


assert(accessController.includes('gx-invite-group-details'),"Asociación de grupo dentro del detalle opcional");
assert(accessController.includes("access.cuenta_id?'open':''"),"Si ya está vinculado, su grupo se muestra abierto");
assert(accessController.includes("Vincular a grupo (opcional)"),"Etiqueta clara para asociación interna");
assert(accessController.includes("Solo organiza accesos; no activa licencias ni invitaciones"),
 "Explicar que la vinculación no activa la licencia externa");
assert(!accessController.includes("'Beneficio activo':'Revisar estado'"),
 "La cápsula del beneficio no debe duplicar el estado del selector");
assert(accessController.includes("!current?'<em class=\"missing\">Pendiente</em>':''"),
 "Conservar Pendiente si falta cuenta y ocultar indicador redundante cuando está asignada");
assert(css.includes(".gx-invite-group-details>summary"),
 "El grupo opcional se pliega sin cambiar el resto de la pantalla");

const handlers={};
const listenerStart=accessController.indexOf("document.addEventListener('click',event=>{");
const listenerEnd=accessController.indexOf("    // ---------- Detección visible por plataforma ----------",listenerStart);
assert(listenerStart>=0&&listenerEnd>listenerStart,"Debe existir controlador accesible de clic en el nombre");
vm.runInNewContext(accessController.slice(listenerStart,listenerEnd),{
  document:{addEventListener(type,handler){handlers[type]=handler}}
});
const nativeDetails={open:false};
const titleButton={expanded:"false",closest(sel){
 assert.equal(sel,'.gx-service-compact');
 return {querySelector(q){assert.equal(q,'.gx-service-access-details');return nativeDetails}};
},setAttribute(key,value){if(key==="aria-expanded")this.expanded=value}};
const clickEvent={target:{closest(selector){return selector===".gx-service-title-toggle"?titleButton:null}}};
handlers.click(clickEvent);
assert.equal(nativeDetails.open,true,"Tocar ViX abre detalle");
assert.equal(titleButton.expanded,"true");
handlers.click(clickEvent);
assert.equal(nativeDetails.open,false,"Tocar ViX nuevamente cierra detalle");
handlers.toggle({target:{
 open:true,matches(sel){return sel===".gx-service-access-details"},
 closest(){return {querySelector(){return titleButton}}}
}});
assert.equal(titleButton.expanded,"true","Resumen y nombre del servicio sincronizados");
// iPhone: calendario no comparte columna con el botón General.
assert(page.includes('class="access-date-heading"'),"General va arriba del calendario");
assert(page.includes('Usar fecha general</button></div>'),"Acción General textual y sin superposiciones");
assert(page.includes('height:46px;min-height:46px'),"Altura nativa de control estable");
assert(page.includes('.access-date-row{display:block;'),"Calendario en fila completa");
assert(page.includes('width:100%;min-width:0;max-width:100%'),"El control debe respetar el ancho en móvil");
assert(page.includes('class="date-picker-shell"'),"Las fechas usan contenedor visual estable");
assert(page.includes('class="date-picker-hit"'),"Input nativo táctil sin ocupar el flujo");
assert(page.includes('opacity:0!important'),"Nativo invisible, área táctil disponible");
assert(page.includes('overflow:hidden;cursor:pointer'),"El contenedor recorta desbordamientos de Safari");
assert(page.includes('max-height:46px'),"La tarjeta no crece por las medidas intrínsecas de iOS");
assert(page.includes('id="unifyDateValue"'),"Unificar fechas comparte el mismo control estable");



/* Regresión: campos cortos perfil + PIN en una fila, sin afectar invitaciones. */
assert(accessController.includes('class="gx-tech-credential-grid gx-tech-compact-pair"'),
 "Perfil y PIN deben compartir únicamente un contenedor compacto");
const pairStart=accessController.indexOf('class="gx-tech-credential-grid gx-tech-compact-pair"');
const pairMarkup=accessController.slice(pairStart,pairStart+900);
assert(pairMarkup.includes('<span>Perfil</span>')&&pairMarkup.includes('<span>PIN</span>'),
 "El diseño compacto contiene solo Perfil y PIN");
assert(pairMarkup.includes("'perfil_nombre'")&&pairMarkup.includes("'perfil_pin'"),
 "Guardar y actualizar ambos campos conserva los mismos controladores");
assert(accessController.includes('<div class="gx-tech-invite-grid">'),
 "La rama de invitación personal conserva su diseño independiente");
const credentialCSS=css.slice(css.indexOf('GOXION ADMIN · Compactación de campos breves'));
assert(credentialCSS.includes('grid-template-columns:minmax(0,1.6fr) minmax(88px,1fr)!important'),
 "Retícula de dos columnas 1.6:1 y ancho mínimo del PIN");
assert(credentialCSS.includes('height:46px!important')&&credentialCSS.includes('min-height:46px!important'),
 "Controles de Perfil y PIN conservan 46px de altura");
assert(credentialCSS.includes('@container gx-access-fields (max-width:245px)'),
 "Aptitud responsive según el ancho real del editor, no todo el viewport");
assert(credentialCSS.includes('grid-template-columns:minmax(0,1fr)!important'),
 "La fila se apila automáticamente si el editor no tiene espacio");
assert(!credentialCSS.includes('.gx-tech-invite-grid'),
 "No extender la regla compacta a invitaciones personales");

console.log("GOXION Admin: integración contextual en Servicios, modal y cliente correcto PASS.");

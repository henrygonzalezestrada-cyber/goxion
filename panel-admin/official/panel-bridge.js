(() => {
  'use strict';
  const originalFetch=window.fetch.bind(window);
  // Embedded editors can open a nested calendar. Always let the owning shell authorize the frame.
  let ownerFrame=window, root=null;
  try {
    while(ownerFrame.parent!==ownerFrame) {
      const ancestor=ownerFrame.parent;
      if(ancestor.location.origin!==location.origin)break;
      if(typeof ancestor.goxionPanelEvent==='function' && typeof ancestor.goxionPanelWritable==='function'){
        root=ancestor;break;
      }
      ownerFrame=ancestor;
    }
  } catch { /* a different-origin parent does not own this workspace */ }
  const mirror=root?.document.documentElement.dataset.adminEnv==='aceptacion';
  if(mirror){
    // Only this same-origin editor's Storage prototype, never the parent window.
    for(const name of ['getItem','setItem','removeItem']){
      const method=Storage.prototype[name];
      Storage.prototype[name]=function(key,...args){
        if(this===sessionStorage&&key==='GOXION_ADMIN_TOKEN')key='GOXION_ADMIN_QA_TOKEN';
        return method.call(this,key,...args);
      };
    }
  }
  const connected=()=>root!==null;
  window.goxionAbrirOfertaEnFicha=(cliente,promocion)=>root?.goxionPanelAbrirOferta?.(ownerFrame,cliente,promocion)===true;
  const notify=kind=>{if(root)root.goxionPanelEvent(kind,ownerFrame)};
  const origin='https://hmpevcwodcgbkviarfic.supabase.co';
  const writeActions=/^(actualizar_|asignar_|desasignar$|generar_|admin_accion$|agregar_|ajustar_|aprobar_|b2_activar_cliente$|b2_aprobar_comprobante$|beneficio_|borrar_|cambiar_|cancelar|crear_|desactivar_|editar_|eliminar_|enviar$|guardar_|liberar_|marcar_|misiones_masivas$|pactar_|preparar_activacion$|promocion_|publicar|quitar_|rechazar_|regenerar_|registrar_|reiniciar_|resolver|sincronizar_|trato_justo_|vincular_|hacer_efectiva$|programar$)/;
  let dirty=false,requiredB2='',charge='',clientKey='',lastOpen=null,refreshing=false,firstOpen=true;
  const pendingWrites=new Set();
  window.goxionPanelRequiresB2=()=>Boolean(requiredB2);
  window.goxionPanelReviewCharge=()=>charge;
  window.addEventListener('input',e=>{if(e.isTrusted)dirty=true;},true);
  window.addEventListener('change',e=>{if(e.isTrusted)dirty=true;},true);
  window.addEventListener('panel-session-expired',()=>notify('expired'));
  window.fetch=async (url,init={})=>{
    const target=new URL(typeof url==='string'?url:url.url||String(url),location.href);
    const api=target.origin===origin&&target.pathname.startsWith('/functions/v1/');
    if(mirror&&api){
      const mapped={'admin-acciones':'admin4-acciones','admin-operaciones':'admin4-operaciones','notificar-goxion':'admin4-notificar'};
      const endpoint=target.pathname.split('/').pop();
      target.hostname='nsvybyvvdpdgbgtvydfb.supabase.co';
      if(Object.hasOwn(mapped,endpoint))target.pathname='/functions/v1/'+mapped[endpoint];
      url=url instanceof Request?new Request(target.href,url):target.href;
    }
    if(api&&!connected())throw new Error('Abre este editor desde el panel de GOXION.');
    let payload={};try{if(typeof init.body==='string')payload=JSON.parse(init.body);}catch{}
    const writing=api && String(init.method||'GET').toUpperCase()==='POST' && payload.accion && writeActions.test(payload.accion);
    if(writing&&requiredB2&&(target.pathname.split('/').pop()!=='acciones-financieras-b2-beta'||payload.accion!=='b2_aprobar_comprobante'||payload.datos?.cliente_id!==requiredB2))throw new Error('Esta revisión solo permite acreditar el comprobante B2 verificado.');
    if(writing&&connected()&&(!navigator.onLine||!root.goxionPanelWritable(ownerFrame)))throw new Error('Actualiza la conexión antes de guardar.');
    const writeKey=writing?target.pathname+"\n"+String(init.body||""):"";
    if(writing&&pendingWrites.has(writeKey))throw new Error('Esta operación ya se está procesando.');
    if(writing)pendingWrites.add(writeKey);
    try{
      const response=await originalFetch(url,init);
      if(api&&response.status===401)notify('expired');
      if(writing&&response.ok){
        response.clone().json().then(result=>{if(result?.ok===true && result?.resultado?.ok!==false){dirty=false;notify('saved');}}).catch(()=>{}).finally(()=>pendingWrites.delete(writeKey));
      }else if(writing)pendingWrites.delete(writeKey);
      return response;
    }catch(error){if(writing)pendingWrites.delete(writeKey);throw error;}
  };
  const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
  const ready=new Promise(resolve=>window.addEventListener('panel-model-ready',resolve,{once:true}));
  async function until(fn,limit=3500){
    const end=Date.now()+limit;
    do{const value=fn();if(value)return value;await wait(70);}while(Date.now()<end);
    return null;
  }
  function focusControl(selector,scope=document){
    if(!selector)return;
    const el=scope.querySelector(selector);if(!el)return;
    let parent=el;while(parent){if(parent.tagName==='DETAILS')parent.open=true;parent=parent.parentElement;}
    el.scrollIntoView({block:'center'});
  }
  async function open(options){
    const {route,id,client,reference}=options;lastOpen=options;dirty=false;requiredB2=route[0]==='b2'?client:'';
    charge=requiredB2?String(reference||''):'';
    if(!connected()||!sessionStorage.getItem('GOXION_ADMIN_TOKEN'))throw new Error('Vuelve a iniciar sesión en el panel.');
    await ready;
    // Reuse only a successfully loaded, recent model on the first open of this frame.
    const initialFresh=firstOpen&&Number.isFinite(window.goxionPanelInitialModelAt)&&Date.now()-window.goxionPanelInitialModelAt<10000;
    firstOpen=false;
    if(!initialFresh)await window.goxionReloadAdminModel();
    if(!document.getElementById('gx-rb-admin-host')?.hidden)document.getElementById('gx-rb-admin-close')?.click();
    window.gxCloseClientFocus?.();
    document.querySelectorAll('dialog[open]').forEach(el=>el.close());
    document.querySelectorAll('.show').forEach(el=>el.classList.remove('show'));document.body.style.overflow='';
    const data=typeof clientesDict==='undefined'?{}:clientesDict;
    const key=client?Object.keys(data).find(k=>String(data[k]._id||data[k].id)===client):'';
    clientKey=key;
    if(client&&!key)throw new Error('El cliente ya no está disponible en el Admin.');
    const [destination,section,anchor]=route;
    if(destination==='reminder'){
      if(!key||!window.GOXION_ADMIN_REMINDERS?.prepareClient)throw new Error('No se pudo abrir el recordatorio.');
      return window.GOXION_ADMIN_REMINDERS.prepareClient(key);
    }
    if(destination==='register'){
      await window.gxOpenRegistrationControl();
      document.querySelector('[data-gx-reg-tab="'+section+'"]')?.click();
      if(id==='activation-message'&&window.gxActivationDeliveryData){window.gxShowActivationDelivery(window.gxActivationDeliveryData);return;}
      if(id==='activation-message'&&!window.gxActivationDeliveryData)document.getElementById('gx-registration-control')?.setAttribute('aria-description','Genera o regenera el código de la solicitud para abrir su entrega.');
      if(reference){
        const item=[...document.querySelectorAll('.gx-reg-row')].find(row=>[...row.querySelectorAll('button[onclick]')].some(b=>b.getAttribute('onclick').includes("'"+reference+"'")));
        if(item){item.classList.add('panel-target');item.scrollIntoView({block:'center'});}
      }
    }else if(destination==='manage'){
      window.gxOpenManagementDestination(section);
      if(anchor){await until(()=>document.querySelector(anchor),1800);focusControl(anchor);}
    }else if(destination==='product'){window.gxOpenManagementDestination('catalog');await window.gxOpenProductBuilder();if(!document.getElementById('gx-product-builder')?.classList.contains('show'))throw new Error('No se pudo abrir el constructor de productos.');}
    else if(destination==='promotion'){window.gxOpenManagementDestination('promotions');await window.gxPromoLoad();if(document.getElementById('gx-promo-list')?.textContent.includes('No se pudieron cargar'))throw new Error('No se pudo cargar la oferta comercial. Intenta abrir Promociones de nuevo.');window.gxPromoOpenEditor();}
    else if(destination==='opinions'){await window.gxOpenOpinionsAdmin();}
    else if(destination==='new'){window.goAdminTab('tab-clientes');let create=document.getElementById('panel-new-client');if(!create){create=document.createElement('button');create.id='panel-new-client';create.className='gx-primary-action';create.textContent='Dar de alta un cliente';create.onclick=()=>window.agregarNuevoCliente();document.getElementById('tab-clientes').prepend(create);}create.scrollIntoView({block:'start'});}
    else{
      if(!key)throw new Error('Selecciona un cliente.');
      window.goAdminTab?.('tab-clientes');currentStatusFilter='all';const search=document.getElementById('search-input');if(search)search.value='';window.filtrarClientes?.();
      if(destination==='b2'){
        const modal=document.getElementById('gx-payment-modal');
        if(!modal||!window.gxOpenPaymentModal)throw new Error('La revisión por vencimiento no está disponible.');
        window.gxOpenPaymentModal(key);
        modal.classList.add('show');modal.setAttribute('aria-hidden','false');
        document.getElementById('gx-payment-client-name').textContent=data[key].nombre;
        document.getElementById('gx-payment-client-meta').textContent=data[key].folio+' · Por vencimiento';
        return;
      }
      if(id==='fair'&&reference&&typeof reference==='object'){
        const c=data[key],index=(c.servicios||[]).findIndex(s=>String(s._id||s.id)===String(reference.contract));
        if(index<0)throw Error('El servicio ya no está disponible.');
        const existing=(c.trato_justo_compensaciones||[]).find(x=>x.activo!==false&&String(x.cliente_servicio_id)===String(reference.contract)&&String(x.periodo).slice(0,7)===reference.periodo);
        if(existing&&Number(existing.dias_falla)!==Number(reference.dias))throw Error('Ya existe una compensación distinta en este periodo. Revisa la ficha.');
        window.gxOpenTratoJusto(key,index,reference);return;
      }
      window.gxOpenClientFocus(key);await wait(180);
      if(destination==='benefit'){window.gxFocusSection('benefits');window.gxOpenBenefitModal(key);return;}
      if(destination==='pin'){window.gxFocusSection('account');window.gxOpenPinEditor(key);return;}
      window.gxFocusSection(destination);
      await wait(100);focusControl(section,document.getElementById('gx-focus-body')||document);
    }
  }
  async function refresh(){
    if(refreshing)return;if(!lastOpen){location.reload();return;}refreshing=true;
    const positions=[...document.querySelectorAll('[id]')].filter(el=>el.scrollTop).map(el=>[el.id,el.scrollTop]),top=scrollY;
    try{await open(lastOpen);for(const [id,value]of positions){const el=document.getElementById(id);if(el)el.scrollTop=value;}window.scrollTo(0,top);}finally{refreshing=false;}
  }
  window.goxionPanelNative=Object.freeze({open,refresh,clientKey:()=>clientKey,canRefresh:()=>!dirty&&(!document.activeElement||document.activeElement===document.body)&&!document.querySelector('dialog[open],#gx-activation-delivery.show'),markClean:()=>{dirty=false;}});
  document.addEventListener('DOMContentLoaded',()=>{if(connected())document.documentElement.classList.add('panel-embedded')});
})();


// GOXION Admin · read-only validation of exact file bytes; no payment mutation.
const MAX_BYTES=1000000;
const toBase64=bytes=>{
 let s='';for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.subarray(i,i+8192));return btoa(s);
};
export function mountDocumentVerifier(dialog,request,isCurrent){
 if(!dialog)return;
 const input=document.createElement('input'),label=document.createElement('label');
 input.type='file';input.accept='application/pdf,.pdf';input.required=true;label.textContent='PDF original de GOXION';label.append(input);dialog.fields.append(label);
 dialog.submit.textContent='Verificar PDF';dialog.submit.disabled=true;
 let busy=false,version=0,controller=null;
 const reset=()=>{version++;dialog.message.className='';dialog.message.textContent='';dialog.submit.disabled=busy||!input.files?.[0]};
 input.addEventListener('change',reset);
 dialog.d.addEventListener('close',()=>{version++;controller?.abort();input.value='';},{once:true});
 dialog.form.addEventListener('submit',async ev=>{
  ev.preventDefault();if(busy||!isCurrent())return;
  const file=input.files?.[0];if(!file)return;
  if(file.size<100||file.size>MAX_BYTES){dialog.message.className='gx-fin-error';dialog.message.textContent='Selecciona un PDF de hasta 1 MB.';return}
  busy=true;input.disabled=true;dialog.submit.disabled=true;dialog.message.className='';dialog.message.textContent='Verificando archivo…';
  const seq=++version;controller=new AbortController();
  const active=()=>version===seq&&dialog.d.isConnected&&dialog.d.open&&isCurrent();
  try{
   const bytes=new Uint8Array(await file.arrayBuffer());if(!active())return;
   const result=await request(toBase64(bytes),controller.signal);if(!active())return;
   if(result?.valido===true){
    const name=result.tipo==='receipt'?'Recibo de pago':'Estado de cuenta';
    const date=typeof result.emitido_en==='string'?new Intl.DateTimeFormat('es-MX',{dateStyle:'medium',timeStyle:'short',timeZone:'America/Mexico_City'}).format(new Date(result.emitido_en)):'';
    dialog.message.textContent='Documento auténtico · '+name+' · Cuenta '+result.folio_cuenta+' · '+result.periodo+' · Emitido '+date+' · Folio '+result.id+'. El archivo coincide con el original; no implica que el saldo siga vigente.';
   }else{dialog.message.className='gx-fin-error';dialog.message.textContent='No se pudo autenticar este archivo. No coincide con un PDF original registrado por GOXION.'}
  }catch{if(active()){dialog.message.className='gx-fin-error';dialog.message.textContent='No se pudo consultar la validación. Intenta nuevamente.'}}
  finally{busy=false;input.disabled=false;if(active())dialog.submit.disabled=!input.files?.[0]}
 });
}
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const read=p=>readFileSync(p,'utf8');
const admin=read('panel-admin/app.js');
const index=read('assets/js/index/index3-ui.js');
const sql=read('supabase/migrations/202612060001_altas_independientes_admin.sql');
const edge=read('docs/backend/legal-v2-official/admin-acciones.ts');
const code=admin.slice(admin.indexOf('function Ti(e){'),admin.indexOf('var Dr=',admin.indexOf('function Ti(e){')));
const jr=admin.slice(admin.indexOf('function jr('),admin.indexOf('var Tr='));
const label=admin.slice(admin.indexOf('function gxContractLabel('),admin.indexOf('function Ti(e){'));
const group=index.slice(index.indexOf(' function groupLineItems('),index.indexOf(' function lineItems('));

test('Admin expone las plataformas ya contratadas, con IDs y reintento propio',async()=>{
 const saved=new Map(),cal=new Map(),calls=[],firstId='initial-1',serviceId='youtube';
 const initial={id:firstId,name:'YouTube Premium',price:79,catalogId:serviceId,createdAt:'2026-08-22'};
 const client={id:'client-1',contracts:[initial],dates:[],billingDay:15,multi:false};
 const addRequest=new Set(),pendingErrors=new Set();
 let atomico=false,seq=0,mode='other',date='2026-12-15',failOnce=false,selected=serviceId;
 const setDate=(contract,d)=>cal.set(contract,{cobertura_hasta:d,dia_original:Number(d.slice(-2)),precio_centavos:7900,cobertura_confirmada:true});
 setDate(firstId,'2026-12-15');
 const context={
  crypto:{randomUUID:()=> 'new-'+ ++seq},sessionStorage:{getItem:k=>saved.get(k)||null,setItem:(k,v)=>saved.set(k,v),removeItem:k=>saved.delete(k)},
  Ln:d=>/^\d{4}-\d{2}-\d{2}$/.test(d||''),qr:()=> '2026-12-15',Tr:()=> 'activo',h:s=>String(s??''),he:s=>s,
  Pr:(id,label)=>'<option value="'+id+'">'+label+'</option>',Fe:(key,label)=>'<button data-action="'+key+'">'+label+'</button>',
  In:()=>{},window:{confirm:()=>true},
  ae:async(endpoint,accion,datos)=>{
   calls.push({endpoint,accion,datos});
   if(accion==='agregar_servicio_cliente'){
    assert.ok(datos.alta_id,'clave obligatoria');
    assert.equal(datos.fecha,date); assert.equal(datos.dia_corte,Number(date.slice(-2)));
    if(!addRequest.has(datos.alta_id)){
     addRequest.add(datos.alta_id);
     client.contracts.push({id:datos.alta_id,name:datos.nombre,price:datos.monto,catalogId:datos.servicio_id,createdAt:'2026-12-06T00:00:0'+seq});
    }
    if(failOnce&&!pendingErrors.has(datos.alta_id)){pendingErrors.add(datos.alta_id);throw Error('Respuesta perdida después de insertar')}
    if(atomico){setDate(datos.alta_id,datos.fecha);return {servicio:{id:datos.alta_id},fecha_confirmada:true};}
    return {servicio:{id:datos.alta_id}};
   }
   if(accion==='simular_calendario_beta'){
    const configuracion={},accesos={};
    const servicios=client.contracts.map(c=>{
     accesos[c.id]='access-'+c.id;if(cal.has(c.id))configuracion[c.id]=cal.get(c.id);
     return {id:c.id,cliente_servicio_id:c.id,monto_base_centavos:7900,fecha_vencimiento:cal.get(c.id)?.cobertura_hasta||'2026-12-15',dia_original:15,cobertura_confirmada:cal.has(c.id)};
    });
    return {calendario:{servicios},persistencia:{configuracion,accesos}};
   }
   if(accion==='guardar_calendario_beta'){
    const {contrato_id,unidades}=datos;assert.equal(unidades.length,1);
    assert.equal(unidades[0].acceso_id,'access-'+contrato_id);
    setDate(contrato_id,unidades[0].cobertura_hasta);return {requiere_revision:false};
   }
   throw Error('Unexpected '+accion)
  }
 };
 runInNewContext(jr+label+code+';this.open=Ti;this.label=gxContractLabel;this.compact=gxCompactServiceNames;',context);
 const open=()=>{
  const feedback={textContent:''},button={dataset:{action:''},disabled:false},other={hidden:false};
  const t={innerHTML:'',querySelector(s){return ({
    '[name=service]':{value:selected},'[name=mode]:checked':{value:mode},'[name=date]':{value:date},'[role=status]':feedback,'[data-other]':other
   })[s]}};
  const editor=context.open({id:'add-service',root:t,live:true,client:()=>client,catalog:()=>[{id:serviceId,nombre:'YouTube Premium',precio:79}],valid:()=>true,writable:()=>true,refresh:async()=>true,error:e=>{throw e}});
  return {t,feedback,click:async action=>{button.dataset.action=action;await t.onclick({target:{closest:()=>button}})},dispose:()=>editor.dispose()};
 };
 let d=open();assert.match(d.t.innerHTML,/YouTube Premium.*Agregar otro \(1 contratado\)/);
 await d.click('add');assert.match(d.t.innerHTML,/Servicio y fecha confirmados/);
 assert.equal(client.contracts.length,2);assert.equal(cal.get('new-1').cobertura_hasta,'2026-12-15');assert.equal(saved.size,0);
 date='2026-12-20';failOnce=true;d=open();await d.click('add');
 assert.match(d.feedback.textContent,/Respuesta perdida/);assert.equal(client.contracts.length,3);assert(saved.size===1);
 d.dispose();d=open();assert.match(d.t.innerHTML,/Completar alta/);
 await d.click('resume');assert.equal(client.contracts.length,3);assert.equal(cal.get('new-2').cobertura_hasta,'2026-12-20');
 assert.equal(cal.get(firstId).cobertura_hasta,'2026-12-15');
 assert.equal(calls.filter(x=>x.accion==='agregar_servicio_cliente'&&x.datos.alta_id==='new-2').length,2);
 assert.equal(saved.size,0);
 assert.deepEqual(JSON.parse(JSON.stringify(context.compact(client.contracts.map(x=>x.name)))),['YouTube Premium ×3']);
 assert.match(context.label(client,client.contracts[1]),/Acceso 2/);
 // Si B2 confirmó atómicamente, no se reescribe el calendario.
 atomico=true;failOnce=false;date='2026-12-25';d=open();
 const prev=calls.length;await d.click('add');
 assert.match(d.t.innerHTML,/Servicio y fecha confirmados/);
 assert.equal(client.contracts.length,4);assert.equal(cal.get('new-3').cobertura_hasta,date);
 assert.equal(calls.slice(prev).filter(x=>x.accion==='guardar_calendario_beta').length,0);
 assert.equal(saved.size,0);
});

test('Index compacta sólo filas compatibles y nunca modifica objetos de cobro',()=>{
 const cx={};runInNewContext(group+';this.group=groupLineItems;',cx);
 const a={name:'YouTube Premium',extra:'',amount:7900};
 const input=[a,{...a},{name:'Netflix Premium',extra:'',amount:10900}];
 const before=JSON.stringify(input),rows=JSON.parse(JSON.stringify(cx.group(input)));
 assert.equal(JSON.stringify(input),before);
 assert.deepEqual(rows,[{name:'YouTube Premium ×2',extra:'',amount:15800},input[2]]);
 assert.deepEqual(JSON.parse(JSON.stringify(cx.group([a,{...a},{...a}]))),[{...a,name:'YouTube Premium ×3',amount:23700}]);
 assert.equal(cx.group([a,{...a,extra:'Pagado',amount:null}]).length,2);
 assert.equal(cx.group([a,{...a,amount:6900}]).length,2);
 assert.equal(cx.group([a,{...a,extra:'Perfil 2'}]).length,2);
 assert.equal(cx.group([{...a,name:'ViX (x2)'},{...a,name:'ViX (x2)'}]).length,2);
 assert.equal(cx.group([a])[0],a);
 assert.match(index,/lineItems\(pending.map\(asService\)/); // "pagar todo": cada grupo/fecha por separado
});

test('guarda las rutas anteriores y llama a la misma operación financiera por contrato',()=>{
 assert.match(sql,/where not alta_independiente/i);
 assert.match(sql,/p_operacion_id,p_cliente_id,p_servicio_id/);
 assert.match(sql,/security invoker set search_path = ''/i);
 assert.match(sql,/revoke all on function.+ from public,anon,authenticated/i);
 assert.match(edge,/datos.alta_id !== undefined/);
 assert.match(edge,/goxion_alta_servicio_fecha_admin_v1/);
 assert.match(code,/await L\(k.contract,"",k.date,k.anchor\)/);
 assert.doesNotMatch(code,/contracts.find\(Z=>String\(Z.catalogId\)===k.service/);
 assert.match(read('preview/mi-espacio-v2/official-feed-runtime-k3.js'),/article.dataset.service=String\(s.id\|\|index\)/);
});

// Deterministic vector A4 renderer, server only. No browser-derived amounts.
export function pdf(lines,meta={}){
  const pages=[];let page=[],y=0;
  const ink='0.10 0.14 0.20',muted='0.32 0.39 0.45',brand='0.04 0.33 0.39',green='0.07 0.43 0.31';
  const hex=t=>Array.from(String(t??'').normalize('NFC')).map(c=>{const k=c.codePointAt(0);return (k<=255?k:c==='−'?45:32).toString(16).padStart(2,'0')}).join('');
  const text=(t,x,yy,size=11,color=ink,bold=false)=>page.push('BT '+color+' rg /F'+(bold?2:1)+' '+size+' Tf 1 0 0 1 '+x+' '+yy+' Tm <'+hex(t)+'> Tj ET');
  const rect=(x,yy,w,h,color)=>page.push(color+' rg '+x+' '+yy+' '+w+' '+h+' re f');
  const right=(t,x,yy,size=11,color=ink,bold=false)=>{const w=String(t).split('').reduce((n,c)=>n+(/[ilI.,: ]/.test(c)?.28:/[WM]/.test(c)?.87:.56),0)*size;text(t,Math.max(46,x-w),yy,size,color,bold)};
  const line=(yy)=>rect(46,yy,503,0.7,'0.86 0.90 0.91');
  function wrap(t,n=67){
   const words=String(t??'').trim().split(/\s+/),out=[];let row='';
   for(let word of words){
    if(row&&row.length+word.length+1>n){out.push(row);row=''}
    while(word.length>n){out.push(word.slice(0,n));word=word.slice(n)}
    if(word)row+=(row?' ':'')+word;
   }
   if(row||!out.length)out.push(row);return out;
  }
  function start(){
   page=[];rect(46,779,503,2,brand);
   text('GOXION',46,799,24,brand,true);text('DOCUMENTO DIGITAL',410,802,9,muted,true);
   text(meta.title||'Estado de cuenta',46,746,24,ink,true);
   if(meta.periodLabel)right(meta.periodLabel,549,748,11,brand,true);
   y=716;
  }
  function finish(){
   line(104);text('Validación GOXION',46,87,10,brand,true);
   text('Folio: '+meta.id,46,71,9,ink);
   text('Sello: '+meta.seal,46,57,8,ink);
   if(meta.issuedAt)text('Emisión: '+new Intl.DateTimeFormat('es-MX',{day:'numeric',month:'short',year:'numeric',hour:'numeric',minute:'2-digit',timeZone:'America/Mexico_City'}).format(new Date(meta.issuedAt)),46,44,8,muted);
   text('Documento verificable en Admin GOXION con el PDF original.',46,31,8,muted);
   text('No es un CFDI ni un comprobante bancario.',46,18,8,muted);
   text('Pág. '+(pages.length+1),509,18,8,muted);
   pages.push(page);
  }
  function need(h){if(y-h<122){finish();start()}}
  start();
  for(let idx=0;idx<lines.length;idx++){
   const input=lines[idx],e=typeof input==='string'?{text:input}:input;
   if(e.hero){
    need(92);rect(46,y-74,503,82,'0.93 0.97 0.96');text(e.caption,60,y-15,12,green,true);text(e.hero,60,y-52,30,green,true);y-=96;continue;
   }
   if(e.summary){
    need(92);rect(46,y-72,503,82,'0.93 0.96 0.97');text('Acreditado',60,y-15,10,muted,true);text(e.summary.paid,60,y-45,22,green,true);
    text('Saldo del periodo',315,y-15,10,muted,true);text(e.summary.pending,315,y-45,22,ink,true);y-=94;continue;
   }
   if(e.chart){
    const bars=e.chart, maximum=Math.max(1,...bars.map(b=>b.cents)),height=32+bars.length*29;
    need(height+10);rect(46,y-height+8,503,height,'0.95 0.97 0.98');
    for(const b of bars){
     text(b.label,60,y-11,10,ink,false);right(b.amount,535,y-11,10,ink,true);
     rect(60,y-21,475,5,'0.86 0.90 0.92');
     if(b.cents>0)rect(60,y-21,Math.max(1,475*b.cents/maximum),5,b.color||brand);
     y-=29;
    }
    y-=32;continue;
   }
   if(e.section){need(lines[idx+1]?.chart?75+lines[idx+1].chart.length*29:48);y-=7;text(e.section,46,y,12,brand,true);y-=8;line(y);y-=18;continue}
   if(e.label){
    const full=e.label+': '+String(e.value??'No disponible');
    const parts=wrap(full,68);need(23);
    for(const part of parts){need(22);text(part,46,y,11,ink,false);y-=17}y-=5;continue;
   }
   if(e.row){
    const parts=wrap(e.row,44);need(Math.max(25,e.keep||0));
    for(let i=0;i<parts.length;i++){need(21);text(parts[i],e.muted?60:46,y,11,e.muted?muted:ink,!e.muted);if(i===0&&e.amount)right(e.amount,549,y,11,e.muted?muted:ink,true);y-=16}y-=5;continue;
   }
   const parts=wrap(e.text,75);need(21);for(const part of parts){need(20);text(part,46,y,e.size||11,e.color||muted,!!e.bold);y-=16}y-=4;
  }
  finish();
  const objs=['<< /Type /Catalog /Pages 2 0 R >>','',
   '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
   '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
  const kids=[];
  for(const p of pages){const stream=p.join('\n'),pid=objs.length+1,cid=pid+1;kids.push(pid+' 0 R');objs.push('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents '+cid+' 0 R >>','<< /Length '+stream.length+' >>\nstream\n'+stream+'\nendstream');}
  objs[1]='<< /Type /Pages /Kids ['+kids.join(' ')+'] /Count '+kids.length+' >>';
  let out='%PDF-1.4\n'+(meta.id?'%GX-DOC '+meta.id+'\n':'');const offsets=[0];
  for(let i=0;i<objs.length;i++){offsets.push(out.length);out+=(i+1)+' 0 obj\n'+objs[i]+'\nendobj\n';}
  const xref=out.length;
  out+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(x=>String(x).padStart(10,'0')+' 00000 n \n').join('')+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n';
  return out;
 }

const money=c=>Number.isSafeInteger(c)?(c<0?'-':'')+'$'+(Math.abs(c)/100).toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2})+' MXN':'No disponible';
const positive=c=>Number.isSafeInteger(c)&&c>=0;
const day=s=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)?new Intl.DateTimeFormat('es-MX',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z')):'No disponible';
const month=s=>new Intl.DateTimeFormat('es-MX',{month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z'));
const labels={subtotal:'Base del periodo',descuentos:'Descuentos del corte',promociones:'Promociones incluidas',mora:'Mora del corte',reactivacion:'Reactivación'};
function cutLines(c,lines,previous=false){
 if(!c)return;
 lines.push({section:previous?'Último corte emitido (no es cierre mensual)':['cierre_b2_conciliado','cierre_global_conciliado'].includes(c.alcance)?'Cierre conciliado':'Desglose del corte verificado'});
 if(c.fecha)lines.push({text:'Fecha de corte consultado: '+day(c.fecha)});
 for(const [k,label] of Object.entries(labels))lines.push({row:label,amount:money(c[k]),muted:true});
 if(positive(c.saldo_paquetes)&&c.saldo_paquetes>0){
   lines.push({row:'Saldo ordinario',amount:money(c.saldo_ordinario)});
   lines.push({row:'Paquetes por cobrar',amount:money(c.saldo_paquetes)});
 }
 lines.push({row:'Saldo al corte',amount:money(c.saldo)});
 const bars=[];
 if(positive(c.descuentos))bars.push({label:'Descuentos',amount:money(c.descuentos),cents:c.descuentos,color:'0.07 0.43 0.31'});
 if(positive(c.mora))bars.push({label:'Mora',amount:money(c.mora),cents:c.mora,color:'0.70 0.37 0.11'});
 if(positive(c.reactivacion)&&c.reactivacion>0)bars.push({label:'Reactivación',amount:money(c.reactivacion),cents:c.reactivacion,color:'0.70 0.37 0.11'});
 if(bars.some(b=>b.cents>0))lines.push({section:'Ahorros y cargos del corte'},{chart:bars});
 if(Array.isArray(c.desglose)&&c.desglose.length){
   lines.push({section:'Servicios y conceptos'});
   for(const item of c.desglose)if(typeof item.concepto==='string'&&Number.isSafeInteger(item.centavos))lines.push({row:item.concepto,amount:money(item.centavos),muted:true});
 }
}
export function renderDocument(doc){
 const p=doc.payload;
 if(!p||!doc.id||!doc.sello||!doc.emitido_en||!['receipt','statement'].includes(p.tipo))throw Error('Documento inválido');
 const lines=[];
 if(p.tipo==='receipt'){
   const m=p.movimiento;if(!positive(m?.centavos)||m.centavos===0)throw Error('Movimiento inválido');
   lines.push({hero:money(m.centavos),caption:m.partidas?.length===1?'Pago de paquete':m.concepto},{section:'Registro del pago'},{label:'Cuenta',value:p.cuenta},{label:'Folio de cuenta',value:p.folio_cuenta},{label:'Periodo',value:month(p.periodo)},{label:'Fecha registrada',value:day(m.fecha)});
   if(m.partidas!==undefined){
     if(!Array.isArray(m.partidas)||!m.partidas.length||m.partidas.some(x=>!x||typeof x.concepto!=='string'||!x.concepto.trim()||!positive(x.centavos)||x.centavos===0)
        ||m.partidas.reduce((total,x)=>total+x.centavos,0)!==m.centavos)throw Error('Partidas del recibo inválidas');
     lines.push({section:'Conceptos pagados'});
     for(const x of m.partidas)lines.push({row:x.concepto,amount:money(x.centavos)});
   }
   if(positive(m.principal))lines.push({row:'Aplicado a principal',amount:money(m.principal)});
   if(positive(m.mora))lines.push({row:'Aplicado a mora',amount:money(m.mora)});
   lines.push({text:'Este documento acredita el movimiento registrado, no necesariamente el saldo total del periodo.'});
 }else{
   const movements=p.movimientos;if(!Array.isArray(movements)||movements.some(m=>!positive(m.centavos)))throw Error('Movimientos inválidos');
   const sum=movements.reduce((a,m)=>a+m.centavos,0);
   if(!Number.isSafeInteger(sum))throw Error('Importe inválido');
   lines.push({summary:{paid:money(sum),pending:p.corte?money(p.corte.saldo):'No disponible'}},
     {section:'Datos de la cuenta'},{label:'Cuenta',value:p.cuenta},{label:'Folio de cuenta',value:p.folio_cuenta},{label:'Periodo',value:month(p.periodo)});
   if(p.alcance==='historial_parcial')lines.push({text:'Historial de movimientos registrados. No hay un cierre completo verificable de este periodo; no se reconstruyen saldos, mora ni descuentos con precios actuales.',bold:true});
   else if(p.alcance==='corte_verificado')lines.push({text:'Corte al momento de la consulta; puede cambiar con nuevos movimientos.'});
   else if(p.alcance==='cierre_global_conciliado')lines.push({text:'Cierre del saldo global capturado al registrar el pago final.'});
   else lines.push({text:'Cierre conciliado contra los cargos y abonos del ciclo.'});
   lines.push({section:'Movimientos acreditados'});
   if(!movements.length)lines.push({text:'Sin movimientos acreditados disponibles.'});
   for(const m of movements){
     lines.push({row:day(m.fecha)+' · '+m.concepto,amount:money(m.centavos)});
     if(positive(m.mora)&&m.mora>0)lines.push({row:'Mora incluida en el pago',amount:money(m.mora),muted:true});
   }
   lines.push({row:'Total de movimientos',amount:money(sum)});
   cutLines(p.corte,lines);
   cutLines(p.corte_previo,lines,true);
   const recorded=[['promociones_registradas','Promociones consumidas'],['promociones_adquisicion_registradas','Promociones por adquisición'],['beneficios_registrados','Beneficios consumidos']].filter(([k])=>positive(p.aplicaciones?.[k])&&p.aplicaciones[k]>0);
   if(recorded.length){
     lines.push({section:'Aplicaciones registradas'},{text:'Importes registrados por separado; no se suman a los descuentos del corte.'});
     for(const [k,l] of recorded)lines.push({row:l,amount:money(p.aplicaciones[k]),muted:true});
   }
   lines.push({text:'Los comprobantes pendientes de revisión no constituyen pagos acreditados.'});
 }
 return pdf(lines,{id:doc.id,seal:doc.sello,issuedAt:doc.emitido_en,periodLabel:month(p.periodo),title:p.tipo==='receipt'?'Recibo de pago':'Estado de cuenta'});
}

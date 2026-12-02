/* M1: one transient navigation receipt, never a coupon or a financial mutation.
   Capture a successfully rendered account; sync the existing authenticated
   mission on return to Mi Espacio. The B2 read-only guard remains untouched. */
(function(root){
 'use strict';
 const key='goxion_m1_account_view_v1',ttl=15*60*1000;
 function read(){try{return JSON.parse(root.sessionStorage.getItem(key)||'null')}catch{return null}}
 function clear(){try{root.sessionStorage.removeItem(key)}catch{}}
 function write(value){try{root.sessionStorage.setItem(key,JSON.stringify(value));return true}catch{return false}}
 function identity(c,g){return {account:String(c?.id||''),version:Number(g?.misiones_version||0)}}
 function valid(m,c,g){const x=identity(c,g);return !!m&&!!x.account&&Number.isSafeInteger(x.version)&&x.version>0&&m.account===x.account&&m.version===x.version&&m.expires>Date.now()&&g?.m1_round?.stage===1&&g.m1_round.active===true&&Number(g.m1_round.version)===x.version&&Number(g.m1_round.cycle)===Number(g.cupon_ciclo)&&g?.misiones_activas===true&&g?.cupon_reclamado!==true&&String(g.tareas||'').trim()==='Explora el catálogo [CATALOGO]\nConoce las opciones de soporte [SOPORTE]\nConsulta tu estado de cuenta [ESTADO]'}
 function begin(c,g){const m={...identity(c,g),expires:Date.now()+ttl,seen:false};clear();return valid(m,c,g)&&write(m)}
 function record(c,g,confirmed){const m=read();if(confirmed!==true||!valid(m,c,g))return false;return write({...m,seen:true})}
 function take(c,g){const m=read();if(!valid(m,c,g)){clear();return null}if(!m.seen)return null;clear();return m.version}
 root.GOXION_M1_ACCOUNT_VIEW=Object.freeze({begin,record,take,clear});
})(window);

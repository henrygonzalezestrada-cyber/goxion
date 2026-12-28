// Admin no almacena respuestas ni intercepta el tráfico de Mi Espacio.
self.addEventListener("push",event=>event.waitUntil((async()=>{
 let data={};
 try{data=event.data.json()||{}}catch{}
 const total=Math.max(1,Number(data.count)||1);
 await self.registration.showNotification(data.urgent?"GOXION Admin · Urgente":"GOXION Admin",{
  body:data.test?"Recibiste el aviso de prueba.":total===1?"Tienes un aviso nuevo.":"Tienes "+total+" avisos nuevos.",
  icon:new URL("../assets/icons/goxion-pwa-192.png",self.location.href).href,
  data:{id:data.id||null},tag:data.test?"gx-test":data.urgent?"gx-urgent":"gx-inbox"
 });
 if(Number.isInteger(data.badge)&&self.navigator.setAppBadge)await self.navigator.setAppBadge(data.badge);
})()));
self.addEventListener("notificationclick",event=>{
 event.notification.close();
 event.waitUntil((async()=>{
  const url=new URL("../admin.html",self.location.href);
  const id=event.notification.data?.id||"1";
  const list=await self.clients.matchAll({type:"window",includeUncontrolled:true});
  const admin=list.find(c=>new URL(c.url).pathname===url.pathname);
  if(admin){admin.postMessage({type:"gx-open-inbox",id});await admin.focus();return}
  url.searchParams.set("bandeja",id);
  await self.clients.openWindow(url.href);
 })());
});

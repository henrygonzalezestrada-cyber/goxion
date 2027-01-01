// Admin no almacena respuestas ni intercepta el tráfico de Mi Espacio.
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("push",event=>event.waitUntil((async()=>{
 let data={};
 try{data=event.data.json()||{}}catch{}
 const total=Math.max(1,Number(data.count)||1);
 const labels={
  acceso_confirmado:["Nuevo inicio de sesión","Un cliente entró a Mi Espacio."],
  cancelacion_solicitada:["Solicitud de cancelación","Un cliente quiere cancelar un servicio."],
  pedidos:["Nuevo pedido","Tienes una solicitud por revisar."],
  pagos:["Pago reportado","Consulta los detalles en la bandeja."],
  pago_revision:["Comprobante recibido","Hay un pago por revisar."],
  soporte:["Solicitud de soporte","Tienes una consulta por atender."],
  prorroga_solicitada:["Solicitud de prórroga","Revisa el calendario de pagos."],
  calificacion:["Nueva valoración","Un cliente calificó una plataforma."],
  pin_actualizado:["PIN actualizado","Se registró un cambio de PIN."],
  registro_activado:["Registro activado","Se activó una cuenta de Mi Espacio."],
  logins:["Actividad en Mi Espacio","Consulta los detalles en la bandeja."],
  retencion_aceptada:["Oferta aceptada","Un cliente aceptó la oferta de retención."]
 };
 const [title,body]=data.test?["Aviso de prueba","Las notificaciones están activas."]:
  total>1?["Resumen de actividad","Tienes "+total+" avisos nuevos."]:
  Object.hasOwn(labels,data.kind)?labels[data.kind]:["Nuevo aviso","Consulta la bandeja de notificaciones."];
 await self.registration.showNotification((data.urgent?"Urgente · ":"")+title,{
  body,
  icon:new URL("../assets/icons/goxion-pwa-192.png",self.location.href).href,
  data:{id:data.id||null},tag:data.test?"gx-test":data.id?"gx-"+data.id:data.urgent?"gx-urgent":"gx-inbox"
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

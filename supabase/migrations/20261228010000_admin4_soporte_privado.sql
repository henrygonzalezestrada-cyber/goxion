-- Evidencia de soporte separada de comprobantes de pago.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('goxion-soporte-privado','goxion-soporte-privado',false,10485760,array['image/png','image/jpeg','image/webp','application/pdf']);

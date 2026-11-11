# Aislamiento de fotos de clientes

1. Publicar `borrar-fotos` con la configuración de `supabase/config.toml` y el secreto compartido que ya usa la instalación. Durante el intervalo anterior a la migración, la función rechazará los borrados hasta que exista el registro de retiros.
2. Aplicar `20261110000000_aislar_fotos_de_clientes.sql`. La migración registra las fotos existentes que se pueden atribuir a un solo cliente, sin mover los archivos. Las rutas compartidas, faltantes o con señales de pertenecer a otro gimnasio quedan para revisión manual.
3. Distribuir la versión de la app que sube a `users/<gym_id>/<branch_id>/<uuid>.jpg`. Coordinar la distribución con la migración. Las versiones anteriores pueden seguir leyendo las fotos autorizadas, pero necesitan actualizarse para subir o reemplazar una foto.

Probar en un entorno aislado con personal de dos gimnasios, dos sucursales del mismo gimnasio y el rol Almacén. Comprobar también el alta con foto, el reemplazo, el borrado de un cliente y el borrado de un gimnasio con más de una sucursal. Antes de probar el borrado, configurar `pedir_borrado_de_fotos` con la URL y el secreto del entorno de prueba. La función heredada contiene la URL del proyecto original. El borrado físico pasa por `borrar-fotos` y la tarea programada reintenta las solicitudes pendientes.

Para revisar las fichas con una foto histórica que quedó fuera del registro, consultar como administrador:

```sql
select u.id, u.gym_id, u.branch_id
from public.users u
where nullif(u.photo_url, '') is not null
  and not exists (
    select 1 from public.fotos_de_clientes_registro f
    where f.cliente_id = u.id and f.retirada_en is null
  );
```

Los enlaces firmados antes del cambio pueden seguir vigentes hasta que expiren. Si se requiere invalidarlos antes, seguir el procedimiento de [revocación de claves de firma de Storage](https://supabase.com/docs/guides/storage/security/signing-keys).

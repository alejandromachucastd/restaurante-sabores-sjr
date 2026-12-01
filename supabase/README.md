# Backend económico de Sabores

La primera versión usa Supabase: PostgreSQL, autenticación, almacenamiento y Realtime en un solo servicio. El frontend Angular puede seguir alojado en Vercel.

## Qué contiene la migración

- Usuarios internos con roles `admin`, `mesero`, `cajero` y `cocina`.
- Seis mesas iniciales.
- Catálogo de categorías y platillos.
- Sesiones de mesa para separar una visita de la siguiente.
- Pedidos de mesa, para llevar y domicilio, con datos de cliente y renglones con precio/nombre históricos.
- Estados de cocina y forma de pago.
- RLS: el público solo consulta menú activo; el personal autenticado administra la operación.
- Función pública segura para consultar si una mesa está abierta desde el QR.

## Puesta en marcha

1. Crear un proyecto Supabase gratuito.
2. Ejecutar `migrations/001_restaurant_mvp.sql`, `migrations/002_seed_menu.sql`, `migrations/002_public_order_rpc.sql`, `migrations/003_table_operations.sql`, `migrations/004_harden_order.sql`, `migrations/005_multi_channel_orders.sql`, `migrations/006_public_table_account.sql`, `migrations/007_order_safety.sql`, `migrations/008_comida_corrida_order.sql`, `migrations/009_kitchen_flow.sql`, `migrations/010_cocina_role.sql`, `migrations/011_staff_admin.sql`, `migrations/012_menu_write_roles.sql`, `migrations/013_waiter_table_ownership.sql` y `migrations/014_cobro_solo_caja.sql` en el SQL Editor.
3. Desplegar la función `admin-users` (ver abajo) para poder dar de alta personal desde el panel.
4. Crear el primer usuario en Authentication y registrar su perfil con rol `admin`.
5. Abrir `src/app/core/infrastructure/supabase-config.ts` y añadir únicamente la URL pública y la clave `anon` de Supabase.
6. Publicar con esas mismas variables en el entorno de build de Vercel cuando pasemos la configuración a producción.
7. En `/operacion`, iniciar sesión con el usuario de Authentication que tenga un perfil activo en `profiles`.

El panel pide un nombre de usuario, sin correo al personal. Para la cuenta `sabores`, crear
desde Authentication el identificador interno `sabores@sabores.invalid`, confirmarlo manualmente
y asignarle un perfil activo. No es un buzón real: la recuperación de contraseña por correo no
funciona para estas cuentas y un administrador tendrá que restablecerlas desde Supabase.

Para recorrer la interfaz sin configurar credenciales reales, `/operacion` acepta `admin` / `1234`
y abre la demostración local. Es una cuenta pública de prueba, no protege información real; solo
usa datos de ejemplo. Los QR de esa demostración abren el menú con `demo=1`, que usa el catálogo
local y simula la confirmación sin consultar ni guardar pedidos en Supabase.

La aplicación consulta el menú publicado y el estado de la mesa mediante el RPC
`get_table_status`. Si no hay categorías en Supabase, conserva el menú local. Con Supabase
configurado, no permite ordenar si no puede confirmar que la mesa está abierta.

El QR de una mesa consulta con `get_public_table_account` solamente el total acumulado de la sesión
activa; no expone nombres, teléfonos ni el detalle de pedidos. El total proyectado incluye los
productos que el cliente tenga en su carrito.

Los QR de mesa siguen abriendo el menú con `?mesa=N`. Desde el carrito, los clientes sin QR
pueden pedir para llevar o a domicilio; estos pedidos requieren nombre y teléfono, y domicilio
también requiere dirección. El panel autenticado incluye Caja para registrar ventas de mostrador,
llamadas y pedidos a domicilio. Caja puede marcar el cobro como pendiente o cobrado; la aplicación
no procesa pagos. La función `create_order` valida el canal, mesa, disponibilidad, cantidades y
precios en PostgreSQL, y reserva la creación desde Caja al personal activo.

La migración `007_order_safety.sql` impide cerrar una mesa con comandas sin
entregar o saldo pendiente, evita reactivar pedidos asociados a sesiones
cerradas y valida que los teléfonos de pedidos externos contengan entre 7 y 15
dígitos.

La migración `008_comida_corrida_order.sql` registra el paquete como producto
interno para que los pedidos públicos validen su precio. La categoría se
mantiene oculta del menú normal; la selección de guiso se guarda en las notas
del renglón y se muestra en Comandas.

La migración `011_staff_admin.sql` agrega `profiles.email` (con índice único),
la función `is_admin()` y políticas para que solo un administrador activo pueda
insertar, editar o borrar perfiles. Un trigger impide desactivar o degradar al
último administrador activo, para no perder el acceso al panel.

La migración `013_waiter_table_ownership.sql` ata cada mesa a su mesero:
`can_operate_session` deja operar la sesión solo a quien la abrió (o a
`admin`/`cajero`), `set_table_open` rechaza el cierre de mesas ajenas y
`create_order` rechaza comandas de caja en mesas de otro mesero. Las políticas
RLS siguen permitiendo leer todo el salón, pero la escritura de sesiones,
comandas y partidas queda en la sesión propia, caja/administración y cocina.

La migración `014_cobro_solo_caja.sql` separa el servicio del dinero: agrega
`can_register_payment()` (solo `admin` y `cajero`) y el trigger
`orders_guard_payment`, que rechaza cualquier `INSERT` o `UPDATE` de
`payment_status`, `payment_method`, `subtotal`, `tip` o `total` hecho por un
mesero o por cocina. Así el mesero no puede marcar una comanda como pagada, ni
poner el total en cero para que `set_table_open` le deje cerrar la mesa, ni
saltarse el panel llamando la API. Sí conserva lo suyo: crear comandas, marcar
`entregada` y cerrar una mesa que ya está cobrada o sin consumo.

### Si el proyecto aparece pausado

Un proyecto gratuito sin uso se pausa y su dominio deja de resolver (`curl`
devuelve `000`, `dig` no encuentra el host), aunque los datos sigan guardados.
No hace falta recrearlo: se restaura con la Management API y conserva
esquema, datos, usuarios de Auth y llaves.

```bash
curl -X POST -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" \
  https://api.supabase.com/v1/projects/<ref>/restore
```

El estado avanza de `INACTIVE` a `RESTORING` y luego a `ACTIVE_HEALTHY`.
Después hay que volver a ejecutar las migraciones que falten y redesplegar las
Edge Functions, porque la pausa no las conserva en ejecución.

La visibilidad del salón para el mesero es una regla de pantalla, no de base: el
panel filtra las mesas cerradas (`visibleTables()` en `ops.utils.ts`) y el mesero
abre su mesa con el botón **Abrir mesa**. `set_table_open()` es `security definer`
y pide `is_staff()`, así que cualquier perfil activo puede abrir mesa por API; la
propiedad la fija `013_waiter_table_ownership.sql`, que guarda `opened_by` en
`table_sessions` y de ahí derivan las políticas de comanda. Se descartó una
migración que reservaba la apertura a `admin`/`cajero`: en el salón el mesero abre
la mesa cuando sienta al cliente y la comanda tiene que quedar a su nombre. Leer el
salón completo sigue abierto al personal; ocultar mesas cerradas a un mesero no es
privacidad, es foco de trabajo.

Estado del 30/11/2026: `btphplidpvdltapsbiec` se restauró así, se aplicaron
`004` a `014` (21 mesas, canales de pedido, flujo de cocina, `profiles.email`,
permisos de escritura del menú, mesas asignadas a su mesero y cobro reservado a
`admin`/`cajero`) y se desplegó `admin-users`. La vista restringida de Mesas no
necesita migración: si quieres confirmar qué está aplicado en el proyecto, corre
`select version from supabase_migrations.schema_migrations order by version;` en el
SQL Editor.

### Función `admin-users`

Crear cuentas en Supabase Auth necesita la `service_role`, así que el alta de
personal del panel pasa por una Edge Function:

```bash
supabase login
supabase functions deploy admin-users --project-ref <ref>
```

La función verifica el JWT de quien llama, exige un perfil `admin` activo y
acepta tres acciones: `create` (correo, contraseña, nombre y rol, con
`email_confirm: true`), `update` (nombre, rol y `active`; al desactivar también
banea el login) y `password`. No permite que un administrador se quite su propio
acceso ni que se quede el sistema sin administradores. Las variables
`SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` las inyecta Supabase; no se guardan
en el repositorio.

La migración `002_seed_menu.sql` carga el catálogo actual de `public/assets/data/menu.json`.
No subas la `service_role` key al frontend.

No se incluyen credenciales, claves ni datos operativos. El plan gratuito es suficiente para el MVP, pero los proyectos inactivos pueden pausarse; para producción con respaldos y sin pausa habrá que presupuestar el plan de pago.

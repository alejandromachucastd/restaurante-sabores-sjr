// Edge Function: admin-users
//
// Administra las cuentas del panel (crear, editar, activar/desactivar y cambiar
// contraseña). Vive en el servidor porque crear usuarios en Supabase Auth exige
// la service_role key, que nunca debe viajar al navegador.
//
// Seguridad:
//   1. Verifica el JWT del solicitante con la Admin API.
//   2. Exige que su perfil esté activo y tenga rol `admin`.
//   3. No permite que un administrador se quite a sí mismo el acceso.
//   4. No permite dejar el sistema sin administradores activos.
//
// Despliegue:
//   supabase functions deploy admin-users --project-ref <ref>
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY las inyecta Supabase.

import { createClient } from 'jsr:@supabase/supabase-js@2';

type Role = 'admin' | 'mesero' | 'cajero' | 'cocina';

const ROLES: Role[] = ['admin', 'mesero', 'cajero', 'cocina'];

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const json = (body: unknown, status = 200): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  });

const cleanEmail = (value: unknown): string | null => {
  const email = String(value ?? '').trim().toLowerCase();
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) ? email : null;
};

const profileError = (message: string): string => {
  if (message.includes('profiles_email_key') || message.includes('duplicate key')) {
    return 'Ya existe un usuario con ese correo.';
  }
  if (message.includes('al menos un administrador')) {
    return 'Debe quedar al menos un administrador activo.';
  }
  return `No se pudo guardar el perfil: ${message}`;
};

const authError = (message: string | undefined): string => {
  const text = message ?? '';
  if (text.includes('already been registered') || text.includes('already registered')) {
    return 'Ese correo ya tiene una cuenta.';
  }
  if (text.includes('Unable to validate email')) return 'El correo no es válido.';
  if (text.includes('Password should be')) return 'La contraseña es demasiado débil.';
  if (text.includes('rate limit') || text.includes('Too many')) {
    return 'Demasiados intentos. Espera un minuto.';
  }
  return text ? `Supabase rechazó la cuenta: ${text}` : 'No se pudo crear la cuenta.';
};

const countOtherAdmins = async (
  admin: ReturnType<typeof createClient>,
  id: string,
): Promise<number> => {
  const { count } = await admin
    .from('profiles')
    .select('id', { count: 'exact', head: true })
    .eq('role', 'admin')
    .eq('active', true)
    .neq('id', id);
  return count ?? 0;
};

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Método no permitido.' }, 405);

  const url = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceKey) return json({ error: 'Falta configuración del proyecto.' }, 500);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'Sesión requerida.' }, 401);

  const { data: authData, error: tokenError } = await admin.auth.getUser(token);
  if (tokenError || !authData.user) return json({ error: 'Sesión inválida.' }, 401);

  const { data: me, error: meError } = await admin
    .from('profiles')
    .select('id,role,active')
    .eq('id', authData.user.id)
    .maybeSingle();

  if (meError) return json({ error: 'No se pudo verificar tu perfil.' }, 500);
  if (!me || !me.active) return json({ error: 'Tu cuenta no tiene acceso al panel.' }, 403);
  if (me.role !== 'admin') {
    return json({ error: 'Solo un administrador puede gestionar usuarios.' }, 403);
  }

  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return json({ error: 'Cuerpo inválido.' }, 400);
  }

  const action = String(body.action ?? '');
  if (action === 'create') return await createUser(admin, body);
  if (action === 'update') return await updateUser(admin, me.id, body);
  if (action === 'password') return await setPassword(admin, body);
  return json({ error: 'Acción desconocida.' }, 400);
});

/** Cliente con service_role: solo vive dentro de esta función. */
type Admin = ReturnType<typeof createClient>;

async function createUser(admin: Admin, body: Record<string, unknown>): Promise<Response> {
  const email = cleanEmail(body.email);
  const password = String(body.password ?? '');
  const name = String(body.name ?? '').trim();
  const role = String(body.role ?? 'mesero') as Role;

  if (!name || name.length < 2) return json({ error: 'Escribe el nombre completo.' }, 400);
  if (!email) return json({ error: 'El correo no es válido.' }, 400);
  if (password.length < 8) {
    return json({ error: 'La contraseña debe tener al menos 8 caracteres.' }, 400);
  }
  if (!ROLES.includes(role)) return json({ error: 'Rol desconocido.' }, 400);

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { name },
  });
  if (createError || !created.user) {
    return json({ error: authError(createError?.message) }, 400);
  }

  const { error: insertError } = await admin.from('profiles').insert({
    id: created.user.id,
    name,
    email,
    role,
    active: true,
  });

  if (insertError) {
    // Sin perfil la cuenta no sirve: se revierte para poder reintentar.
    await admin.auth.admin.deleteUser(created.user.id);
    return json({ error: profileError(insertError.message) }, 400);
  }

  return json({ profile: { id: created.user.id, name, email, role, active: true } }, 201);
}

async function updateUser(
  admin: Admin,
  meId: string,
  body: Record<string, unknown>,
): Promise<Response> {
  const id = String(body.id ?? '');
  if (!id) return json({ error: 'Falta el usuario.' }, 400);

  const patch: Record<string, unknown> = {};
  if (typeof body.name === 'string') {
    const name = body.name.trim();
    if (name.length < 2) return json({ error: 'Escribe el nombre completo.' }, 400);
    patch.name = name;
  }
  if (typeof body.role === 'string') {
    if (!ROLES.includes(body.role as Role)) return json({ error: 'Rol desconocido.' }, 400);
    patch.role = body.role;
  }
  if (typeof body.active === 'boolean') patch.active = body.active;

  if (!Object.keys(patch).length) return json({ error: 'Nada que actualizar.' }, 400);
  if (id === meId && (patch.active === false || (patch.role && patch.role !== 'admin'))) {
    return json({ error: 'No puedes quitarte tu propio acceso de administrador.' }, 400);
  }

  const { data: target, error: targetError } = await admin
    .from('profiles')
    .select('role,active')
    .eq('id', id)
    .maybeSingle();
  if (targetError) return json({ error: 'No se pudo leer el usuario.' }, 500);
  if (!target) return json({ error: 'El usuario ya no existe.' }, 404);

  const nextRole = (patch.role as Role | undefined) ?? target.role;
  const nextActive = (patch.active as boolean | undefined) ?? target.active;
  const losesAdmin = target.role === 'admin' && target.active && (nextRole !== 'admin' || !nextActive);

  if (losesAdmin && (await countOtherAdmins(admin, id)) === 0) {
    return json({ error: 'Debe quedar al menos un administrador activo.' }, 400);
  }

  const { data: updated, error: updateError } = await admin
    .from('profiles')
    .update(patch)
    .eq('id', id)
    .select('id,name,email,role,active')
    .single();

  if (updateError) return json({ error: profileError(updateError.message) }, 400);

  if (typeof patch.active === 'boolean') {
    // Bloquea o libera el inicio de sesión en Auth para que el cambio sea real.
    const { error: banError } = await admin.auth.admin.updateUserById(id, {
      ban_duration: patch.active ? 'none' : '876000h',
    });
    if (banError) {
      return json(
        {
          profile: updated,
          warning: 'Se guardó el perfil pero Auth no aplicó el bloqueo; revisa la cuenta a mano.',
        },
        200,
      );
    }
  }

  return json({ profile: updated });
}

async function setPassword(admin: Admin, body: Record<string, unknown>): Promise<Response> {
  const id = String(body.id ?? '');
  const password = String(body.password ?? '');
  if (!id) return json({ error: 'Falta el usuario.' }, 400);
  if (password.length < 8) {
    return json({ error: 'La contraseña debe tener al menos 8 caracteres.' }, 400);
  }

  const { error } = await admin.auth.admin.updateUserById(id, { password });
  if (error) return json({ error: `No se pudo cambiar la contraseña: ${error.message}` }, 400);

  return json({ ok: true });
}


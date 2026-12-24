import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return reply({ ok: false, code: 'method_not_allowed' }, 405);
  }

  try {
    const url = Deno.env.get('SUPABASE_URL');
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !serviceRoleKey) {
      return reply({ ok: false, code: 'server_not_configured' }, 500);
    }

    const authorization = request.headers.get('Authorization') ?? '';
    const token = authorization.replace(/^Bearer\s+/i, '');
    if (!token) {
      return reply({ ok: false, code: 'not_signed_in' }, 401);
    }

    // This client is server-only. The publishable key is never needed here,
    // and the service-role value is read from Edge Function secrets.
    const admin = createClient(url, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const {
      data: { user: caller },
      error: callerError,
    } = await admin.auth.getUser(token);
    if (callerError || !caller) {
      return reply({ ok: false, code: 'not_signed_in' }, 401);
    }

    const { data: roleRow, error: roleLookupError } = await admin
      .from('account_roles')
      .select('role')
      .eq('user_id', caller.id)
      .maybeSingle();
    if (roleLookupError) {
      return reply({ ok: false, code: 'role_lookup_failed' }, 500);
    }
    if (roleRow?.role !== 'admin') {
      return reply({ ok: false, code: 'not_admin' }, 403);
    }

    const body = (await request.json().catch(() => ({}))) ?? {};
    const email = typeof body.email === 'string'
      ? body.email.trim().toLowerCase()
      : '';
    const password = typeof body.password === 'string' ? body.password : '';
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return reply({ ok: false, code: 'invalid_email' }, 400);
    }
    if (password.length < 6 || password.length > 128) {
      return reply({ ok: false, code: 'weak_password' }, 400);
    }

    // The role is fixed on the server. A client-supplied role is ignored.
    const { data: created, error: createError } = await admin.auth.admin
      .createUser({
        email,
        password,
        email_confirm: true,
        app_metadata: {
          provider: 'email',
          providers: ['email'],
          role: 'secondary',
        },
      });
    if (createError || !created.user) {
      const message = createError?.message.toLowerCase() ?? '';
      const code = createError?.code?.toLowerCase() ?? '';
      if (
        code === 'email_exists' ||
        message.includes('already') ||
        message.includes('registered')
      ) {
        return reply({ ok: false, code: 'email_exists' }, 409);
      }
      if (code === 'weak_password' || message.includes('password')) {
        return reply({ ok: false, code: 'weak_password' }, 400);
      }
      return reply({ ok: false, code: 'unexpected' }, 500);
    }

    const { error: insertRoleError } = await admin
      .from('account_roles')
      .insert({ user_id: created.user.id, role: 'secondary' });
    if (insertRoleError) {
      // Do not leave an Auth user without an explicit role (which would be
      // unusable or confusing). Best-effort cleanup; the original error is
      // still returned without exposing internals to the caller.
      await admin.auth.admin.deleteUser(created.user.id);
      return reply({ ok: false, code: 'role_create_failed' }, 500);
    }

    return reply({
      ok: true,
      user: { id: created.user.id, email: created.user.email, role: 'secondary' },
    }, 201);
  } catch (_) {
    return reply({ ok: false, code: 'unexpected' }, 500);
  }
});

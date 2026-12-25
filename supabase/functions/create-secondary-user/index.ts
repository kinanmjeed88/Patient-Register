// Pin npm rather than JSR: this deployment cannot fetch JSR manifests.
import { createClient } from 'npm:@supabase/supabase-js@2.121.0';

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

function readServiceRoleKey() {
  // New Supabase projects expose named secret keys as JSON. Prefer that
  // variable, while retaining compatibility with older projects.
  const secretKeys = Deno.env.get('SUPABASE_SECRET_KEYS');
  if (secretKeys) {
    try {
      const parsed = JSON.parse(secretKeys) as Record<string, unknown>;
      const key = parsed.default;
      if (typeof key === 'string' && key.length > 0) return key;
    } catch {
      // Fall through to the legacy variable if the JSON is unavailable.
    }
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
}

function isNewApiKey(key: string) {
  return key.startsWith('sb_secret_') || key.startsWith('sb_publishable_');
}

function createAdminClient(url: string, serviceRoleKey: string) {
  // supabase-js can fall back to sending the API key as a Bearer token.
  // sb_secret/sb_publishable keys are not JWTs and must only be sent in
  // `apikey`. Remove only that fallback; preserve a caller's user JWT.
  const secureFetch: typeof fetch = (input, init) => {
    const headers = new Headers(
      init?.headers ?? (input instanceof Request ? input.headers : undefined),
    );
    if (
      isNewApiKey(serviceRoleKey) &&
      headers.get('Authorization') === `Bearer ${serviceRoleKey}`
    ) {
      headers.delete('Authorization');
    }
    return fetch(input, { ...init, headers });
  };

  return createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: secureFetch },
  });
}

type PermissionKey =
  | 'can_edit_patients'
  | 'can_delete_patients'
  | 'can_manage_appointments';
type PermissionValues = Record<PermissionKey, boolean>;
type PermissionsParse =
  | { ok: true; value: PermissionValues }
  | { ok: false };

const permissionKeys: PermissionKey[] = [
  'can_edit_patients',
  'can_delete_patients',
  'can_manage_appointments',
];

function defaultPermissions(): PermissionValues {
  // User-confirmed creation default: edit patients only. The client can still
  // explicitly send all three values as false for a baseline-only account.
  return {
    can_edit_patients: true,
    can_delete_patients: false,
    can_manage_appointments: false,
  };
}

function parsePermissions(
  value: unknown,
  required: boolean,
): PermissionsParse {
  if (value === undefined && !required) {
    return { ok: true, value: defaultPermissions() };
  }
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return { ok: false };
  }
  const input = value as Record<string, unknown>;
  const result = {} as PermissionValues;
  for (const key of permissionKeys) {
    const permission = input[key];
    if (typeof permission !== 'boolean') return { ok: false };
    result[key] = permission;
  }
  return { ok: true, value: result };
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
    const serviceRoleKey = readServiceRoleKey();
    if (!url || !serviceRoleKey) {
      return reply({ ok: false, code: 'server_not_configured' }, 500);
    }

    const authorization = request.headers.get('Authorization') ?? '';
    const token = authorization.replace(/^Bearer\s+/i, '');
    if (!token) {
      return reply({ ok: false, code: 'not_signed_in' }, 401);
    }

    // This client is server-only. The publishable key is never needed here;
    // secureFetch keeps new secret keys out of the Authorization header.
    const admin = createAdminClient(url, serviceRoleKey);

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

    const parsedBody: unknown = await request.json().catch(() => ({}));
    const body = parsedBody !== null &&
        typeof parsedBody === 'object' &&
        !Array.isArray(parsedBody)
      ? parsedBody as Record<string, unknown>
      : {};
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
    const permissions = parsePermissions(body.permissions, false);
    if (!permissions.ok) {
      return reply({ ok: false, code: 'invalid_permissions' }, 400);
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
      .insert({
        user_id: created.user.id,
        role: 'secondary',
        ...permissions.value,
      });
    if (insertRoleError) {
      // Do not leave an Auth user without an explicit role (which would be
      // unusable or confusing). Best-effort cleanup; the original error is
      // still returned without exposing internals to the caller.
      await admin.auth.admin.deleteUser(created.user.id);
      return reply({ ok: false, code: 'role_create_failed' }, 500);
    }

    return reply({
      ok: true,
      user: {
        id: created.user.id,
        email: created.user.email,
        role: 'secondary',
        permissions: permissions.value,
      },
    }, 201);
  } catch (_) {
    return reply({ ok: false, code: 'unexpected' }, 500);
  }
});

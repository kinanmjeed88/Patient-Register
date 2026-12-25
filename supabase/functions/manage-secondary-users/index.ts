import {
  createClient,
  type SupabaseClient,
} from "npm:@supabase/supabase-js@2.121.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type Database = {
  public: {
    Tables: {
      account_roles: {
        Row: {
          user_id: string;
          role: string;
          created_at: string;
          updated_at: string;
          can_edit_patients: boolean;
          can_delete_patients: boolean;
          can_manage_appointments: boolean;
        };
        Insert: {
          user_id: string;
          role: string;
          created_at?: string;
          updated_at?: string;
          can_edit_patients?: boolean;
          can_delete_patients?: boolean;
          can_manage_appointments?: boolean;
        };
        Update: {
          user_id?: string;
          role?: string;
          created_at?: string;
          updated_at?: string;
          can_edit_patients?: boolean;
          can_delete_patients?: boolean;
          can_manage_appointments?: boolean;
        };
        Relationships: [];
      };
    };
    Views: Record<string, never>;
    Functions: Record<string, never>;
  };
};

type AdminClient = SupabaseClient<Database>;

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

function permissionsFromRow(row: unknown): PermissionValues {
  const input = row !== null && typeof row === 'object'
    ? row as Record<string, unknown>
    : {};
  return {
    can_edit_patients: input.can_edit_patients === true,
    can_delete_patients: input.can_delete_patients === true,
    can_manage_appointments: input.can_manage_appointments === true,
  };
}

function parsePermissions(
  value: unknown,
  required: boolean,
): PermissionsParse {
  if (value === undefined && !required) {
    return {
      ok: true,
      value: permissionsFromRow(null),
    };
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

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function readServiceRoleKey() {
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (secretKeys) {
    try {
      const parsed = JSON.parse(secretKeys) as Record<string, unknown>;
      const key = parsed.default;
      if (typeof key === "string" && key.length > 0) return key;
    } catch {
      // Fall through to the legacy variable if the JSON is unavailable.
    }
  }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
}

function isNewApiKey(key: string) {
  return key.startsWith("sb_secret_") || key.startsWith("sb_publishable_");
}

function createAdminClient(
  url: string,
  serviceRoleKey: string,
): AdminClient {
  // Never send an sb_secret/sb_publishable key as a Bearer token. Preserve
  // the signed-in user's JWT when Auth needs to verify the caller.
  const secureFetch: typeof fetch = (input, init) => {
    const headers = new Headers(
      init?.headers ?? (input instanceof Request ? input.headers : undefined),
    );
    if (
      isNewApiKey(serviceRoleKey) &&
      headers.get("Authorization") === `Bearer ${serviceRoleKey}`
    ) {
      headers.delete("Authorization");
    }
    return fetch(input, { ...init, headers });
  };

  return createClient<Database>(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: secureFetch },
  });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
      value,
    );
}

function isUserNotFound(error: { code?: string; message: string }) {
  return error.code === "user_not_found" ||
    error.message.toLowerCase().includes("user not found") ||
    error.message.toLowerCase().includes("user_not_found");
}

function isValidPassword(value: unknown): value is string {
  return typeof value === "string" && value.length >= 6 && value.length <= 128;
}

async function getRole(admin: AdminClient, userId: string) {
  const { data, error } = await admin
    .from("account_roles")
    .select("role")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) return { error: true as const, role: null };
  const row = data as { role?: unknown } | null;
  return {
    error: false as const,
    role: typeof row?.role === "string" ? row.role : null,
  };
}

async function getPermissions(admin: AdminClient, userId: string) {
  const { data, error } = await admin
    .from("account_roles")
    .select(
      "can_edit_patients, can_delete_patients, can_manage_appointments",
    )
    .eq("user_id", userId)
    .maybeSingle();
  if (error) return { error: true as const, permissions: null };
  return {
    error: false as const,
    permissions: data ? permissionsFromRow(data) : null,
  };
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return reply({ ok: false, code: "method_not_allowed" }, 405);
  }

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = readServiceRoleKey();
    if (!url || !serviceRoleKey) {
      return reply({ ok: false, code: "server_not_configured" }, 500);
    }

    const authorization = request.headers.get("Authorization") ?? "";
    const token = authorization.replace(/^Bearer\s+/i, "");
    if (!token) {
      return reply({ ok: false, code: "not_signed_in" }, 401);
    }

    const admin = createAdminClient(url, serviceRoleKey);
    const {
      data: { user: caller },
      error: callerError,
    } = await admin.auth.getUser(token);
    if (callerError || !caller) {
      return reply({ ok: false, code: "not_signed_in" }, 401);
    }

    const callerRole = await getRole(admin, caller.id);
    if (callerRole.error) {
      return reply({ ok: false, code: "role_lookup_failed" }, 500);
    }
    if (callerRole.role !== "admin") {
      return reply({ ok: false, code: "not_admin" }, 403);
    }

    const parsedBody: unknown = await request.json().catch(() => ({}));
    const body = parsedBody && typeof parsedBody === "object" &&
        !Array.isArray(parsedBody)
      ? parsedBody as Record<string, unknown>
      : {};
    const action = typeof body.action === "string" ? body.action : "list";
    if (
      !["list", "update_password", "update_permissions", "delete"].includes(
        action,
      )
    ) {
      return reply({ ok: false, code: "invalid_action" }, 400);
    }

    if (action === "list") {
      const { data: roleRows, error: rolesError } = await admin
        .from("account_roles")
        .select(
          "user_id, can_edit_patients, can_delete_patients, can_manage_appointments",
        )
        .eq("role", "secondary");
      if (rolesError) {
        return reply({ ok: false, code: "list_failed" }, 500);
      }

      const ids = (roleRows ?? [])
        .map((row) => row.user_id)
        .filter((id): id is string => typeof id === "string");
      const accounts: Array<{
        id: string;
        email: string;
        created_at: string;
        permissions: PermissionValues;
      }> = [];

      // Auth.users is private to PostgREST. Read each secondary ID through
      // the server-only Admin API and return only safe account fields.
      for (const id of ids) {
        const roleRow = (roleRows ?? []).find((row) => row.user_id === id);
        const { data, error } = await admin.auth.admin.getUserById(id);
        if (error) {
          if (isUserNotFound(error)) continue;
          return reply({ ok: false, code: "list_failed" }, 500);
        }
        const user = data.user;
        if (!user) continue;
        accounts.push({
          id: user.id,
          email: user.email ?? "",
          created_at: user.created_at,
          permissions: permissionsFromRow(roleRow),
        });
      }
      return reply({ ok: true, accounts });
    }

    const targetId = body.userId;
    if (!isUuid(targetId)) {
      return reply({ ok: false, code: "invalid_user_id" }, 400);
    }
    if (action === "update_password" && !isValidPassword(body.password)) {
      return reply({ ok: false, code: "weak_password" }, 400);
    }
    let permissionsUpdate: PermissionValues | null = null;
    if (action === "update_permissions") {
      const parsedPermissions = parsePermissions(body.permissions, true);
      if (!parsedPermissions.ok) {
        return reply({ ok: false, code: "invalid_permissions" }, 400);
      }
      permissionsUpdate = parsedPermissions.value;
    }

    const targetRole = await getRole(admin, targetId);
    if (targetRole.error) {
      return reply({ ok: false, code: "account_lookup_failed" }, 500);
    }
    // Never allow an admin to reset or delete another admin through this
    // endpoint. Only rows explicitly marked secondary are manageable.
    if (targetRole.role !== "secondary" || targetId === caller.id) {
      return reply({ ok: false, code: "account_not_found" }, 404);
    }

    if (action === "update_password") {
      const { error: updateError } = await admin.auth.admin.updateUserById(
        targetId,
        { password: body.password as string },
      );
      if (updateError) {
        const message = updateError.message.toLowerCase();
        const code = updateError.code?.toLowerCase() ?? "";
        if (code === "weak_password" || message.includes("password")) {
          return reply({ ok: false, code: "weak_password" }, 400);
        }
        return reply({ ok: false, code: "account_update_failed" }, 500);
      }
      return reply({ ok: true });
    }

    if (action === "update_permissions") {
      if (permissionsUpdate === null) {
        return reply({ ok: false, code: "invalid_permissions" }, 400);
      }
      const currentPermissions = await getPermissions(admin, targetId);
      if (
        currentPermissions.error ||
        currentPermissions.permissions === null
      ) {
        return reply({ ok: false, code: "account_not_found" }, 404);
      }
      const { error: permissionsError } = await admin
        .from("account_roles")
        .update({
          ...permissionsUpdate,
          updated_at: new Date().toISOString(),
        })
        .eq("user_id", targetId)
        .eq("role", "secondary");
      if (permissionsError) {
        return reply({ ok: false, code: "permissions_update_failed" }, 500);
      }
      return reply({ ok: true, permissions: permissionsUpdate });
    }

    // Preserve the grants while removing the private role. If Auth deletion
    // fails, restore the same role and permissions; never silently revoke a
    // secondary account's grants or leave an orphaned role authorizing a JWT.
    const targetPermissions = await getPermissions(admin, targetId);
    const restoredPermissions = targetPermissions.permissions;
    if (targetPermissions.error || restoredPermissions === null) {
      return reply({ ok: false, code: "account_not_found" }, 404);
    }
    const { error: roleDeleteError } = await admin
      .from("account_roles")
      .delete()
      .eq("user_id", targetId)
      .eq("role", "secondary");
    if (roleDeleteError) {
      return reply({ ok: false, code: "role_cleanup_failed" }, 500);
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(targetId);
    if (deleteError) {
      if (isUserNotFound(deleteError)) {
        // The role is already gone, so an orphaned Auth-less row is cleaned up.
        return reply({ ok: false, code: "account_not_found" }, 404);
      }
      const { error: restoreError } = await admin
        .from("account_roles")
        .insert({
          user_id: targetId,
          role: "secondary",
          ...restoredPermissions,
        });
      if (restoreError) {
        // Missing role fails closed for clinic data; do not expose details.
        return reply({ ok: false, code: "role_cleanup_failed" }, 500);
      }
      return reply({ ok: false, code: "account_delete_failed" }, 500);
    }
    return reply({ ok: true });
  } catch (_) {
    return reply({ ok: false, code: "unexpected" }, 500);
  }
});

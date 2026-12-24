-- 0008: account roles and create-only secondary access (2026-12-24)
--
-- The role is kept in a private table rather than user_metadata: users cannot
-- edit user_metadata to grant themselves admin. Existing auth users are
-- backfilled as admins once; subsequent secondary users are created only by
-- the admin-only create-secondary-user Edge Function.

create table if not exists public.account_roles (
  user_id uuid primary key,
  role text not null check (role in ('admin', 'secondary')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.account_roles enable row level security;
revoke all on public.account_roles from anon, authenticated, public;

-- PostgREST exposes these two GUCs through auth.uid()/auth.jwt(). Reading them
-- directly also keeps the migration usable on plain local Postgres, where the
-- Supabase auth schema is not installed.
create or replace function public.current_user_id()
returns uuid
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), '')::uuid,
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
  )
$$;

create or replace function public.current_account_role()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select ar.role
  from public.account_roles ar
  where ar.user_id = public.current_user_id()
  limit 1
$$;

revoke all on function public.current_user_id() from public, anon, authenticated;
revoke all on function public.current_account_role() from public, anon;
grant execute on function public.current_account_role() to authenticated;

-- One-time backfill. Dynamic SQL keeps plain local Postgres (which has no
-- auth.users table) compatible with the migration.
do $$
begin
  if exists (
    select 1 from pg_catalog.pg_tables
    where schemaname = 'auth' and tablename = 'users'
  ) then
    execute $backfill$
      insert into public.account_roles (user_id, role)
      select id, 'admin' from auth.users
      on conflict (user_id) do nothing
    $backfill$;
  end if;
end $$;

-- The service role is used only by the server-side Edge Function. Keep this
-- grant conditional so the same file can run on plain local Postgres.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant all on public.account_roles to service_role';
  end if;
end $$;

-- Replace the previous permissive policies. In particular, no policy is left
-- with USING (true) / WITH CHECK (true) for the secondary role.
do $$
declare
  t text;
  p record;
begin
  foreach t in array array[
    'patients', 'appointments', 'medical_records', 'prescriptions',
    'patient_vitals', 'suggestions'
  ] loop
    for p in
      select policyname from pg_policies
      where schemaname = 'public' and tablename = t
    loop
      execute format('drop policy %I on public.%I', p.policyname, t);
    end loop;
  end loop;
end $$;

-- Both known roles can read clinic data. Unknown/missing roles can read none.
do $$
declare
  t text;
begin
  foreach t in array array[
    'patients', 'appointments', 'medical_records', 'prescriptions',
    'patient_vitals', 'suggestions'
  ] loop
    execute format(
      'create policy %I on public.%I for select to authenticated using (public.current_account_role() in (''admin'', ''secondary''))',
      t || '_select', t
    );
    execute format(
      'create policy %I on public.%I for update to authenticated using (public.current_account_role() = ''admin'') with check (public.current_account_role() = ''admin'')',
      t || '_update', t
    );
    execute format(
      'create policy %I on public.%I for delete to authenticated using (public.current_account_role() = ''admin'')',
      t || '_delete', t
    );
  end loop;

  -- Secondary can create only these three entity types. The row trigger below
  -- additionally restricts which columns/values it may supply.
  foreach t in array array['patients', 'appointments', 'patient_vitals'] loop
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.current_account_role() in (''admin'', ''secondary''))',
      t || '_insert', t
    );
  end loop;

  foreach t in array array['medical_records', 'prescriptions', 'suggestions'] loop
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.current_account_role() = ''admin'')',
      t || '_insert', t
    );
  end loop;
end $$;

-- Keep the existing table privileges for admin, while RLS and the trigger
-- enforce the per-user role. Never grant TRUNCATE to application users.
grant select, insert, update, delete on public.patients, public.appointments,
  public.medical_records, public.prescriptions, public.patient_vitals,
  public.suggestions to authenticated;
revoke truncate on public.patients, public.appointments, public.medical_records,
  public.prescriptions, public.patient_vitals, public.suggestions
  from authenticated;

-- Defense in depth for direct PostgREST calls and for column-level writes that
-- RLS alone cannot express. Superusers/service_role are internal maintenance
-- paths (seed, migrations, and the Edge Function), not end users.
create or replace function public.guard_account_permissions()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_role text := public.current_account_role();
begin
  if current_user in ('postgres', 'service_role')
     or exists (
       select 1 from pg_roles
       where rolname = current_user and rolsuper
     ) then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if v_role = 'admin' then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if v_role is distinct from 'secondary' or tg_op <> 'INSERT' then
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  if tg_table_name = 'patients' then
    -- Only full_name, age (date_of_birth), phone and address are client-writable
    -- for a new patient. Legacy clinical/status fields stay at their defaults.
    if new.gender is not null
       or new.disease_type is not null
       or new.diagnosis_date is not null
       or new.illness_duration is not null
       or new.notes is not null
       or new.is_active is distinct from true
       or new.first_visit_date is not null
       or new.last_visit_date is not null then
      raise exception 'account_permission_denied' using errcode = '42501';
    end if;
  elsif tg_table_name = 'appointments' then
    -- A secondary booking starts as scheduled and cannot acknowledge reminders.
    if new.status is distinct from 'scheduled'
       or new.reminder_acknowledged is distinct from false then
      raise exception 'account_permission_denied' using errcode = '42501';
    end if;
  elsif tg_table_name = 'patient_vitals' then
    -- BP/PR/SpO2/temperature are explicitly allowed for a new measurement.
    -- UPDATE and DELETE were already rejected above.
    null;
  else
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  return new;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array[
    'patients', 'appointments', 'medical_records', 'prescriptions',
    'patient_vitals', 'suggestions'
  ] loop
    execute format('drop trigger if exists trg_account_permissions on public.%I', t);
    execute format(
      'create trigger trg_account_permissions before insert or update or delete on public.%I for each row execute function public.guard_account_permissions()',
      t
    );
  end loop;
end $$;

-- 0009: independent permissions for secondary accounts (2026-12-24)
--
-- 0008 is already applied on the live project. Keep it immutable and add the
-- new grants in a forward migration. The three permissions are independent:
--   can_edit_patients       -> UPDATE public.patients
--   can_delete_patients     -> DELETE public.patients
--   can_manage_appointments -> all appointment mutations
-- The existing secondary baseline (read + create patients/appointments/vitals)
-- is intentionally preserved. Existing rows receive false defaults; the
-- create-secondary-user function explicitly supplies the user-confirmed new-
-- account default (edit patients = true, the other two = false). No permission
-- is stored in user_metadata.

alter table public.account_roles
  add column if not exists can_edit_patients boolean not null default false,
  add column if not exists can_delete_patients boolean not null default false,
  add column if not exists can_manage_appointments boolean not null default false;

-- The table remains private. This RPC returns only the caller's own safe
-- permission fields and never accepts a user id from the client.
create or replace function public.current_account_permissions()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (
      select jsonb_build_object(
        'role', ar.role,
        'can_edit_patients', case
          when ar.role = 'admin' then true
          else ar.can_edit_patients
        end,
        'can_delete_patients', case
          when ar.role = 'admin' then true
          else ar.can_delete_patients
        end,
        'can_manage_appointments', case
          when ar.role = 'admin' then true
          else ar.can_manage_appointments
        end
      )
      from public.account_roles ar
      where ar.user_id = public.current_user_id()
      limit 1
    ),
    '{}'::jsonb
  )
$$;

-- A single boolean predicate keeps RLS policies and the row trigger in sync.
-- Unknown roles, unknown permission names, and missing rows all return false.
create or replace function public.has_account_permission(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (
      select case
        when ar.role = 'admin' then true
        when ar.role = 'secondary' then case p_permission
          when 'edit_patients' then ar.can_edit_patients
          when 'delete_patients' then ar.can_delete_patients
          when 'manage_appointments' then ar.can_manage_appointments
          else false
        end
        else false
      end
      from public.account_roles ar
      where ar.user_id = public.current_user_id()
      limit 1
    ),
    false
  )
$$;

revoke all on function public.current_account_permissions() from public, anon, authenticated;
revoke all on function public.has_account_permission(text) from public, anon, authenticated;
grant execute on function public.current_account_permissions() to authenticated;
grant execute on function public.has_account_permission(text) to authenticated;
revoke all on public.account_roles from anon, authenticated, public;

-- Recreate only the policies affected by the new grants. The other clinic
-- tables retain the admin-only policies installed by 0008.
drop policy if exists patients_select on public.patients;
create policy patients_select on public.patients for select to authenticated
using (public.current_account_role() in ('admin', 'secondary'));
drop policy if exists patients_insert on public.patients;
create policy patients_insert on public.patients for insert to authenticated
with check (public.current_account_role() in ('admin', 'secondary'));
drop policy if exists patients_update on public.patients;
create policy patients_update on public.patients for update to authenticated
using (public.has_account_permission('edit_patients'))
with check (public.has_account_permission('edit_patients'));
drop policy if exists patients_delete on public.patients;
create policy patients_delete on public.patients for delete to authenticated
using (public.has_account_permission('delete_patients'));

drop policy if exists appointments_select on public.appointments;
create policy appointments_select on public.appointments for select to authenticated
using (public.current_account_role() in ('admin', 'secondary'));
drop policy if exists appointments_insert on public.appointments;
create policy appointments_insert on public.appointments for insert to authenticated
with check (public.current_account_role() in ('admin', 'secondary'));
drop policy if exists appointments_update on public.appointments;
create policy appointments_update on public.appointments for update to authenticated
using (public.has_account_permission('manage_appointments'))
with check (public.has_account_permission('manage_appointments'));
drop policy if exists appointments_delete on public.appointments;
create policy appointments_delete on public.appointments for delete to authenticated
using (public.has_account_permission('manage_appointments'));

-- Defense in depth for direct PostgREST calls. RLS alone cannot express the
-- column restrictions for a secondary insert or immutable system fields.
create or replace function public.guard_account_permissions()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_role text := public.current_account_role();
  v_manage_appointments boolean := public.has_account_permission('manage_appointments');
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

  if v_role is distinct from 'secondary' then
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  if tg_op = 'UPDATE' then
    if tg_table_name = 'patients'
       and public.has_account_permission('edit_patients') then
      -- Editing a patient does not grant changing identity, system visit
      -- dates, or the separately controlled active/disabled state.
      if new.id is distinct from old.id
         or new.created_at is distinct from old.created_at
         or new.first_visit_date is distinct from old.first_visit_date
         or new.last_visit_date is distinct from old.last_visit_date
         or new.is_active is distinct from old.is_active then
        raise exception 'account_permission_denied' using errcode = '42501';
      end if;
      return new;
    elsif tg_table_name = 'appointments' and v_manage_appointments then
      if new.id is distinct from old.id
         or new.created_at is distinct from old.created_at then
        raise exception 'account_permission_denied' using errcode = '42501';
      end if;
      -- For a granted secondary account guard_appointment is bypassed below;
      -- structural FK/CHECK/exclusion constraints still apply. Other roles
      -- retain patient immutability, closed-appointment and transition checks.
      return new;
    end if;
    raise exception 'account_permission_denied' using errcode = '42501';
  elsif tg_op = 'DELETE' then
    if tg_table_name = 'patients'
       and public.has_account_permission('delete_patients') then
      return old;
    elsif tg_table_name = 'appointments' and v_manage_appointments then
      return old;
    end if;
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  -- INSERT: retain the original create-only restrictions unless the relevant
  -- full-appointments grant explicitly relaxes appointment field restrictions.
  if tg_table_name = 'patients' then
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
    if not v_manage_appointments and (
      new.status is distinct from 'scheduled'
      or new.reminder_acknowledged is distinct from false
    ) then
      raise exception 'account_permission_denied' using errcode = '42501';
    end if;
  elsif tg_table_name = 'patient_vitals' then
    -- The existing insert-only vitals path remains unchanged.
    null;
  else
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  return new;
end $$;

-- The user explicitly chose unrestricted appointment business rules for a
-- secondary account only when the full-appointments grant is enabled. Keep the
-- original guard for admins and for secondary accounts without that grant.
-- FK, CHECK and exclusion constraints are database structure and are not
-- bypassed here.
create or replace function public.guard_appointment()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user = 'authenticated'
     and public.current_account_role() = 'secondary'
     and public.has_account_permission('manage_appointments') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.appointment_time < now() - interval '5 minutes' then
      raise exception 'appointment_in_past' using errcode = 'P0001';
    end if;
    if new.status not in ('scheduled','confirmed') then
      raise exception 'invalid_initial_status' using errcode = 'P0001';
    end if;
  else
    if new.patient_id <> old.patient_id then
      raise exception 'patient_change_not_allowed' using errcode = 'P0001';
    end if;
    if new.status <> old.status and not (
         (old.status = 'scheduled' and new.status in ('confirmed','completed','cancelled','no_show'))
      or (old.status = 'confirmed' and new.status in ('completed','cancelled','no_show'))
    ) then
      raise exception 'invalid_status_transition' using errcode = 'P0001';
    end if;
    if new.appointment_time <> old.appointment_time or new.ends_at <> old.ends_at then
      if old.status in ('completed','cancelled','no_show') then
        raise exception 'appointment_closed' using errcode = 'P0001';
      end if;
      if new.appointment_time < now() - interval '5 minutes' then
        raise exception 'appointment_in_past' using errcode = 'P0001';
      end if;
      new.reminder_acknowledged := false;
    end if;
  end if;
  return new;
end $$;

-- 0008 installs these triggers. Recreate them by name so this forward
-- migration also works if an installation is repairing a missing trigger;
-- CREATE OR REPLACE above updates the function used by existing triggers.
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

  execute 'drop trigger if exists trg_appointments_guard on public.appointments';
  execute 'create trigger trg_appointments_guard before insert or update on public.appointments for each row execute function public.guard_appointment()';
end $$;

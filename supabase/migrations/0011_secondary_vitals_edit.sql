-- 0011: include vitals updates in the patient-edit permission (2026-12-24)
--
-- 0009 and 0010 are already applied on the live project; keep them immutable.
-- For a secondary account, can_edit_patients now also authorizes UPDATE of an
-- existing public.patient_vitals row. The original baseline still allows the
-- first INSERT without that grant. DELETE remains admin-only, and the row's
-- id/patient_id cannot be changed by a secondary account.

-- The update policy must allow both sides of an upsert/update: the existing
-- row (USING) and the resulting row (WITH CHECK). Administrators retain full
-- access; a secondary account needs the patient-edit grant.
drop policy if exists patient_vitals_update on public.patient_vitals;
create policy patient_vitals_update on public.patient_vitals
  for update to authenticated
using (
    public.current_account_role() = 'admin'
    or public.has_account_permission('edit_patients')
  )
with check (
    public.current_account_role() = 'admin'
    or public.has_account_permission('edit_patients')
  );

-- Keep the existing defense-in-depth trigger behavior for every table, and add
-- only the vitals UPDATE branch. In particular, do not weaken patient identity,
-- appointment, delete, or secondary INSERT restrictions.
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
    elsif tg_table_name = 'patient_vitals'
          and public.has_account_permission('edit_patients') then
      -- Vital values and measured_at may change, but the measurement cannot be
      -- moved to another patient or given a different row identity.
      if new.id is distinct from old.id
         or new.patient_id is distinct from old.patient_id then
        raise exception 'account_permission_denied' using errcode = '42501';
      end if;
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
    -- The original secondary baseline still permits the first measurement.
    null;
  else
    raise exception 'account_permission_denied' using errcode = '42501';
  end if;

  return new;
end $$;

-- Reattach the trigger explicitly so a repair installation gets the same
-- defense-in-depth boundary even if the trigger was missing.
drop trigger if exists trg_account_permissions on public.patient_vitals;
create trigger trg_account_permissions
  before insert or update or delete on public.patient_vitals
  for each row execute function public.guard_account_permissions();

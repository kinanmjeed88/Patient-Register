-- Independent secondary-account permission checks.
-- Run as a SUPERUSER after migrations 0001 through 0011. The whole script is
-- rolled back: it does not keep test accounts, patients, or appointments.
--
-- This is intentionally a SQL integration test, not a mocked RLS test. It
-- exercises the actual authenticated role, RLS policies, and row triggers.

begin;

truncate table public.prescriptions, public.medical_records,
  public.appointments, public.patient_vitals, public.patients;

-- Fixed IDs make each assertion independent of seed data. The transaction
-- rollback restores any rows with these IDs if this script is rerun.
delete from public.account_roles where user_id in (
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222'
);
insert into public.account_roles
  (user_id, role, can_edit_patients, can_delete_patients,
   can_manage_appointments)
values
  ('11111111-1111-4111-8111-111111111111', 'admin', false, false, false),
  ('22222222-2222-4222-8222-222222222222', 'secondary', false, false, false);

insert into public.patients (id, full_name, phone, address) values
  ('33333333-3333-4333-8333-333333333333', 'Edit Target', '+9647700000001', 'original'),
  ('44444444-4444-4444-8444-444444444444', 'Delete Target', '+9647700000002', 'original'),
  ('55555555-5555-4555-8555-555555555555', 'Appointment Target', '+9647700000003', 'original');
insert into public.patient_vitals
  (patient_id, bp_sys, bp_dia, pr, spo2, temperature, measured_at)
values
  ('33333333-3333-4333-8333-333333333333',
   120, 80, 70, 98, 36.5, now());
insert into public.appointments
  (id, patient_id, appointment_time, ends_at, status, notes)
values
  ('66666666-6666-4666-8666-666666666666',
   '55555555-5555-4555-8555-555555555555',
   now() + interval '1 day', now() + interval '1 day 15 minutes',
   'scheduled', 'original');

select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

-- The private role table is not exposed, while the safe RPC returns only the
-- caller's own permissions.
do $$
declare
  v_permissions jsonb;
  v_count integer;
begin
  select public.current_account_permissions() into v_permissions;
  if (v_permissions ->> 'can_edit_patients') is distinct from 'false'
     or (v_permissions ->> 'can_delete_patients') is distinct from 'false'
     or (v_permissions ->> 'can_manage_appointments') is distinct from 'false' then
    raise exception 'FAIL: initial permission RPC values are not false';
  end if;

  begin
    select count(*) into v_count from public.account_roles;
    raise exception 'FAIL: authenticated can read account_roles';
  exception when insufficient_privilege then
    null;
  end;
end $$;

-- Without grants, RLS makes these writes affect zero rows. Check the stored
-- values rather than expecting PostgREST to return an error for every update.
update public.patients set address = 'denied'
where id = '33333333-3333-4333-8333-333333333333';
update public.appointments set notes = 'denied'
where id = '66666666-6666-4666-8666-666666666666';
delete from public.patients
where id = '44444444-4444-4444-8444-444444444444';
delete from public.appointments
where id = '66666666-6666-4666-8666-666666666666';
-- An existing vitals row is not editable without the patient-edit grant.
update public.patient_vitals set bp_sys = 121
where patient_id = '33333333-3333-4333-8333-333333333333';
-- The original baseline still permits a secondary account's first measurement.
insert into public.patient_vitals (patient_id, bp_sys)
values ('55555555-5555-4555-8555-555555555555', 118);

do $$
begin
  if (select bp_sys from public.patient_vitals
      where patient_id = '33333333-3333-4333-8333-333333333333') is distinct from 120 then
    raise exception 'FAIL: vitals updated without edit grant';
  end if;
  if not exists (select 1 from public.patient_vitals
                 where patient_id = '55555555-5555-4555-8555-555555555555'
                   and bp_sys = 118) then
    raise exception 'FAIL: secondary could not create a first vitals row';
  end if;
  if (select address from public.patients
      where id = '33333333-3333-4333-8333-333333333333') is distinct from 'original' then
    raise exception 'FAIL: patient updated without edit grant';
  end if;
  if (select notes from public.appointments
      where id = '66666666-6666-4666-8666-666666666666') is distinct from 'original' then
    raise exception 'FAIL: appointment updated without manage grant';
  end if;
  if not exists (select 1 from public.patients
                 where id = '44444444-4444-4444-8444-444444444444') then
    raise exception 'FAIL: patient deleted without delete grant';
  end if;
  if not exists (select 1 from public.appointments
                 where id = '66666666-6666-4666-8666-666666666666') then
    raise exception 'FAIL: appointment deleted without manage grant';
  end if;
end $$;

reset role;

-- Edit grant alone permits ordinary patient fields, but not the separately
-- controlled active state or identity/system fields.
update public.account_roles
set can_edit_patients = true
where user_id = '22222222-2222-4222-8222-222222222222';
select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

update public.patients set address = 'edited'
where id = '33333333-3333-4333-8333-333333333333';
-- The same edit grant now includes updating an existing vitals row.
update public.patient_vitals
set bp_sys = 121, pr = 72
where patient_id = '33333333-3333-4333-8333-333333333333';
do $$
begin
  if (select address from public.patients
      where id = '33333333-3333-4333-8333-333333333333') is distinct from 'edited' then
    raise exception 'FAIL: edit grant did not permit patient update';
  end if;
  if (select bp_sys from public.patient_vitals
      where patient_id = '33333333-3333-4333-8333-333333333333') is distinct from 121
     or (select pr from public.patient_vitals
      where patient_id = '33333333-3333-4333-8333-333333333333') is distinct from 72 then
    raise exception 'FAIL: edit grant did not permit vitals update';
  end if;

  begin
    update public.patients set is_active = false
    where id = '33333333-3333-4333-8333-333333333333';
    raise exception 'FAIL: edit grant changed is_active';
  exception when insufficient_privilege then
    null;
  end;

  delete from public.patients
  where id = '44444444-4444-4444-8444-444444444444';
  if not exists (select 1 from public.patients
                 where id = '44444444-4444-4444-8444-444444444444') then
    raise exception 'FAIL: edit grant also granted patient delete';
  end if;
end $$;

-- A granted update may change vital values, but cannot move the row to another
-- patient. RLS may reject it with zero rows or the trigger may raise 42501.
do $$
begin
  begin
    update public.patient_vitals
    set patient_id = '44444444-4444-4444-8444-444444444444'
    where patient_id = '33333333-3333-4333-8333-333333333333';
  exception when insufficient_privilege then
    null;
  end;
  if not exists (select 1 from public.patient_vitals
                 where patient_id = '33333333-3333-4333-8333-333333333333'
                   and bp_sys = 121) then
    raise exception 'FAIL: vitals row was moved to another patient';
  end if;
  if exists (select 1 from public.patient_vitals
             where patient_id = '44444444-4444-4444-8444-444444444444') then
    raise exception 'FAIL: vitals patient_id change was accepted';
  end if;
end $$;

reset role;

-- Delete grant alone permits deletion of an unrelated patient, not editing.
update public.account_roles
set can_edit_patients = false, can_delete_patients = true
where user_id = '22222222-2222-4222-8222-222222222222';
select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

delete from public.patients
where id = '44444444-4444-4444-8444-444444444444';
do $$
begin
  if exists (select 1 from public.patients
             where id = '44444444-4444-4444-8444-444444444444') then
    raise exception 'FAIL: delete grant did not permit patient delete';
  end if;

  update public.patients set address = 'denied again'
  where id = '33333333-3333-4333-8333-333333333333';
  if (select address from public.patients
      where id = '33333333-3333-4333-8333-333333333333') is distinct from 'edited' then
    raise exception 'FAIL: delete grant also granted patient edit';
  end if;
end $$;

reset role;

-- Full appointment grant covers notes, status, reminders, create, and delete.
-- The next assertions verify the user-confirmed removal of guard_appointment
-- for this granted secondary account only.
update public.account_roles
set can_delete_patients = false, can_manage_appointments = true
where user_id = '22222222-2222-4222-8222-222222222222';
select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

update public.appointments set notes = 'managed'
where id = '66666666-6666-4666-8666-666666666666';
update public.appointments set status = 'confirmed'
where id = '66666666-6666-4666-8666-666666666666';
update public.appointments set reminder_acknowledged = true
where id = '66666666-6666-4666-8666-666666666666';
insert into public.appointments
  (id, patient_id, appointment_time, ends_at, status)
values
  ('77777777-7777-4777-8777-777777777777',
   '55555555-5555-4555-8555-555555555555',
   now() + interval '2 days', now() + interval '2 days 15 minutes',
   'confirmed');

do $$
declare
  v_appointment public.appointments%rowtype;
begin
  select * into v_appointment from public.appointments
  where id = '66666666-6666-4666-8666-666666666666';
  if v_appointment.notes is distinct from 'managed'
     or v_appointment.status is distinct from 'confirmed'
     or v_appointment.reminder_acknowledged is distinct from true then
    raise exception 'FAIL: full appointment grant did not apply updates';
  end if;
  if not exists (select 1 from public.appointments
                 where id = '77777777-7777-4777-8777-777777777777'
                   and status = 'confirmed') then
    raise exception 'FAIL: full appointment grant did not permit confirmed create';
  end if;
end $$;

-- With the grant, guard_appointment no longer blocks past/nonstandard initial
-- rows, patient reassignment, invalid transitions, or closed/past time edits.
-- The table's FK, CHECK and exclusion constraints still apply independently.
insert into public.appointments
  (id, patient_id, appointment_time, ends_at, status)
values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
   '55555555-5555-4555-8555-555555555555',
   now() - interval '10 days', now() - interval '9 days 23 hours 45 minutes',
   'completed');
update public.appointments
set patient_id = '33333333-3333-4333-8333-333333333333',
    status = 'scheduled',
    appointment_time = now() - interval '3 days',
    ends_at = now() - interval '2 days 23 hours 45 minutes'
where id = '77777777-7777-4777-8777-777777777777';

do $$
begin
  if not exists (select 1 from public.appointments
                 where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
                   and status = 'completed'
                   and appointment_time < now()) then
    raise exception 'FAIL: granted secondary remained restricted by guard_appointment insert';
  end if;
  if not exists (select 1 from public.appointments
                 where id = '77777777-7777-4777-8777-777777777777'
                   and patient_id = '33333333-3333-4333-8333-333333333333'
                   and status = 'scheduled'
                   and appointment_time < now()) then
    raise exception 'FAIL: granted secondary could not reassign/reschedule/retransition';
  end if;
end $$;

delete from public.appointments
where id = '66666666-6666-4666-8666-666666666666';
do $$
begin
  if exists (select 1 from public.appointments
             where id = '66666666-6666-4666-8666-666666666666') then
    raise exception 'FAIL: full appointment grant did not permit delete';
  end if;
end $$;

reset role;

-- Without the appointment grant, creation returns to the original scheduled
-- default and a confirmed/forged initial status is rejected.
update public.account_roles
set can_manage_appointments = false
where user_id = '22222222-2222-4222-8222-222222222222';
select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

insert into public.appointments
  (id, patient_id, appointment_time, ends_at, status)
values
  ('88888888-8888-4888-8888-888888888888',
   '55555555-5555-4555-8555-555555555555',
   now() + interval '3 days', now() + interval '3 days 15 minutes',
   'scheduled');

do $$
declare
  v_past_rejected boolean := false;
  v_confirmed_rejected boolean := false;
begin
  begin
    insert into public.appointments
      (id, patient_id, appointment_time, ends_at, status)
    values
      ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
       '55555555-5555-4555-8555-555555555555',
       now() - interval '1 day', now() - interval '23 hours 45 minutes',
       'scheduled');
  exception when raise_exception then
    if sqlerrm = 'appointment_in_past' then
      v_past_rejected := true;
    else
      raise;
    end if;
  end;
  if not v_past_rejected then
    raise exception 'FAIL: secondary without manage grant bypassed past guard';
  end if;

  begin
    insert into public.appointments
      (id, patient_id, appointment_time, ends_at, status)
    values
      ('99999999-9999-4999-8999-999999999999',
       '55555555-5555-4555-8555-555555555555',
       now() + interval '4 days', now() + interval '4 days 15 minutes',
       'confirmed');
  exception
    when insufficient_privilege then
      v_confirmed_rejected := true;
    when raise_exception then
      if sqlerrm in ('account_permission_denied', 'invalid_initial_status') then
        v_confirmed_rejected := true;
      else
        raise;
      end if;
  end;
  if not v_confirmed_rejected then
    raise exception 'FAIL: secondary created a confirmed appointment without manage grant';
  end if;
end $$;

reset role;

-- Administrators retain their existing full access, including is_active.
select set_config(
  'request.jwt.claim.sub',
  '11111111-1111-4111-8111-111111111111',
  true
);
set local role authenticated;
update public.patients set is_active = false
where id = '33333333-3333-4333-8333-333333333333';
do $$
begin
  if (select is_active from public.patients
      where id = '33333333-3333-4333-8333-333333333333') is distinct from false then
    raise exception 'FAIL: administrator lost full patient access';
  end if;
end $$;

reset role;

do $$
begin
  raise notice 'ALL SECONDARY PERMISSION CHECKS PASSED';
end $$;

rollback;

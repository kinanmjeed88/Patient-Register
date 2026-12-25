-- RLS + guard checks for the clinic schema.
-- Run as a SUPERUSER (Supabase SQL Editor, or local psql as the DB owner).
-- Everything runs inside BEGIN ... ROLLBACK: no data is kept.
-- Prints "PASS: ..." per check and raises an exception on the first failure.
--
-- Checks (current account-role schema):
--   1) anon cannot read/write any table or call dashboard_stats
--   2) the authenticated admin fixture can insert/update/read all four tables
--   3) a secondary fixture cannot delete without its delete grant
--   4) overlapping scheduled appointments are rejected (23P01);
--      a cancelled appointment does not block its slot
--   5) booking in the past is rejected; invalid status transition rejected
--   6) first_visit_date / last_visit_date sync after two medical records
--   7) rx_number is 1 then 2 for the same patient and never changes
--   8) dashboard_stats returns the expected numbers on this test data

begin;

-- Clear the four tables for this transaction so the numeric assertions are
-- exact regardless of existing (seed) data; ROLLBACK restores everything.
truncate table public.prescriptions, public.medical_records,
  public.appointments, public.patient_vitals, public.patients;

-- 0008/0009/0010/0011 make authorization depend on account_roles. These fixed test
-- identities are rolled back with the rest of this script. The admin fixture
-- keeps the original admin-oriented assertions below meaningful.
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
select set_config(
  'request.jwt.claim.sub',
  '11111111-1111-4111-8111-111111111111',
  true
);

------------------------------------------------------------------
-- 1) anon: no read, no write, no dashboard_stats
------------------------------------------------------------------
set local role anon;

do $$
declare
  t text;
  v integer;
  anon_inserts text[] := array[
    'insert into public.patients (full_name, phone) values (''anon'', ''+9647700000090'')',
    'insert into public.appointments (patient_id, appointment_time, ends_at) values (gen_random_uuid(), now() + interval ''1 day'', now() + interval ''1 day 5 minutes'')',
    'insert into public.medical_records (patient_id, visit_date) values (gen_random_uuid(), now())',
    'insert into public.prescriptions (patient_id, medical_record_id, items) values (gen_random_uuid(), gen_random_uuid(), ''[{"drug_name":"x"}]''::jsonb)'
  ];
  stmt text;
begin
  foreach t in array array['patients','appointments','medical_records','prescriptions'] loop
    begin
      execute format('select count(*) from public.%I', t) into v;
      raise exception 'FAIL: anon can read %', t;
    exception when insufficient_privilege then
      raise notice 'PASS: anon cannot read %', t;
    end;

    begin
      execute format('update public.%I set updated_at = now()', t);
      raise exception 'FAIL: anon can update %', t;
    exception when insufficient_privilege then
      raise notice 'PASS: anon cannot update %', t;
    end;

    begin
      execute format('delete from public.%I', t);
      raise exception 'FAIL: anon can delete %', t;
    exception when insufficient_privilege then
      raise notice 'PASS: anon cannot delete %', t;
    end;
  end loop;

  foreach stmt in array anon_inserts loop
    begin
      execute stmt;
      raise exception 'FAIL: anon insert was accepted: %', stmt;
    exception when insufficient_privilege then
      raise notice 'PASS: anon insert rejected';
    end;
  end loop;
end $$;

do $$
declare r record;
begin
  select * into r from public.dashboard_stats(now(), now(), now());
  raise exception 'FAIL: anon could call dashboard_stats';
exception when insufficient_privilege then
  raise notice 'PASS: anon cannot call dashboard_stats';
end $$;

reset role;

------------------------------------------------------------------
-- 2) authenticated: insert / update / read on all four tables
------------------------------------------------------------------
set local role authenticated;

do $$
declare
  pid uuid;
  aid uuid;
  rid uuid;
  prid uuid;
  n integer;
begin
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test One', '+9647700000001', date '1990-01-01', 'male', true)
  returning id into pid;
  update public.patients set address = 'Baghdad' where id = pid;
  select count(*) into n from public.patients where id = pid;
  if n <> 1 then
    raise exception 'FAIL: authenticated cannot read patients';
  end if;

  insert into public.appointments (patient_id, appointment_time, ends_at, status, notes)
  values (pid, now() + interval '1 day', now() + interval '1 day 15 minutes',
          'scheduled', 'block A')
  returning id into aid;
  update public.appointments set notes = 'block A edited' where id = aid;
  select count(*) into n from public.appointments where id = aid;
  if n <> 1 then
    raise exception 'FAIL: authenticated cannot read appointments';
  end if;

  insert into public.medical_records (patient_id, visit_date, complaint)
  values (pid, now(), 'first visit complaint')
  returning id into rid;
  update public.medical_records set notes = 'record note' where id = rid;
  select count(*) into n from public.medical_records where id = rid;
  if n <> 1 then
    raise exception 'FAIL: authenticated cannot read medical_records';
  end if;

  insert into public.prescriptions (patient_id, medical_record_id, items, notes)
  values (pid, rid, '[{"drug_name":"Drug A","dose":"500mg"}]'::jsonb, 'first rx')
  returning id into prid;
  update public.prescriptions set notes = 'first rx edited' where id = prid;
  select count(*) into n from public.prescriptions where id = prid;
  if n <> 1 then
    raise exception 'FAIL: authenticated cannot read prescriptions';
  end if;

  raise notice 'PASS: authenticated can insert/update/read all four tables';
end $$;

------------------------------------------------------------------
-- 3) secondary without a delete grant cannot delete a patient
------------------------------------------------------------------
reset role;
select set_config(
  'request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222',
  true
);
set local role authenticated;

delete from public.patients where phone = '+9647700000001';
do $$
begin
  if not exists (select 1 from public.patients
                 where phone = '+9647700000001') then
    raise exception 'FAIL: secondary deleted without a delete grant';
  end if;
  raise notice 'PASS: secondary DELETE is denied without a delete grant';
end $$;

reset role;
select set_config(
  'request.jwt.claim.sub',
  '11111111-1111-4111-8111-111111111111',
  true
);
set local role authenticated;

------------------------------------------------------------------
-- 6) dataset + first/last visit dates sync
------------------------------------------------------------------
do $$
declare
  fv timestamptz;
  lv timestamptz;
begin
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test Two',   '+9647700000002', date '1985-05-05', 'female', true);
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test Three', '+9647700000003', date '1975-02-02', 'male',   true);
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test Four',  '+9647700000004', date '1995-07-07', 'female', true);
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test Five',  '+9647700000005', date '1960-10-10', 'male',   true);
  insert into public.patients (full_name, phone, date_of_birth, gender, is_active)
  values ('RLS Test Six',   '+9647700000006', date '2000-12-12', 'female', false);

  -- T1 gets a second, older record (also used by the rx test below)
  insert into public.medical_records (patient_id, visit_date, complaint)
  values ((select id from public.patients where phone = '+9647700000001'),
          now() - interval '10 days', 'older visit complaint');

  -- dashboard dataset records
  insert into public.medical_records (patient_id, visit_date, complaint) values
    ((select id from public.patients where phone = '+9647700000002'), now() - interval '1 day',   't2 visit'),
    ((select id from public.patients where phone = '+9647700000003'), now() - interval '400 days', 't3 visit'),
    ((select id from public.patients where phone = '+9647700000004'), now() - interval '20 days',  't4 visit a'),
    ((select id from public.patients where phone = '+9647700000004'), now() - interval '200 days', 't4 visit b'),
    ((select id from public.patients where phone = '+9647700000005'), now() - interval '100 days', 't5 visit');

  select first_visit_date, last_visit_date into fv, lv
  from public.patients where phone = '+9647700000001';

  if fv is distinct from (now() - interval '10 days') or lv is distinct from now() then
    raise exception 'FAIL: visit dates are (%, %) but expected (%, %)',
      fv, lv, now() - interval '10 days', now();
  end if;
  raise notice 'PASS: first/last visit dates synced after two medical records';
end $$;

------------------------------------------------------------------
-- 7) rx numbering: 1 then 2, never changes on update
------------------------------------------------------------------
do $$
declare
  lo integer;
  hi integer;
  n integer;
  v integer;
begin
  insert into public.prescriptions (patient_id, medical_record_id, items)
  select p.id, mr.id, '[{"drug_name":"Drug B"}]'::jsonb
  from public.patients p
  join public.medical_records mr on mr.patient_id = p.id
  where p.phone = '+9647700000001'
    and mr.visit_date = now() - interval '10 days';

  select min(rx_number), max(rx_number), count(*) into lo, hi, n
  from public.prescriptions
  where patient_id = (select id from public.patients where phone = '+9647700000001');

  if lo <> 1 or hi <> 2 or n <> 2 then
    raise exception 'FAIL: rx numbering is (min=%, max=%, count=%), expected (1, 2, 2)', lo, hi, n;
  end if;

  update public.prescriptions
  set notes = 'edited rx'
  where patient_id = (select id from public.patients where phone = '+9647700000001')
    and rx_number = 2
  returning rx_number into v;

  if v <> 2 then
    raise exception 'FAIL: rx_number changed on update: %', v;
  end if;
  raise notice 'PASS: rx numbering (1, 2) and stable on update';
end $$;

------------------------------------------------------------------
-- 4) + 5) appointment guards
------------------------------------------------------------------
do $$
declare
  pid uuid;
  a1 uuid;
  a2 uuid;
  ok boolean;
  n integer;
begin
  select id into pid from public.patients where phone = '+9647700000001';

  -- 5a) booking in the past is rejected
  ok := false;
  begin
    insert into public.appointments (patient_id, appointment_time, ends_at, status)
    values (pid, now() - interval '1 hour', now() - interval '45 minutes', 'scheduled');
  exception when raise_exception then
    if sqlerrm = 'appointment_in_past' then
      ok := true;
    else
      raise exception 'FAIL: past booking raised unexpected error: %', sqlerrm;
    end if;
  end;
  if not ok then
    raise exception 'FAIL: booking in the past was accepted';
  end if;
  raise notice 'PASS: booking in the past is rejected';

  -- 4a) overlapping scheduled appointment is rejected (23P01)
  insert into public.appointments (patient_id, appointment_time, ends_at, status)
  values (pid, now() + interval '2 days', now() + interval '2 days 15 minutes', 'scheduled')
  returning id into a1;

  ok := false;
  begin
    insert into public.appointments (patient_id, appointment_time, ends_at, status)
    values (pid, now() + interval '2 days 5 minutes',
            now() + interval '2 days 25 minutes', 'scheduled');
  exception when exclusion_violation then
    ok := true;
  end;
  if not ok then
    raise exception 'FAIL: overlapping appointment was accepted';
  end if;
  raise notice 'PASS: overlapping appointment rejected (23P01)';

  -- 4b) cancelled appointment frees its slot
  update public.appointments set status = 'cancelled' where id = a1;
  insert into public.appointments (patient_id, appointment_time, ends_at, status)
  values (pid, now() + interval '2 days', now() + interval '2 days 15 minutes', 'scheduled');
  select count(*) into n from public.appointments
  where patient_id = pid
    and status = 'scheduled'
    and appointment_time = now() + interval '2 days';
  if n <> 1 then
    raise exception 'FAIL: slot not reusable after cancellation (n=%)', n;
  end if;
  raise notice 'PASS: cancelled appointment does not block the slot';

  -- 5b) allowed transitions work, completed -> scheduled is rejected
  insert into public.appointments (patient_id, appointment_time, ends_at, status)
  values (pid, now() + interval '5 days', now() + interval '5 days 15 minutes', 'scheduled')
  returning id into a2;
  update public.appointments set status = 'confirmed' where id = a2;
  update public.appointments set status = 'completed' where id = a2;

  ok := false;
  begin
    update public.appointments set status = 'scheduled' where id = a2;
  exception when raise_exception then
    if sqlerrm = 'invalid_status_transition' then
      ok := true;
    else
      raise exception 'FAIL: bad transition raised unexpected error: %', sqlerrm;
    end if;
  end;
  if not ok then
    raise exception 'FAIL: completed -> scheduled transition was accepted';
  end if;
  raise notice 'PASS: allowed transitions work, invalid transition rejected';
end $$;

------------------------------------------------------------------
-- 8) dashboard_stats on this dataset: active=5, week=2, month=3, year=4
------------------------------------------------------------------
do $$
declare r record;
begin
  select * into r from public.dashboard_stats(
    now() - interval '7 days',
    now() - interval '30 days',
    now() - interval '365 days');
  if r.total_patients <> 5
     or r.week_patients <> 2
     or r.month_patients <> 3
     or r.year_patients <> 4 then
    raise exception 'FAIL: dashboard_stats = (%, %, %, %), expected (5, 2, 3, 4)',
      r.total_patients, r.week_patients, r.month_patients, r.year_patients;
  end if;
  raise notice 'PASS: dashboard_stats = (5, 2, 3, 4)';
end $$;

reset role;

do $$
begin
  raise notice 'ALL RLS CHECKS PASSED';
end $$;

rollback;

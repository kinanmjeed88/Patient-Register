create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;
create extension if not exists pg_trgm with schema extensions;

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

create table public.patients (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (length(trim(full_name)) >= 2),
  phone text not null check (phone ~ '^\+?[0-9]{8,15}$'),
  date_of_birth date,
  gender text check (gender in ('male','female')),
  address text,
  disease_type text,
  diagnosis_date date,
  illness_duration text,
  first_visit_date timestamptz,
  last_visit_date timestamptz,
  notes text,
  is_active boolean not null default true,
  search_name text generated always as (
    lower(translate(full_name,
      U&'\0623\0625\0622\0649\0629\064B\064C\064D\064E\064F\0650\0651\0652\0640',
      U&'\0627\0627\0627\064A\0647'))
  ) stored,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  appointment_time timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'scheduled'
    check (status in ('scheduled','confirmed','completed','cancelled','no_show')),
  reminder_acknowledged boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > appointment_time),
  constraint appointments_no_overlap exclude using gist (
    tstzrange(appointment_time, ends_at, '[)') with &&
  ) where (status in ('scheduled','confirmed'))
);

create table public.medical_records (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  appointment_id uuid references public.appointments(id) on delete set null,
  visit_date timestamptz not null default now(),
  disease_type text,
  diagnosis_date date,
  illness_duration text,
  complaint text,
  diagnosis text,
  notes text,
  follow_up_date date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- وصفة واحدة كحد أقصى لكل سجل طبي. items مصفوفة JSON عناصرها:
-- {"drug_name": "...", "dose": "...", "frequency": "...", "duration": "...", "instructions": "..."}
-- drug_name إلزامي، والبقية اختيارية. من 1 إلى 30 عنصراً. تاريخ الوصفة = visit_date للسجل المرتبط.
create table public.prescriptions (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients(id) on delete restrict,
  medical_record_id uuid not null unique references public.medical_records(id) on delete restrict,
  rx_number integer not null default 0,
  items jsonb not null default '[]'::jsonb
    check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 30),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (patient_id, rx_number)
);

-- حراسة المواعيد: لا حجز في الماضي، حالات أولية صحيحة، انتقالات الحالة، منع تغيير المريض، تصفير التذكير عند تغيّر الوقت
create or replace function public.guard_appointment()
returns trigger language plpgsql as $$
begin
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

create trigger trg_appointments_guard before insert or update on public.appointments
  for each row execute function public.guard_appointment();

-- السجل الطبي: لا يُنقل لمريض آخر
create or replace function public.guard_medical_record()
returns trigger language plpgsql as $$
begin
  if new.patient_id <> old.patient_id then
    raise exception 'patient_change_not_allowed' using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger trg_records_guard before update on public.medical_records
  for each row execute function public.guard_medical_record();

-- تحديث أول وآخر مراجعة للمريض تلقائياً
create or replace function public.sync_patient_visit_dates()
returns trigger language plpgsql as $$
begin
  update public.patients p
  set first_visit_date = s.min_visit,
      last_visit_date = s.max_visit
  from (
    select min(visit_date) as min_visit, max(visit_date) as max_visit
    from public.medical_records
    where patient_id = new.patient_id
  ) s
  where p.id = new.patient_id;
  return new;
end $$;

create trigger trg_records_sync_visit_dates
  after insert or update on public.medical_records
  for each row execute function public.sync_patient_visit_dates();

-- ترقيم الوصفات: تسلسلي لكل مريض، ثابت بعد الإنشاء
create or replace function public.assign_rx_number()
returns trigger language plpgsql as $$
declare
  rec_patient uuid;
  next_no integer;
begin
  if tg_op = 'INSERT' then
    select patient_id into rec_patient from public.medical_records where id = new.medical_record_id;
    if rec_patient is distinct from new.patient_id then
      raise exception 'record_patient_mismatch' using errcode = 'P0001';
    end if;
    perform pg_advisory_xact_lock(hashtextextended(new.patient_id::text, 0));
    select coalesce(max(rx_number), 0) + 1 into next_no
    from public.prescriptions where patient_id = new.patient_id;
    new.rx_number := next_no;
  else
    new.rx_number := old.rx_number;
    new.patient_id := old.patient_id;
    new.medical_record_id := old.medical_record_id;
  end if;
  return new;
end $$;

create trigger trg_rx_number before insert or update on public.prescriptions
  for each row execute function public.assign_rx_number();

create index on public.appointments (appointment_time);
create index on public.appointments (patient_id, appointment_time desc);
create index on public.medical_records (patient_id, visit_date desc);
create index patients_search_name_trgm on public.patients using gin (search_name extensions.gin_trgm_ops);
create index patients_phone_trgm on public.patients using gin (phone extensions.gin_trgm_ops);
create index patients_phone_idx on public.patients (phone);

create trigger trg_patients_updated before update on public.patients
  for each row execute function public.set_updated_at();
create trigger trg_appointments_updated before update on public.appointments
  for each row execute function public.set_updated_at();
create trigger trg_records_updated before update on public.medical_records
  for each row execute function public.set_updated_at();
create trigger trg_prescriptions_updated before update on public.prescriptions
  for each row execute function public.set_updated_at();

-- إحصائيات اللوحة (تعمل بصلاحيات المستدعي فتحترم RLS)
create or replace function public.dashboard_stats(
  p_week_start timestamptz, p_month_start timestamptz, p_year_start timestamptz)
returns table (total_patients bigint, week_patients bigint, month_patients bigint, year_patients bigint)
language sql stable security invoker set search_path = public as $$
  select
    (select count(*) from public.patients where is_active),
    (select count(distinct patient_id) from public.medical_records where visit_date >= p_week_start),
    (select count(distinct patient_id) from public.medical_records where visit_date >= p_month_start),
    (select count(distinct patient_id) from public.medical_records where visit_date >= p_year_start);
$$;

-- RLS: قراءة وإضافة وتعديل فقط للمستخدم الموثّق، ولا DELETE
do $$
declare t text;
begin
  foreach t in array array['patients','appointments','medical_records','prescriptions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (true)', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (true) with check (true)', t || '_update', t);
  end loop;
end $$;

revoke all on all tables in schema public from anon;
revoke all on all functions in schema public from anon, public;
revoke delete, truncate on all tables in schema public from authenticated;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on functions from anon, public;
grant execute on function public.dashboard_stats(timestamptz, timestamptz, timestamptz) to authenticated;

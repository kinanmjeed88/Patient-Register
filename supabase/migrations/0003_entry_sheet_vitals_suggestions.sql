-- 0003: consultation-sheet scope (user 2026-12-19):
--  * medical-record entry fields: PMH, P&H, chief complaint (reuses
--    `complaint`), and investigation sub-fields ECG / Echo / Cath report /
--    Lab tests.
--  * patient_vitals: one row per patient, valid for 24 hours (the app shows
--    zeros afterwards). Cascades with the patient so it never blocks a
--    patient delete (ephemeral data).
--  * suggestions: per-field autocomplete dictionary (scope + value).

alter table public.medical_records
  add column if not exists pmh text,
  add column if not exists ph text,
  add column if not exists ecg text,
  add column if not exists echo text,
  add column if not exists cath_report text,
  add column if not exists lab_tests text;

create table if not exists public.patient_vitals (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null unique references public.patients (id) on delete cascade,
  bp_sys integer,
  bp_dia integer,
  pr integer,
  spo2 integer,
  temperature numeric(4, 1),
  measured_at timestamptz not null default now()
);

alter table public.patient_vitals enable row level security;

create policy patient_vitals_all on public.patient_vitals
  for all to authenticated using (true) with check (true);

grant select, insert, update, delete on public.patient_vitals to authenticated;

create table if not exists public.suggestions (
  id uuid primary key default gen_random_uuid(),
  scope text not null,
  value text not null,
  use_count integer not null default 1,
  last_used_at timestamptz not null default now(),
  unique (scope, value)
);

create index if not exists suggestions_scope_idx
  on public.suggestions (scope, value);

alter table public.suggestions enable row level security;

create policy suggestions_all on public.suggestions
  for all to authenticated using (true) with check (true);

grant select, insert, update, delete on public.suggestions to authenticated;

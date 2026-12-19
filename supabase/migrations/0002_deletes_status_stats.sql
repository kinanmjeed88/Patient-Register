-- 0002: user-approved scope changes (2026-12-19):
--  * DELETE allowed for patients and medical_records only (FKs still
--    restrict: a patient with appointments/records or a record with a
--    prescription cannot be deleted -> 23503 -> errHasRelatedData).
--  * first/last visit dates are recalculated after a record DELETE too.
--  * appointment_status_stats RPC powers the dashboard cancellation /
--    no-show counts (month and year windows).

create policy patients_delete on public.patients
  for delete to authenticated using (true);

create policy medical_records_delete on public.medical_records
  for delete to authenticated using (true);

grant delete on public.patients, public.medical_records to authenticated;

create or replace function public.sync_patient_visit_dates()
returns trigger language plpgsql as $$
declare
  v_patient uuid;
begin
  v_patient := case when tg_op = 'DELETE' then old.patient_id else new.patient_id end;
  update public.patients p
  set first_visit_date = s.min_visit,
      last_visit_date = s.max_visit
  from (
    select min(visit_date) as min_visit, max(visit_date) as max_visit
    from public.medical_records
    where patient_id = v_patient
  ) s
  where p.id = v_patient;
  return coalesce(new, old);
end $$;

drop trigger if exists trg_records_sync_visit_dates on public.medical_records;
create trigger trg_records_sync_visit_dates
  after insert or update or delete on public.medical_records
  for each row execute function public.sync_patient_visit_dates();

create or replace function public.appointment_status_stats(
  p_from timestamptz, p_to timestamptz)
returns table (status text, cnt bigint)
language sql stable security invoker set search_path = public as $$
  select a.status, count(*)::bigint
  from public.appointments a
  where a.appointment_time >= p_from and a.appointment_time < p_to
  group by a.status;
$$;

grant execute on function public.appointment_status_stats(timestamptz, timestamptz)
  to authenticated;

-- 0007: Examination text (user 2026-12-22): the first field of the
-- "Examinations & Investigations" section on the consultation sheet.
-- 0005 (cascade deletes) and 0006 (authenticated access) are applied to the
-- live project but have no file in this folder.

alter table public.medical_records
  add column if not exists examination text;

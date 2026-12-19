-- 0004: prescription review-after text (user 2026-12-19): each prescription
-- ends with "المراجعة بعد" free text (word-autocomplete in the form).

alter table public.prescriptions
  add column if not exists review_after text;

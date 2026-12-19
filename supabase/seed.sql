-- Development seed data ONLY.
-- لا يُشغَّل على قاعدة الإنتاج — DO NOT RUN ON PRODUCTION DATABASES.
-- Fake Iraqi phones +9647700000001..10; appointments are always in the
-- future because the guard trigger rejects bookings in the past.

-- 10 patients: 9 active + 1 disabled (exercises the is_active filter).
insert into public.patients
  (full_name, phone, date_of_birth, gender, address, disease_type,
   diagnosis_date, illness_duration, notes, is_active)
values
  ('أحمد كريم الموسوي', '+9647700000001', date '1985-03-12', 'male',
   'بغداد - الكرادة شارع 14', 'التهاب مفاصل روماتويدي', date '2023-05-10',
   'سنتان', 'مريض منتظم، يفضل الاتصال صباحاً', true),
  ('زينب عبد الرحمن الجبوري', '+9647700000002', date '1992-07-23', 'female',
   'بغداد - الأعظمية', 'سكري النوع الثاني', date '2021-09-01',
   'أربع سنوات', 'تحكّم جيد بالحمية', true),
  ('محمد حسين الشمري', '+9647700000003', date '1978-11-05', 'male',
   'بغداد - الدورة', 'ارتفاع ضغط الدم', date '2019-02-18',
   'سبع سنوات', 'يأخذ الدواء يومياً', true),
  ('فاطمة علي الزبيدي', '+9647700000004', date '2001-01-30', 'female',
   'بغداد - الكاظمية', 'حساسية موسمية', date '2025-03-12',
   'ثلاثة أشهر', null, true),
  ('كرار عبد الله العبيدي', '+9647700000005', date '1969-06-14', 'male',
   'بغداد - شرق', 'قلب - متابعة دورية', date '2018-11-20',
   'تسعة سنوات', 'متابعة شهرية', true),
  ('نور الهدى صباح الخفاجي', '+9647700000006', date '1996-09-08', 'female',
   'بغداد - المدينة الصناعية', 'قولون عصبي', date '2024-06-15',
   'سنة ونصف', null, true),
  ('علي حسن التميمي', '+9647700000007', date '1955-04-02', 'male',
   'بغداد - الغزالي', 'خشونة مفاصل', date '2015-07-07',
   'إحدى عشرة سنة', 'يستخدم عكاز المشي', true),
  ('رقية محمود عيدان', '+9647700000008', date '2015-12-21', 'female',
   'بغداد - الحبيبية', 'نقص فيتامين د', date '2026-01-10',
   'شهران', 'مرافقة مع الأم', true),
  ('سعد ناصر الزيدي', '+9647700000009', date '1988-02-17', 'male',
   'بغداد - الوزيرية', 'صداع نصفي', date '2024-10-03',
   'سنة تقريباً', null, true),
  ('منى جاسم العلي', '+9647700000010', date '1974-08-19', 'female',
   'بغداد - السيدية', 'غدة درقية', date '2020-04-25',
   'ست سنوات', 'مريض معطّل لتجربة القائمة', false);

-- Medical records (past visits on purpose; visit dates feed first/last visit).
insert into public.medical_records
  (patient_id, visit_date, complaint, diagnosis, disease_type,
   diagnosis_date, illness_duration, notes, follow_up_date)
values
  ((select id from public.patients where phone = '+9647700000001'),
   now() - interval '3 days', 'ألم في المفاصل صباحاً وتيبس',
   'التهاب مفاصل روماتويدي', 'التهاب مفاصل', date '2023-05-10', 'سنتان',
   'استجابة جيدة للعلاج المضاد للالتهاب', current_date + 21),
  ((select id from public.patients where phone = '+9647700000001'),
   now() - interval '34 days', 'تيبس في أصابع اليدين',
   'التهاب مفاصل روماتويدي', 'التهاب مفاصل', date '2023-05-10', 'سنتان',
   null, null),
  ((select id from public.patients where phone = '+9647700000002'),
   now() - interval '10 days', 'ارتفاع متكرر في سكر الدم',
   'سكري النوع الثاني', 'سكري', date '2021-09-01', 'أربع سنوات',
   'تعديل جرعة الميتفورمين', current_date + 30),
  ((select id from public.patients where phone = '+9647700000003'),
   now() - interval '5 days', 'صداع ودوخة عند الوقوف',
   'ارتفاع ضغط الدم', 'ضغط', date '2019-02-18', 'سبع سنوات',
   'متابعة الضغط يومياً', current_date + 14),
  ((select id from public.patients where phone = '+9647700000004'),
   now() - interval '2 days', 'عطش شديد وتكرار التبول',
   'مراجعة عامة', 'حساسية موسمية', date '2025-03-12', 'ثلاثة أشهر',
   null, current_date + 7),
  ((select id from public.patients where phone = '+9647700000005'),
   now() - interval '60 days', 'ضيق تنفس بسيط عند المجهود',
   'متابعة قلب', 'قلب', date '2018-11-20', 'تسعة سنوات',
   'راحة وخفض الملح', current_date + 30),
  ((select id from public.patients where phone = '+9647700000006'),
   now() - interval '1 day', 'ألم بطني بعد الأكل',
   'قولون عصبي', 'قولون', date '2024-06-15', 'سنة ونصف',
   'تنظيم الوجبات', null),
  ((select id from public.patients where phone = '+9647700000007'),
   now() - interval '15 days', 'ألم في الركبة عند الحركة',
   'خشونة مفاصل', 'مفاصل', date '2015-07-07', 'إحدى عشرة سنة',
   'علاج طبيعي مرتين أسبوعياً', current_date + 45),
  ((select id from public.patients where phone = '+9647700000009'),
   now() - interval '20 days', 'صداع نصفي شهري',
   'صداع نصفي', 'عصبي', date '2024-10-03', 'سنة تقريباً',
   null, current_date + 30),
  ((select id from public.patients where phone = '+9647700000010'),
   now() - interval '100 days', 'تعب عام وخمول',
   'مراجعة عامة', 'غدة درقية', date '2020-04-25', 'ست سنوات',
   null, null);

-- Prescriptions: rx_number is assigned automatically by trigger (1, 2, ...).
with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000001')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Methotrexate 15mg","dose":"15mg","frequency":"once weekly","duration":"3 months","instructions":"with food"},
    {"drug_name":"Folic acid 1mg","dose":"1mg","frequency":"once daily","duration":"3 months","instructions":null}]'::jsonb,
  'مراجعة بعد شهر' from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000001')
  order by visit_date asc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Paracetamol 500mg","dose":"500mg","frequency":"3x daily","duration":"5 days","instructions":"after meals"}]'::jsonb,
  null from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000002')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Metformin 850mg","dose":"850mg","frequency":"2x daily","duration":"3 months","instructions":"after meals"},
    {"drug_name":"Glimepiride 2mg","dose":"2mg","frequency":"once daily","duration":"3 months","instructions":"before breakfast"},
    {"drug_name":"Vitamin B12","dose":"1 tablet","frequency":"once daily","duration":"3 months","instructions":null}]'::jsonb,
  'تحديث الجرعة' from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000003')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Amlodipine 5mg","dose":"5mg","frequency":"once daily","duration":"1 month","instructions":"morning"}]'::jsonb,
  null from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000006')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Mebeverine 135mg","dose":"135mg","frequency":"3x daily","duration":"2 weeks","instructions":"before meals"}]'::jsonb,
  null from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000007')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Glucosamine 1500mg","dose":"1500mg","frequency":"once daily","duration":"3 months","instructions":"with water"},
    {"drug_name":"Paracetamol 500mg","dose":"500mg","frequency":"3x daily","duration":"7 days","instructions":"for pain"}]'::jsonb,
  'المريض يفضّل القراءة بالعربية في النشرة' from rec;

with rec as (
  select id, patient_id from public.medical_records
  where patient_id = (select id from public.patients where phone = '+9647700000009')
  order by visit_date desc limit 1
)
insert into public.prescriptions (patient_id, medical_record_id, items, notes)
select rec.patient_id, rec.id,
  '[{"drug_name":"Propranolol 10mg","dose":"10mg","frequency":"3x daily","duration":"1 month","instructions":"after meals"}]'::jsonb,
  null from rec;

-- Phone-call appointments: always future (computed from run time), non-overlapping.
insert into public.appointments (patient_id, appointment_time, ends_at, status, notes)
values
  ((select id from public.patients where phone = '+9647700000002'),
   now() + interval '2 hours', now() + interval '2 hours 15 minutes',
   'scheduled', 'اتصال بخصوص نتائج التحليل'),
  ((select id from public.patients where phone = '+9647700000001'),
   now() + interval '2 hours 45 minutes', now() + interval '3 hours',
   'scheduled', 'متابعة جرعة الدواء'),
  ((select id from public.patients where phone = '+9647700000003'),
   now() + interval '3 hours 30 minutes', now() + interval '3 hours 50 minutes',
   'confirmed', 'تذكير بقياس الضغط قبل الموعد'),
  ((select id from public.patients where phone = '+9647700000004'),
   now() + interval '1 day', now() + interval '1 day 15 minutes',
   'scheduled', 'استفسار عن نتائج الفحص'),
  ((select id from public.patients where phone = '+9647700000005'),
   now() + interval '1 day 45 minutes', now() + interval '1 day 60 minutes',
   'scheduled', 'متابعة القلب'),
  ((select id from public.patients where phone = '+9647700000006'),
   now() + interval '2 days', now() + interval '2 days 15 minutes',
   'scheduled', null),
  ((select id from public.patients where phone = '+9647700000007'),
   now() + interval '3 days', now() + interval '3 days 15 minutes',
   'scheduled', 'موعد يُلغى لتجربة الحالات'),
  ((select id from public.patients where phone = '+9647700000009'),
   now() + interval '4 days', now() + interval '4 days 20 minutes',
   'scheduled', null);

-- Exercise the allowed transitions and the reminder flag.
update public.appointments
set status = 'cancelled'
where notes = 'موعد يُلغى لتجربة الحالات';

update public.appointments
set reminder_acknowledged = true
where notes = 'تذكير بقياس الضغط قبل الموعد';

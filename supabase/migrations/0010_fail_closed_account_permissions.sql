-- 0010: fail closed for unknown account permission names (2026-12-25)
--
-- 0009 is already applied on the live project. Keep that migration immutable
-- and correct this predicate in a forward migration. Administrators retain all
-- three known permissions, but an unknown name must never be treated as a
-- grant merely because the caller is an admin.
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
        when ar.role = 'admin' then case p_permission
          when 'edit_patients' then true
          when 'delete_patients' then true
          when 'manage_appointments' then true
          else false
        end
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

-- CREATE OR REPLACE preserves the function owner and the EXECUTE grants made
-- by 0009. No table privileges, policies, or stored account data change here.

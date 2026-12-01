-- Permission functions. Row-level security (030_policies.sql) and the PHI functions call these.
-- Grants live in transfuser.user_grant: one role plus one scope (an agency, a hospital, or all).

alter table transfuser.user_grant add constraint user_grant_scope_check check (
  (role in ('ems_data_entry', 'ems_read_only', 'agency_admin') and agency_id is not null and facility_id is null) or
  (role in ('hospital_data_entry', 'hospital_read_only', 'hospital_admin') and facility_id is not null and agency_id is null) or
  (role in ('admin', 'all_data_entry', 'all_ems_data_entry', 'all_hospital_data_entry', 'all_read_only',
            'all_ems_read_only', 'all_hospital_read_only') and agency_id is null and facility_id is null));
create unique index user_grant_unique on transfuser.user_grant (user_id, role, agency_id, facility_id) nulls not distinct;
alter table transfuser.agency_monthly_report add constraint agency_monthly_report_month_check check (report_month between 1 and 12);
create unique index agency_monthly_inventory_unique on transfuser.agency_monthly_inventory (monthly_id, product_category, supplier_id) nulls not distinct;
alter table transfuser.blood_supplier add constraint blood_supplier_fin_check check (isbt_fin is null or isbt_fin ~ '^[A-Z0-9]{5}$');

-- Demo and real records never mix: this is the side of the line the signed-in user is on.
create function transfuser.is_demo_user() returns boolean language sql stable security definer set search_path = pg_temp as $$
  select coalesce((select is_demo from transfuser.app_user where id = transfuser.current_user_id()), false)
$$;

-- Local time. EMS works in local time on a 24-hour clock. Times are stored as instants and shown in the time zone
-- of the agency or hospital they belong to. The NEMSIS time zone (dAgency.23) and daylight saving flag (dAgency.24)
-- give the zone name the database uses for the conversion.
create function transfuser.zone_name(p_time_zone text, p_daylight_savings text) returns text language sql immutable as $$
  select case when coalesce(p_daylight_savings, '9923003') = '9923003' then   -- uses daylight saving time
    case p_time_zone when '1027003' then 'America/Halifax' when '1027005' then 'America/New_York' when '1027007' then 'America/Chicago'
      when '1027009' then 'America/Denver' when '1027011' then 'America/Los_Angeles' when '1027013' then 'America/Anchorage'
      when '1027015' then 'Pacific/Honolulu' when '1027017' then 'Pacific/Pago_Pago' else 'America/New_York' end
  else
    case p_time_zone when '1027003' then 'America/Puerto_Rico' when '1027005' then 'Etc/GMT+5' when '1027007' then 'Etc/GMT+6'
      when '1027009' then 'America/Phoenix' when '1027011' then 'Etc/GMT+8' when '1027013' then 'Etc/GMT+9'
      when '1027015' then 'Pacific/Honolulu' when '1027017' then 'Pacific/Pago_Pago' else 'America/New_York' end
  end
$$;
create function transfuser.agency_zone(p_agency uuid) returns text language sql stable security definer set search_path = pg_temp as $$
  select coalesce((select transfuser.zone_name(time_zone, daylight_savings) from transfuser.agency where id = p_agency), 'America/New_York')
$$;
create function transfuser.facility_zone(p_facility uuid) returns text language sql stable security definer set search_path = pg_temp as $$
  select coalesce((select transfuser.zone_name(time_zone, daylight_savings) from transfuser.facility where id = p_facility), 'America/New_York')
$$;

-- True when the current user holds one of p_all, or one of p_scoped for the given agency or hospital.
-- The agency or hospital must be on the same side of the demo line as the user.
create function transfuser.user_has(p_all text[], p_scoped text[], p_agency uuid, p_facility uuid) returns boolean
language sql stable security definer set search_path = pg_temp as $$
  select exists (
    select 1
    from transfuser.user_grant g
    join transfuser.app_user u on u.id = g.user_id
    where u.id = transfuser.current_user_id() and u.active
      and (g.role = any (p_all)
        or (g.role = any (p_scoped) and (g.agency_id = p_agency or g.facility_id = p_facility)))
      -- Demo accounts reach only demo agencies and hospitals; real accounts never reach demo ones.
      -- (A row that cannot be seen yet, such as one being inserted by the same statement, passes here; the restrictive
      -- policy of the table decides.)
      and not exists (select 1 from transfuser.agency a where a.id = p_agency and a.is_demo <> u.is_demo)
      and not exists (select 1 from transfuser.facility f where f.id = p_facility and f.is_demo <> u.is_demo))
$$;

create function transfuser.is_admin() returns boolean language sql stable as $$
  select transfuser.user_has(array['admin'], array[]::text[], null, null)
$$;
create function transfuser.has_any_grant() returns boolean language sql stable security definer set search_path = pg_temp as $$
  select exists (select 1 from transfuser.user_grant g join transfuser.app_user u on u.id = g.user_id
                 where u.id = transfuser.current_user_id() and u.active)
$$;

-- EMS records
create function transfuser.can_read_agency(p_agency uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin', 'all_data_entry', 'all_ems_data_entry', 'all_read_only', 'all_ems_read_only'],
                             array['ems_data_entry', 'ems_read_only', 'agency_admin'], p_agency, null)
$$;
-- Write access is also PHI access: only Admin and Data Entry accounts see identifiers.
create function transfuser.can_write_agency(p_agency uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin', 'all_data_entry', 'all_ems_data_entry'],
                             array['ems_data_entry', 'agency_admin'], p_agency, null)
$$;
create function transfuser.can_edit_agency(p_agency uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin'], array['agency_admin'], p_agency, null)
$$;

-- Hospital records
create function transfuser.can_read_facility(p_facility uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin', 'all_data_entry', 'all_hospital_data_entry', 'all_read_only', 'all_hospital_read_only'],
                             array['hospital_data_entry', 'hospital_read_only', 'hospital_admin'], null, p_facility)
$$;
create function transfuser.can_write_facility(p_facility uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin', 'all_data_entry', 'all_hospital_data_entry'],
                             array['hospital_data_entry', 'hospital_admin'], null, p_facility)
$$;
create function transfuser.can_edit_facility(p_facility uuid) returns boolean language sql stable as $$
  select transfuser.user_has(array['admin'], array['hospital_admin'], null, p_facility)
$$;

-- Agency and Hospital Admins manage the accounts of people who work in their agency or hospital.
create function transfuser.can_manage_user(p_user uuid) returns boolean language sql stable security definer set search_path = pg_temp as $$
  select exists (select 1 from transfuser.user_grant g where g.user_id = p_user
                 and (transfuser.can_edit_agency(g.agency_id) or transfuser.can_edit_facility(g.facility_id)))
$$;

-- Parent lookups for child tables. Security definer so the lookup itself is not filtered.
create function transfuser.response_agency(p_response uuid) returns uuid language sql stable security definer set search_path = pg_temp as $$
  select agency_id from transfuser.ems_response where id = p_response
$$;
create function transfuser.encounter_facility(p_encounter uuid) returns uuid language sql stable security definer set search_path = pg_temp as $$
  select facility_id from transfuser.hospital_encounter where id = p_encounter
$$;
create function transfuser.monthly_agency(p_monthly uuid) returns uuid language sql stable security definer set search_path = pg_temp as $$
  select agency_id from transfuser.agency_monthly_report where id = p_monthly
$$;

-- Patient cases: PCRs of the same patient share a case. A user who can read one PCR of a case can read the
-- linked PCRs of other agencies too (clinical data only; identifiers stay with each agency).
create function transfuser.can_read_case(p_case uuid) returns boolean language sql stable security definer set search_path = pg_temp as $$
  select exists (select 1 from transfuser.ems_response r where r.case_id = p_case and transfuser.can_read_agency(r.agency_id))
$$;
create function transfuser.can_read_response(p_response uuid) returns boolean language sql stable security definer set search_path = pg_temp as $$
  select coalesce((select transfuser.can_read_agency(r.agency_id) or transfuser.can_read_case(r.case_id)
                   from transfuser.ems_response r where r.id = p_response), false)
$$;
-- True when the user has Data Entry or Admin access to any PCR of the case.
create function transfuser.can_write_case(p_case uuid) returns boolean language sql stable security definer set search_path = pg_temp as $$
  select exists (select 1 from transfuser.ems_response r where r.case_id = p_case and transfuser.can_write_agency(r.agency_id))
$$;
-- Agency names for linked PCRs of agencies the user has no grant for.
create function transfuser.agency_name(p_agency uuid) returns text language sql stable security definer set search_path = pg_temp as $$
  select name from transfuser.agency where id = p_agency
$$;

-- Only an Admin can change the identity of an agency or hospital, or deactivate it.
create function transfuser.protect_identity() returns trigger language plpgsql as $$
begin
  if current_user = 'transfuser_app' and not transfuser.is_admin() then
    if tg_table_name = 'agency' then
      if (new.state, new.state_agency_id, new.active) is distinct from (old.state, old.state_agency_id, old.active) then
        raise exception 'Only an Admin can change an agency''s state, state ID or active flag' using errcode = '42501';
      end if;
    elsif (new.state, new.active) is distinct from (old.state, old.active) then
      raise exception 'Only an Admin can change a hospital''s state or active flag' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger protect_identity before update on transfuser.agency for each row execute function transfuser.protect_identity();
create trigger protect_identity before update on transfuser.facility for each row execute function transfuser.protect_identity();

-- Called by the application after the OIDC provider has verified the user. Returns the user's id.
-- A user added by an Admin before first login is matched by username.
create function transfuser.login_user(p_subject text, p_username text, p_email text, p_name text, p_bootstrap_admin text default null,
                                      p_first_name text default null, p_last_name text default null)
returns table (user_id uuid, active boolean)
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_id uuid;
  v_active boolean;
begin
  select u.id, u.active into v_id, v_active from transfuser.app_user u where u.oidc_subject = p_subject;
  if v_id is null then
    select u.id, u.active into v_id, v_active from transfuser.app_user u
      where u.oidc_subject is null and lower(u.username) = lower(p_username);
    if v_id is null then
      insert into transfuser.app_user (oidc_subject, username, email, display_name, first_name, last_name)
        values (p_subject, lower(p_username), p_email, p_name, p_first_name, p_last_name) returning id, app_user.active into v_id, v_active;
    else
      update transfuser.app_user set oidc_subject = p_subject where id = v_id;
    end if;
  end if;
  update transfuser.app_user set email = coalesce(p_email, email), display_name = coalesce(p_name, display_name),
      first_name = coalesce(p_first_name, first_name), last_name = coalesce(p_last_name, last_name), last_login_at = now()
    where id = v_id;
  -- First real administrator: the configured username becomes Admin if no non-demo Admin exists yet.
  if p_bootstrap_admin is not null and p_bootstrap_admin <> '' and lower(p_bootstrap_admin) = lower(p_username)
     and not exists (select 1 from transfuser.user_grant g where g.role = 'admin' and not g.is_demo) then
    insert into transfuser.user_grant (user_id, role) values (v_id, 'admin') on conflict do nothing;
  end if;
  return query select v_id, v_active;
end $$;
revoke execute on function transfuser.login_user(text, text, text, text, text, text, text) from public;
grant execute on function transfuser.login_user(text, text, text, text, text, text, text) to transfuser_app;

-- Report sessions: the web application issues a short-lived token, the dashboard exchanges it for the user's identity.
create function transfuser.create_report_token() returns text
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if transfuser.current_user_id() is null or not transfuser.has_any_grant() then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  delete from transfuser.report_token where expires_at < now();
  insert into transfuser.report_token (token, user_id, expires_at) values (v_token, transfuser.current_user_id(), now() + interval '8 hours');
  return v_token;
end $$;
revoke execute on function transfuser.create_report_token() from public;
grant execute on function transfuser.create_report_token() to transfuser_app;

create function transfuser.report_login(p_token text) returns text
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_user uuid;
  v_name text;
begin
  select t.user_id, coalesce(u.display_name, u.username) into v_user, v_name
    from transfuser.report_token t join transfuser.app_user u on u.id = t.user_id
    where t.token = p_token and t.expires_at > now() and u.active;
  if v_user is null then
    perform set_config('app.user_id', '', false);
    return null;
  end if;
  perform set_config('app.user_id', v_user::text, false);
  return v_name;
end $$;
revoke execute on function transfuser.report_login(text) from public;
grant execute on function transfuser.report_login(text) to transfuser_report;

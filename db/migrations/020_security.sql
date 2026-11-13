-- Permission functions. Row-level security (030_policies.sql) and the PHI functions call these.
-- Grants live in transfuser.user_grant: one role plus one scope (an agency, a hospital, or all).

alter table transfuser.user_grant add constraint user_grant_scope_check check (
  (role in ('ems_data_entry', 'ems_read_only', 'agency_admin') and agency_id is not null and facility_id is null) or
  (role in ('hospital_data_entry', 'hospital_read_only', 'hospital_admin') and facility_id is not null and agency_id is null) or
  (role in ('admin', 'all_data_entry', 'all_ems_data_entry', 'all_hospital_data_entry', 'all_read_only',
            'all_ems_read_only', 'all_hospital_read_only') and agency_id is null and facility_id is null));
create unique index user_grant_unique on transfuser.user_grant (user_id, role, agency_id, facility_id) nulls not distinct;
alter table transfuser.agency add constraint agency_state_check check (state ~ '^[A-Z]{2}$');
alter table transfuser.facility add constraint facility_state_check check (state ~ '^[A-Z]{2}$');
alter table transfuser.facility_location_code add constraint facility_location_code_state_check check (state ~ '^[A-Z]{2}$');
alter table transfuser.agency_monthly_report add constraint agency_monthly_report_month_check check (report_month between 1 and 12);

-- True when the current user holds one of p_all, or one of p_scoped for the given agency or hospital.
create function transfuser.user_has(p_all text[], p_scoped text[], p_agency uuid, p_facility uuid) returns boolean
language sql stable security definer set search_path = pg_temp as $$
  select exists (
    select 1
    from transfuser.user_grant g
    join transfuser.app_user u on u.id = g.user_id
    where u.id = transfuser.current_user_id() and u.active
      and (g.role = any (p_all)
        or (g.role = any (p_scoped) and (g.agency_id = p_agency or g.facility_id = p_facility))))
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

-- Only an Admin can change the identity of an agency or hospital, or deactivate it.
create function transfuser.protect_identity() returns trigger language plpgsql as $$
begin
  if current_user = 'transfuser_app' and not transfuser.is_admin() then
    if tg_table_name = 'agency' and (new.state, new.state_agency_id, new.active) is distinct from (old.state, old.state_agency_id, old.active) then
      raise exception 'Only an Admin can change an agency''s state, state ID or active flag' using errcode = '42501';
    end if;
    if tg_table_name = 'facility' and (new.state, new.active) is distinct from (old.state, old.active) then
      raise exception 'Only an Admin can change a hospital''s state or active flag' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger protect_identity before update on transfuser.agency for each row execute function transfuser.protect_identity();
create trigger protect_identity before update on transfuser.facility for each row execute function transfuser.protect_identity();

-- Called by the application after the OIDC provider has verified the user. Returns the user's id.
-- A user added by an Admin before first login is matched by username.
create function transfuser.login_user(p_subject text, p_username text, p_email text, p_name text, p_bootstrap_admin text default null)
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
      insert into transfuser.app_user (oidc_subject, username, email, display_name)
        values (p_subject, lower(p_username), p_email, p_name) returning id, app_user.active into v_id, v_active;
    else
      update transfuser.app_user set oidc_subject = p_subject where id = v_id;
    end if;
  end if;
  update transfuser.app_user set email = coalesce(p_email, email), display_name = coalesce(p_name, display_name), last_login_at = now()
    where id = v_id;
  -- First real administrator: the configured username becomes Admin if no non-dummy Admin exists yet.
  if p_bootstrap_admin is not null and p_bootstrap_admin <> '' and lower(p_bootstrap_admin) = lower(p_username)
     and not exists (select 1 from transfuser.user_grant g where g.role = 'admin' and not g.is_dummy) then
    insert into transfuser.user_grant (user_id, role) values (v_id, 'admin') on conflict do nothing;
  end if;
  return query select v_id, v_active;
end $$;
revoke execute on function transfuser.login_user(text, text, text, text, text) from public;
grant execute on function transfuser.login_user(text, text, text, text, text) to transfuser_app;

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

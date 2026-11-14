-- Business rules, audit logging and the PHI access functions.

-- ------------------------------------------------------------------ audit

create function transfuser.audit(p_table text, p_record uuid, p_action text, p_detail jsonb) returns void
language sql security definer set search_path = pg_temp as $$
  insert into transfuser.audit_log (user_id, table_name, record_id, action, detail, is_demo)
  -- Logged as demo when a demo account did it, or when the record it is about is demo (a loader has no account).
  values (transfuser.current_user_id(), p_table, p_record, p_action, p_detail,
          transfuser.is_demo_user() or coalesce((p_detail ->> 'is_demo')::boolean, (p_detail #>> '{new,is_demo}')::boolean, (p_detail #>> '{old,is_demo}')::boolean, false))
$$;
revoke execute on function transfuser.audit(text, uuid, text, jsonb) from public;

-- Grant changes are always logged.
create function transfuser.audit_grant() returns trigger language plpgsql security definer set search_path = pg_temp as $$
begin
  if tg_op = 'DELETE' then
    perform transfuser.audit('user_grant', old.id, 'delete', to_jsonb(old));
    return old;
  end if;
  perform transfuser.audit('user_grant', new.id, lower(tg_op), to_jsonb(new));
  return new;
end $$;
create trigger audit_grant after insert or update or delete on transfuser.user_grant
  for each row execute function transfuser.audit_grant();

-- User accounts. Changes to an account are logged. A person who has signed in is never removed, only disabled,
-- so the audit trail of their work keeps its owner; demo accounts and accounts never used can be removed.
create function transfuser.audit_user() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_row transfuser.app_user;
  v_detail jsonb;
begin
  if tg_op = 'DELETE' then v_row := old; else v_row := new; end if;
  if tg_op = 'UPDATE' then
    if (new.username, new.email, new.first_name, new.last_name, new.phone, new.active)
       is not distinct from (old.username, old.email, old.first_name, old.last_name, old.phone, old.active) then
      return new;
    end if;
    v_detail := jsonb_build_object(
      'before', jsonb_build_object('username', old.username, 'email', old.email, 'first_name', old.first_name, 'last_name', old.last_name, 'phone', old.phone, 'active', old.active),
      'after', jsonb_build_object('username', new.username, 'email', new.email, 'first_name', new.first_name, 'last_name', new.last_name, 'phone', new.phone, 'active', new.active));
  else
    v_detail := jsonb_build_object('username', v_row.username, 'active', v_row.active);
  end if;
  insert into transfuser.audit_log (user_id, table_name, record_id, action, detail, is_demo)
  values (transfuser.current_user_id(), 'app_user', v_row.id, lower(tg_op), v_detail, v_row.is_demo or transfuser.is_demo_user());
  return v_row;
end $$;
create trigger audit_user after insert or update or delete on transfuser.app_user
  for each row execute function transfuser.audit_user();

create function transfuser.protect_user() returns trigger language plpgsql as $$
begin
  if not old.is_demo and old.oidc_subject is not null then
    raise exception 'A user who has signed in is never removed. Disable the account instead.' using errcode = '23514';
  end if;
  return old;
end $$;
create trigger protect_user before delete on transfuser.app_user
  for each row execute function transfuser.protect_user();

-- Actions on a sign-in account that leave no row change behind (a forced password change, a new temporary password).
-- An Admin can act on anyone; an Agency Admin or Hospital Admin on users with a grant for their agency or hospital,
-- but not on an Admin.
create function transfuser.can_act_on_user(p_user uuid) returns boolean language sql stable security definer set search_path = pg_temp as $$
  select transfuser.is_admin()
      or (transfuser.can_manage_user(p_user)
          and not exists (select 1 from transfuser.user_grant g where g.user_id = p_user and g.role = 'admin'))
$$;
grant execute on function transfuser.can_act_on_user(uuid) to transfuser_app;

create function transfuser.log_user_action(p_user uuid, p_action text) returns void
language plpgsql security definer set search_path = pg_temp as $$
begin
  if p_action not in ('force_password_change', 'temporary_password', 'sign_in_account_created', 'sign_in_account_removed') then
    raise exception 'Unknown action' using errcode = '22023';
  end if;
  if not transfuser.can_act_on_user(p_user) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  insert into transfuser.audit_log (user_id, table_name, record_id, action, detail, is_demo)
  select transfuser.current_user_id(), 'app_user', u.id, p_action, jsonb_build_object('username', u.username), u.is_demo or transfuser.is_demo_user()
  from transfuser.app_user u where u.id = p_user;
end $$;
revoke execute on function transfuser.log_user_action(uuid, text) from public;
grant execute on function transfuser.log_user_action(uuid, text) to transfuser_app;

-- The Glasgow Coma Score: eye 1 to 4, verbal 1 to 5, motor 1 to 6, total 3 to 15.
alter table transfuser.vital_sign add constraint vital_sign_gcs_range check (
  (gcs_eye is null or gcs_eye between 1 and 4) and (gcs_verbal is null or gcs_verbal between 1 and 5)
  and (gcs_motor is null or gcs_motor between 1 and 6) and (gcs_total is null or gcs_total between 3 and 15));

-- Program forms: draft and submitted. Submitting stamps the form; any change to a submitted form is logged.
create function transfuser.form_status() returns trigger language plpgsql as $$
begin
  if new.status = 'submitted' and (tg_op = 'INSERT' or old.status is distinct from 'submitted') then
    new.submitted_at := now();
    new.submitted_by := transfuser.current_user_id();
  elsif new.status = 'draft' then
    new.submitted_at := null;
    new.submitted_by := null;
  else
    new.submitted_at := old.submitted_at;
    new.submitted_by := old.submitted_by;
  end if;
  return new;
end $$;
create trigger form_status before insert or update on transfuser.agency_annual_statistic for each row execute function transfuser.form_status();
create trigger form_status before insert or update on transfuser.agency_monthly_report for each row execute function transfuser.form_status();

create function transfuser.log_submitted_edit() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_old jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) - 'updated_at' - 'updated_by' end;
  v_new jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) - 'updated_at' - 'updated_by' end;
  v_submitted boolean;
begin
  if v_old is not distinct from v_new then return null; end if;
  if tg_argv[0] = 'self' then
    v_submitted := tg_op <> 'INSERT' and old.status = 'submitted';
  else
    select status = 'submitted' into v_submitted from transfuser.agency_monthly_report
      where id = coalesce((v_new ->> 'monthly_id')::uuid, (v_old ->> 'monthly_id')::uuid);
  end if;
  if coalesce(v_submitted, false) then
    perform transfuser.audit(tg_table_name, coalesce((v_new ->> 'id')::uuid, (v_old ->> 'id')::uuid),
      'edit_after_submission', jsonb_build_object('operation', lower(tg_op), 'old', v_old, 'new', v_new));
  end if;
  return null;
end $$;
create trigger log_submitted_edit after update or delete on transfuser.agency_annual_statistic for each row execute function transfuser.log_submitted_edit('self');
create trigger log_submitted_edit after update or delete on transfuser.agency_monthly_report for each row execute function transfuser.log_submitted_edit('self');
create trigger log_submitted_edit after insert or update or delete on transfuser.agency_monthly_inventory for each row execute function transfuser.log_submitted_edit('child');

-- The log of changes made after submission, for anyone who can read the form.
create function transfuser.form_edit_log(p_form uuid)
returns table (at timestamptz, user_name text, table_name text, operation text)
language sql stable security definer set search_path = pg_temp as $$
  select l.at, coalesce(u.display_name, u.username), l.table_name, l.detail ->> 'operation'
  from transfuser.audit_log l
  left join transfuser.app_user u on u.id = l.user_id
  where l.action = 'edit_after_submission'
    and (l.record_id = p_form or l.detail -> 'old' ->> 'monthly_id' = p_form::text or l.detail -> 'new' ->> 'monthly_id' = p_form::text)
    and transfuser.can_read_agency(coalesce(
      (select agency_id from transfuser.agency_annual_statistic where id = p_form),
      (select agency_id from transfuser.agency_monthly_report where id = p_form)))
  order by l.at desc
  limit 50
$$;

-- ------------------------------------------------------- calculated values
-- Program forms ask only for what the PCRs cannot tell us. Units and patients transfused come from the PCRs.
-- A PCR belongs to the month of its unit notified time (eTimes.03) in the agency's local time.
create function transfuser.product_category(p_code text, p_subtype text) returns text language sql immutable as $$
  select case p_code when '33389009' then 'whole_blood' when '71493000' then 'prbc'
    when '116861002' then case when p_subtype = 'dried_plasma' then 'dried_plasma' else 'plasma' end else 'other' end
$$;

create function transfuser.monthly_calculated(p_agency uuid, p_year integer, p_month integer) returns jsonb
language sql stable as $$
  with zone as (select transfuser.agency_zone(p_agency) as z),
  pcr as (
    select r.id, r.case_id from transfuser.ems_response r, zone
    where r.agency_id = p_agency
      and extract(year from r.unit_notified_at at time zone zone.z) = p_year
      and extract(month from r.unit_notified_at at time zone zone.z) = p_month),
  unit as (
    select t.response_id, pcr.case_id, t.supplier_id, t.complication, transfuser.product_category(t.product_code, t.product_subtype) as category
    from transfuser.transfusion t join pcr on pcr.id = t.response_id)
  select jsonb_build_object(
    'pcrs', (select count(*) from pcr),
    'patients_transfused', (select count(distinct case_id) from unit),
    'units_transfused', (select count(*) from unit),
    'complications_documented', (select count(*) from unit u
       where exists (select 1 from unnest(u.complication) c
         where not exists (select 1 from transfuser.choice_option o where o.set_code = 'eMedications.08' and o.code = c and o.label = 'None'))),
    'by_product', (select coalesce(jsonb_object_agg(category, n), '{}'::jsonb) from (select category, count(*) as n from unit group by category) x),
    'by_product_supplier', (select coalesce(jsonb_agg(jsonb_build_object('product_category', category, 'supplier_id', supplier_id, 'units', n)), '[]'::jsonb)
       from (select category, supplier_id, count(*) as n from unit group by category, supplier_id) x))
$$;

-- What should be on hand at the start of a month, worked out from the month before:
-- on hand at its start + received - transfused (counted from the PCRs) - returned - expired - wasted.
-- The monthly form shows this beside the figure entered by hand.
create function transfuser.monthly_carry_over(p_agency uuid, p_year integer, p_month integer) returns jsonb
language sql stable as $$
  with prev as (
    select m.id, m.report_year as y, m.report_month as mo from transfuser.agency_monthly_report m
    where m.agency_id = p_agency and m.report_year = case when p_month = 1 then p_year - 1 else p_year end
      and m.report_month = case when p_month = 1 then 12 else p_month - 1 end),
  used as (
    select x ->> 'product_category' as category, nullif(x ->> 'supplier_id', '')::uuid as supplier_id, (x ->> 'units')::int as n
    from prev, jsonb_array_elements(transfuser.monthly_calculated(p_agency, prev.y, prev.mo) -> 'by_product_supplier') x)
  select jsonb_build_object('previous_report', exists (select 1 from prev),
    -- The service area figures of the latest earlier report that has them (they rarely change from month to month).
    'service_area', (select jsonb_build_object('size', m.service_area_size, 'population', m.service_area_population, 'year', m.report_year, 'month', m.report_month)
       from transfuser.agency_monthly_report m
       where m.agency_id = p_agency and (m.report_year, m.report_month) < (p_year, p_month)
         and (m.service_area_size is not null or m.service_area_population is not null)
       order by m.report_year desc, m.report_month desc limit 1),
    'rows', coalesce((
    select jsonb_agg(jsonb_build_object('product_category', i.product_category, 'supplier_id', i.supplier_id,
      'expected', greatest(0, coalesce(i.units_on_hand, 0) + coalesce(i.units_received, 0) - coalesce(u.n, 0)
                             - coalesce(i.units_returned, 0) - coalesce(i.units_expired, 0) - coalesce(i.units_wasted, 0))))
    from prev join transfuser.agency_monthly_inventory i on i.monthly_id = prev.id
    -- Units given count against the row of their supplier; a row without a supplier takes the units of every
    -- supplier that has no row of its own for that product.
    left join lateral (
      select sum(x.n)::int as n from used x
      where x.category = i.product_category
        and (x.supplier_id = i.supplier_id
          or (i.supplier_id is null and not exists (select 1 from transfuser.agency_monthly_inventory j
                where j.monthly_id = prev.id and j.product_category = i.product_category and j.supplier_id = x.supplier_id)))) u on true), '[]'::jsonb))
$$;

-- The service area figures rarely change: when they are entered on a monthly report, later drafts of the same agency that
-- have none yet take them. A report that already has figures, and a submitted report, are never touched.
create function transfuser.service_area_forward() returns trigger language plpgsql security definer set search_path = pg_temp as $$
begin
  if new.service_area_size is null and new.service_area_population is null then return null; end if;
  update transfuser.agency_monthly_report m
     set service_area_size = new.service_area_size, service_area_population = new.service_area_population
   where m.agency_id = new.agency_id and (m.report_year, m.report_month) > (new.report_year, new.report_month)
     and m.status = 'draft' and m.service_area_size is null and m.service_area_population is null and m.is_demo = new.is_demo;
  return null;
end $$;
create trigger service_area_forward after insert or update of service_area_size, service_area_population on transfuser.agency_monthly_report
  for each row when (pg_trigger_depth() = 0) execute function transfuser.service_area_forward();

-- Annual statistics from the twelve monthly reports of a year. Counts are summed; the service area size and
-- population come from the latest month that has them. "complete" is true only when all twelve months are submitted.
create function transfuser.annual_from_monthly(p_agency uuid, p_year integer) returns jsonb
language sql stable as $$
  with m as (select * from transfuser.agency_monthly_report where agency_id = p_agency and report_year = p_year and status = 'submitted')
  select jsonb_build_object(
    'months_submitted', (select count(*) from m),
    'complete', (select count(*) = 12 from m),
    'values', jsonb_build_object(
      'scene_responses', (select sum(scene_responses) from m), 'total_responses', (select sum(total_responses) from m),
      'transport_volume', (select sum(transport_volume) from m), 'patient_contact_volume', (select sum(patient_contact_volume) from m),
      'billable_calls', (select sum(billable_calls) from m),
      'service_area_size', (select service_area_size from m where service_area_size is not null order by report_month desc limit 1),
      'service_area_population', (select service_area_population from m where service_area_population is not null order by report_month desc limit 1)))
$$;

-- -------------------------------------------------------------- suppliers
-- A request from an Agency Admin is always "requested". Only an Admin makes an approved supplier.
create function transfuser.supplier_request() returns trigger language plpgsql as $$
begin
  new.isbt_fin := nullif(upper(trim(new.isbt_fin)), '');
  if current_user = 'transfuser_app' and not transfuser.is_admin() then new.status := 'requested'; end if;
  if new.status = 'requested' and new.requested_by_agency_id is null then
    raise exception 'A supplier request needs the agency that asks for it' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger supplier_request before insert on transfuser.blood_supplier for each row execute function transfuser.supplier_request();

-- The request turned out to be a supplier that is already listed: point everything at the existing one and drop the request.
create function transfuser.merge_supplier(p_request uuid, p_into uuid) returns void
language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.is_admin() then raise exception 'Only an Admin can merge suppliers' using errcode = '42501'; end if;
  if p_request = p_into or not exists (select 1 from transfuser.blood_supplier where id = p_into and status = 'approved') then
    raise exception 'Choose an approved supplier to merge into' using errcode = '23514';
  end if;
  update transfuser.transfusion set supplier_id = p_into where supplier_id = p_request;
  -- inventory rows: add to an existing row for the same product, otherwise move the row
  update transfuser.agency_monthly_inventory k set
      units_received = coalesce(k.units_received, 0) + coalesce(d.units_received, 0), units_returned = coalesce(k.units_returned, 0) + coalesce(d.units_returned, 0),
      units_expired = coalesce(k.units_expired, 0) + coalesce(d.units_expired, 0), units_wasted = coalesce(k.units_wasted, 0) + coalesce(d.units_wasted, 0),
      units_on_hand = coalesce(k.units_on_hand, 0) + coalesce(d.units_on_hand, 0)
    from transfuser.agency_monthly_inventory d
    where d.supplier_id = p_request and k.supplier_id = p_into and k.monthly_id = d.monthly_id and k.product_category = d.product_category;
  delete from transfuser.agency_monthly_inventory d where d.supplier_id = p_request
    and exists (select 1 from transfuser.agency_monthly_inventory k where k.supplier_id = p_into and k.monthly_id = d.monthly_id and k.product_category = d.product_category);
  update transfuser.agency_monthly_inventory set supplier_id = p_into where supplier_id = p_request;
  perform transfuser.audit('blood_supplier', p_into, 'merge', jsonb_build_object('merged', p_request));
  delete from transfuser.blood_supplier where id = p_request;
end $$;
revoke execute on function transfuser.merge_supplier(uuid, uuid) from public;
grant execute on function transfuser.merge_supplier(uuid, uuid) to transfuser_app;

-- The first five characters of an ISBT 128 unit number are the facility identification number of the facility
-- that collected the unit. When they match a supplier, the supplier is filled in.
create function transfuser.supplier_from_unit_number() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_unit text := upper(regexp_replace(coalesce(new.unit_number, ''), '^[=\s]+', ''));
begin
  if new.supplier_id is null and length(v_unit) >= 5 then
    select id into new.supplier_id from transfuser.blood_supplier
      where status = 'approved' and active and isbt_fin = left(v_unit, 5) order by created_at limit 1;
  end if;
  return new;
end $$;
create trigger supplier_from_unit_number before insert or update of unit_number, supplier_id on transfuser.transfusion
  for each row execute function transfuser.supplier_from_unit_number();

-- ------------------------------------------------- NASEMSO transfusion rule
-- A response with the procedure 116859006 (Transfusion of blood product) must have at least one transfusion row,
-- and a response with a transfusion row must have that procedure. Checked when the transaction commits.
create function transfuser.check_transfusion_rule() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_response uuid;
  v_procedure boolean;
  v_transfusion boolean;
begin
  if tg_op = 'DELETE' then v_response := old.response_id; else v_response := new.response_id; end if;
  if not exists (select 1 from transfuser.ems_response where id = v_response) then return null; end if;
  v_procedure := exists (select 1 from transfuser.procedure_performed where response_id = v_response and procedure_code = '116859006');
  v_transfusion := exists (select 1 from transfuser.transfusion where response_id = v_response);
  if v_procedure and not v_transfusion then
    raise exception 'NASEMSO rule: the procedure "Transfusion of blood product" (116859006) needs at least one blood product row'
      using errcode = '23514';
  elsif v_transfusion and not v_procedure then
    raise exception 'NASEMSO rule: a blood product row needs the procedure "Transfusion of blood product" (116859006)'
      using errcode = '23514';
  end if;
  return null;
end $$;
create constraint trigger transfusion_rule after insert or update or delete on transfuser.procedure_performed
  deferrable initially deferred for each row execute function transfuser.check_transfusion_rule();
create constraint trigger transfusion_rule after insert or update or delete on transfuser.transfusion
  deferrable initially deferred for each row execute function transfuser.check_transfusion_rule();


-- ------------------------------------------------- codes that were not in a list
-- An import keeps a code that is not in its list: it joins the list as category "unlisted", inactive, so it is counted,
-- shown as "not in the list" and kept off the pick lists. An Admin can name it and put it on the list for good.
create function transfuser.set_unlisted_code(p_set text, p_code text, p_label text, p_listed boolean) returns void
language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.is_admin() then raise exception 'Only an Admin can change the lists' using errcode = '42501'; end if;
  if nullif(btrim(p_label), '') is null then raise exception 'Give the code a name' using errcode = '23514'; end if;
  update transfuser.choice_option set label = btrim(p_label),
      category = case when p_listed then 'added' else category end,   -- kept when the lists are reloaded
      active = case when p_listed then true else active end,
      sort_order = case when p_listed then (select coalesce(max(sort_order), 0) + 1 from transfuser.choice_option where set_code = p_set and sort_order < 9999) else sort_order end
    where set_code = p_set and code = p_code and category = 'unlisted';
  if not found then raise exception 'That code is not waiting to be listed' using errcode = '23514'; end if;
  perform transfuser.audit('choice_option', null, case when p_listed then 'list_code' else 'name_code' end,
    jsonb_build_object('set', p_set, 'code', p_code, 'label', btrim(p_label)));
end $$;
revoke execute on function transfuser.set_unlisted_code(text, text, text, boolean) from public;
grant execute on function transfuser.set_unlisted_code(text, text, text, boolean) to transfuser_app;

-- ------------------------------------------------------------ patient cases
-- One patient can have several PCRs: a first-response unit and the ambulance, ground EMS and a helicopter,
-- or a fire department that carries the blood and an agency that transports. Every EMS response belongs to a
-- patient case. Linked PCRs share the case. The PCR of the unit that transported the patient is the master record.
-- Each case gets a registry number, TFR-<year of the incident>-<running number>: TransfuseR's own number for one
-- patient on one incident. Linked PCRs and the hospital record share it. It is not an identifier.
create sequence transfuser.registry_number_seq;
create function transfuser.new_case(p_demo boolean, p_year integer) returns uuid language sql security definer set search_path = pg_temp as $$
  insert into transfuser.patient_case (is_demo, registry_number)
  values (coalesce(p_demo, false), format('TFR-%s-%s', coalesce(p_year, extract(year from now())::int), lpad(nextval('transfuser.registry_number_seq')::text, 6, '0')))
  returning id
$$;
create function transfuser.registry_number(p_case uuid) returns text language sql stable security definer set search_path = pg_temp as $$
  select registry_number from transfuser.patient_case where id = p_case
$$;

-- Choose the master record and remove a case that has no PCR left.
create function transfuser.refresh_case(p_case uuid) returns void language plpgsql security definer set search_path = pg_temp as $$
declare
  v_best uuid;
begin
  if p_case is null then return; end if;
  if not exists (select 1 from transfuser.ems_response where case_id = p_case) then
    delete from transfuser.patient_case where id = p_case;
    return;
  end if;
  -- Transport by this unit (eDisposition.30 = 4230001 or 4230003) first, then a recorded destination,
  -- then the latest arrival at the destination.
  select r.id into v_best from transfuser.ems_response r where r.case_id = p_case
    order by (r.transport_disposition in ('4230001', '4230003')) desc nulls last, (r.destination_facility_id is not null) desc,
             r.arrived_destination_at desc nulls last, r.unit_notified_at, r.id
    limit 1;
  update transfuser.patient_case c set master_response_id = v_best, master_locked = false
    where c.id = p_case
      and (c.master_response_id is null or not c.master_locked
           or not exists (select 1 from transfuser.ems_response r where r.id = c.master_response_id and r.case_id = p_case))
      and c.master_response_id is distinct from v_best;
end $$;
revoke execute on function transfuser.refresh_case(uuid) from public;

-- Runs as the caller: the application can never choose or change a case itself. Only the linking functions can.
create function transfuser.assign_case() returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    if current_user = 'transfuser_app' then new.case_id := null; end if;
    if new.case_id is null then
      new.case_id := transfuser.new_case(new.is_demo, extract(year from new.unit_notified_at at time zone transfuser.agency_zone(new.agency_id))::int);
    end if;
  elsif current_user = 'transfuser_app' and new.case_id is distinct from old.case_id then
    raise exception 'PCRs are linked and unlinked with the linking functions' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger zz_assign_case before insert or update on transfuser.ems_response for each row execute function transfuser.assign_case();

create function transfuser.case_changed() returns trigger language plpgsql security definer set search_path = pg_temp as $$
begin
  if tg_op <> 'INSERT' then perform transfuser.refresh_case(old.case_id); end if;
  if tg_op <> 'DELETE' and (tg_op = 'INSERT' or new.case_id is distinct from old.case_id
      or new.transport_disposition is distinct from old.transport_disposition
      or new.destination_facility_id is distinct from old.destination_facility_id
      or new.arrived_destination_at is distinct from old.arrived_destination_at) then
    perform transfuser.refresh_case(new.case_id);
  end if;
  return null;
end $$;
create trigger case_changed after insert or update or delete on transfuser.ems_response for each row execute function transfuser.case_changed();

-- PCRs that could belong to the same patient: PCRs of the same agency with the same incident number (listed first),
-- other responses within p_hours of this one, or the given ids. An incident number is the same for every unit and
-- every patient of an agency on an incident, so it suggests a link but never makes one.
-- Shows what is needed to recognise the patient, and no identifiers.
create function transfuser.link_candidates(p_response uuid, p_hours integer default 24, p_ids uuid[] default null)
returns table (response_id uuid, case_id uuid, registry_number text, agency_name text, unit_call_sign text, unit_notified_at timestamptz, age integer, sex text,
               destination_name text, transport_disposition text, units integer, linked_pcrs integer, same_incident boolean)
language plpgsql stable security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_agency(transfuser.response_agency(p_response)) then
    raise exception 'Not allowed to link this PCR' using errcode = '42501';
  end if;
  return query
    select c.id, c.case_id, pc.registry_number, a.name, c.unit_call_sign, c.unit_notified_at, c.age,
           (select o.label from transfuser.choice_option o where o.set_code = 'ePatient.25' and o.code = c.sex),
           f.name,
           (select o.label from transfuser.choice_option o where o.set_code = 'eDisposition.30' and o.code = c.transport_disposition),
           (select count(*)::int from transfuser.transfusion t where t.response_id = c.id),
           (select count(*)::int from transfuser.ems_response x where x.case_id = c.case_id),
           s.same
    from transfuser.ems_response me
    join transfuser.ems_response c on c.case_id <> me.case_id and c.is_demo = me.is_demo
    join transfuser.patient_case pc on pc.id = c.case_id
    join transfuser.agency a on a.id = c.agency_id
    left join transfuser.facility f on f.id = c.destination_facility_id
    cross join lateral (select c.agency_id = me.agency_id and exists (
        select 1 from transfuser_phi.response_identifier mi join transfuser_phi.response_identifier ci on ci.incident_number = mi.incident_number
        where mi.response_id = me.id and ci.response_id = c.id) as same) s
    where me.id = p_response
      and case when p_ids is null
               then s.same or c.unit_notified_at between me.unit_notified_at - make_interval(hours => p_hours) and me.unit_notified_at + make_interval(hours => p_hours)
               else c.id = any (p_ids) end
    order by s.same desc, abs(extract(epoch from c.unit_notified_at - me.unit_notified_at))
    limit 50;
end $$;

-- Link the PCR p_response (which the user can write) to the patient of p_other. Returns the case they now share.
create function transfuser.link_responses(p_response uuid, p_other uuid) returns uuid
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_mine transfuser.ems_response;
  v_other transfuser.ems_response;
  v_keep uuid;
  v_drop uuid;
begin
  select * into v_mine from transfuser.ems_response where id = p_response;
  select * into v_other from transfuser.ems_response where id = p_other;
  if v_mine.id is null or v_other.id is null then raise exception 'PCR not found' using errcode = '23503'; end if;
  if not transfuser.can_write_agency(v_mine.agency_id) then raise exception 'Not allowed to link this PCR' using errcode = '42501'; end if;
  if v_mine.case_id = v_other.case_id then return v_mine.case_id; end if;
  if v_mine.is_demo <> v_other.is_demo then raise exception 'A demo record cannot be linked to a real record' using errcode = '23514'; end if;
  if exists (select 1 from transfuser.hospital_encounter where case_id = v_mine.case_id)
     and exists (select 1 from transfuser.hospital_encounter where case_id = v_other.case_id) then
    raise exception 'Both patients already have a hospital follow-up record. Remove one of them before linking.' using errcode = '23514';
  end if;
  -- Keep the case that has the hospital follow-up; otherwise keep the case that was opened first, so the patient
  -- keeps the registry number that was given first. The other registry number is retired and never used again.
  if exists (select 1 from transfuser.hospital_encounter where case_id = v_mine.case_id) then
    v_keep := v_mine.case_id; v_drop := v_other.case_id;
  elsif exists (select 1 from transfuser.hospital_encounter where case_id = v_other.case_id) then
    v_keep := v_other.case_id; v_drop := v_mine.case_id;
  else
    select c.id into v_keep from transfuser.patient_case c where c.id in (v_mine.case_id, v_other.case_id)
      order by split_part(c.registry_number, '-', 3)::bigint nulls last, c.id limit 1;
    v_drop := case when v_keep = v_mine.case_id then v_other.case_id else v_mine.case_id end;
  end if;
  perform transfuser.audit('patient_case', v_drop, 'registry_number_retired', jsonb_build_object('registry_number', transfuser.registry_number(v_drop), 'merged_into', transfuser.registry_number(v_keep)));
  update transfuser.patient_case set master_locked = false where id = v_keep;
  update transfuser.ems_response set case_id = v_keep where case_id = v_drop;
  perform transfuser.refresh_case(v_keep);
  perform transfuser.audit('patient_case', v_keep, 'link', jsonb_build_object('response', p_response, 'linked_to', p_other, 'merged_case', v_drop,
    'registry_number', transfuser.registry_number(v_keep)));
  return v_keep;
end $$;

-- Take one PCR out of its case. It becomes a patient of its own. The hospital follow-up stays with the others.
create function transfuser.unlink_response(p_response uuid) returns uuid
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_row transfuser.ems_response;
  v_new uuid;
begin
  select * into v_row from transfuser.ems_response where id = p_response;
  if v_row.id is null then raise exception 'PCR not found' using errcode = '23503'; end if;
  if not transfuser.can_write_case(v_row.case_id) then raise exception 'Not allowed to unlink this PCR' using errcode = '42501'; end if;
  if (select count(*) from transfuser.ems_response where case_id = v_row.case_id) < 2 then
    raise exception 'This PCR is not linked to another PCR' using errcode = '23514';
  end if;
  v_new := transfuser.new_case(v_row.is_demo, extract(year from v_row.unit_notified_at at time zone transfuser.agency_zone(v_row.agency_id))::int);
  update transfuser.ems_response set case_id = v_new where id = p_response;
  perform transfuser.audit('patient_case', v_row.case_id, 'unlink', jsonb_build_object('response', p_response, 'new_case', v_new));
  return v_new;
end $$;

-- Choose the master record by hand, when the automatic choice (the transporting unit) is not right.
create function transfuser.set_case_master(p_response uuid) returns void
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_case uuid;
begin
  select case_id into v_case from transfuser.ems_response where id = p_response;
  if v_case is null then raise exception 'PCR not found' using errcode = '23503'; end if;
  if not transfuser.can_write_case(v_case) then raise exception 'Not allowed to change this patient''s master record' using errcode = '42501'; end if;
  update transfuser.patient_case set master_response_id = p_response, master_locked = true where id = v_case;
  perform transfuser.audit('patient_case', v_case, 'set_master', jsonb_build_object('response', p_response));
end $$;

revoke execute on function transfuser.link_responses(uuid, uuid), transfuser.unlink_response(uuid), transfuser.set_case_master(uuid),
  transfuser.link_candidates(uuid, integer, uuid[]) from public;
grant execute on function transfuser.link_responses(uuid, uuid), transfuser.unlink_response(uuid), transfuser.set_case_master(uuid),
  transfuser.link_candidates(uuid, integer, uuid[]) to transfuser_app;

-- A hospital follow-up belongs to the hospital the patient was taken to.
create function transfuser.check_encounter_destination() returns trigger language plpgsql security definer set search_path = pg_temp as $$
begin
  if exists (select 1 from transfuser.ems_response r where r.case_id = new.case_id and r.destination_facility_id is not null)
     and not exists (select 1 from transfuser.ems_response r where r.case_id = new.case_id and r.destination_facility_id = new.facility_id) then
    raise exception 'This patient was taken to a different hospital' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger check_destination before insert or update of case_id, facility_id on transfuser.hospital_encounter
  for each row execute function transfuser.check_encounter_destination();

-- Limited view of a patient case for the hospital follow-up form: no identifiers.
create function transfuser.case_summary(p_case uuid)
returns table (case_id uuid, unit_notified_at timestamptz, agency_name text, destination_name text, transfusion_count integer,
               pcr_count integer, agencies text, registry_number text)
language sql stable security definer set search_path = pg_temp as $$
  select c.id,
         (select min(r.unit_notified_at) from transfuser.ems_response r where r.case_id = c.id),
         a.name, f.name,
         (select count(*)::int from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id where r.case_id = c.id),
         (select count(*)::int from transfuser.ems_response r where r.case_id = c.id),
         (select string_agg(distinct x.name, ', ') from transfuser.ems_response r join transfuser.agency x on x.id = r.agency_id where r.case_id = c.id),
         c.registry_number
  from transfuser.patient_case c
  left join transfuser.ems_response m on m.id = c.master_response_id
  left join transfuser.agency a on a.id = m.agency_id
  left join transfuser.facility f on f.id = m.destination_facility_id
  where c.id = p_case
    and (transfuser.can_read_case(c.id)
      or exists (select 1 from transfuser.ems_response r where r.case_id = c.id and transfuser.can_read_facility(r.destination_facility_id))
      or exists (select 1 from transfuser.hospital_encounter e where e.case_id = c.id and transfuser.can_read_facility(e.facility_id)))
$$;

-- -------------------------------------------------------------------- PHI
-- Identifiers are never selected directly by the application. Every function below checks the caller's grants
-- and writes one row to transfuser_phi.phi_access_log for each record read, written or searched.
create function transfuser_phi.log_access(p_action text, p_table text, p_record uuid, p_fields text) returns void
language sql security definer set search_path = pg_temp as $$
  insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo)
  values (transfuser.current_user_id(), p_action, p_table, p_record, p_fields, transfuser.is_demo_user())
$$;
revoke execute on function transfuser_phi.log_access(text, text, uuid, text) from public;

create function transfuser_phi.can_phi_response(p_response uuid) returns boolean
language sql stable security definer set search_path = pg_temp as $$
  select transfuser.can_write_agency(transfuser.response_agency(p_response))
      or exists (select 1 from transfuser.hospital_encounter e join transfuser.ems_response r on r.case_id = e.case_id
                 where r.id = p_response and transfuser.can_write_facility(e.facility_id))
$$;

create function transfuser_phi.get_response_identifiers(p_responses uuid[])
returns table (response_id uuid, pcr_number text, incident_number text, response_number text)
language plpgsql security definer set search_path = pg_temp as $$
#variable_conflict use_column
begin
  return query
    with allowed as (
      select i.* from transfuser_phi.response_identifier i
      where i.response_id = any (p_responses) and transfuser_phi.can_phi_response(i.response_id)),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo)
      select transfuser.current_user_id(), 'read', 'response_identifier', a.response_id,
             'pcr_number,incident_number,response_number', transfuser.is_demo_user()
      from allowed a returning 1)
    select a.response_id, a.pcr_number, a.incident_number, a.response_number
    from allowed a where (select count(*) from logged) >= 0;
end $$;

-- A PCR number (eRecord.01) is always kept for a unit and patient. An import brings the number of the source system
-- (ESO issues a long hexadecimal value). A manual entry without one gets a short number made here from the response
-- number (eResponse.04), else the incident number (eResponse.03), with a sequence so each patient of the unit differs.
create function transfuser_phi.make_pcr_number(p_agency uuid, p_incident text, p_response_number text) returns text
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_base text := coalesce(nullif(p_response_number, ''), nullif(p_incident, ''));
  v_n int := 1;
  v_try text;
begin
  loop
    v_try := case when v_base is null then 'TF-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8)) else v_base || '-' || v_n end;
    exit when not exists (select 1 from transfuser_phi.response_identifier i join transfuser.ems_response r on r.id = i.response_id
                          where i.pcr_number = v_try and r.agency_id = p_agency);
    v_n := v_n + 1;
  end loop;
  return v_try;
end $$;

create function transfuser_phi.set_response_identifier(p_response uuid, p_pcr text, p_incident text, p_response_number text, p_source text default null)
returns void language plpgsql security definer set search_path = pg_temp as $$
declare
  v_agency uuid := transfuser.response_agency(p_response);
  v_pcr text := nullif(p_pcr, '');
  v_source text := nullif(p_source, '');
begin
  if not transfuser.can_write_agency(v_agency) then
    raise exception 'Not allowed to write identifiers for this response' using errcode = '42501';
  end if;
  if v_pcr is not null and exists (
       select 1 from transfuser_phi.response_identifier i join transfuser.ems_response r on r.id = i.response_id
       where i.pcr_number = v_pcr and i.response_id <> p_response and r.agency_id = v_agency) then
    raise exception 'PCR number % is already used by another PCR of this agency', v_pcr using errcode = '23505';
  end if;
  if v_pcr is null then
    v_pcr := (select i.pcr_number from transfuser_phi.response_identifier i where i.response_id = p_response);
    if v_pcr is null then v_pcr := transfuser_phi.make_pcr_number(v_agency, p_incident, p_response_number); v_source := 'TransfuseR'; end if;
  end if;
  insert into transfuser_phi.response_identifier as i (response_id, pcr_number, pcr_number_source, incident_number, response_number)
  values (p_response, v_pcr, coalesce(v_source, 'TransfuseR'), nullif(p_incident, ''), nullif(p_response_number, ''))
  on conflict on constraint response_identifier_response_id_key do update
    set pcr_number = excluded.pcr_number, incident_number = excluded.incident_number, response_number = excluded.response_number,
        pcr_number_source = case when excluded.pcr_number is distinct from i.pcr_number then excluded.pcr_number_source else i.pcr_number_source end;
  perform transfuser_phi.log_access('write', 'response_identifier', p_response, 'pcr_number,incident_number,response_number');
end $$;

create function transfuser_phi.get_encounter_identifiers(p_encounters uuid[])
returns table (encounter_id uuid, mrn text, csn text)
language plpgsql security definer set search_path = pg_temp as $$
#variable_conflict use_column
begin
  return query
    with allowed as (
      select i.* from transfuser_phi.encounter_identifier i
      where i.encounter_id = any (p_encounters) and transfuser.can_write_facility(transfuser.encounter_facility(i.encounter_id))),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo)
      select transfuser.current_user_id(), 'read', 'encounter_identifier', a.encounter_id, 'mrn,csn', transfuser.is_demo_user()
      from allowed a returning 1)
    select a.encounter_id, a.mrn, a.csn from allowed a where (select count(*) from logged) >= 0;
end $$;

-- The medical record number (this patient, every encounter at the hospital) and the chart number, or CSN (this
-- patient, this encounter). A value that is not given (null) is left as it is; an empty value clears it.
create function transfuser_phi.set_encounter_identifier(p_encounter uuid, p_mrn text, p_csn text default null)
returns void language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_facility(transfuser.encounter_facility(p_encounter)) then
    raise exception 'Not allowed to write identifiers for this follow-up' using errcode = '42501';
  end if;
  insert into transfuser_phi.encounter_identifier as i (encounter_id, mrn, csn) values (p_encounter, nullif(p_mrn, ''), nullif(p_csn, ''))
  on conflict on constraint encounter_identifier_encounter_id_key do update
    set mrn = case when p_mrn is null then i.mrn else excluded.mrn end, csn = case when p_csn is null then i.csn else excluded.csn end;
  perform transfuser_phi.log_access('write', 'encounter_identifier', p_encounter, 'mrn,csn');
end $$;

-- A follow-up is opened from the pick lists of the new follow-up form (transfuser_phi.followup_candidates), which
-- name the PCR of the transporting unit. This returns the patient of that PCR when it is the master record and
-- the patient was taken to the hospital.
create function transfuser.followup_case(p_response uuid, p_facility uuid) returns uuid
language plpgsql stable security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_facility(p_facility) then
    raise exception 'Not allowed to create follow-up records for this hospital' using errcode = '42501';
  end if;
  return (select c.id from transfuser.patient_case c join transfuser.ems_response r on r.id = c.master_response_id
          where r.id = p_response and r.destination_facility_id = p_facility);
end $$;
grant execute on function transfuser.followup_case(uuid, uuid) to transfuser_app;

-- The PCR numbers of every PCR of a patient, for users who may see identifiers of that PCR. Each read is logged.
create function transfuser_phi.get_case_identifiers(p_case uuid)
returns table (response_id uuid, agency_name text, is_master boolean, pcr_number text, incident_number text)
language plpgsql security definer set search_path = pg_temp as $$
#variable_conflict use_column
begin
  return query
    with allowed as (
      select r.id, a.name, r.id = c.master_response_id as is_master, i.pcr_number, i.incident_number, r.unit_notified_at
      from transfuser.ems_response r
      join transfuser.patient_case c on c.id = r.case_id
      join transfuser.agency a on a.id = r.agency_id
      left join transfuser_phi.response_identifier i on i.response_id = r.id
      where r.case_id = p_case and transfuser_phi.can_phi_response(r.id)),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo)
      select transfuser.current_user_id(), 'read', 'response_identifier', a.id, 'pcr_number,incident_number', transfuser.is_demo_user()
      from allowed a returning 1)
    select a.id, a.name, a.is_master, a.pcr_number, a.incident_number from allowed a
    where (select count(*) from logged) >= 0
    order by a.is_master desc, a.unit_notified_at;
end $$;

-- The pick lists of the new follow-up form: patients taken to this hospital who have no follow-up yet.
-- One row per patient, with the incident number and PCR number of the transporting unit (the master record).
create function transfuser_phi.followup_candidates(p_facility uuid)
returns table (response_id uuid, case_id uuid, registry_number text, agency_name text, incident_number text, pcr_number text,
               unit_call_sign text, unit_notified_at timestamptz, zone text)
language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_facility(p_facility) then
    raise exception 'Not allowed to create follow-up records for this hospital' using errcode = '42501';
  end if;
  return query
    with waiting as (
      select r.id, r.case_id, c.registry_number, a.name, i.incident_number, i.pcr_number, r.unit_call_sign, r.unit_notified_at,
             transfuser.zone_name(a.time_zone, a.daylight_savings) as zone
      from transfuser.patient_case c
      join transfuser.ems_response r on r.id = c.master_response_id
      join transfuser.agency a on a.id = r.agency_id
      join transfuser_phi.response_identifier i on i.response_id = r.id
      where r.destination_facility_id = p_facility and i.pcr_number is not null and i.incident_number is not null
        and not exists (select 1 from transfuser.hospital_encounter e where e.case_id = c.id)
      order by r.unit_notified_at desc
      limit 300),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_demo)
      select transfuser.current_user_id(), 'read', 'response_identifier', w.id, 'pcr_number,incident_number (follow-up list)', transfuser.is_demo_user()
      from waiting w returning 1)
    select w.id, w.case_id, w.registry_number, w.name, w.incident_number, w.pcr_number, w.unit_call_sign, w.unit_notified_at, w.zone
    from waiting w where (select count(*) from logged) >= 0
    order by w.unit_notified_at desc;
end $$;

-- The hospitals that have a patient waiting for a follow-up (the pick list of the new follow-up form starts here): a patient
-- taken there by the transporting unit (the master PCR) with no follow-up yet and the identifiers that form asks for.
-- Only hospitals the caller may enter data for. Returns counts, no identifiers.
create function transfuser_phi.followup_hospitals()
returns table (facility_id uuid, waiting integer)
language sql stable security definer set search_path = pg_temp as $$
  select r.destination_facility_id, count(*)::int
  from transfuser.patient_case c
  join transfuser.ems_response r on r.id = c.master_response_id
  join transfuser_phi.response_identifier i on i.response_id = r.id
  where r.destination_facility_id is not null and i.pcr_number is not null and i.incident_number is not null
    and transfuser.can_write_facility(r.destination_facility_id)
    and not exists (select 1 from transfuser.hospital_encounter e where e.case_id = c.id)
  group by r.destination_facility_id
$$;
revoke execute on function transfuser_phi.followup_hospitals() from public;
grant execute on function transfuser_phi.followup_hospitals() to transfuser_app;

-- Find PCRs to link by an exact PCR number, incident number or registry number, across agencies. The search is logged.
create function transfuser_phi.find_link_candidates(p_response uuid, p_number text) returns uuid[]
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_ids uuid[];
begin
  if not transfuser.can_write_agency(transfuser.response_agency(p_response)) then
    raise exception 'Not allowed to link this PCR' using errcode = '42501';
  end if;
  select coalesce(array_agg(r.id), '{}') into v_ids
    from transfuser.ems_response r
    left join transfuser_phi.response_identifier i on i.response_id = r.id
    left join transfuser.patient_case c on c.id = r.case_id
    where r.id <> p_response and (i.pcr_number = p_number or i.incident_number = p_number or c.registry_number = upper(p_number));
  perform transfuser_phi.log_access('search', 'response_identifier', p_response, 'pcr_number,incident_number (link search)');
  return v_ids;
end $$;

revoke execute on all functions in schema transfuser_phi from public;
grant execute on function transfuser_phi.get_response_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_response_identifier(uuid, text, text, text, text) to transfuser_app;
grant execute on function transfuser_phi.get_encounter_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_encounter_identifier(uuid, text, text) to transfuser_app;
grant execute on function transfuser_phi.get_case_identifiers(uuid) to transfuser_app;
grant execute on function transfuser_phi.find_link_candidates(uuid, text) to transfuser_app;
grant execute on function transfuser_phi.followup_candidates(uuid) to transfuser_app;
grant execute on function transfuser_phi.followup_hospitals() to transfuser_app;

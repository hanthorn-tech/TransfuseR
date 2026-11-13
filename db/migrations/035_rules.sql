-- Business rules, audit logging and the PHI access functions.

-- ------------------------------------------------------------------ audit
create function transfuser.is_dummy_user() returns boolean language sql stable security definer set search_path = pg_temp as $$
  select coalesce((select is_dummy from transfuser.app_user where id = transfuser.current_user_id()), false)
$$;

create function transfuser.audit(p_table text, p_record uuid, p_action text, p_detail jsonb) returns void
language sql security definer set search_path = pg_temp as $$
  insert into transfuser.audit_log (user_id, table_name, record_id, action, detail, is_dummy)
  values (transfuser.current_user_id(), p_table, p_record, p_action, p_detail, transfuser.is_dummy_user())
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
create trigger log_submitted_edit after insert or update or delete on transfuser.agency_monthly_supplier for each row execute function transfuser.log_submitted_edit('child');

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

-- A hospital follow-up belongs to the hospital the patient was taken to.
create function transfuser.check_encounter_destination() returns trigger language plpgsql security definer set search_path = pg_temp as $$
declare
  v_destination uuid;
begin
  select destination_facility_id into v_destination from transfuser.ems_response where id = new.response_id;
  if v_destination is not null and v_destination <> new.facility_id then
    raise exception 'This EMS response was taken to a different hospital' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger check_destination before insert or update of response_id, facility_id on transfuser.hospital_encounter
  for each row execute function transfuser.check_encounter_destination();

-- Limited view of an EMS response for the hospital follow-up form.
create function transfuser.response_summary(p_response uuid)
returns table (response_id uuid, unit_notified_at timestamptz, agency_name text, destination_name text, transfusion_count integer)
language sql stable security definer set search_path = pg_temp as $$
  select r.id, r.unit_notified_at, a.name, f.name, (select count(*)::int from transfuser.transfusion t where t.response_id = r.id)
  from transfuser.ems_response r
  join transfuser.agency a on a.id = r.agency_id
  left join transfuser.facility f on f.id = r.destination_facility_id
  where r.id = p_response
    and (transfuser.can_read_agency(r.agency_id)
      or transfuser.can_read_facility(r.destination_facility_id)
      or exists (select 1 from transfuser.hospital_encounter e where e.response_id = r.id and transfuser.can_read_facility(e.facility_id)))
$$;

-- -------------------------------------------------------------------- PHI
-- Identifiers are never selected directly by the application. Every function below checks the caller's grants
-- and writes one row to transfuser_phi.phi_access_log for each record read, written or searched.
create function transfuser_phi.log_access(p_action text, p_table text, p_record uuid, p_fields text) returns void
language sql security definer set search_path = pg_temp as $$
  insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_dummy)
  values (transfuser.current_user_id(), p_action, p_table, p_record, p_fields, transfuser.is_dummy_user())
$$;
revoke execute on function transfuser_phi.log_access(text, text, uuid, text) from public;

create function transfuser_phi.can_phi_response(p_response uuid) returns boolean
language sql stable security definer set search_path = pg_temp as $$
  select transfuser.can_write_agency(transfuser.response_agency(p_response))
      or exists (select 1 from transfuser.hospital_encounter e where e.response_id = p_response and transfuser.can_write_facility(e.facility_id))
$$;

create function transfuser_phi.get_response_identifiers(p_responses uuid[])
returns table (response_id uuid, pcr_number text, incident_number text, response_number text, incident_city text, incident_zip text)
language plpgsql security definer set search_path = pg_temp as $$
#variable_conflict use_column
begin
  return query
    with allowed as (
      select i.* from transfuser_phi.response_identifier i
      where i.response_id = any (p_responses) and transfuser_phi.can_phi_response(i.response_id)),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_dummy)
      select transfuser.current_user_id(), 'read', 'response_identifier', a.response_id,
             'pcr_number,incident_number,response_number,incident_city,incident_zip', transfuser.is_dummy_user()
      from allowed a returning 1)
    select a.response_id, a.pcr_number, a.incident_number, a.response_number, a.incident_city, a.incident_zip
    from allowed a where (select count(*) from logged) >= 0;
end $$;

create function transfuser_phi.set_response_identifier(p_response uuid, p_pcr text, p_incident text, p_response_number text, p_city text, p_zip text)
returns void language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_agency(transfuser.response_agency(p_response)) then
    raise exception 'Not allowed to write identifiers for this response' using errcode = '42501';
  end if;
  insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number, response_number, incident_city, incident_zip)
  values (p_response, nullif(p_pcr, ''), nullif(p_incident, ''), nullif(p_response_number, ''), nullif(p_city, ''), nullif(p_zip, ''))
  on conflict on constraint response_identifier_response_id_key do update
    set pcr_number = excluded.pcr_number, incident_number = excluded.incident_number, response_number = excluded.response_number,
        incident_city = excluded.incident_city, incident_zip = excluded.incident_zip;
  perform transfuser_phi.log_access('write', 'response_identifier', p_response, 'pcr_number,incident_number,response_number,incident_city,incident_zip');
end $$;

create function transfuser_phi.get_encounter_identifiers(p_encounters uuid[])
returns table (encounter_id uuid, mrn text)
language plpgsql security definer set search_path = pg_temp as $$
#variable_conflict use_column
begin
  return query
    with allowed as (
      select i.* from transfuser_phi.encounter_identifier i
      where i.encounter_id = any (p_encounters) and transfuser.can_write_facility(transfuser.encounter_facility(i.encounter_id))),
    logged as (
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_dummy)
      select transfuser.current_user_id(), 'read', 'encounter_identifier', a.encounter_id, 'mrn', transfuser.is_dummy_user()
      from allowed a returning 1)
    select a.encounter_id, a.mrn from allowed a where (select count(*) from logged) >= 0;
end $$;

create function transfuser_phi.set_encounter_identifier(p_encounter uuid, p_mrn text)
returns void language plpgsql security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_facility(transfuser.encounter_facility(p_encounter)) then
    raise exception 'Not allowed to write identifiers for this follow-up' using errcode = '42501';
  end if;
  insert into transfuser_phi.encounter_identifier (encounter_id, mrn) values (p_encounter, nullif(p_mrn, ''))
  on conflict on constraint encounter_identifier_encounter_id_key do update set mrn = excluded.mrn;
  perform transfuser_phi.log_access('write', 'encounter_identifier', p_encounter, 'mrn');
end $$;

-- Hospital follow-up is linked to an EMS response by PCR number and incident number.
create function transfuser_phi.find_response_for_followup(p_pcr text, p_incident text, p_facility uuid) returns uuid
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_response uuid;
begin
  if not transfuser.can_write_facility(p_facility) then
    raise exception 'Not allowed to create follow-up records for this hospital' using errcode = '42501';
  end if;
  select r.id into v_response
    from transfuser_phi.response_identifier i
    join transfuser.ems_response r on r.id = i.response_id
    where i.pcr_number = p_pcr and i.incident_number = p_incident
      and (r.destination_facility_id = p_facility or r.destination_facility_id is null)
    limit 1;
  perform transfuser_phi.log_access('search', 'response_identifier', v_response, 'pcr_number,incident_number');
  return v_response;
end $$;

revoke execute on all functions in schema transfuser_phi from public;
grant execute on function transfuser_phi.get_response_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_response_identifier(uuid, text, text, text, text, text) to transfuser_app;
grant execute on function transfuser_phi.get_encounter_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_encounter_identifier(uuid, text) to transfuser_app;
grant execute on function transfuser_phi.find_response_for_followup(text, text, uuid) to transfuser_app;

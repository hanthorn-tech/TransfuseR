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

-- ------------------------------------------------------------ patient cases
-- One patient can have several PCRs: a first-response unit and the ambulance, ground EMS and a helicopter,
-- or a fire department that carries the blood and an agency that transports. Every EMS response belongs to a
-- patient case. Linked PCRs share the case. The PCR of the unit that transported the patient is the master record.
create function transfuser.new_case(p_dummy boolean) returns uuid language sql security definer set search_path = pg_temp as $$
  insert into transfuser.patient_case (is_dummy) values (coalesce(p_dummy, false)) returning id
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
    if new.case_id is null then new.case_id := transfuser.new_case(new.is_dummy); end if;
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

-- PCRs that could belong to the same patient: other responses within p_hours of this one, or the given ids.
-- Shows what is needed to recognise the patient, and no identifiers.
create function transfuser.link_candidates(p_response uuid, p_hours integer default 24, p_ids uuid[] default null)
returns table (response_id uuid, case_id uuid, agency_name text, unit_call_sign text, unit_notified_at timestamptz, age integer, sex text,
               destination_name text, transport_disposition text, units integer, linked_pcrs integer)
language plpgsql stable security definer set search_path = pg_temp as $$
begin
  if not transfuser.can_write_agency(transfuser.response_agency(p_response)) then
    raise exception 'Not allowed to link this PCR' using errcode = '42501';
  end if;
  return query
    select c.id, c.case_id, a.name, c.unit_call_sign, c.unit_notified_at, c.age,
           (select o.label from transfuser.choice_option o where o.set_code = 'ePatient.25' and o.code = c.sex),
           f.name,
           (select o.label from transfuser.choice_option o where o.set_code = 'eDisposition.30' and o.code = c.transport_disposition),
           (select count(*)::int from transfuser.transfusion t where t.response_id = c.id),
           (select count(*)::int from transfuser.ems_response x where x.case_id = c.case_id)
    from transfuser.ems_response me
    join transfuser.ems_response c on c.case_id <> me.case_id and c.is_dummy = me.is_dummy
    join transfuser.agency a on a.id = c.agency_id
    left join transfuser.facility f on f.id = c.destination_facility_id
    where me.id = p_response
      and case when p_ids is null
               then c.unit_notified_at between me.unit_notified_at - make_interval(hours => p_hours) and me.unit_notified_at + make_interval(hours => p_hours)
               else c.id = any (p_ids) end
    order by abs(extract(epoch from c.unit_notified_at - me.unit_notified_at))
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
  if v_mine.is_dummy <> v_other.is_dummy then raise exception 'A dummy record cannot be linked to a real record' using errcode = '23514'; end if;
  if exists (select 1 from transfuser.hospital_encounter where case_id = v_mine.case_id)
     and exists (select 1 from transfuser.hospital_encounter where case_id = v_other.case_id) then
    raise exception 'Both patients already have a hospital follow-up record. Remove one of them before linking.' using errcode = '23514';
  end if;
  -- Keep the case that has the hospital follow-up; otherwise keep the other PCR's case.
  if exists (select 1 from transfuser.hospital_encounter where case_id = v_mine.case_id) then
    v_keep := v_mine.case_id; v_drop := v_other.case_id;
  else
    v_keep := v_other.case_id; v_drop := v_mine.case_id;
  end if;
  update transfuser.patient_case set master_locked = false where id = v_keep;
  update transfuser.ems_response set case_id = v_keep where case_id = v_drop;
  perform transfuser.refresh_case(v_keep);
  perform transfuser.audit('patient_case', v_keep, 'link', jsonb_build_object('response', p_response, 'linked_to', p_other, 'merged_case', v_drop));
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
  v_new := transfuser.new_case(v_row.is_dummy);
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
               pcr_count integer, agencies text)
language sql stable security definer set search_path = pg_temp as $$
  select c.id,
         (select min(r.unit_notified_at) from transfuser.ems_response r where r.case_id = c.id),
         a.name, f.name,
         (select count(*)::int from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id where r.case_id = c.id),
         (select count(*)::int from transfuser.ems_response r where r.case_id = c.id),
         (select string_agg(distinct x.name, ', ') from transfuser.ems_response r join transfuser.agency x on x.id = r.agency_id where r.case_id = c.id)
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
  insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_dummy)
  values (transfuser.current_user_id(), p_action, p_table, p_record, p_fields, transfuser.is_dummy_user())
$$;
revoke execute on function transfuser_phi.log_access(text, text, uuid, text) from public;

create function transfuser_phi.can_phi_response(p_response uuid) returns boolean
language sql stable security definer set search_path = pg_temp as $$
  select transfuser.can_write_agency(transfuser.response_agency(p_response))
      or exists (select 1 from transfuser.hospital_encounter e join transfuser.ems_response r on r.case_id = e.case_id
                 where r.id = p_response and transfuser.can_write_facility(e.facility_id))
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

-- Hospital follow-up is found by the PCR number and incident number of any PCR of the patient.
create function transfuser_phi.find_case_for_followup(p_pcr text, p_incident text, p_facility uuid) returns uuid
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_response uuid;
  v_case uuid;
begin
  if not transfuser.can_write_facility(p_facility) then
    raise exception 'Not allowed to create follow-up records for this hospital' using errcode = '42501';
  end if;
  select r.id, r.case_id into v_response, v_case
    from transfuser_phi.response_identifier i
    join transfuser.ems_response r on r.id = i.response_id
    where i.pcr_number = p_pcr and i.incident_number = p_incident
      and (exists (select 1 from transfuser.ems_response x where x.case_id = r.case_id and x.destination_facility_id = p_facility)
        or not exists (select 1 from transfuser.ems_response x where x.case_id = r.case_id and x.destination_facility_id is not null))
    limit 1;
  perform transfuser_phi.log_access('search', 'response_identifier', v_response, 'pcr_number,incident_number');
  return v_case;
end $$;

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
      insert into transfuser_phi.phi_access_log (user_id, action, table_name, record_id, fields, is_dummy)
      select transfuser.current_user_id(), 'read', 'response_identifier', a.id, 'pcr_number,incident_number', transfuser.is_dummy_user()
      from allowed a returning 1)
    select a.id, a.name, a.is_master, a.pcr_number, a.incident_number from allowed a
    where (select count(*) from logged) >= 0
    order by a.is_master desc, a.unit_notified_at;
end $$;

-- Find PCRs to link by an exact PCR number or incident number, across agencies. The search is logged.
create function transfuser_phi.find_link_candidates(p_response uuid, p_number text) returns uuid[]
language plpgsql security definer set search_path = pg_temp as $$
declare
  v_ids uuid[];
begin
  if not transfuser.can_write_agency(transfuser.response_agency(p_response)) then
    raise exception 'Not allowed to link this PCR' using errcode = '42501';
  end if;
  select coalesce(array_agg(i.response_id), '{}') into v_ids from transfuser_phi.response_identifier i
    where (i.pcr_number = p_number or i.incident_number = p_number) and i.response_id <> p_response;
  perform transfuser_phi.log_access('search', 'response_identifier', p_response, 'pcr_number,incident_number (link search)');
  return v_ids;
end $$;

revoke execute on all functions in schema transfuser_phi from public;
grant execute on function transfuser_phi.get_response_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_response_identifier(uuid, text, text, text, text, text) to transfuser_app;
grant execute on function transfuser_phi.get_encounter_identifiers(uuid[]) to transfuser_app;
grant execute on function transfuser_phi.set_encounter_identifier(uuid, text) to transfuser_app;
grant execute on function transfuser_phi.find_case_for_followup(text, text, uuid) to transfuser_app;
grant execute on function transfuser_phi.get_case_identifiers(uuid) to transfuser_app;
grant execute on function transfuser_phi.find_link_candidates(uuid, text) to transfuser_app;

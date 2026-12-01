-- Demo data. Everything created here is flagged is_demo and named DEMO, and is removed by db/demo/purge.sh.
-- Values are random and obviously fake. No real agency, hospital or patient is represented.
select setseed(0.42);

create function pg_temp.pick(p_set text, p_like text default '%') returns text language sql volatile as $$
  select coalesce(
    (select code from transfuser.choice_option where set_code = p_set and active and label ilike p_like order by random() limit 1),
    (select code from transfuser.choice_option where set_code = p_set and active order by random() limit 1))
$$;
create function pg_temp.chance(p numeric) returns boolean language sql volatile as $$ select random() < p $$;
-- Everything is set in and around Henry County, Georgia. The ZIP codes and town names are real; the agencies,
-- hospitals, suppliers, people and incidents placed there are demo.
create temporary table demo_place (agency text, zip text, city text, county text) on commit drop;
insert into demo_place values
  ('DEMO-001', '30253', 'McDonough', 'Henry'), ('DEMO-001', '30253', 'McDonough', 'Henry'), ('DEMO-001', '30252', 'McDonough', 'Henry'),
  ('DEMO-001', '30281', 'Stockbridge', 'Henry'), ('DEMO-001', '30281', 'Stockbridge', 'Henry'), ('DEMO-001', '30228', 'Hampton', 'Henry'),
  ('DEMO-001', '30248', 'Locust Grove', 'Henry'), ('DEMO-001', '30294', 'Ellenwood', 'Henry'), ('DEMO-001', '30273', 'Rex', 'Clayton'),
  ('DEMO-001', '30236', 'Jonesboro', 'Clayton'), ('DEMO-001', '30094', 'Conyers', 'Rockdale'),
  ('DEMO-002', '30233', 'Jackson', 'Butts'), ('DEMO-002', '30233', 'Jackson', 'Butts'), ('DEMO-002', '30234', 'Jenkinsburg', 'Butts'),
  ('DEMO-002', '30216', 'Flovilla', 'Butts'), ('DEMO-002', '30248', 'Locust Grove', 'Henry'), ('DEMO-002', '30252', 'McDonough', 'Henry'),
  ('DEMO-002', '30223', 'Griffin', 'Spalding');
create function pg_temp.between(lo int, hi int) returns int language sql volatile as $$ select lo + floor(random() * (hi - lo + 1))::int $$;

-- Agencies. All three are Georgia agencies on Eastern time.
insert into transfuser.agency (state, state_agency_id, agency_number, name, primary_service_type, levels_of_service, organization_status, organizational_type,
  service_area_states, time_zone, daylight_savings, address_city, address_zip, contact_name, contact_email, contact_phone,
  medical_director_name, medical_director_email, medical_director_phone, is_phbt_program, phbt_start_date, is_demo) values
  ('13', 'DEMO-001', 'D001', 'DEMO Alpha County EMS', pg_temp.pick('dAgency.09', '911 Response%'), array[pg_temp.pick('dAgency.11', '%Paramedic%')],
   pg_temp.pick('dAgency.12', 'Non-Volunteer'), pg_temp.pick('dAgency.13', 'Government%'), array['13'], '1027005', '9923003', 'McDonough', '30253',
   'DEMO Contact Alpha', 'alpha@example.invalid', '000-000-0101', 'DEMO Director Alpha', 'director.alpha@example.invalid', '000-000-0111', true, date '2025-01-01', true),
  ('13', 'DEMO-002', 'D002', 'DEMO Bravo Fire Rescue', pg_temp.pick('dAgency.09', '911 Response%'), array[pg_temp.pick('dAgency.11', '%Paramedic%')],
   pg_temp.pick('dAgency.12', 'Mixed'), pg_temp.pick('dAgency.13', 'Fire%'), array['13'], '1027005', '9923003', 'Jackson', '30233',
   'DEMO Contact Bravo', 'bravo@example.invalid', '000-000-0102', 'DEMO Director Bravo', 'director.bravo@example.invalid', '000-000-0112', true, date '2025-07-01', true),
  -- Charlie flies patients of the ground agencies to the trauma centers. It has no blood program of its own.
  ('13', 'DEMO-003', 'D003', 'DEMO Charlie Air Medical', pg_temp.pick('dAgency.09', '%Air%'), array[pg_temp.pick('dAgency.11', '%Paramedic%')],
   pg_temp.pick('dAgency.12', 'Non-Volunteer'), pg_temp.pick('dAgency.13', 'Private%'), array['13'], '1027005', '9923003', 'Griffin', '30223',
   'DEMO Contact Charlie', 'charlie@example.invalid', '000-000-0103', 'DEMO Director Charlie', 'director.charlie@example.invalid', '000-000-0113', false, null, true);

-- Hospitals: a Level 3 trauma center in the county, a community hospital without a trauma designation to the south,
-- and in Atlanta a Level 1 trauma center and a Level 1 pediatric trauma center.
insert into transfuser.facility (name, state, facility_type, designations, time_zone, daylight_savings, address_city, address_zip, contact_name, contact_email, is_demo) values
  ('DEMO Xray Regional Medical Center', '13', '1701005', array['9908025', '9908007'], '1027005', '9923003', 'Stockbridge', '30281', 'DEMO Registrar Xray', 'xray@example.invalid', true),
  ('DEMO Yankee Community Hospital', '13', '1701005', array['9908007'], '1027005', '9923003', 'Jackson', '30233', 'DEMO Registrar Yankee', 'yankee@example.invalid', true),
  ('DEMO Zulu Trauma Center', '13', '1701005', array['9908021', '9908003'], '1027005', '9923003', 'Atlanta', '30303', 'DEMO Registrar Zulu', 'zulu@example.invalid', true),
  ('DEMO Whiskey Children''s Hospital', '13', '1701005', array['9908021', '9908011'], '1027005', '9923003', 'Atlanta', '30329', 'DEMO Registrar Whiskey', 'whiskey@example.invalid', true);
insert into transfuser.facility_location_code (facility_id, state, code)
  select id, state, 'DEMO-' || upper(substr(split_part(name, ' ', 2), 1, 1)) || '01' from transfuser.facility where is_demo;
-- a second campus of the same hospital
insert into transfuser.facility_location_code (facility_id, state, code)
  select id, state, 'DEMO-X02' from transfuser.facility where name = 'DEMO Xray Regional Medical Center';

-- Blood suppliers. The DEMO FINs are not real ISBT 128 facility numbers.
insert into transfuser.blood_supplier (name, supplier_type, isbt_fin, fda_fei_number, aabb_accredited, facility_id, address_city, state, contact_name, contact_email, status, is_demo)
  select 'DEMO Regional Blood Center', 'community_blood_center', 'D0001', '0000000001', 'yes', null, 'McDonough', '13', 'DEMO Donor Services', 'blood.center@example.invalid', 'approved', true
  union all
  select 'DEMO Xray Hospital Blood Bank', 'hospital_blood_bank', 'D0002', '0000000002', 'yes', f.id, 'Stockbridge', '13', 'DEMO Blood Bank Supervisor', 'xray.bloodbank@example.invalid', 'approved', true
    from transfuser.facility f where f.name = 'DEMO Xray Regional Medical Center';
insert into transfuser.blood_supplier (name, supplier_type, address_city, state, status, requested_by_agency_id, request_note, is_demo)
  select 'DEMO Regional Blood Ctr (Jackson branch)', 'community_blood_center', 'Jackson', '13', 'requested', a.id, 'DEMO request: may be the same as DEMO Regional Blood Center.', true
  from transfuser.agency a where a.state_agency_id = 'DEMO-002';

-- Users: one for each role, one with mixed grants, one with none. They sign in with the Keycloak users made by load.sh.
-- "demo-" usernames belong to the demo data. One that signed in after an earlier purge came back as an empty
-- account that is not flagged as demo: remove it, so the demo user can be made again.
update transfuser.app_user set oidc_subject = null where username like 'demo-%' and not is_demo;
delete from transfuser.app_user where username like 'demo-%' and not is_demo;
insert into transfuser.app_user (username, first_name, last_name, display_name, email, phone, is_demo)
  select u, 'DEMO', n, 'DEMO ' || n, u || '@example.invalid', '000-000-02' || lpad((row_number() over ())::text, 2, '0'), true
  from (values ('demo-admin', 'Admin'), ('demo-all-entry', 'All Data Entry'), ('demo-all-ems-entry', 'All EMS Data Entry'),
    ('demo-all-hosp-entry', 'All Hospital Data Entry'), ('demo-all-read', 'All Read Only'), ('demo-all-ems-read', 'All EMS Read Only'),
    ('demo-all-hosp-read', 'All Hospital Read Only'), ('demo-ems-entry', 'EMS Data Entry Alpha'), ('demo-hosp-entry', 'Hospital Data Entry Xray'),
    ('demo-ems-read', 'EMS Read Only Alpha'), ('demo-hosp-read', 'Hospital Read Only Xray'), ('demo-agency-admin', 'Agency Admin Alpha'),
    ('demo-hosp-admin', 'Hospital Admin Xray'), ('demo-mixed', 'Mixed Grants'), ('demo-nogrant', 'No Grants')) as t(u, n);

insert into transfuser.user_grant (user_id, role, agency_id, facility_id)
  select u.id, g.role, a.id, f.id
  from (values
    ('demo-admin', 'admin', null, null), ('demo-all-entry', 'all_data_entry', null, null), ('demo-all-ems-entry', 'all_ems_data_entry', null, null),
    ('demo-all-hosp-entry', 'all_hospital_data_entry', null, null), ('demo-all-read', 'all_read_only', null, null),
    ('demo-all-ems-read', 'all_ems_read_only', null, null), ('demo-all-hosp-read', 'all_hospital_read_only', null, null),
    ('demo-ems-entry', 'ems_data_entry', 'DEMO-001', null), ('demo-hosp-entry', 'hospital_data_entry', null, 'DEMO Xray Regional Medical Center'),
    ('demo-ems-read', 'ems_read_only', 'DEMO-001', null), ('demo-hosp-read', 'hospital_read_only', null, 'DEMO Xray Regional Medical Center'),
    ('demo-agency-admin', 'agency_admin', 'DEMO-001', null), ('demo-hosp-admin', 'hospital_admin', null, 'DEMO Xray Regional Medical Center'),
    ('demo-mixed', 'ems_read_only', 'DEMO-001', null), ('demo-mixed', 'ems_data_entry', 'DEMO-002', null),
    ('demo-mixed', 'hospital_data_entry', null, 'DEMO Xray Regional Medical Center'), ('demo-mixed', 'hospital_read_only', null, 'DEMO Yankee Community Hospital')
  ) as g(username, role, agency, facility)
  join transfuser.app_user u on u.username = g.username
  left join transfuser.agency a on a.state_agency_id = g.agency
  left join transfuser.facility f on f.name = g.facility;

-- EMS responses with vital signs, procedures, medications, transfusions, arrests and hospital follow-up
do $$
declare
  v_agency record;
  v_n int := 0;
  v_response uuid;
  v_encounter uuid;
  v_facility uuid;
  v_notified timestamptz;
  v_scene timestamptz;
  v_tx timestamptz;
  v_dest timestamptz;
  v_units int;
  v_trauma boolean;
  v_shock boolean;
  v_dead boolean;
  v_hr int;
  v_sbp int;
  v_place demo_place;
  v_child boolean;
  v_medical boolean;
  v_age int;
  v_weight int;
  v_followup numeric;
  v_hospital text;
  i int;
begin
  for v_agency in select id, state_agency_id, case state_agency_id when 'DEMO-001' then 26 else 18 end as n
                  from transfuser.agency where is_demo and is_phbt_program order by state_agency_id loop
    for i in 1 .. v_agency.n loop
      v_n := v_n + 1;
      v_notified := date_trunc('minute', now() - (random() * 330 + 5) * interval '1 day');
      v_scene := v_notified + pg_temp.between(5, 16) * interval '1 minute';
      v_tx := v_scene + pg_temp.between(6, 22) * interval '1 minute';
      v_dest := v_scene + pg_temp.between(18, 48) * interval '1 minute';
      v_trauma := pg_temp.chance(0.72);
      v_shock := pg_temp.chance(0.6);
      v_units := case when pg_temp.chance(0.55) then 1 when pg_temp.chance(0.7) then 2 else 3 end;
      -- About one patient in nine is a child, and goes to the pediatric trauma center. Adults with an injury go to the
      -- Level 3 center in the county or the Level 1 center in Atlanta; bleeding that is not from an injury goes to the
      -- nearest hospital, which for the southern agency is the community hospital.
      v_child := pg_temp.chance(0.11);
      v_medical := not v_trauma and not v_child;
      v_age := case when v_child then pg_temp.between(2, 14) else pg_temp.between(16, 88) end;
      v_weight := case when v_child then 10 + v_age * 3 + pg_temp.between(0, 6) else pg_temp.between(52, 118) end;
      v_hospital := case
        when v_child then 'DEMO Whiskey Children''s Hospital'
        when v_medical and v_agency.state_agency_id = 'DEMO-002' then 'DEMO Yankee Community Hospital'
        when v_medical then 'DEMO Xray Regional Medical Center'
        when pg_temp.chance(case when v_shock then 0.7 else 0.25 end) then 'DEMO Zulu Trauma Center'
        else 'DEMO Xray Regional Medical Center' end;
      select id into v_facility from transfuser.facility where is_demo and name = v_hospital;
      select * into v_place from demo_place where agency = v_agency.state_agency_id order by random() limit 1;

      insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, destination_facility_id, transport_disposition, psap_call_at, unit_notified_at,
          unit_enroute_at, arrived_scene_at, arrived_patient_at, left_scene_at, arrived_destination_at, transfer_of_care_at, back_in_service_at,
          incident_location_type, incident_city, incident_county, incident_state, incident_zip, age, age_units, sex, race, weight_kg, primary_symptom, primary_impression, cause_of_injury,
          bleeding_cause, alcohol_drug_indicators, anticoagulant_use, antiplatelet_use, airway_self_protected, notes)
      values (v_agency.id, 'DEMO-M' || pg_temp.between(1, 9), pg_temp.pick('eResponse.05', '%911%'), v_facility, '4230001',
          v_notified - interval '2 minutes', v_notified, v_notified + interval '1 minute', v_scene, v_scene + interval '2 minutes',
          v_scene + pg_temp.between(8, 24) * interval '1 minute', v_dest, v_dest + interval '6 minutes', v_dest + interval '35 minutes',
          pg_temp.pick('list.IncidentLocationType'), v_place.city, v_place.county, '13', v_place.zip, v_age, pg_temp.pick('ePatient.16', 'Years'), pg_temp.pick('ePatient.25', '%ale'),
          array[pg_temp.pick('ePatient.14')], v_weight, pg_temp.pick('list.Symptom'), pg_temp.pick('list.Impression'),
          case when v_trauma then pg_temp.pick('list.CauseOfInjury') end,
          case when v_trauma then (array['shooting', 'stabbing', 'mvc', 'mvc', 'fall', 'assault', 'pedestrian_struck', 'blast'])[pg_temp.between(1, 8)]
               when v_child then (array['gi_bleed', 'vascular_access_device', 'other_medical'])[pg_temp.between(1, 3)]
               else (array['gi_bleed', 'gi_bleed', 'vaginal_bleed', 'peripartum', 'vascular_access_device', 'other_medical'])[pg_temp.between(1, 6)] end,
          case when pg_temp.chance(0.2) then array[pg_temp.pick('eHistory.17')] end,
          (array['yes', 'no', 'no', 'unknown'])[pg_temp.between(1, 4)], (array['yes', 'no', 'no', 'unknown'])[pg_temp.between(1, 4)],
          (array['yes', 'yes', 'no'])[pg_temp.between(1, 3)], 'DEMO record ' || v_n)
      returning id into v_response;

      insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number, response_number)
      values (v_response, 'DEMO-PCR-' || lpad(v_n::text, 4, '0'), 'DEMO-INC-' || lpad(v_n::text, 4, '0'), 'DEMO-RSP-' || lpad(v_n::text, 4, '0'));

      -- vital signs: initial, just before blood, first after blood, hand-off
      v_hr := case when v_shock then pg_temp.between(112, 148) else pg_temp.between(88, 118) end;
      v_sbp := case when v_shock then pg_temp.between(62, 92) else pg_temp.between(94, 128) end;
      insert into transfuser.vital_sign (response_id, taken_at, prior_to_ems_care, cardiac_rhythm, sbp, dbp, bp_method, heart_rate, spo2, resp_rate, etco2, gcs_total, avpu)
      select v_response, t.at, pg_temp.pick('eVitals.02', 'No'), pg_temp.pick('eVitals.03', 'Sinus Tachycardia'), t.sbp, round(t.sbp * 0.62), pg_temp.pick('eVitals.08', '%Automated%'),
             t.hr, pg_temp.between(88, 99), pg_temp.between(14, 30), pg_temp.between(22, 40), pg_temp.between(9, 15), pg_temp.pick('eVitals.26')
      from (values (v_scene + interval '4 minutes', v_hr, v_sbp),
                   (v_tx - interval '2 minutes', v_hr + pg_temp.between(0, 8), v_sbp - pg_temp.between(0, 8)),
                   (v_tx + interval '9 minutes', v_hr - pg_temp.between(4, 18), v_sbp + pg_temp.between(6, 22)),
                   (v_dest, v_hr - pg_temp.between(8, 26), v_sbp + pg_temp.between(10, 30))) as t(at, hr, sbp);

      -- The three parts of the Glasgow Coma Score and their total; the other unit times of the response.
      update transfuser.vital_sign v set gcs_eye = g.e, gcs_verbal = g.v, gcs_motor = g.m, gcs_total = g.e + g.v + g.m
        from (select id, pg_temp.between(2, 4) as e, pg_temp.between(2, 5) as v, pg_temp.between(4, 6) as m from transfuser.vital_sign where response_id = v_response) g
        where g.id = v.id;
      update transfuser.ems_response set dispatch_notified_at = psap_call_at + interval '1 minute', dispatch_acknowledged_at = unit_notified_at + interval '20 seconds',
             call_completed_at = back_in_service_at + interval '10 minutes', back_at_home_at = back_in_service_at + interval '18 minutes'
        where id = v_response;

      insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, attempts, successful)
      values (v_response, v_tx, '116859006', 1, pg_temp.pick('eProcedures.06', 'Yes'));
      insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, equipment_size, attempts, successful, vascular_access_location)
      values (v_response, v_scene + interval '5 minutes', pg_temp.pick('list.Procedure', '%venous%'), (array['16', '18', '20'])[pg_temp.between(1, 3)], pg_temp.between(1, 2),
              pg_temp.pick('eProcedures.06', 'Yes'), pg_temp.pick('eProcedures.13', '%Antecubital%'));
      if v_trauma and pg_temp.chance(0.45) then
        insert into transfuser.procedure_performed (response_id, performed_at, procedure_code, attempts, successful)
        values (v_response, v_scene + interval '3 minutes', pg_temp.pick('list.Procedure', '%tourniquet%'), 1, pg_temp.pick('eProcedures.06', 'Yes'));
      end if;
      if pg_temp.chance(0.6) then
        insert into transfuser.medication_administered (response_id, administered_at, medication_code, route, dose, dose_units)
        values (v_response, v_tx - interval '3 minutes', pg_temp.pick('list.Medication', '%tranexamic%'), pg_temp.pick('eMedications.04', 'Intravenous%'), 1, pg_temp.pick('eMedications.06', 'Grams%'));
      end if;
      if pg_temp.chance(0.45) then
        insert into transfuser.medication_administered (response_id, administered_at, medication_code, route, dose, dose_units)
        values (v_response, v_tx + interval '4 minutes', pg_temp.pick('list.Medication', '%calcium%'), pg_temp.pick('eMedications.04', 'Intravenous%'), 1, pg_temp.pick('eMedications.06', 'Grams%'));
      end if;

      insert into transfuser.transfusion (response_id, started_at, stopped_at, product_code, product_subtype, route, volume, volume_units, unit_number, donor_abo, donor_rh)
      select v_response, v_tx + (u - 1) * interval '11 minutes', v_tx + (u - 1) * interval '11 minutes' + pg_temp.between(6, 14) * interval '1 minute',
             p.code, case p.code when '33389009' then 'ltowb' when '116861002' then 'liquid_plasma' end,
             pg_temp.pick('eMedications.04', case when pg_temp.chance(0.85) then 'Intravenous%' else 'Intraosseous%' end),
             case p.code when '33389009' then 500 when '116861002' then 250 else 300 end, pg_temp.pick('eMedications.06', 'Milliliters%'),
             case p.code when '71493000' then 'D0002' else 'D0001' end || '26' || lpad((v_n * 10 + u)::text, 6, '0'), 'O', (array['positive', 'positive', 'negative'])[pg_temp.between(1, 3)]
      from generate_series(1, v_units) u
      cross join lateral (select (array['33389009', '33389009', '33389009', '71493000', '116861002'])[pg_temp.between(1, 5) + 0 * u] as code) p;

      -- Complications of a unit: most have none, a few have one or two (eMedications.08 takes more than one).
      update transfuser.transfusion set complication = case when pg_temp.chance(0.9) then array['3708031']
               when pg_temp.chance(0.5) then array['3708043', '3708045'] else array['3708037'] end
        where response_id = v_response and pg_temp.chance(0.6);

      if pg_temp.chance(0.14) then
        insert into transfuser.cardiac_arrest (response_id, cardiac_arrest, etiology, witnessed_by, first_monitored_rhythm, pea_qrs, rosc, who_initiated_cpr, arrest_at, end_of_event)
        values (v_response, pg_temp.pick('eArrest.01', 'Yes%'), pg_temp.pick('eArrest.02'), array[pg_temp.pick('eArrest.04')], pg_temp.pick('eArrest.11'),
                (array['wide', 'narrow', 'unknown'])[pg_temp.between(1, 3)], array[pg_temp.pick('eArrest.12')], pg_temp.pick('eArrest.20'),
                v_scene + interval '10 minutes', pg_temp.pick('eArrest.18'));
      end if;

      -- Hospital follow-up for most patients. The newest are still waiting for theirs.
      v_followup := case when v_notified > now() - interval '45 days' then 0.35 else 0.9 end;
      if pg_temp.chance(v_followup) then
        v_dead := pg_temp.chance(case when v_shock then 0.24 else 0.07 end);
        insert into transfuser.hospital_encounter (case_id, facility_id, ed_arrival_at, initial_weight_kg, iss, blood_type, rh_status, prbc_4h_ml, whole_blood_4h_ml,
            plasma_4h_ml, platelets_4h_ml, cryo_4h_ml, surgery_hemorrhage_control, angiography, ed_txa, ed_disposition, hospital_disposition,
            hospital_discharge_at, icu_los_days, alive_at_arrival, alive_6h, alive_12h, alive_24h, alive_72h, alive_30d, death_at, death_from_hemorrhage,
            transfusion_reaction_24h, notes)
        values ((select case_id from transfuser.ems_response where id = v_response), v_facility, v_dest + interval '3 minutes', v_weight, case when v_trauma then pg_temp.between(9, 50) end,
            (array['A', 'B', 'AB', 'O', 'O'])[pg_temp.between(1, 5)], (array['positive', 'positive', 'negative'])[pg_temp.between(1, 3)],
            pg_temp.between(0, 4) * 300, pg_temp.between(0, 3) * 500, pg_temp.between(0, 4) * 250, pg_temp.between(0, 1) * 300, 0,
            (array['1', '1', '2', '3', '5'])[pg_temp.between(1, 5)], (array['1', '1', '1', '2', '3'])[pg_temp.between(1, 5)], (array['yes', 'no', 'no'])[pg_temp.between(1, 3)],
            case when v_dead and pg_temp.chance(0.3) then '5' else (array['7', '7', '8', '8', '3', '1'])[pg_temp.between(1, 6)] end,
            case when v_dead then '5' else (array['6', '6', '6', '11', '7', '3'])[pg_temp.between(1, 6)] end,
            v_dest + pg_temp.between(1, 21) * interval '1 day', pg_temp.between(0, 9), 'yes',
            case when v_dead and pg_temp.chance(0.4) then 'no' else 'yes' end, null, null, null, case when v_dead then 'no' else 'yes' end,
            case when v_dead then v_dest + pg_temp.between(2, 200) * interval '1 hour' end, case when v_dead then (array['yes', 'yes', 'no'])[pg_temp.between(1, 3)] end,
            case when pg_temp.chance(0.06) then 'yes' else 'no' end, 'DEMO follow-up ' || v_n)
        returning id into v_encounter;
        update transfuser.hospital_encounter set alive_12h = alive_6h, alive_24h = alive_6h, alive_72h = case when alive_6h = 'no' then 'no' else alive_30d end,
               death_at = case when alive_6h = 'no' then ed_arrival_at + interval '3 hours' else death_at end
          where id = v_encounter;
        insert into transfuser_phi.encounter_identifier (encounter_id, mrn, csn)
        values (v_encounter, 'DEMO-MRN-' || lpad(v_n::text, 4, '0'), 'DEMO-CSN-' || lpad(v_n::text, 4, '0'));
        insert into transfuser.hospital_lab (encounter_id, lab_type, drawn_at, value, units) values
          (v_encounter, 'hemoglobin', v_dest + interval '12 minutes', round((6.5 + random() * 7)::numeric, 1), 'g/dL'),
          (v_encounter, 'lactate', v_dest + interval '12 minutes', round((1.2 + random() * 7)::numeric, 1), 'mmol/L'),
          (v_encounter, 'inr', v_dest + interval '12 minutes', round((0.9 + random() * 1.2)::numeric, 1), null);
        if pg_temp.chance(0.35) then
          insert into transfuser.hospital_procedure (encounter_id, category, performed_at)
          values (v_encounter, (array['exploratory_laparotomy', 'thoracostomy', 'intubation', 'angiography'])[pg_temp.between(1, 4)], v_dest + interval '50 minutes');
        end if;
        insert into transfuser.transfusion_reaction (encounter_id, reaction_type, recognized_at, notes)
          select v_encounter, (array['allergic', 'febrile_non_hemolytic', 'taco'])[pg_temp.between(1, 3)], v_dest + interval '5 hours', 'DEMO reaction'
          from transfuser.hospital_encounter e where e.id = v_encounter and e.transfusion_reaction_24h = 'yes';
      end if;
    end loop;
  end loop;
end $$;

-- Linked PCRs: the same patient seen by two agencies. The transporting unit's PCR becomes the master record.
do $$
declare
  v_bravo uuid := (select id from transfuser.agency where state_agency_id = 'DEMO-002');
  v_charlie uuid := (select id from transfuser.agency where state_agency_id = 'DEMO-003');
  v_alpha uuid := (select id from transfuser.agency where state_agency_id = 'DEMO-001');
  v_zulu uuid := (select id from transfuser.facility where name = 'DEMO Zulu Trauma Center');
  v_whiskey uuid := (select id from transfuser.facility where name = 'DEMO Whiskey Children''s Hospital');
  v_main transfuser.ems_response;
  v_new uuid;
  v_n int := 0;
begin
  -- 1. A first-response unit from Bravo reaches five of Alpha's patients first. In two of them it starts the blood.
  for v_main in select * from transfuser.ems_response r where r.is_demo and r.agency_id = (select id from transfuser.agency where state_agency_id = 'DEMO-001')
                order by r.unit_notified_at limit 5 loop
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, transport_disposition, unit_notified_at, unit_enroute_at,
        arrived_scene_at, arrived_patient_at, incident_location_type, incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, bleeding_cause, notes)
    values (v_bravo, 'DEMO-QRV' || v_n, v_main.service_requested, '4230005', v_main.unit_notified_at - interval '1 minute', v_main.unit_notified_at,
        v_main.arrived_scene_at - interval '6 minutes', v_main.arrived_scene_at - interval '5 minutes', v_main.incident_location_type,
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13',
        v_main.age, v_main.age_units, v_main.sex, v_main.bleeding_cause, 'DEMO first-response unit, linked to the transporting PCR')
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number)
    values (v_new, 'DEMO-PCR-L' || lpad(v_n::text, 3, '0'), 'DEMO-INC-L' || lpad(v_n::text, 3, '0'));
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.arrived_scene_at - interval '4 minutes', pg_temp.between(118, 146), pg_temp.between(64, 88), 50, pg_temp.between(88, 97), pg_temp.between(18, 30));
    if v_n <= 2 then
      insert into transfuser.procedure_performed (response_id, performed_at, procedure_code) values (v_new, v_main.arrived_scene_at - interval '2 minutes', '116859006');
      insert into transfuser.transfusion (response_id, started_at, stopped_at, product_code, product_subtype, route, volume, volume_units, unit_number, donor_abo, donor_rh)
      values (v_new, v_main.arrived_scene_at - interval '2 minutes', v_main.arrived_scene_at + interval '8 minutes', '33389009', 'ltowb',
              pg_temp.pick('eMedications.04', 'Intravenous%'), 500, pg_temp.pick('eMedications.06', 'Milliliters%'), 'D000126' || lpad((900 + v_n)::text, 6, '0'), 'O', 'positive');
    end if;
    update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
  end loop;

  -- 2. Three of Bravo's patients get blood from the ground crew and are then flown by Charlie Air Medical.
  --    The flight transports, so its PCR is the master record.
  v_n := 0;
  for v_main in select r.* from transfuser.ems_response r where r.is_demo and r.agency_id = v_bravo and r.unit_call_sign like 'DEMO-M%'
                order by r.unit_notified_at limit 3 loop
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, destination_facility_id, transport_disposition, unit_notified_at,
        unit_enroute_at, arrived_scene_at, arrived_patient_at, left_scene_at, arrived_destination_at, transfer_of_care_at,
        incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, weight_kg, primary_impression, cause_of_injury, bleeding_cause, notes)
    values (v_charlie, 'DEMO-AIR' || v_n, v_main.service_requested, case when v_main.destination_facility_id = v_whiskey then v_whiskey else v_zulu end, '4230001', v_main.arrived_scene_at + interval '4 minutes',
        v_main.arrived_scene_at + interval '8 minutes', v_main.left_scene_at + interval '2 minutes', v_main.left_scene_at + interval '3 minutes',
        v_main.left_scene_at + interval '12 minutes', v_main.arrived_destination_at, v_main.transfer_of_care_at,
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13', v_main.age, v_main.age_units, v_main.sex, v_main.weight_kg, v_main.primary_impression, v_main.cause_of_injury, v_main.bleeding_cause,
        'DEMO flight, linked to the ground PCR that gave the blood')
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number)
    values (v_new, 'DEMO-PCR-A' || lpad(v_n::text, 3, '0'), 'DEMO-INC-A' || lpad(v_n::text, 3, '0'));
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.left_scene_at + interval '6 minutes', pg_temp.between(96, 120), pg_temp.between(92, 116), 60, pg_temp.between(93, 99), pg_temp.between(14, 24)),
           (v_new, v_main.arrived_destination_at - interval '1 minute', pg_temp.between(90, 112), pg_temp.between(98, 122), 64, pg_temp.between(94, 99), pg_temp.between(14, 22));
    -- the ground crew did not transport
    update transfuser.ems_response set transport_disposition = '4230005', destination_facility_id = null, arrived_destination_at = null,
           transfer_of_care_at = null, left_scene_at = v_main.left_scene_at + interval '12 minutes' where id = v_main.id;
    update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
    -- flown patients go to a Level 1 center; the follow-up, if there is one, belongs to that hospital
    update transfuser.hospital_encounter set facility_id = v_zulu where case_id = v_main.case_id and facility_id <> v_whiskey;
  end loop;

  -- 3. Two units of the same agency on one incident. Alpha's supervisor unit also responds to four of Alpha's newest
  --    patients. Its PCR has the same incident number as the ambulance's, its own response number and its own PCR
  --    number. Three are linked to the patient; the fourth is left for the linking menu to suggest.
  v_n := 0;
  for v_main in select r.* from transfuser.ems_response r where r.is_demo and r.agency_id = v_alpha and r.unit_call_sign like 'DEMO-M%'
                order by r.unit_notified_at desc limit 4 loop
    v_n := v_n + 1;
    insert into transfuser.ems_response (agency_id, unit_call_sign, service_requested, transport_disposition, unit_notified_at, unit_enroute_at,
        arrived_scene_at, arrived_patient_at, incident_location_type, incident_city, incident_county, incident_zip, incident_state, age, age_units, sex, bleeding_cause, notes)
    values (v_alpha, 'DEMO-SUP1', v_main.service_requested, '4230005', v_main.unit_notified_at + interval '1 minute', v_main.unit_notified_at + interval '2 minutes',
        v_main.arrived_scene_at + interval '3 minutes', v_main.arrived_scene_at + interval '4 minutes', v_main.incident_location_type,
        v_main.incident_city, v_main.incident_county, v_main.incident_zip, '13', v_main.age, v_main.age_units, v_main.sex, v_main.bleeding_cause,
        'DEMO supervisor unit on the same incident as the ambulance' || case when v_n = 4 then ', not linked yet' else '' end)
    returning id into v_new;
    insert into transfuser_phi.response_identifier (response_id, pcr_number, incident_number, response_number)
    select v_new, 'DEMO-PCR-S' || lpad(v_n::text, 3, '0'), i.incident_number, 'DEMO-RSP-S' || lpad(v_n::text, 3, '0')
    from transfuser_phi.response_identifier i where i.response_id = v_main.id;
    insert into transfuser.vital_sign (response_id, taken_at, heart_rate, sbp, dbp, spo2, resp_rate)
    values (v_new, v_main.arrived_scene_at + interval '6 minutes', pg_temp.between(104, 138), pg_temp.between(70, 96), 54, pg_temp.between(90, 98), pg_temp.between(16, 28));
    if v_n < 4 then
      update transfuser.ems_response set case_id = v_main.case_id where id = v_new;
    end if;
  end loop;
end $$;

-- Program forms. Monthly reports for the last 12 months and for every month of last year; annual statistics for last year.
insert into transfuser.agency_monthly_report (agency_id, report_year, report_month, status, program_status, service_area_size, service_area_population,
    scene_responses, total_responses, transport_volume, patient_contact_volume, billable_calls, notes)
  select a.id, extract(year from m)::int, extract(month from m)::int, case when m < date_trunc('month', now()) then 'submitted' else 'draft' end,
         case when a.is_phbt_program then 'active' end, 327, 248000, v.scene, v.scene + pg_temp.between(150, 400), round(v.scene * 0.68), round(v.scene * 0.82), round(v.scene * 0.6),
         'DEMO monthly report'
  from transfuser.agency a
  cross join generate_series(least(date_trunc('year', now()) - interval '1 year', date_trunc('month', now()) - interval '11 months'), date_trunc('month', now()), interval '1 month') m
  cross join lateral (select pg_temp.between(900, 1600) + 0 * extract(month from m)::int as scene) v
  where a.is_demo;

-- Inventory by product and supplier. Units transfused are not entered: they are counted from the PCRs. Each month
-- starts with what the month before left: on hand + received - transfused - returned - expired - wasted.
do $$
declare
  v_row record;
  v_rep record;
  v_on int;
  v_used int;
  v_ret int;
  v_exp int;
  v_was int;
  v_target int;
  v_recv int;
begin
  for v_row in select a.id as agency_id, p.category, s.id as supplier_id
               from transfuser.agency a
               cross join (values ('whole_blood', 'DEMO Regional Blood Center'), ('plasma', 'DEMO Regional Blood Center'), ('prbc', 'DEMO Xray Hospital Blood Bank')) as p(category, supplier)
               join transfuser.blood_supplier s on s.name = p.supplier
               where a.is_demo and a.is_phbt_program order by a.state_agency_id, p.category loop
    v_on := pg_temp.between(3, 6);
    for v_rep in select r.id, r.report_year as y, r.report_month as m from transfuser.agency_monthly_report r
                 where r.agency_id = v_row.agency_id order by r.report_year, r.report_month loop
      select coalesce(sum((x ->> 'units')::int), 0) into v_used
        from jsonb_array_elements(transfuser.monthly_calculated(v_row.agency_id, v_rep.y, v_rep.m) -> 'by_product_supplier') x
        where x ->> 'product_category' = v_row.category and nullif(x ->> 'supplier_id', '')::uuid = v_row.supplier_id;
      v_ret := pg_temp.between(0, 3);
      v_exp := case when pg_temp.chance(0.2) then 1 else 0 end;
      v_was := case when pg_temp.chance(0.15) then 1 else 0 end;
      v_target := pg_temp.between(2, 6);
      v_recv := v_target - v_on + v_used + v_ret + v_exp + v_was;
      if v_recv < 0 then v_ret := v_ret - v_recv; v_recv := 0; end if;
      insert into transfuser.agency_monthly_inventory (monthly_id, product_category, supplier_id, units_on_hand, units_received, units_returned, units_expired, units_wasted)
      values (v_rep.id, v_row.category, v_row.supplier_id, v_on, v_recv, v_ret, v_exp, v_was);
      v_on := v_target;
    end loop;
  end loop;
  -- One count that does not agree with the carry-over, in Alpha's current month, for the form to flag.
  update transfuser.agency_monthly_inventory i set units_on_hand = i.units_on_hand + 1
  from transfuser.agency_monthly_report r join transfuser.agency a on a.id = r.agency_id
  where i.monthly_id = r.id and a.state_agency_id = 'DEMO-001' and i.product_category = 'whole_blood'
    and r.report_year = extract(year from now())::int and r.report_month = extract(month from now())::int;
end $$;

insert into transfuser.agency_annual_statistic (agency_id, stat_year, status, service_area_size, service_area_population, scene_responses, total_responses,
    transport_volume, patient_contact_volume, billable_calls, notes)
  select a.id, extract(year from now())::int - 1, 'submitted', 327, 248000, sum(m.scene_responses), sum(m.total_responses), sum(m.transport_volume),
         sum(m.patient_contact_volume), sum(m.billable_calls), 'DEMO annual statistics, calculated from the twelve monthly reports'
  from transfuser.agency a join transfuser.agency_monthly_report m on m.agency_id = a.id and m.report_year = extract(year from now())::int - 1
  where a.is_demo group by a.id;

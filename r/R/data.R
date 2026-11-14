# Database access for the dashboard and the reports. Connection settings come from the PG* environment variables.
# The database role is read-only and has no access to identifiers. Row-level security limits every query to the
# records the signed-in user can see.
#
# Times are read as instants. Each record also carries the time zone of its agency or hospital (`zone`), and
# everything shown to a person is local time on a 24-hour clock (see local_time()).

tf_connect <- function() DBI::dbConnect(RPostgres::Postgres(), timezone = "UTC", timezone_out = "UTC")

#' Exchange the token issued by the web application for the user's identity. Returns the user's name, or NULL.
tf_login <- function(con, token) {
  if (is.null(token) || !nzchar(token)) return(NULL)
  name <- DBI::dbGetQuery(con, "select transfuser.report_login($1) as name", params = list(token))$name
  if (is.na(name)) NULL else name
}

#' Local date and time, "YYYY-MM-DD HH:MM", of instants in their own time zones.
local_time <- function(x, zone, format = "%Y-%m-%d %H:%M") {
  out <- rep(NA_character_, length(x))
  zone <- rep_len(as.character(zone), length(x))
  zone[is.na(zone) | zone == ""] <- "America/New_York"
  for (z in unique(zone)) {
    i <- zone == z
    out[i] <- format(x[i], format = format, tz = z)
  }
  out
}
local_date <- function(x, zone) as.Date(local_time(x, zone, "%Y-%m-%d"))
local_hour <- function(x, zone) as.integer(local_time(x, zone, "%H"))

tf_load_raw <- function(con, user = NULL) {
  q <- function(sql) DBI::dbGetQuery(con, sql)
  # Codes an import kept that are not in their list are grouped as "Other (not in the list)" so every chart adds up.
  lab <- function(set, col, as) sprintf("(select case when o.category = 'unlisted' then 'Other (not in the list)' else o.label end from transfuser.choice_option o where o.set_code = '%s' and o.code = %s) as %s", set, col, as)
  abbr <- function(col, as) sprintf("(select o.source_label from transfuser.choice_option o where o.set_code = 'ansi.state' and o.code = %s) as %s", col, as)
  list(
    user = user,
    agencies = q(paste("select a.id, a.name,", abbr("a.state", "state"), ", transfuser.zone_name(a.time_zone, a.daylight_savings) as zone, a.is_phbt_program",
                       "from transfuser.agency a order by a.name")),
    facilities = q(paste("select f.id, f.name,", abbr("f.state", "state"), ", transfuser.zone_name(f.time_zone, f.daylight_savings) as zone from transfuser.facility f order by f.name")),
    suppliers = q(paste("select s.id, s.name, s.status,", lab("local.supplier_type", "s.supplier_type", "supplier_type"), ", s.isbt_fin from transfuser.blood_supplier s order by s.name")),
    responses = q(paste("select r.id, r.case_id, c.registry_number, r.id = c.master_response_id as is_master, r.agency_id, transfuser.agency_name(r.agency_id) as agency_name,",
      "transfuser.agency_zone(r.agency_id) as zone,", abbr("(select a.state from transfuser.agency a where a.id = r.agency_id)", "agency_state"), ",",
      "r.psap_call_at, r.unit_notified_at, r.arrived_scene_at, r.left_scene_at, r.arrived_destination_at, r.age, r.weight_kg, r.is_demo,",
      "r.incident_zip, r.incident_city, r.incident_county, r.primary_impression as impression_code, r.cause_of_injury as injury_code,",
      "r.bleeding_cause as bleeding_cause_code, r.anticoagulant_use, r.antiplatelet_use, r.airway_self_protected, r.destination_facility_id,",
      "coalesce(array_length(r.alcohol_drug_indicators, 1), 0) > 0 as alcohol_drug_indicator,",
      "exists (select 1 from unnest(r.medical_history) h where h like 'F10.2%') as alcohol_dependence,",
      "(select string_agg(o.label, ', ' order by o.sort_order) from transfuser.choice_option o where o.set_code = 'ePatient.14' and o.code = any (r.race)) as race,",
      lab("list.Impression", "r.primary_impression", "impression"), ",",
      lab("ePatient.25", "r.sex", "sex"), ",", lab("local.bleeding_cause", "r.bleeding_cause", "bleeding_cause"), ",",
      lab("list.IncidentLocationType", "r.incident_location_type", "incident_location"),
      "from transfuser.ems_response r join transfuser.patient_case c on c.id = r.case_id order by r.unit_notified_at")),
    vitals = q(paste("select v.response_id, v.taken_at, v.sbp, v.dbp, v.heart_rate, v.spo2, v.resp_rate, v.etco2, v.bp_unable,",
      lab("eVitals.26", "v.avpu", "avpu"), ",", lab("eVitals.03", "v.cardiac_rhythm", "rhythm"), ",", lab("eVitals.08", "v.bp_method", "bp_method"), "from transfuser.vital_sign v")),
    transfusions = q(paste("select t.response_id, t.started_at, t.stopped_at, t.volume, t.product_code, t.supplier_id,",
      "(select r.agency_id from transfuser.ems_response r where r.id = t.response_id) as agency_id,",
      "transfuser.product_category(t.product_code, t.product_subtype) as product_category,", lab("nasemso.blood_product", "t.product_code", "product"), ",",
      lab("local.product_subtype", "t.product_subtype", "subtype"), ",", lab("eMedications.04", "t.route", "route"), "from transfuser.transfusion t")),
    procedures = q(paste("select p.response_id, p.performed_at, p.procedure_code,", lab("list.Procedure", "p.procedure_code", "procedure"), ",",
      lab("eProcedures.13", "p.vascular_access_location", "access_location"), "from transfuser.procedure_performed p")),
    medications = q(paste("select m.response_id, m.administered_at,", lab("list.Medication", "m.medication_code", "medication"), ",", lab("eMedications.04", "m.route", "route"),
      "from transfuser.medication_administered m")),
    arrests = q(paste("select c.response_id,", lab("eArrest.01", "c.cardiac_arrest", "cardiac_arrest"), ",", lab("eArrest.11", "c.first_monitored_rhythm", "first_rhythm"), ",",
      lab("eArrest.20", "c.who_initiated_cpr", "who_initiated_cpr"), ", c.pea_qrs from transfuser.cardiac_arrest c")),
    encounters = q(paste("select e.id, e.case_id, e.facility_id, f.name as facility_name, transfuser.zone_name(f.time_zone, f.daylight_savings) as zone,",
      "e.ed_arrival_at, e.hospital_discharge_at, e.iss, e.icu_los_days, e.death_at, e.blood_type, e.rh_status, e.antibodies, e.ed_txa,",
      "e.alive_at_arrival, e.alive_6h, e.alive_12h, e.alive_24h, e.alive_72h, e.alive_30d, e.death_from_hemorrhage, e.transfusion_reaction_24h,",
      "e.ed_disposition as ed_disposition_code, e.hospital_disposition as hospital_disposition_code,",
      "e.prbc_4h_ml, e.whole_blood_4h_ml, e.plasma_4h_ml, e.platelets_4h_ml, e.cryo_4h_ml,",
      lab("local.hcg_qualitative", "e.hcg_qualitative", "hcg_qualitative"), ",", lab("ntds.surgery_hemorrhage_control", "e.surgery_hemorrhage_control", "surgery_hemorrhage_control"), ",",
      lab("ntds.ed_discharge_disposition", "e.ed_disposition", "ed_disposition"), ",", lab("ntds.hospital_discharge_disposition", "e.hospital_disposition", "hospital_disposition"),
      "from transfuser.hospital_encounter e join transfuser.facility f on f.id = e.facility_id")),
    labs = q(paste("select l.encounter_id, l.lab_type as lab_code, l.value, l.units,", lab("local.lab_type", "l.lab_type", "lab"), "from transfuser.hospital_lab l")),
    hospital_procedures = q(paste("select p.encounter_id,", lab("local.hospital_procedure_category", "p.category", "category"), "from transfuser.hospital_procedure p")),
    reactions = q(paste("select x.encounter_id,", lab("local.transfusion_reaction_type", "x.reaction_type", "reaction"), "from transfuser.transfusion_reaction x")),
    monthly = q(paste("select m.id, m.agency_id, transfuser.agency_name(m.agency_id) as agency_name, m.report_year, m.report_month, m.status, m.program_status,",
      "m.scene_responses, m.total_responses, m.transport_volume, m.patient_contact_volume, m.billable_calls from transfuser.agency_monthly_report m")),
    inventory = q(paste("select i.monthly_id, i.product_category, i.supplier_id, i.units_on_hand, i.units_received, i.units_returned, i.units_expired, i.units_wasted,",
      lab("local.inventory_product", "i.product_category", "product"), "from transfuser.agency_monthly_inventory i")),
    annual = q("select s.agency_id, s.stat_year, s.status, s.transport_volume, s.total_responses, s.scene_responses, s.service_area_population from transfuser.agency_annual_statistic s")
  )
}

#' Load the user's records with linked PCRs combined: one row per patient.
tf_load <- function(con, user = NULL) collapse_cases(tf_load_raw(con, user))

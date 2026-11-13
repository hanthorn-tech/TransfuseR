# Database access for the dashboard and the report. Connection settings come from the PG* environment variables.
# The database role is read-only and has no access to identifiers. Row-level security limits every query to the
# records the signed-in user can see.

tf_connect <- function() DBI::dbConnect(RPostgres::Postgres(), timezone = "UTC", timezone_out = "UTC")

#' Exchange the token issued by the web application for the user's identity. Returns the user's name, or NULL.
tf_login <- function(con, token) {
  if (is.null(token) || !nzchar(token)) return(NULL)
  name <- DBI::dbGetQuery(con, "select transfuser.report_login($1) as name", params = list(token))$name
  if (is.na(name)) NULL else name
}

tf_load_raw <- function(con, user = NULL) {
  q <- function(sql) DBI::dbGetQuery(con, sql)
  lab <- function(set, col, as) sprintf("(select o.label from transfuser.choice_option o where o.set_code = '%s' and o.code = %s) as %s", set, col, as)
  list(
    user = user,
    agencies = q("select id, name from transfuser.agency order by name"),
    responses = q(paste("select r.id, r.case_id, r.id = c.master_response_id as is_master, r.agency_id, transfuser.agency_name(r.agency_id) as agency_name,",
      "r.psap_call_at, r.unit_notified_at, r.arrived_scene_at, r.left_scene_at, r.arrived_destination_at, r.age, r.weight_kg, r.is_dummy,",
      "r.incident_zip, r.incident_city, r.incident_county, r.primary_impression as impression_code, r.cause_of_injury as injury_code,",
      "r.bleeding_cause as bleeding_cause_code,",
      "(select string_agg(o.label, ', ' order by o.sort_order) from transfuser.choice_option o where o.set_code = 'ePatient.14' and o.code = any (r.race)) as race,",
      lab("list.Impression", "r.primary_impression", "impression"), ",",
      lab("ePatient.25", "r.sex", "sex"), ",", lab("local.bleeding_cause", "r.bleeding_cause", "bleeding_cause"), ",",
      lab("list.IncidentLocationType", "r.incident_location_type", "incident_location"),
      "from transfuser.ems_response r join transfuser.patient_case c on c.id = r.case_id order by r.unit_notified_at")),
    vitals = q(paste("select v.response_id, v.taken_at, v.sbp, v.dbp, v.heart_rate, v.spo2, v.resp_rate, v.etco2, v.bp_unable,",
      lab("eVitals.26", "v.avpu", "avpu"), "from transfuser.vital_sign v")),
    transfusions = q(paste("select t.response_id, t.started_at, t.stopped_at, t.volume, t.product_code,", lab("nasemso.blood_product", "t.product_code", "product"), ",",
      lab("local.product_subtype", "t.product_subtype", "subtype"), ",", lab("eMedications.04", "t.route", "route"), "from transfuser.transfusion t")),
    procedures = q(paste("select p.response_id, p.performed_at, p.procedure_code,", lab("list.Procedure", "p.procedure_code", "procedure"), "from transfuser.procedure_performed p")),
    medications = q(paste("select m.response_id, m.administered_at,", lab("list.Medication", "m.medication_code", "medication"), "from transfuser.medication_administered m")),
    arrests = q(paste("select c.response_id,", lab("eArrest.01", "c.cardiac_arrest", "cardiac_arrest"), ",", lab("eArrest.11", "c.first_monitored_rhythm", "first_rhythm"), "from transfuser.cardiac_arrest c")),
    encounters = q(paste("select e.id, e.case_id, e.facility_id, f.name as facility_name, e.ed_arrival_at, e.hospital_discharge_at, e.iss, e.icu_los_days,",
      "e.alive_at_arrival, e.alive_6h, e.alive_12h, e.alive_24h, e.alive_72h, e.alive_30d, e.death_from_hemorrhage, e.transfusion_reaction_24h,",
      lab("ntds.ed_discharge_disposition", "e.ed_disposition", "ed_disposition"), ",", lab("ntds.hospital_discharge_disposition", "e.hospital_disposition", "hospital_disposition"),
      "from transfuser.hospital_encounter e join transfuser.facility f on f.id = e.facility_id")),
    reactions = q(paste("select x.encounter_id,", lab("local.transfusion_reaction_type", "x.reaction_type", "reaction"), "from transfuser.transfusion_reaction x"))
  )
}

#' Load the user's records with linked PCRs combined: one row per patient.
tf_load <- function(con, user = NULL) collapse_cases(tf_load_raw(con, user))

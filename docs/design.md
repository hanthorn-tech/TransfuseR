# Design notes

## Data model

- `model/*.csv` is the single source of truth. `db/tools/build.mjs schema` generates the table definitions
  (`db/migrations/010_schema.sql`), the row-level security policies (`030_policies.sql`), the reference data
  (`040_reference_data.sql`), the model used by the web forms (`web/src/generated/model.json`), `docs/data-dictionary.md`
  and `docs/element-mapping.md`.
- Hand-written migrations hold what the model cannot express: `000_bootstrap.sql` (schemas, roles, shared triggers),
  `020_security.sql` (permission functions) and `035_rules.sql` (business rules, audit, identifier functions).
- Times are stored. Intervals are never stored; `r/R/intervals.R` derives them.
- Coded values are stored as codes. A trigger refuses a code that is not in the column's choice set.
- Keys are random GUIDs. Agencies are unique by state and state ID; hospital location codes by state and code.
  Nothing is matched across states by name.
- One EMS response is one PCR. A patient case groups the PCRs of one patient (see Patient cases).

## Patient cases and linked PCRs

- Every EMS response belongs to a row in `patient_case`. A new response gets a case of its own.
- A case has a registry number, `TFR-<year>-<running number>`, given when the case is made. It is the patient's label
  everywhere and is not an identifier. Linking keeps the case with the hospital follow-up, or else the one whose
  number was given first; the other number is retired (written to the audit log) and never used again.
- The three NEMSIS numbers nest: the incident number (eResponse.03) is shared by every unit and patient of an agency
  on an incident, the response number (eResponse.04) is one unit's, the PCR number (eRecord.01) is one patient's
  encounter with one unit and is unique within the agency.
- Linking moves PCRs into one case. A user links from a PCR they have Data Entry access to, to any PCR found in the
  linking menu: PCRs of any agency notified within 24 hours (other units of the same agency on the same incident
  number first), or an exact PCR number, incident number or registry number. The menu shows the
  agency, unit, time, age, sex, destination and transport disposition of a candidate, and never its identifiers.
- The master record is the PCR of the unit that transported the patient: transport disposition (eDisposition.30)
  "Transport by This EMS Unit", then a recorded destination, then the latest arrival at the destination. The database
  chooses it again whenever a PCR is linked, unlinked or changed. "Make master" sets it by hand and locks it until the
  next link or unlink.
- Reading crosses agencies inside a case: a user who can read one PCR can read the others, read-only. Writing does not:
  each agency edits only its own PCR. Identifiers do not cross either.
- Anyone with Data Entry access to one PCR of the case can unlink a PCR or set the master record. Linking, unlinking and
  master changes are written to `transfuser.audit_log`.
- The application role cannot set `ems_response.case_id` itself; a trigger refuses it. Only the linking functions
  (`link_responses`, `unlink_response`, `set_case_master` in `035_rules.sql`) change cases.
- Hospital follow-up belongs to the case. It is found by the numbers of any linked PCR. Two cases that both have a
  follow-up cannot be linked until one follow-up is removed.
- A demo PCR cannot be linked to a real one.
- Reports combine linked PCRs into one patient (`collapse_cases()` in `r/R/metrics.R`): patient details, agency and
  destination times from the master record, first notification and first arrival from whichever unit was first, and
  one timeline of vital signs, procedures, medications and blood products. An agency's patients are those with a PCR
  from that agency, whether or not it transported them.

## Blood products

- The procedure is SNOMED CT 116859006 in `procedure_performed` (eProcedures.03).
- Each unit is one row in `transfusion`. The product is one of the seven SNOMED CT codes in the NASEMSO guidance
  (`nasemso.blood_product` choice set), because the NEMSIS medication list does not include blood products yet.
- Unit number, donor ABO, donor Rh, blood facility ID and the transfusion stop time are local fields marked
  *temporary* in the model. They are expected to change when NEMSIS adds blood product elements.
- NASEMSO rule: a response with the transfusion procedure must have at least one transfusion row, and the reverse.
  A deferred constraint trigger checks this when the transaction commits. The entry form adds the procedure when a
  unit is recorded.

## Access control

- The OIDC provider supplies identity only. Grants are rows in `transfuser.user_grant`: a role plus one scope.
- The web application runs every query in a transaction that sets `app.user_id`. It connects as `transfuser_app`,
  which owns nothing and is subject to row-level security on every table.
- The permission rules exist twice on purpose: `web/src/lib/perms.ts` (API layer, clear error messages) and
  `db/migrations/020_security.sql` (database, final say). Keep them in step; `tests/api-roles.mjs` checks both.
- EMS roles see EMS records and program forms of their agencies, and linked PCRs of other agencies (read-only). Hospital roles see hospital follow-up records of
  their hospitals. Neither sees the other side. The follow-up form shows a short summary of the patient's EMS care.
- Only an Admin adds or removes agencies and hospitals, changes their state or state ID, or deactivates them.
  Agency Admin and Hospital Admin edit the information fields of their own record.

## Identifiers (PHI)

- PCR number, incident number, response number, MRN and chart number (CSN) live in the `transfuser_phi` schema. Scene city, county and ZIP
  code are not identifiers; they are columns of the EMS response (owner decision) and are visible to reports.
- The application role has no table privileges there. It calls functions that check the caller's grants, return or
  write the identifiers, and add a row to `transfuser_phi.phi_access_log` for every record read, written or searched.
- Write access is identifier access: Admin, Data Entry, Agency Admin and Hospital Admin. Read Only roles get no
  identifiers from the API or the UI.
- The dashboard connects as `transfuser_report`, which is read-only and has no access to `transfuser_phi`.
- The new follow-up form reads its pick lists from `transfuser_phi.followup_candidates()`: for one hospital, the
  incident number and PCR number of the master record of each patient brought there who has no follow-up yet. The
  read is logged for every record listed.

## Users and sign-in accounts

- `app_user` holds TransfuseR's record of a person: username, first and last name, email, phone, active. Grants
  give the roles. The OIDC provider holds the sign-in account and the password.
- With `IDP_MANAGEMENT=keycloak` (the bundled Keycloak) the web application manages the sign-in accounts through the
  Keycloak admin API, as its own service account (`web/src/lib/idp.ts`; the permission is given by
  `scripts/keycloak-setup.sh`, which also sets the password policy). With another provider the portal changes only
  TransfuseR's record.
- A user who has signed in is never deleted: a trigger refuses it, and the portal offers "Disable" instead. Demo
  accounts and accounts never used can be removed. Disabling also blocks the sign-in account and ends its sessions.
- Agency Admins and Hospital Admins read the users (and only the grants) of their own agency or hospital through
  row-level security, and can require a password change (`transfuser.can_act_on_user()`).
- Changes to a user, forced password changes and temporary passwords are written to `transfuser.audit_log`. A
  temporary password is shown once and stored nowhere.
- `scripts/create-admin.sh` makes the first administrator, `admin`, when no Admin exists that is not a demo.

## Dashboard and report

- The web application issues a token that lasts 8 hours. The dashboard exchanges it in the database for the user's
  identity, and row-level security then limits what the dashboard can read to that user's records.
- `tf_load()` reads the records and `collapse_cases()` combines linked PCRs, so every row is one patient.
- `case_table()` in `r/R/dashboard.R` builds the per-patient table behind the charts: scene and PSAP intervals to the
  first blood product, vital signs just before blood and the last set after it, product counts, Whole Blood Equivalent
  Units (1 whole blood, or 1 PRBC + 1 plasma), TXA and calcium, the SEMSTAR clinical cohort, trauma or medical etiology,
  and the scene ZIP code with its centroid.
- Clinical cohorts: Cohort 1 HCC (SBP < 70, or SBP < 90 with heart rate > 108, or SBP < 90 with no heart rate, or
  cardiac arrest), Cohort 2 At Risk (Shock Index >= 1.0), Cohort 3 Low Risk (Shock Index < 1.0), Unknown.
- Etiology: the recorded SEMSTAR cause of bleeding decides; otherwise the cause of injury group and the impression code.
- Intervals outside plausible limits (scene to blood over 180 minutes, PSAP to blood over 300 minutes) are treated as
  data errors and left out.
- The dashboard (`shiny/app.R`) uses plotly and DT. Each report is a launcher card that opens full screen. Charts are
  drawn in the background so a card opens at once; the map is drawn when its card opens.
- The heat map places each scene ZIP code at its centroid from the US Census ZCTA gazetteer (`r/data/zcta_centroids.csv`),
  on OpenStreetMap tiles, which the browser loads from the internet.
- `r/R/metrics.R` computes the SEMSTAR core and expanded metric tables for the dashboard's SEMSTAR Metrics tab.
- The full mapping of all 168 SEMSTAR metrics to data elements and fields is generated from the model
  (`docs/semstar-mapping.md`, shown on the dashboard).
- The registry CSV export holds the per-patient table. It has no identifiers; the patient label is a short form of
  the internal case key.

## Local time

- EMS works in local time on a 24-hour clock. The application never shows UTC or AM/PM.
- Times are stored as instants. Every agency has a time zone and a daylight saving flag (NEMSIS dAgency.23 and
  dAgency.24); hospitals have the same two fields. `transfuser.zone_name()` turns them into the zone the database
  converts with.
- Entry: a date and a time typed as HH:MM (or 1430), read as local time of the record's agency or hospital. If the
  agency on a new PCR changes to one in another zone, the typed times keep their clock reading.
- Display: lists, forms, the dashboard and the reports show each record in its own local time. A patient with linked
  PCRs is shown in the master record's local time, so a PCR written in another time zone is converted and the
  patient has one timeline. Time-of-day analysis uses that local hour.
- Reports stamp "generated at" in `TRANSFUSER_TIME_ZONE` (set in `.env`).

## States

- States are stored as ANSI state codes (two digits), as NEMSIS does (`ANSIStateCode`), and picked from a list that
  shows the name and the postal abbreviation.

## Program forms

- The forms ask only for what the PCRs cannot tell. Units transfused, patients transfused and documented
  complications are counted from the PCRs (`transfuser.monthly_calculated()`), by the unit notified time in the
  agency's local time, and shown on the monthly form.
- **Annual agency statistics:** service area size and population, scene responses, total responses, transports,
  patient contacts and billable calls. The fields are based on NEMSIS dAgency.15 to dAgency.22 but are the owner's
  own definitions, so the form shows "based on" beside them.
- **Monthly program report:** PHBT program status, the same volume fields, and the inventory by product and,
  optionally, supplier: on hand at the start of the month, received, returned, expired and wasted.
- On hand at the start of the month is entered by hand. `transfuser.monthly_carry_over()` works out what the month
  before should have left (on hand at its start + received - transfused, counted from the PCRs - returned - expired
  - wasted); the form shows it beside the entry and flags a difference. The entry is never overwritten.
- `transfuser.annual_from_monthly()` works out the annual statistics from the twelve monthly reports of a year, only
  when all twelve are submitted: counts are summed, and service area size and population come from the latest month.
- A new monthly or annual form starts with the service area size and population of the agency's most recent
  **submitted** report, monthly or annual (`transfuser.latest_service_area()`): the one whose period ends last, no later
  than the end of the new form's period, and not the form itself. When a December report and the annual report of the
  same year both qualify, the annual one is used. A draft is never a source. The form says which report the figures came
  from, fills only empty fields, and can be changed. When a monthly report is submitted, later drafts that have no
  figures yet take its figures.
- Forms are draft or submitted. A change to a submitted form, or to its inventory rows, is written to
  `transfuser.audit_log` and listed on the form.

## Blood suppliers

- One shared directory (`blood_supplier`), so every agency names a supplier the same way. A supplier has a type
  (hospital blood bank, hospital transfusion service, community or regional blood center, military or government
  blood program, another EMS agency, other), its ISBT 128 facility identification number (FIN), its FDA
  establishment identifier (FEI), AABB accreditation, location and contact.
- The FIN is the five-character code ICCBBA assigns to a facility. It is the first five characters of every unit's
  donation identification number, so a unit number identifies its supplier: a trigger fills in the supplier of a
  transfusion from its unit number.
- An Admin adds suppliers. An Agency Admin can request one for their agency; the request is usable by that agency at
  once and visible only to it and to Admins. An Admin approves the request, or merges it into the supplier that is
  already listed, which moves the units and inventory rows recorded against the request.

## Stakeholder reports

- `reports/stakeholder_report.Rmd` is one R Markdown file with two outputs: an HTML fragment that the dashboard shows
  in the page, and a PDF for export (LaTeX from TinyTeX in the dashboard image). `stakeholder_data()` in
  `r/R/reports.R` gathers the data for one audience, scope and period.
- Audiences: an EMS agency (its patients, whether or not it transported them, and its inventory), a hospital (patients
  it received and their outcomes), a blood supplier (its units and the inventory reported against it), a state (its
  agencies), or all agencies. Periods: calendar month, quarter or year, by the patient's local incident date.
- Two reports come from the file. The short report is tables and a few charts. The full report adds the chart
  sections named in `REPORT_SECTIONS`, which follow the tabs of the dashboard; `rep$sections` says which are on.
- The dashboard's charts are ggplot objects built in `r/R/report_charts.R` (`chart_*`). The dashboard makes them
  interactive; the report prints them. The charts the dashboard draws natively in plotly (the timeline and vital
  sign box plots, the pies, the agency bars and the map) have a printed twin in the same file, so a change to one
  of those needs the twin changed too. The printed map has no street map: it plots ZIP code centroids.
- The Stakeholder Reports screen of the dashboard sets the audience, scope and period, shows the report, and exports
  it as a PDF. A report holds only the records its preparer can see. Counts are not suppressed.
- Planned roll-up levels beyond these: region and federal region, between state and national. They need a region
  assigned to each agency and are not built.

## Demo data

- Every data table has `is_demo`. A row created under a demo parent inherits the flag, so anything entered
  during a demo is removed with the rest.
- `db/demo/purge.sh` deletes demo rows in the order of `db/demo/purge_order.txt` (generated) and removes the
  DEMO sign-in users from the development Keycloak realm.

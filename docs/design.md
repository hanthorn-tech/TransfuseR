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
- Linking moves PCRs into one case. A user links from a PCR they have Data Entry access to, to any PCR found in the
  linking menu: PCRs of any agency notified within 24 hours, or an exact PCR or incident number. The menu shows the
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
- A dummy PCR cannot be linked to a real one.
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

- PCR number, incident number, response number and MRN live in the `transfuser_phi` schema. Scene city, county and ZIP
  code are not identifiers; they are columns of the EMS response (owner decision) and are visible to reports.
- The application role has no table privileges there. It calls functions that check the caller's grants, return or
  write the identifiers, and add a row to `transfuser_phi.phi_access_log` for every record read, written or searched.
- Write access is identifier access: Admin, Data Entry, Agency Admin and Hospital Admin. Read Only roles get no
  identifiers from the API or the UI.
- The dashboard connects as `transfuser_report`, which is read-only and has no access to `transfuser_phi`.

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
- `r/R/metrics.R` computes the SEMSTAR core metric table; the dashboard's Core Metrics tab and the R Markdown report use it.
- The registry CSV export holds the per-patient table. It has no identifiers; the patient label is a short form of
  the internal case key.

## Program forms

- Annual statistics use NEMSIS dAgency.15 to dAgency.21. The monthly report uses the NASEMSO benchmark metrics
  and the AABB measures named in the NASEMSO guidance. Each field shows its source.
- Forms are draft or submitted. A change to a submitted form, or to its inventory and supplier rows, is written
  to `transfuser.audit_log` and listed on the form.

## Dummy data

- Every data table has `is_dummy`. A row created under a dummy parent inherits the flag, so anything entered
  during a demo is removed with the rest.
- `db/dummy/purge.sh` deletes dummy rows in the order of `db/dummy/purge_order.txt` (generated) and removes the
  DUMMY sign-in users from the development Keycloak realm.

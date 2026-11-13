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
- One EMS response holds one patient, as a patient care report does.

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
- EMS roles see EMS records and program forms of their agencies. Hospital roles see hospital follow-up records of
  their hospitals. Neither sees the other side. The follow-up form shows a short summary of the linked EMS response.
- Only an Admin adds or removes agencies and hospitals, changes their state or state ID, or deactivates them.
  Agency Admin and Hospital Admin edit the information fields of their own record.

## Identifiers (PHI)

- PCR number, incident number, response number, incident city and ZIP, and MRN live in the `transfuser_phi` schema.
- The application role has no table privileges there. It calls functions that check the caller's grants, return or
  write the identifiers, and add a row to `transfuser_phi.phi_access_log` for every record read, written or searched.
- Write access is identifier access: Admin, Data Entry, Agency Admin and Hospital Admin. Read Only roles get no
  identifiers from the API or the UI.
- The dashboard connects as `transfuser_report`, which is read-only and has no access to `transfuser_phi`.

## Reports

- The web application issues a token that lasts 8 hours. The dashboard exchanges it in the database for the user's
  identity, and row-level security then limits what the dashboard can read to that user's records.
- `r/R/metrics.R` computes the SEMSTAR core metrics; `r/R/charts.R` draws the charts. The dashboard and the
  R Markdown report use the same functions.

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

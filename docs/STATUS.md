# Build status

Updated after every step of section 8 of the build brief.

## Done

1. **Database.** `model/*.csv` is the source of truth (25 tables, 246 columns, 1,395 choice values).
   `node db/tools/build.mjs schema` generates the SQL, row-level security, the web model and `docs/data-dictionary.md`.
   `db/migrate.sh` builds the schema on an empty PostgreSQL 16 database with no errors.
   Checked by hand: the NASEMSO procedure and blood product rule, choice validation, read-only users get no identifiers,
   and every identifier read and write is logged.

2. **Auth.** Keycloak runs in `compose.yaml` with the committed realm `keycloak/realm-transfuser.json`. The web
   application signs in with OIDC (issuer URL, client ID and client secret only). Grants are stored in PostgreSQL
   and checked on every API route and again by row-level security. `db/dummy/load.sh` makes one test user for each
   of the 13 roles, plus one with mixed grants and one with none.
3. **EMS entry.** One form for an EMS response: times, scene, patient, situation, history, vital signs, procedures,
   medications, blood products (one row per unit) and cardiac arrest. Each field shows its NEMSIS element.
4. **Hospital entry.** Follow-up form, found by PCR number and incident number. Labs, interventions, reactions and outcomes.
5. **Lists.** Pick lists come from the NEMSIS lists and enumerations; labels are shown and codes are stored.
   The database refuses a code that is not in its list.
6. **Admin menu.** Add, edit and deactivate agencies and hospitals, set the PHBT flag, manage users and grants.
7. **Agency and hospital information.** Agency Admin and Hospital Admin edit their own record, not its identity.
8. **Program forms.** Annual agency statistics and the monthly PHBT report with inventory and suppliers.
   Draft and submitted status; edits after submission are logged and listed on the form.

9. **Reports.** `shiny/app.R` is the dashboard and `reports/semstar_core_report.Rmd` is the report. Both use the
   functions in `r/R/` and show the SEMSTAR core metrics for the records the signed-in user can see. The dashboard
   is opened from the Reports page with an 8-hour token; its "Download report" button renders the report.

`make demo` starts everything and loads the dummy data; `make demo-clean` removes it. See `README.md`.

## Checks (section 10 of the brief)

| Check | Result | How |
|---|---|---|
| Schema builds from scratch on an empty PostgreSQL 16 database | Pass | `db/reset.sh`, and a clean checkout |
| Each of the 13 roles tested with a Keycloak test user; Read Only sees no PHI; Data Entry limited to its scope | Pass | `make test-api` (293 checks) and `make test-ui` |
| A mixed-grant user sees exactly the records of each grant | Pass | `make test-api` |
| A response with two transfusions makes two rows and passes the NASEMSO rule | Pass | `make test-api`, `make test-ui` |
| R interval functions give the expected values for fixed timestamps | Pass | `make test-r` (56 checks) |
| Shiny page and R Markdown report run and show the core metrics | Pass | `make test-report`, `make test-ui` |
| `git status` shows no `references/` files and no secrets | Pass | checked before every commit |

## Morning demo (section 10a of the brief)

All six steps were run from a clean clone on empty volumes, and again on the developer machine:

1. `make demo` starts the four services, builds the database, loads the dummy data and prints the URLs and logins. Pass.
2. Admin sees the DUMMY agencies and hospitals in the admin menu and changes a grant. Pass (`make test-ui`).
3. EMS Data Entry creates a response with two transfusions and finds it in the registry. Pass (`make test-ui`).
4. Read Only sees no identifier in the registry, on a record, or in hospital follow-up. Pass (`make test-ui`, `make test-api`).
5. The dashboard and the downloaded R Markdown report show the dummy data. Pass (`make test-ui`, `make test-report`).
6. `make demo-clean` removes every dummy row (1,347 -> 0 in the last run) and the 15 DUMMY sign-in users. Pass.

## Partly done

- **Required fields.** The forms require only what a record cannot exist without (agency, unit notified time, the
  code of a procedure, medication or blood product, the vital sign time). NEMSIS marks many more elements as
  Required, but allows "Not Recorded" for them; those rules are not built. NEMSIS usage for each element is listed
  in `docs/element-mapping.md`.
- **Long pick lists** (for example 368 medical history codes) are plain lists without search.

## Not built

- Per-region ISS and AIS scores (SEMSTAR mapping is waiting for SME review).
- Program forms for hospitals (the brief names EMS agencies only).
- Import, export, mobile layout: out of scope for v0.0.1.

## Next

- Owner review of the open decisions below and of the program form fields.
- Confirm which NEMSIS defined lists are the EMS-specific set. All ten lists in `references/NEMSIS/defined-lists/` are loaded.
- Push to the remotes when the owner says so. Nothing has been pushed.

## Open decisions

Choices made without the owner, most conservative option taken. Change any of them in `model/` or the named file.

- **Containers for the web application and the dashboard.** The host has Node 18, so the web application runs in a Node 22
  container and the dashboard in an R container. `make demo` starts all four services.
- **Ports.** 3100 (web), 8180 (Keycloak), 3939 (dashboard), 5544 (PostgreSQL, loopback only), because 3000, 3838 and 8080
  were in use. Change them in `.env`.
- **One EMS response holds one patient.** Patient fields sit on `ems_response`, as a patient care report does.
- **Cause of bleeding** is entered as a SEMSTAR category (`bleeding_cause`); the coded impression and cause of injury are kept too.
- **Hospital users do not see EMS records, and EMS users do not see hospital records.** The follow-up form shows a
  short summary of the linked response (date, agency, destination, number of units). "All" and Admin roles see both sides.
- **Follow-up linkage** needs the PCR number and the incident number to match, and the response's destination must be
  the user's hospital (or not recorded).
- **Program forms** use NEMSIS dAgency.15 to .21 for the annual statistics and the NASEMSO benchmark metrics for the
  monthly report. The field list should be reviewed by the owner.
- **Per-region ISS and AIS scores** are not built. The SEMSTAR mapping for them is waiting for SME review. Total ISS is recorded.
- **Users are matched by username at first login** when an Admin added them before they signed in.
- **Development sign-in.** The Keycloak realm allows the password grant so the API tests can sign in as each
  dummy user. Turn it off for any realm that holds real accounts.
- **The web application container uses host networking**, so it reaches the OIDC issuer at the same URL as the browser.
- **An agency or hospital with records cannot be removed**, only deactivated, so records are not lost by accident.
- **Dashboard times are in UTC.** The web forms use the browser's time zone.
- **The demo data in `references/demo/` was not used.** All dummy data is generated by `db/dummy/dummy_data.sql`.

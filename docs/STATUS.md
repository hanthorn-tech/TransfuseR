# Build status

Current build: see `VERSION`. What each build changed: `docs/BUILDS.md`.

Updated after every step of section 8 of the build brief.

## Done

1. **Database.** `model/*.csv` is the source of truth (28 tables, 329 columns, 1,774 choice values).
   `node db/tools/build.mjs schema` generates the SQL, row-level security, the web model and `docs/data-dictionary.md`.
   `db/migrate.sh` builds the schema on an empty PostgreSQL 16 database with no errors.
   Checked by hand: the NASEMSO procedure and blood product rule, choice validation, read-only users get no identifiers,
   and every identifier read and write is logged.

2. **Auth.** Keycloak runs in `compose.yaml` with the committed realm `keycloak/realm-transfuser.json`. The web
   application signs in with OIDC (issuer URL, client ID and client secret only). Grants are stored in PostgreSQL
   and checked on every API route and again by row-level security. `db/demo/load.sh` makes one test user for each
   of the 13 roles, plus one with mixed grants and one with none.
3. **EMS entry.** One form for an EMS response: times, scene, patient, situation, history, vital signs, procedures,
   medications, blood products (one row per unit) and cardiac arrest. Each field shows its NEMSIS element.
4. **Hospital entry.** Follow-up form, opened from pick lists (hospital, incident number, PCR number of the transporting unit).
   Labs, interventions, reactions and outcomes.
5. **Lists.** Pick lists come from the NEMSIS lists and enumerations; labels are shown and codes are stored.
   The database refuses a code that is not in its list.
6. **Admin menu.** Add, edit and deactivate agencies and hospitals, set the PHBT flag. **Users page:** add, edit, disable and
   remove users, give roles, require a password change; sign-in accounts in the bundled Keycloak are managed with it.
7. **Agency and hospital information.** Agency Admin and Hospital Admin edit their own record, not its identity.
8. **Program forms.** Annual agency statistics and the monthly PHBT report with inventory and suppliers.
   Draft and submitted status; edits after submission are logged and listed on the form.

9. **Reports.** `shiny/app.R` is the dashboard and `reports/semstar_metrics_report.Rmd` is the metrics report (PDF). Both use the
   functions in `r/R/` and show the SEMSTAR core metrics for the records the signed-in user can see. The dashboard
   is opened from the Reports page with an 8-hour token; the "Download core & expanded metrics (PDF)" buttons render the report.

`make demo` starts everything and loads the demo data; `make demo-clean` removes it. See `README.md`.

## Checks (section 10 of the brief)

| Check | Result | How |
|---|---|---|
| Schema builds from scratch on an empty PostgreSQL 16 database | Pass | `db/reset.sh`, and a clean checkout |
| Each of the 13 roles tested with a Keycloak test user; Read Only sees no PHI; Data Entry limited to its scope | Pass | `make test-api` (426 checks) and `make test-ui` |
| A mixed-grant user sees exactly the records of each grant | Pass | `make test-api` |
| A response with two transfusions makes two rows and passes the NASEMSO rule | Pass | `make test-api`, `make test-ui` |
| R interval functions give the expected values for fixed timestamps | Pass | `make test-r` (169 checks) |
| Stakeholder reports, short and full, on screen and as PDF, for every audience and period; local time and 24-hour clock; suppliers; calculated program values | Pass | `make test-report` (30 checks), `make test-api`, `make test-ui` |
| Registry numbers; follow-up pick lists; PCR number unique in an agency; inventory carry-over | Pass | `make test-api`, `make test-ui` |
| User portal: add, edit, disable, remove, roles, forced password change, scoped admins; password rules; first administrator | Pass | `make test-api`, `make test-ui` |
| Linked PCRs: link, unlink, master record, cross-agency read without identifiers, one patient in reports | Pass | `make test-api`, `make test-r`, `make test-ui` |
| Shiny dashboard and R Markdown report run and show the core metrics | Pass | `make test-report`, `make test-ui` |
| Dashboard: KPIs, launcher cards, interactive charts, heat map, registry and CSV export, no identifiers | Pass | `make test-ui` |
| `git status` shows no `references/` files and no secrets | Pass | checked before every commit |

## Morning demo (section 10a of the brief)

All six steps were run from a clean clone on empty volumes, and again on the developer machine:

1. `make demo` starts the four services, builds the database, loads the demo data and prints the URLs and logins. Pass.
2. Admin sees the DEMO agencies and hospitals in the admin menu and changes a grant. Pass (`make test-ui`).
3. EMS Data Entry creates a response with two transfusions and finds it in the registry. Pass (`make test-ui`).
4. Read Only sees no identifier in the registry, on a record, or in hospital follow-up. Pass (`make test-ui`, `make test-api`).
5. The dashboard and the downloaded R Markdown report show the demo data. Pass (`make test-ui`, `make test-report`).
6. `make demo-clean` removes every demo row (1,038 -> 0 in the last run) and the 15 DEMO sign-in users. Pass.

## Partly done

- **Required fields.** The forms require only what a record cannot exist without (agency, unit notified time, the
  code of a procedure, medication or blood product, the vital sign time). NEMSIS marks many more elements as
  Required, but allows "Not Recorded" for them; those rules are not built. NEMSIS usage for each element is listed
  in `docs/element-mapping.md`.
- **Long pick lists** (for example 368 medical history codes) are plain lists without search.

## Not built

- Per-region ISS and AIS scores (SEMSTAR mapping is waiting for SME review).
- Program forms for hospitals (the brief names EMS agencies only).
- Report roll-ups by region and federal region (planned; need a region for each agency).
- Small-number suppression in reports (planned for a later version, once real counts show what is small).
- Automated or scheduled sending of reports.
- Import, export, mobile layout: out of scope for v0.1.0.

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
- **Linked PCRs (build 20261113.2).** Decided by the owner: cross-agency, the transporting agency's PCR is the master
  record, and a linking menu. Choices made in building it:
  - Linked agencies read each other's PCR for the shared patient, but identifiers stay with the agency that owns the PCR.
  - A user with Data Entry access to one PCR can link it to any candidate PCR without the other agency's approval.
    Every link, unlink and master change is logged.
  - Candidates are PCRs of any agency notified within 24 hours, or an exact PCR or incident number.
  - Patient fields still sit on each `ems_response`; reports take them from the master record.
- **Cause of bleeding** is entered as a SEMSTAR category (`bleeding_cause`); the coded impression and cause of injury are kept too.
- **Hospital users do not see EMS records, and EMS users do not see hospital records.** The follow-up form shows a
  short summary of the patient's EMS care (date, agencies, destination, number of units). "All" and Admin roles see both sides.
- **Follow-up linkage.** A follow-up is opened from the pick lists, which hold the patients whose master record (the
  transporting unit's PCR) names the user's hospital as its destination, has a PCR number and an incident number,
  and has no follow-up yet. A patient whose EMS record has no destination cannot be chosen until the agency adds it.
- **Per-region ISS and AIS scores** are not built. The SEMSTAR mapping for them is waiting for SME review. Total ISS is recorded.
- **Users are matched by username at first login** when an Admin added them before they signed in.
- **Users and passwords (build 20261113.5).** Decided by the owner: a portal to add, edit and disable users with name,
  email and phone; real users are never removed; Admins, Agency Admins and Hospital Admins can force a password
  change; the password rules; OIDC stays the way to sign in, so an organization's own provider can replace the
  bundled one. Choices made in building it:
  - Agency Admins and Hospital Admins see the users who hold a role for their agency or hospital and can require a
    password change. Adding users, changing roles, disabling and temporary passwords stay with the Admin.
  - A scoped admin cannot require a password change of an Admin.
  - The password rules are set in the bundled Keycloak realm and apply to every account there, the demo accounts
    included. With another provider the rules are that provider's.
  - "Signed in" means the account has been used at least once. An account that was never used can be removed.
  - The phone number is kept in TransfuseR only; name and email are also kept at the sign-in service.
  - Usernames that start with `demo-` belong to the demo data.
- **Registry numbers (build 20261113.5).** One running number for all years; the year in the number is the year of
  the incident in the agency's local time. A number is never reused: linking retires the newer number, and a PCR
  that is unlinked gets a new one.
- **Development sign-in.** The Keycloak realm allows the password grant so the API tests can sign in as each
  demo user. Turn it off for any realm that holds real accounts.
- **The web application container uses host networking**, so it reaches the OIDC issuer at the same URL as the browser.
- **An agency or hospital with records cannot be removed**, only deactivated, so records are not lost by accident.
- **Program forms, suppliers, local time and reports (build 20261113.4).** Decided by the owner: PDF reports with a
  scope and period screen, four audiences, local time on a 24-hour clock, the Dataverse field list for the annual
  form, calculated values not entered, and a supplier directory with Admin approval. Choices made in building it:
  - "On hand" is the count at the start of the month, carried over from the month before (owner decision, build
    20261113.5). It is entered by hand; the form shows the calculated carry-over beside it and flags a difference.
    Nothing fills it in automatically.
  - The monthly form carries every annual field, including service area size and population; the annual calculation
    sums the counts and takes size and population from the latest month.
  - A PCR is counted in the month of its unit notified time, in the agency's local time.
  - "Complications documented" on the monthly form counts blood product rows with a complication other than "None"
    (eMedications.08). Hospital-recorded reactions are in the hospital follow-up, not on this form.
  - A supplier request can be used by the requesting agency before it is approved.
  - A state report covers the agencies whose own state is that state.
  - Supplier types follow the FDA establishment types, plus transfusion service, government program and EMS agency.
- **Dashboard (build 20261113.3).** Decided by the owner: built on the owner's first dashboard, with interactive charts,
  and scene city and ZIP code are not identifiers. Choices made in building it:
  - Sex (ePatient.25) is shown where the first dashboard showed gender (ePatient.13, which NEMSIS has deprecated).
  - The primary impression chart uses the NEMSIS impression labels instead of a hand-written code table.
  - Etiology uses the recorded SEMSTAR cause of bleeding first, then the first dashboard's rules.
  - The map uses OpenStreetMap tiles in both colour modes; the free dark map style now needs an API key.
  - The demo incidents are placed at real ZIP codes in and around Henry County, Georgia, so the map has something to show.
- **Dark mode is the default**, to match the owner's other sites; light mode is one click away.
- **The heat map needs internet access in the browser** for the map tiles.
- **The owner's sample files in `references/demo/` were not used.** All demo data is generated by `db/demo/demo_data_statewide.sql` (the first-release Henry County set is `db/demo/demo_data_henry.sql`).
- **Importing (build 20261114.1).** `docs/importing.md`. Choices made in building it:
  - A code that is on no list is kept as an inactive "unlisted" list entry, so the database check still passes, the pick
    lists stay short, and an Admin can name it and put it on the list later.
  - Where a join gives one item two values (for example a cardiac rhythm), the first is kept and the count reported.
    NEMSIS allows several rhythms in one vital sign set (eVitals.03); TransfuseR stores one.
  - A blank "unit notified" time is replaced by the dispatch time (or the 911 call time, or the en route time) and the
    record is listed in the report, because the database requires it.
  - A blood unit's number, donor type, stop time and supplier come from the custom elements eMedications.905 to .909
    of the Georgia data set when an export has them; without them the units are imported and those fields stay empty.
  - Time zones of imported hospitals follow the state, and the position where a state has two zones. Check the list.
- **Demo and real data are separate (build 20261114.1).** One site and one database serve both: a demo account sees only
  demo records, everyone else never sees them, and the database sets the flag from who is signed in.

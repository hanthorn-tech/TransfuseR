# TransfuseR

TransfuseR records and reports prehospital blood transfusion (PHBT) programs. It tracks EMS responses where blood
is given, the hospital outcome of each patient, and the program metrics defined by SEMSTAR.

**Author:** Gregory Hanthorn, Jr., B.S., NRP, CCP-C, FP-C, TP-C. The concept and design are the author's original work; AI coding
assistants wrote the code under the author's direction. The metrics are those of the SEMSTAR project (Levy MJ, et al., 2026). See [AUTHORSHIP.md](AUTHORSHIP.md) for
the credit to the SEMSTAR authors, the ethical AI use statement and the technologies and licenses used.

Version 0.0.1 is a proof of concept. All data entry is manual. The current build is in `VERSION`; `docs/BUILDS.md` lists what each build changed.

## What it does

- **EMS entry.** One form for an EMS response: times, scene, patient, situation, history, vital signs, procedures,
  medications, blood products (one row per unit) and cardiac arrest. Each field shows its NEMSIS 3.5.1 element.
- **Linked PCRs.** One patient can have a PCR from each unit that cared for them, from different agencies: a
  first-response unit and the ambulance, ground EMS and a helicopter, a fire department that carries the blood and the
  agency that transports. "Link PCRs" joins them into one patient. The transporting unit's PCR is the master record.
- **Hospital follow-up.** One per patient. Found by the PCR number and incident number of any linked PCR. Labs, interventions, transfusion reactions and outcomes,
  using NTDS and ITDX element names.
- **Program forms.** Annual agency statistics (the agency's volumes) and a monthly PHBT program report with the blood
  inventory by product and supplier. The forms ask only for what the PCRs cannot tell: units and patients transfused
  are counted from the PCRs. The annual form can be filled from the twelve monthly reports. Draft and submitted
  status; changes after submission are logged.
- **Blood suppliers.** One shared directory, identified by ISBT 128 facility number and FDA establishment identifier.
  An Admin adds suppliers; an Agency Admin requests one and the Admin approves or merges it.
- **Local time.** Every agency and hospital has a time zone. Times are entered and shown in that local time on a
  24-hour clock, everywhere. A linked PCR from another time zone is shown in the master record's local time.
- **Admin menu.** Agencies, hospitals, users and grants.
- **Dashboard.** An interactive Shiny dashboard for the records the user can see: KPIs, transfusion and agency timelines,
  product volumes and Whole Blood Equivalent Units, co-therapies, SEMSTAR clinical cohorts on a heart rate vs. SBP map,
  vital signs and Shock Index before and after blood, demographics and injury profile, a geospatial heat map by scene
  ZIP code, a case registry with CSV export, and hospital outcomes. Each report opens full screen from its card.
- **SEMSTAR metrics.** Core and expanded metric tables, and the full NEMSIS-to-SEMSTAR mapping of all 168 metrics.
- **Stakeholder reports.** Monthly, quarterly and annual PDF reports (R Markdown) for an EMS agency, a hospital, a blood
  supplier, a state or all agencies. You set the scope and the period on the Stakeholder Reports screen and download the PDF.

## Stack

| Part | Technology |
|---|---|
| Web application | Next.js and React (TypeScript), in `web/` |
| Database | PostgreSQL 16, schema generated from `model/*.csv` |
| Sign-in | OIDC. Development uses Keycloak with the realm in `keycloak/` |
| Analysis and reports | R, R Shiny (plotly, DT), R Markdown and TinyTeX for PDF, in `r/`, `shiny/` and `reports/` |

## Run the demo

You need Docker with Compose, `make`, `bash` and `curl`.

```
make demo
```

This starts PostgreSQL, Keycloak, the web application and the dashboard, builds the database, loads dummy data and
prints the URLs and the test logins (one for each role). The first run builds the web image and downloads the
container images, so it takes several minutes.

Every dummy record is flagged `is_dummy` and named `DUMMY`. Records you create under a dummy agency or hospital
are dummy too. Remove all of them, and the DUMMY sign-in users, with:

```
make demo-clean
```

Settings are in `.env`, which `make demo` creates from `.env.example` with random secrets. If your browser is on
another machine, set `PUBLIC_HOST` in `.env` to this machine's name or address before the first start.

To use your own OIDC provider, set `OIDC_ISSUER`, `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in `.env`, and set
`BOOTSTRAP_ADMIN_USERNAME` to the username that should become the first Admin.

## Appearance

Solarized colours with frosted-glass cards. Dark mode is the default; the button in the header switches to light mode
and the choice is remembered in the browser. The dashboard opens in the same mode.

## Roles

A user holds any number of grants. A grant is one role plus one scope: an EMS agency, a hospital, or all records.

| Role | Access |
|---|---|
| Admin | Everything, plus agencies, hospitals, users and grants |
| All Data Entry, All EMS Data Entry, All Hospital Data Entry | Read, write, edit and delete all records, all EMS records, or all hospital records |
| All Read Only, All EMS Read Only, All Hospital Read Only | Read the same records; no identifiers |
| EMS Data Entry, Hospital Data Entry | Read, write, edit and delete for the assigned agency or hospital |
| EMS Read Only, Hospital Read Only | Read the assigned agency or hospital; no identifiers |
| Agency Admin, Hospital Admin | Data entry for the assigned agency or hospital, plus editing its information record |

A user who can read one PCR of a patient can also read the linked PCRs of other agencies, read-only.

Only Admin and Data Entry roles see identifiers (PCR number, incident number, response number, MRN).
Scene city, county and ZIP code are not identifiers: they are part of the EMS response and feed the heat map.
Identifiers live in a separate schema, are reached only through database functions that check the user's grants,
and every read, write and search is logged. Identifiers of a linked PCR stay with the agency that owns that PCR. Access rules are enforced in the API and again in the database with
row-level security. See `docs/design.md`.

## Layout

| Path | Contents |
|---|---|
| `model/` | The data model as CSV: tables, columns, choice lists. The single source of truth |
| `db/` | Generated and hand-written migrations, `migrate.sh`, the model build tool, dummy data scripts |
| `web/` | Next.js application: pages, API routes, permission checks |
| `r/` | R functions: intervals, SEMSTAR core metrics, clinical cohorts, the per-patient dashboard table, charts, with tests; ZIP code centroids in `r/data/` |
| `shiny/` | The dashboard |
| `reports/` | R Markdown reports: the stakeholder report (PDF) and the SEMSTAR core metrics report |
| `keycloak/` | Development realm |
| `tests/` | API role tests, report tests, browser walk-through |
| `docs/` | Design notes, data dictionary, element mapping, build log, build status |
| `VERSION` | The current version and build |
| `AUTHORSHIP.md` | Author, ethical AI use statement, technologies and licenses, source material |

## Changing the data model

Edit `model/tables.csv`, `model/columns.csv` or `model/local_choices.csv`, then run `make generate`. This rewrites
the schema and policy migrations, the reference data, the web model and the docs in `docs/`. Do not edit generated
files by hand. `node db/tools/build.mjs reference` rebuilds the NEMSIS choice lists from the NEMSIS XSD files and
defined lists, and needs those source files in `references/NEMSIS/`.

## Tests

With the demo running:

```
make test       # R tests, API tests for all 13 roles, report tests (PDF text checks use pdftotext when it is installed)
make test-ui    # browser walk-through of the demo; screenshots in tests/out/
```

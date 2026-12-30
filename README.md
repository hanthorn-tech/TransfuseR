# TransfuseR

> **ALPHA: early public preview.** TransfuseR 0.1.2 is an alpha release for evaluation with demonstration data only. **Do not enter real patient information.** It has not had an independent security review or clinical validation, and its interfaces and data model may change without notice. Read [SECURITY.md](SECURITY.md) first.

TransfuseR records and reports prehospital blood transfusion (PHBT) programs. It tracks EMS responses where blood
is given, the hospital outcome of each patient, and the program metrics defined by SEMSTAR.

**Author:** Gregory Hanthorn, Jr., B.S., NRP, CCP-C, FP-C, TP-C. The concept and design are the author's original work; AI coding
assistants wrote the code under the author's direction. The metrics are those of the SEMSTAR project (Levy MJ, et al., 2026). See [AUTHORSHIP.md](AUTHORSHIP.md) for
the credit to the SEMSTAR authors, the ethical AI use statement and the technologies and licenses used.

Version 0.1.2 is a public alpha. It runs from Docker (see below), takes data by manual entry or by the importers in plain R (`docs/importing.md`), and
is meant for evaluation and for programs that will review it with their own privacy and security officers before holding real patient data (see
[SECURITY.md](SECURITY.md)). The current build is in `VERSION`; `CHANGELOG.md` lists what each version changed.

## What it does

- **EMS entry.** One form for an EMS response: times, scene, patient, situation, history, vital signs, procedures,
  medications, blood products (one row per unit) and cardiac arrest. Each field shows its NEMSIS 3.5.1 element.
- **Linked PCRs.** One patient can have a PCR from each unit that cared for them, from different agencies: a
  first-response unit and the ambulance, ground EMS and a helicopter, a fire department that carries the blood and the
  agency that transports. "Link PCRs" joins them into one patient. The transporting unit's PCR is the master record.
- **Registry number.** TransfuseR numbers every patient on an incident (`TFR-2026-000042`). The linked PCRs and the
  hospital follow-up share the number. It is not an identifier, so reports and Read Only users can use it.
- **Hospital follow-up.** One per patient. The patient is chosen from pick lists: hospital, then incident number, then
  the PCR number of the transporting unit. Labs, interventions, transfusion reactions and outcomes, using NTDS and
  ITDX element names.
- **Program forms.** Annual agency statistics (the agency's volumes) and a monthly PHBT program report with the blood
  inventory by product and supplier. The forms ask only for what the PCRs cannot tell: units and patients transfused
  are counted from the PCRs. The count on hand at the start of each month is entered by hand and checked against
  the figure carried over from the month before. The annual form can be filled from the twelve monthly reports. Draft and submitted
  status; changes after submission are logged.
- **Blood suppliers.** One shared directory, identified by ISBT 128 facility number and FDA establishment identifier.
  An Admin adds suppliers; an Agency Admin requests one and the Admin approves or merges it.
- **Local time.** Every agency and hospital has a time zone. Times are entered and shown in that local time on a
  24-hour clock, everywhere. A linked PCR from another time zone is shown in the master record's local time.
- **Admin menu.** Agencies, hospitals and suppliers.
- **Users.** Add, edit and disable users, with name, email and phone, and give them roles. A user who has signed in is
  never removed, only disabled. Admins, Agency Admins and Hospital Admins can require a password change.
- **Dashboard.** An interactive Shiny dashboard for the records the user can see: KPIs, transfusion and agency timelines,
  product volumes and Whole Blood Equivalent Units, co-therapies, SEMSTAR clinical cohorts on a heart rate vs. SBP map,
  vital signs and Shock Index before and after blood, demographics and injury profile, a geospatial heat map by scene
  ZIP code, a case registry with CSV export, and hospital outcomes. Each report opens full screen from its card.
- **SEMSTAR metrics.** Core and expanded metric tables, and the full NEMSIS-to-SEMSTAR mapping of all 168 metrics.
- **Stakeholder reports.** Monthly, quarterly and annual performance reports (R Markdown) for an EMS agency, a
  hospital, a blood supplier, a state or all agencies. You set the scope and the period on the Stakeholder Reports
  screen, read the report there, and export it as a PDF. The short report is a few pages of tables; the full report
  adds every chart of the dashboard, and each chart section can be turned off.

## Stack

| Part | Technology |
|---|---|
| Web application | Next.js and React (TypeScript), in `web/` |
| Database | PostgreSQL 16, schema generated from `model/*.csv` |
| Sign-in | Local username and password (hashed in the database), or your own OIDC provider |
| Analysis and reports | R, R Shiny (plotly, DT), R Markdown and TinyTeX for PDF, in `r/`, `shiny/` and `reports/` |

## Run the demo

You need Docker with Compose, `make`, `bash` and `curl`.

```
make demo
```

This starts PostgreSQL, the web application and the dashboard, builds the database, loads demo data and
prints the URLs and the test logins (one for each role). The first run builds the web image and downloads the
container images, so it takes several minutes.

The demo is statewide: 14 fictional agencies and 14 fictional hospitals across Georgia, about 1,880 patients given blood between October 2024
and October 2026, and every report type (see [docs/DEMO.md](docs/DEMO.md)).

Every demo record is flagged `is_demo` and named `DEMO`. Records you create under a demo agency or hospital
are demo too. Remove all of them, and the DEMO sign-in users, with:

```
make demo-clean
```

Settings are in `.env`, which `make demo` creates from `.env.example` with random secrets. If your browser is on
another machine, set `PUBLIC_HOST` in `.env` to this machine's name or address before the first start.

Behind a reverse proxy (HTTPS, one host name), set `PUBLIC_WEB_URL` and `PUBLIC_DASHBOARD_URL` in `.env` as shown in
`.env.example`, and run `make up` again. The proxy sends `/` to the web application and `/dashboard/` (prefix removed,
WebSocket allowed) to the dashboard.

## Run it for real (no demo data)

```
make up                              # the stack, with a first administrator "admin" (a temporary password is printed once)
scripts/import.sh lists <agencies.csv> <facilities.csv> --user <username>     # your state's agency and hospital lists
```

Then add people on the Users page, set each agency's PHBT flag on the Admin page, and load data by entry or with the importers
(`docs/importing.md`). Read [SECURITY.md](SECURITY.md) first.

## Run the published images

Release tags (`v0.1.2`) publish the web and dashboard images to the GitHub Container Registry. To run them instead of
building from source:

```
docker compose -f compose.yaml -f compose.release.yaml up -d
```

Set `TRANSFUSER_VERSION` (for example `0.1.2`) to pin a release.

## Users, sign-in and passwords

There are two ways to sign in:

- **Local accounts (the default).** TransfuseR keeps the accounts itself, with passwords hashed in the database. The
  first start creates the administrator `admin` and prints a temporary password once; the first sign-in asks for a new
  one. `make admin-password` gives `admin` a new temporary password. The Users page of the web application then manages the
  accounts: it creates the account with a temporary password, changes names and email, disables and enables, requires a
  password change, issues a new temporary password, and removes accounts that were never used. Passwords need at least
  12 characters with an upper-case letter, a lower-case letter, a number and a symbol; the last 3 passwords cannot be
  used again; a password lasts 360 days; five wrong passwords lock the account for 15 minutes. There is no two-factor
  sign-in in local mode.
- **Your own OIDC provider** (for example Microsoft Entra ID), which can also provide multi-factor sign-in. Set
  `OIDC_ISSUER`, `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in `.env`, and set `BOOTSTRAP_ADMIN_USERNAME` to the username that
  becomes the first Admin. Accounts and password rules then belong to that provider; the Users page keeps the
  contact details and the roles, and `IDP_ADMIN_URL` adds a link to the provider's user administration.

A user who has signed in is never removed, only disabled, so the record of who entered what stays complete.

## Importing data

The state agency and hospital lists and a CSV export from another EMS record system can be loaded with plain R, without any
other service: `scripts/import.sh`, described in [docs/importing.md](docs/importing.md). Demo records and real records are kept
apart: a demo account sees only demo records, and everyone else never sees them.

## License

MIT. See [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Screen sizes

The web application and the dashboard adapt to a phone, a tablet or small desktop, and a wide desktop or TV.

## Appearance

Solarized colours with frosted-glass cards. Dark mode is the default; the button in the header switches to light mode
and the choice is remembered in the browser. The dashboard opens in the same mode.

## Roles

A user holds any number of grants. A grant is one role plus one scope: an EMS agency, a hospital, or all records.

| Role | Access |
|---|---|
| Admin | Everything, plus agencies, hospitals, suppliers, users and their roles |
| All Data Entry, All EMS Data Entry, All Hospital Data Entry | Read, write, edit and delete all records, all EMS records, or all hospital records |
| All Read Only, All EMS Read Only, All Hospital Read Only | Read the same records; no identifiers |
| EMS Data Entry, Hospital Data Entry | Read, write, edit and delete for the assigned agency or hospital |
| EMS Read Only, Hospital Read Only | Read the assigned agency or hospital; no identifiers |
| Agency Admin, Hospital Admin | Data entry for the assigned agency or hospital, plus editing its information record, seeing its users and requiring a password change |

A user who can read one PCR of a patient can also read the linked PCRs of other agencies, read-only.

Only Admin and Data Entry roles see identifiers (PCR number, incident number, response number, MRN and chart number).
Scene city, county and ZIP code are not identifiers: they are part of the EMS response and feed the heat map.
Identifiers live in a separate schema, are reached only through database functions that check the user's grants,
and every read, write and search is logged. Identifiers of a linked PCR stay with the agency that owns that PCR. Access rules are enforced in the API and again in the database with
row-level security. See `docs/design.md`.

## Layout

| Path | Contents |
|---|---|
| `model/` | The data model as CSV: tables, columns, choice lists. The single source of truth |
| `db/` | Generated and hand-written migrations, `migrate.sh`, the model build tool, demo data scripts |
| `web/` | Next.js application: pages, API routes, permission checks |
| `r/` | R functions: intervals, SEMSTAR core metrics, clinical cohorts, the per-patient dashboard table, charts, with tests; ZIP code centroids in `r/data/` |
| `shiny/` | The dashboard |
| `reports/` | R Markdown reports: the stakeholder report (on screen and PDF) and the SEMSTAR core and expanded metrics report (PDF) |
| `site/` | The public website for transfuser.app: static HTML pages, one stylesheet, and the Cloudflare Worker that serves them (`worker.js`). Update the pages when the documents they summarize change |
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
make test       # R tests, API tests for all 13 roles, report tests (PDF text checks use pdftotext when it is installed),
                # and the importers on made-up files (demo data only; removed afterwards)
make test-ui    # browser walk-through of the demo; screenshots in tests/out/
```

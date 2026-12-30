# Changelog

TransfuseR uses semantic versions, MAJOR.MINOR.PATCH. 0.1.x is alpha, 0.2.x beta, 0.3.x release candidate, and 1.0.0 the
first full release. The current version is in `VERSION` and is shown in the footer of the web application and on the
dashboard. Local test builds may add a build number after the version (for example `0.1.2 20261205.1`); releases never do.
Entries below 0.1.2 were numbered by build, `yyyymmdd.n`.

## 0.1.2

- **The demo administrator has its own password.** `demo-admin` no longer uses the shared `DEMO_PASSWORD`, so demo logins can be
  given out without giving Admin access. The new `DEMO_ADMIN_PASSWORD` is added to an existing `.env` the first time it is needed.
  On a running demo, `make demo-admin-password` sets and shows it without reloading the data.
- **A demo without a password.** With `DEMO_NO_PASSWORD=1`, visitors pick a user type from a list, and every sign-out of a demo account
  puts the demo data back (`db/migrations/080_open_demo.sql`). Off by default. It never opens a real account or the demo Admin. See docs/DEMO.md.
- **No file upload in the demo.** Demo accounts cannot import PCRs in the web application.
- **Local sign-in replaces the bundled Keycloak.** TransfuseR keeps the accounts itself: passwords are hashed in the database
  (`db/migrations/070_local_signin.sql`), with the same rules as before (12 characters with upper case, lower case, a number and a
  symbol, no reuse of the last 3, 360 days) and a lockout after 5 wrong passwords. The Users page creates accounts with temporary
  passwords, requires password changes and issues new temporary passwords; people change their own password from the header.
  An external OIDC provider still works when `OIDC_ISSUER` is set. There is no two-factor sign-in in local mode yet.
- **Smaller stack.** The Keycloak container, its realm, its setup scripts and the sign-in port are gone.
- **Docker only.** Docker is the only supported way to run TransfuseR. The Linux desktop and Windows stand-alone packages of
  0.1.1 are withdrawn and removed from the repository, and no RStudio Project package is planned.
- **Versioning.** Releases use plain `MAJOR.MINOR.PATCH` versions; `docs/BUILDS.md` is now this file.
- **Agency filter on the EMS responses list.** A menu above the list shows only the PCRs of one agency, with the number of
  PCRs of each agency the user can see; "Show all" returns to the full list. The filter runs in the database, so the 500-row
  limit and the logging of identifier views cover only the rows shown.
- **Blood stewardship corrected.** Stewardship is now 1 - (expired + wasted) / received: the share of the units received that
  were not lost. The old formula, (administered + returned) / received, counted units still on hand at the end of a month, or
  given or returned in a later month, as losses, so a program with no expired or wasted units showed less than 100%. The
  program measures table of the stakeholder report adds an "Expired or wasted" column.

## 0.1.1 build 20261201.1

- **Statewide demo.** `make demo` now loads a statewide Georgia set (`db/demo/demo_data_statewide.sql`): 14 fictional agencies,
  14 fictional hospitals, 8 blood suppliers and about 1,880 patients given blood from October 2024 to October 2026, covering every
  report type. `DEMO_SET=henry make demo` loads the Henry County set of the first release (`db/demo/demo_data_henry.sql`, formerly
  `demo_data.sql`). See docs/DEMO.md.
- **Demo notice.** While demo accounts are loaded, the sign-in page and the sign-in form say that this is a proof-of-concept demo
  with fictional data (migration 060, `transfuser.demo_loaded()`; the stand-alone editions set `DEMO_EDITION`).
- **No password tools in the demo.** Demo accounts all use `DEMO_PASSWORD`; the user portal hides password changes and temporary
  passwords, and the Keycloak account console is off while the demo is loaded (purge.sh turns it back on).
- **Agency colours.** Charts use a 20-colour agency palette, enough for a statewide set.

## 0.1.1 build 20261123.4

- **Scene county filter for stakeholder reports.** The Stakeholder Reports screen has a **Scene county** list (every county with a
  response in the records the user can see; the default is all counties). A report limited to a county holds only the patients
  whose scene was in that county, whatever agency gave the blood and whatever hospital received the patient, for every audience.
  It is the scene county (eScene.21), not the patient's home county. Monthly program reports, blood inventory and program
  measures belong to agencies, so a county report leaves them out and says so. `reports/render.R` takes the county (name such as
  "Baldwin County, GA", or the FIPS code) as a last argument. In R, `stakeholder_data()` has a `county` argument and
  `report_counties()` lists the choices.

## 0.1.1 build 20261123.3


## 0.1.1 build 20261123.2


## 0.1.1 build 20261123.1


## 0.1.1 build 20261117.3

- **TransfuseR for Windows, stand-alone.** One package runs TransfuseR on a Windows computer for one Windows user, with no
  Docker and no administrator rights: PostgreSQL, the sign-in service (Keycloak on a bundled Java), the web application
  (a bundled Node.js) and the dashboard, reports and import service on the computer's own R. Every service listens on
  127.0.0.1 only; secrets are kept with Windows DPAPI. The data comes in a separate encrypted file made from the server's
  live data without the demo data (`scripts/windows-data.sh`); `scripts/package-windows.sh` builds the package.
  See `docs/windows.md`.

## 0.1.1 build 20261117.2

- **Import PCRs in the web application.** Data Entry and Admin users upload the CSV files of an export under **Import PCRs**:
  `response.csv` is needed every time, and only the other files the person has are added. Each file is given its standard
  name (the page guesses it from the file name). **Check the files** tries the import and undoes it, and shows what would
  be added, corrected and left out, with every value that would change, old and new; **Import** runs it after a
  confirmation. The uploaded files are deleted after the import (unused uploads after 24 hours, or at once with Cancel),
  and the same set of files cannot be imported twice.
- **Corrected exports correct PCRs.** A PCR already in TransfuseR takes the values of the files that differ (a destination,
  a time); an empty value never erases one. Child rows are matched by time and code (a blood unit by its unit number, else
  its start time) and corrected, or added. Nothing is deleted.
- **A Data Entry user imports only the PCRs of the agencies they enter data for.** The import guide and the templates are
  open to Data Entry too.
- **Import service.** The web application hands the files to a new internal service (`r/import/service.R`, the `importer`
  service), the only part with the database owner role: it listens on 127.0.0.1 only, answers only the web application
  (`IMPORT_TOKEN`, generated in `.env`), checks access again, and logs each import with the checksums of its files.

## 0.1.1 build 20261117.1


## 0.1.1 build 20261116.1

- **Service area figures come from the most recent submitted report, monthly or annual.** A new monthly or annual form
  starts with the service area size and population of the agency's latest submitted report of either kind, up to the
  form's own period; when a December report and the annual report of the same year both qualify, the annual one is used.
  Drafts are no longer a source, and figures are passed on to later drafts only once the report that holds them is
  submitted. The annual form now fills in too, and both forms name the report the figures came from.

## 0.1.1 build 20261115.1

- **License metadata.** The web application's `package.json` and the R package's `DESCRIPTION` now name the MIT License, and the R package
  carries its own copy of `LICENSE`, as R packages require. No change to the running application.

## 0.1.1 build 20261114.16

- **The 11 standard import files and a guide to map any ePCR to them.** A PCR import reads up to 11 CSV files (response, patient,
  patient_impression, patient_history, patient_medication, patient_allergies, vitals, medications, treatment, airway, arrest) named by
  NEMSIS element IDs, so any ePCR software that can export those tables can be imported, not only one product. A `column_map.csv`
  in the export's folder maps an export's own headers to the elements, and `--source "Name"` records which software the PCR numbers
  came from (`scripts/import.sh pcr`; `eso` still works). **Admin, Import** shows every file with every column, its element, where it is
  stored, the format, an example and notes, with a template to download for each file (and for the column map). The guide is generated
  from the importer's own tables (`docs/import-formats.md`), so it cannot drift from what the importer reads.

## 0.1.0 build 20261114.15

- **An import leaves out PCRs from before the agency's PHBT start date** (the date on the agency's page), and says how many in its report. Before
  the program began there is nothing to report, so a transfer between hospitals of that time is not imported again.

## 0.1.0 build 20261114.14

- **The footer shows the running build.** `make deploy` (`scripts/deploy.sh`) rebuilds the web application and dashboard and writes the current
  build to `.env`; a plain `docker compose up -d --build` left the build of the last `make up` in the footer.

## 0.1.0 build 20261114.13

- **MIT License** (`LICENSE`), `THIRD-PARTY-NOTICES.md`, the font license beside the bundled font files, and release notes for 0.1.0
  (`docs/RELEASE-0.1.0.md`).

## 0.1.0 build 20261114.12

- **Importing again never doubles a corrected unit.** A PCR that is already there gets rows of vitals, medications, blood units and the
  rest only in a table that has none for it yet, so a correction made in TransfuseR (for example a blood product that was
  documented wrongly) is not added again from the export.

## 0.1.0 build 20261114.11 — the first release

TransfuseR 0.1.0 brings together the work of builds 0.0.1 build 20261113.1 to 20261114.10:

- EMS, hospital and program data entry on a model-driven PostgreSQL schema with row-level security, identifiers (PHI) held apart
  and every read and write logged; OIDC sign-in (bundled Keycloak or your own provider); roles and scopes for agencies and hospitals.
- The SEMSTAR core and expanded metrics, the dashboard, and PDF and on-screen stakeholder reports for a month, a quarter, a year or
  any run of months, with the program measures that are not SEMSTAR metrics.
- Importers in plain R: state agency and hospital lists, a CSV export from another EMS record system, and monthly inventory from a
  blood movement log (`docs/importing.md`). Demo and real data are kept apart in the database.
- Phone, tablet and wide-screen layouts, and the published container images (`compose.release.yaml`).

Known limits: no independent security review or clinical validation (see `SECURITY.md`); the Windows desktop version is planned
for a later release; the bundled Keycloak is meant for evaluation and small programs.

## 0.0.1 build 20261114.10

- **Scene cities and counties are names in the reports and on the dashboard.** NEMSIS stores the scene city as a USGS place code
  (eScene.17) and the county as a Census FIPS code (eScene.21), as an import brings them. The PDF reports, the dashboard map and
  the scene table now show "Macon" and "Bibb County". The lookup tables are `r/data/places.csv` (Georgia and Alabama) and
  `r/data/counties.csv`; `scripts/build-places.sh` rebuilds them from the public USGS and Census lists and can add more states.
  A code that is not in the table is left out, never printed as a number.

## 0.0.1 build 20261114.9

- **The new hospital follow-up form offers only hospitals that have a patient waiting** (a patient the transporting unit's PCR
  took there, with no follow-up yet and its incident and PCR numbers), with how many are waiting.
- **A new EMS response offers only agencies with a prehospital blood program** (the PHBT flag of the agency). An existing
  response keeps its agency.
- **Stakeholder reports offer only agencies with a PHBT program**: the agency and state choices, and the state and system
  reports, leave out agencies that are not set up for PHBT.

## 0.0.1 build 20261114.8

- **A reporting period of any run of months** (for example March to October 2026) joins Month, Quarter and Year in the
  stakeholder reports, on screen and as a PDF.
- **The program measures table in the PDF is split in two** so it fits the page.
- **Patient acuity is now the Shock Index**, not AVPU: a box plot by agency of the first set and the set just before blood,
  with the SEMSTAR 1.0 line and a count of patients with no usable value. The key figure is the share at 1.0 or more
  before blood. AVPU stays in the data.
- **The geospatial map shows PHBT patients for each scene ZIP code**, not the Shock Index change: bubbles are sized and
  coloured by the number of patients given blood from that ZIP code, on the dashboard and in the PDF report.
- **The scene locations map in the PDF report has a street map behind it** (OpenStreetMap tiles, cached after the first
  use, credited on the map). Without internet access the map is drawn as before.

## 0.0.1 build 20261114.7

- **Program measures that are not SEMSTAR metrics**, on a new dashboard tab (and in the stakeholder PDF report for agency,
  state and system reports): blood stewardship ((administered + returned) / received), % administered (administered /
  received), and patients given blood per 1,000 EMS responses, scene (911) responses, patient transports and patient
  contacts. Units given and patients are counted from the PCRs; received, returned and the volumes come from the monthly
  program reports. A month that lacks a figure shows nothing for the measures that need it, and is left out of the
  period rates. The figures follow the dashboard's agency and date filters.

## 0.0.1 build 20261114.6

- **Service area size and population on the monthly report fill themselves in.** A new monthly report starts with the
  figures of the latest earlier report that has them, with a line saying which report they came from. A "Copy from last
  report" button fills them on a report that has none. When the figures are entered on a report, later draft reports of
  the same agency that have none take them (a report that already has figures, and a submitted report, are never changed).

## 0.0.1 build 20261114.5

- **The movement-log import takes a supplier** (`--supplier <name>`): the monthly inventory rows are for that supplier, and
  rows made earlier without one take it.

## 0.0.1 build 20261114.4

- **Monthly reports from a blood movement log** (`scripts/import.sh movement`, `docs/importing.md`): received, returned
  and on hand at the start of each month from the cooler log, as draft reports, compared with the units counted from
  the PCRs.
- **Fixed:** a column of times written with AM and PM (such as `3/9/2026 9:38 AM`) was not read when every value had
  AM or PM.

## 0.0.1 build 20261114.3

- **Fixed (tests):** the importer test removed real codes that its made-up files shared with real data (they were
  deleted from the lists although records used them). The test now removes only its own made-up codes.

## 0.0.1 build 20261114.2

- **Free-standing emergency departments are loaded with the state hospital list**, because patients are taken to them
  (type Hospital and type Freestanding Emergency Department; other facility types are still left out).
- **Mutual aid across a state line.** A PCR whose record carries the other state is matched to its agency by the
  agency's state ID when only one agency has it, and is listed in the import report. A one-digit state code (a lost
  leading zero) is read as two digits.
- **Fixed:** importing a file again failed for PCRs that had a child row with no time (a procedure, for example).

## 0.0.1 build 20261114.1

- **Demo and real data never mix.** A demo account sees only demo records; every other account never sees them, and a
  record made by a demo account is a demo record automatically. The database enforces it with a restrictive
  row-level-security policy on every data table, so the API, the dashboard and the PHI functions all follow it.
- **Importers in plain R** (`scripts/import.sh`, `r/import/`, described in `docs/importing.md`): the state agency
  and hospital lists (hospitals only), and a CSV export from another EMS record system. They clean the data
  (de-duplicate joined rows, strip thousands separators, unify date formats, read times in the agency's time zone),
  keep the source's record ID, never overwrite, can be run again safely, and report what they did. `--dry-run` shows
  the result and changes nothing.
- **Codes that are not in a list are kept**, shown as "not in the list", counted as Other in the reports, and
  reviewed by an Admin (Admin, Codes outside the lists), who can name a code and put it on the list.
- **A PCR number (eRecord.01) is always kept.** An import keeps the number of the source system (and records which
  system issued it); a PCR entered by hand without one gets a short number made from the response or incident number.
- **More of NEMSIS is kept**, for trends: airway management, dispatch reason, EMD, unit capability, unit and crew
  disposition, level of care, gender, mechanism of injury, medication allergies, current medications, ECG type, heart
  rate method, who performed a procedure or gave a medication, and the other cardiac arrest elements. Procedure and
  medication complications can now be more than one.
- **Imports are logged** for an Admin (Data import).

## 0.0.1 build 20261113.10

- **The heat map and the case registry open full size** on their own pages, with no tile to click first, because each
  is the only report on its page.

## 0.0.1 build 20261113.9

- **A key figure on every dashboard tile**, under the icon and above the title, for the records the filters select:
  for example the median scene-to-blood time, blood product units, Whole Blood Equivalent Units, the share in
  hemorrhagic collapse, trauma share, median age, the busiest hour and day, the number of scene ZIP codes, and the
  share alive at 30 days.

## 0.0.1 build 20261113.8

- **Works on a phone, a tablet or small desktop, and a wide desktop or TV.** On a phone the menu is a button, the
  forms are one column, buttons and fields are big enough to touch, and a wide table scrolls sideways inside the
  page. A tablet or small desktop gets a compact header and two-column forms. From 1800 pixels wide the page is
  scaled up (more at 4K), so a TV can be read from a distance. The dashboard follows the same rules.
- **Wide and ultrawide screens use the width, not bigger type.** Only a tall wide screen, such as a 4K TV, is scaled
  up. On a 2560 by 1080 display the web application gives its pages more room, and the dashboard shows its report
  tiles in a compact grid, as many to a row as fit, with smaller icons and corners.
- **Sign-out works behind HTTPS** (the session cookie was not being cleared), and the proxy hosts serve the
  dashboard over HTTP/1.1, because HTTP/2 cut off report downloads.
- **Demo password.** `db/demo/load.sh` lifts the sign-in service's password rules while the demo users are made and
  puts them back, so the demo password can be short and easy to share. Real accounts keep the rules.

## 0.0.1 build 20261113.7

- **"Demo", not "dummy".** The word is replaced everywhere: the demo agencies, hospitals and suppliers are named
  `DEMO`, the test users are `demo-admin`, `demo-ems-entry` and so on, the flag is `is_demo`, the setting is
  `DEMO_PASSWORD`, and the scripts are in `db/demo/`.
- **All unit times.** The EMS response has every NEMSIS eTimes element, eTimes.01 to eTimes.17, in the order they
  happen: dispatch notified, dispatch acknowledged, staging area, transfer of EMS patient care, landing area, unit
  canceled, back at home location and call completed were added.
- **Weight in kilograms and pounds.** Type either one and the other is worked out. The weight is stored in kilograms.
- **Glasgow Coma Score.** Vital signs take the eye, verbal and motor scores (eVitals.19 to .21); the total is added up.
- **Cardiac arrest.** A "No cardiac arrest" button records the answer in one click.
- **Complications.** "Complication or suspected reaction" of a blood product takes more than one answer.
- **Medical record number and chart number.** The hospital follow-up holds the MRN (this patient, every encounter at
  the hospital) and the chart number, CSN (this patient, this encounter). Both are identifiers: only Admin and Data
  Entry accounts see them and every read is logged.
- **Metrics report as a PDF.** "Download core & expanded metrics (PDF)" is on the Core metrics and the Expanded
  metrics pages and gives one PDF with both. No report is exported as HTML any more.
- **Behind a reverse proxy.** `PUBLIC_WEB_URL`, `PUBLIC_AUTH_URL`, `PUBLIC_DASHBOARD_URL` and `KEYCLOAK_PATH` put the
  web application, the sign-in service and the dashboard behind one host name with HTTPS.
- Decided without the owner, easy to change: the chart number is shown as "Chart number (CSN)"; a group of up to 24
  answers is shown as tick boxes.

## 0.0.1 build 20261113.6

- **Short report and full report.** The Stakeholder Reports tab offers two reports. The short report is the report
  of the last build. The full report is the short report followed by every chart of the dashboard, in the
  dashboard's sections: executive summary charts, clinical and shock analysis, demographics and injury profile,
  scene locations, and hospital outcome charts. Each section can be turned off. Both are shown on screen and export
  as a PDF; the file name ends in `_Short` or `_Full`.
- **The dashboard charts in print.** The charts are built once in `r/R/report_charts.R` and used by the dashboard and
  the report. The charts the dashboard draws natively as interactive box plots, pies and a street map have a
  printed twin. The printed map shows a bubble for each scene ZIP code, with a table of the same figures; it has
  no street map behind it.
- **The SEMSTAR paper.** The SEMSTAR Framework Info tab links to the paper in *Trauma Surgery & Acute Care Open* and
  credits its authors by name.

## 0.0.1 build 20261113.5

- **Registry number.** TransfuseR gives every patient on an incident its own number, `TFR-<year>-<running number>`
  (for example `TFR-2026-000042`). Every linked PCR and the hospital follow-up share it. It is shown on the PCR, in
  the lists, in the linking menu and on the follow-up, and it is the patient label in the dashboard, the registry
  export and the reports. It is not an identifier. When two patients are linked, the number given first is kept and
  the other is retired.
- **Incident, response and PCR numbers** are explained on the form: the incident number is the same for every unit
  and every patient of the agency on the incident, the response number is one unit's, and the PCR number is one
  patient's encounter with one unit. A PCR number can be used once in an agency. The linking menu lists other units
  of the same agency on the same incident number first, and also finds a PCR by its registry number.
- **New hospital follow-up from pick lists.** Hospital, then incident number, then PCR number: each list narrows the
  next. The lists hold the patients brought to the hospital who have no follow-up yet, by the PCR of the transporting
  unit, which is the master record. Nothing is typed to find the patient.
- **Inventory: on hand at the start of the month.** The monthly report asks for the count on hand at the start of the
  month, entered by hand as an audit point. Beside each row the form shows the figure carried over from the month
  before (on hand at its start + received - transfused - returned - expired - wasted) and flags a difference. The
  reports show "On hand at start"; the count at the end of the month is gone.
- **Reports on screen.** The Stakeholder Reports tab renders the R Markdown report in the page for the chosen
  audience, scope and period. "Export PDF" gives the same report as a PDF for the month, quarter or year.
- **User portal.** A Users page: add, edit, disable and remove users, with first name, last name, email and phone,
  and give them roles. A user who has signed in is never removed, only disabled; demo accounts and accounts never
  used can be removed. Admins can require a password change and set a new temporary password. Agency Admins and
  Hospital Admins see the users of their agency or hospital and can require a password change. With the bundled
  sign-in service the portal also creates, updates, disables and removes the sign-in account; with another OIDC
  provider it keeps TransfuseR's record and links to the provider.
- **Password rules** (bundled sign-in service): at least 12 characters with an upper-case letter, a lower-case letter,
  a number and a symbol; not one of the last 3 passwords; changed at least every 360 days.
- **First administrator.** The first start creates the account `admin` with a generated temporary password, shown
  once; the first sign-in asks for a new password. `make admin-password` gives a new temporary password. The demo
  data and its users can be removed and `admin` stays.
- **Demo data in one area.** The demo agencies, hospitals, suppliers and incidents are all placed in and around
  Henry County, Georgia, on Eastern time: a Level 3 trauma center, a community hospital without a trauma
  designation, a Level 1 trauma center and a pediatric Level 1 trauma center, with pediatric patients, two units of
  one agency on the same incident, and inventory that follows on from month to month.
- Decided without the owner, easy to change: an Agency Admin or Hospital Admin can require a password change but
  cannot add users, change roles or set a temporary password; a follow-up can only be opened for a patient whose
  transporting PCR names the hospital as its destination.

## 0.0.1 build 20261113.4

- **Stakeholder reports (PDF).** Monthly, quarterly and annual reports made with R Markdown, for an EMS agency, a
  hospital, a blood supplier, a state, or all agencies. The Stakeholder Reports screen of the dashboard sets who the
  report is for, its scope and its period, shows what it will cover, and downloads the PDF.
- **SEMSTAR Expanded metrics** on the dashboard, beside the Core metrics. Metrics with no field yet are listed as
  "Not collected" (the per-region AIS and ISS scores).
- **Complete NEMSIS-to-SEMSTAR mapping.** All 86 core and 82 expanded metrics, with their data elements and the field
  that stores each one, searchable on the dashboard and in `docs/semstar-mapping.md`.
- **Local time, 24-hour clock.** Every agency and hospital has a time zone (NEMSIS dAgency.23 and dAgency.24). Times
  are typed as a date and HH:MM and shown in the local time of the record's agency or hospital, in the web
  application, the dashboard and the reports. A linked PCR written in another time zone is shown in the master
  record's local time, so one patient has one timeline. New Time of Day and Day of Week charts use local time.
- **States** are picked from a list and stored as ANSI state codes, as NEMSIS does.
- **Agency information.** Medical director email and phone, tax status, other types of service, service area states,
  NPI and fire department ID. The program contact stays a general contact.
- **Annual agency statistics** hold only the agency's volumes: service area size and population, scene responses,
  total responses, transports, patient contacts and billable calls. No PHBT fields.
- **Monthly program report** holds the PHBT program status, the same volume fields as the annual form, and the blood
  inventory by product (and supplier): on hand, received, returned, expired and wasted. Units transfused, patients
  transfused and documented complications are counted from the PCRs and shown, not entered.
- **Annual from monthly.** A button on the annual form fills it from the twelve monthly reports, once all twelve are
  submitted. Counts are added up; service area size and population come from the latest month.
- **Blood supplier directory.** Name, type, ISBT 128 facility identification number, FDA establishment identifier,
  AABB accreditation, location and contact. An Admin adds suppliers; an Agency Admin can request one, and the Admin
  approves it or merges it into a supplier that is already listed. A unit number fills in its supplier from its
  first five characters.
- Decided without the owner, easy to change: "on hand" is the count at the end of the month. (Changed in build
  20261113.5: it is the count at the start of the month.)

## 0.0.1 build 20261113.3

- **Dashboard rebuilt on the owner's first dashboard.** Filter sidebar (agency, age, sex, clinical cohort, etiology,
  dates), launcher cards that open each report full screen, and its tabs and charts: Executive Summary (KPIs,
  transfusion timelines, agency timelines, product volumes, WBEU, co-therapies, AVPU), Clinical & Shock Analysis
  (heart rate vs. SBP cohort map, cohort distribution, vital signs and Shock Index before and after blood),
  Demographics & Injury Profile, Geospatial Heat Map, Case Registry with CSV export, and SEMSTAR Framework Info.
  Hospital Outcomes and the SEMSTAR Core Metrics table are extra tabs.
- **Interactive charts.** The dashboard uses plotly and DT; the dashboard image now installs them (`shiny/Dockerfile`).
- **Scene city, county and ZIP code are not identifiers.** They moved from the restricted schema to the EMS response
  (eScene.17, eScene.21, eScene.19) and are visible to reports. Identifiers are now the PCR number, incident number,
  response number and MRN.
- **Heat map.** Scene ZIP codes are placed at ZIP code centroids from the US Census ZCTA gazetteer (`r/data/zcta_centroids.csv`).
- **SEMSTAR clinical cohorts** (HCC, At Risk, Low Risk), trauma or medical etiology, and Whole Blood Equivalent Units
  are computed in `r/R/dashboard.R`, with tests.

## 0.0.1 build 20261113.2

- **Patient cases.** One patient can have PCRs from several agencies (a first-response unit and the ambulance, ground EMS
  and a helicopter, a fire department that carries the blood and the agency that transports). Every EMS response belongs
  to a patient case; linked PCRs share it.
- **Master record.** The PCR of the unit that transported the patient (eDisposition.30) is the master record. It can be
  chosen by hand.
- **Linking menu.** "Link PCRs" lists your PCRs. For each one it finds PCRs of any agency notified within 24 hours, or
  by an exact PCR or incident number, and links, unlinks or sets the master record.
- **Cross-agency reading.** A user who can read one PCR of a patient can read the linked PCRs of other agencies,
  read-only and without identifiers.
- **Hospital follow-up** belongs to the patient, not to one PCR, and is found by the numbers of any linked PCR.
- **Reports** count linked PCRs as one patient, with one timeline of vital signs and blood products.
- **Theme.** Solarized colours with frosted-glass cards; dark by default, with a light mode toggle. The dashboard follows it.
- **Build numbers** in `VERSION`, this file, the web footer and the dashboard.

## 0.0.1 build 20261113.1

- First build: data model generated from `model/*.csv`, OIDC sign-in, 13 roles with grants, EMS entry, hospital
  follow-up, program forms, admin menu, Shiny dashboard, R Markdown report, demo data with one-command removal.

# Build log

Builds are numbered `yyyymmdd.n`, where `n` counts the builds of that day. The current build is in `VERSION`
and is shown in the footer of the web application and on the dashboard.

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
- Decided without the owner, easy to change: "on hand" is the count at the end of the month.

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
  follow-up, program forms, admin menu, Shiny dashboard, R Markdown report, dummy data with one-command removal.

# Build log

Builds are numbered `yyyymmdd.n`, where `n` counts the builds of that day. The current build is in `VERSION`
and is shown in the footer of the web application and on the dashboard.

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

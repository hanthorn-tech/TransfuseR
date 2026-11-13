# Build log

Builds are numbered `yyyymmdd.n`, where `n` counts the builds of that day. The current build is in `VERSION`
and is shown in the footer of the web application and on the dashboard.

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

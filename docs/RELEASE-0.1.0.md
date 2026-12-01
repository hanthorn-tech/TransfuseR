# TransfuseR 0.1.0

The first release of TransfuseR, a records and reporting system for prehospital blood transfusion (PHBT) programs.

## What is in it
- EMS, hospital follow-up and program (monthly and annual) data entry on a PostgreSQL schema with row-level security; patient and
  encounter identifiers held apart and every read and write of them logged; OIDC sign-in (bundled Keycloak, or your own provider).
- The SEMSTAR core and expanded metrics, an interactive dashboard, and on-screen and PDF stakeholder reports for a month, a
  quarter, a year or any run of months. Program measures that are not SEMSTAR metrics: blood stewardship, % administered, and PHBT
  per call, 911 call, transport and patient contact. A street map behind scene locations in the PDF.
- Importers in plain R for a state's EMS agency and hospital lists, for a CSV export from another EMS record system, and for monthly
  inventory from a blood movement log.
- Demo and real data kept apart in the database; phone, tablet and wide-screen layouts.

## Run it
`make demo` (evaluation with demo data), `make up` (real use) or `docker compose -f compose.yaml -f compose.release.yaml up -d`
(published images). See the README.

## Know before you use it
No independent security review or clinical validation has been done. Read `SECURITY.md` before holding real patient data. The
Windows desktop version is planned for a later release.

MIT License. Third-party notices: `THIRD-PARTY-NOTICES.md`.

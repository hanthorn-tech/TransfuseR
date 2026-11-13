# Build status

Updated after every step of section 8 of the build brief.

## Done

1. **Database.** `model/*.csv` is the source of truth (25 tables, 246 columns, 1,395 choice values).
   `node db/tools/build.mjs schema` generates the SQL, row-level security, the web model and `docs/data-dictionary.md`.
   `db/migrate.sh` builds the schema on an empty PostgreSQL 16 database with no errors.
   Checked by hand: the NASEMSO procedure and blood product rule, choice validation, read-only users get no identifiers,
   and every identifier read and write is logged.

## Partly done

Nothing.

## Next

2. Auth: Keycloak, OIDC login in the web application, grants enforced on every API route.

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

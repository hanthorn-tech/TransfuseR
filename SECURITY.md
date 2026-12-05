# Security and responsible use

TransfuseR is built to hold patient care data. Version 0.1.2 is an **alpha** public preview. It is for evaluation with demonstration data only.
It has not been through an independent security review or a clinical validation. Do not enter real patient information into it.

## Before you put real patient data in it

- Run it only where your own privacy and security officers have approved it. The software helps, but it does not make you
  compliant: HIPAA and your organization's policies are yours to meet (access reviews, encryption at rest, backups, audit
  retention, incident response, business associate agreements).
- Serve it over HTTPS only. See "Behind a reverse proxy" in the README.
- Use your organization's own OIDC provider (for example Microsoft Entra ID) where you can, and turn on its multi-factor
  sign-in. The built-in local sign-in (username and password, with lockout) has no two-factor sign-in, so it is meant for
  evaluation and small programs. It has had no independent security review.
- Replace every secret in `.env`. `make demo` generates random ones; never reuse the demo password, and remove the demo
  data (`make demo-clean`) before real use.
- The identifiers (MRN, chart number, PCR, incident and response numbers) are kept in a separate schema, reached only through
  functions that check the user's grants and log every read and write. Read the access log (`transfuser_phi.phi_access_log`)
  as part of your review.
- Uploaded PCR files go to the import service, the only part with the database owner role. It listens on 127.0.0.1 only,
  answers only the web application (shared secret `IMPORT_TOKEN`), checks the person's access again, and deletes the files
  after the import (unused uploads after 24 hours). Keep its port off the network. See "Import PCRs in the web
  application" in `docs/importing.md`.
- Nothing in TransfuseR is a clinical decision tool. The reports and measures are for program evaluation.

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private vulnerability reporting for this repository
(Security tab, "Report a vulnerability"). Say what you found, how to reproduce it, and which version. A response is not
guaranteed within a fixed time, but reports are read.

# TransfuseR 0.1.2 (alpha)

0.1.2 replaces 0.1.1, which has been withdrawn: its downloads were removed because the distribution formats were consolidated and
the sign-in changed. Use 0.1.2.

## What changed
- **Local sign-in.** The bundled Keycloak is gone. TransfuseR now signs people in with a username and password kept in its own
  database (12-character rules, no reuse of the last 3 passwords, 360-day expiry, lockout after 5 wrong passwords). An external
  OIDC provider such as Microsoft Entra ID still works when you set `OIDC_ISSUER`. There is no two-factor sign-in in local mode.
- **A smaller stack.** PostgreSQL, the web application, the dashboard and the importer. No Java, no sign-in port.
- **Two ways to run it.** Docker (preferred; Windows with WSL 2, macOS, Linux), and an RStudio Project package for people who
  cannot or will not use Docker (coming).

## Know before you use it
No independent security review or clinical validation has been done. Read `SECURITY.md` before holding real patient data.

MIT License. Third-party notices: `THIRD-PARTY-NOTICES.md`.

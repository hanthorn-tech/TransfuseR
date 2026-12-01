# TransfuseR for Windows (stand-alone)

A copy of TransfuseR that runs on one Windows computer for one Windows user, with no Docker, no server and no
administrator rights. It is meant for demonstrations and for a single person's work; the server edition (`compose.yaml`)
stays the edition for a program.

## What runs

| Part | Program | Port (127.0.0.1 only) |
| --- | --- | --- |
| Database | PostgreSQL 16 (bundled) | 5433 |
| Sign-in | Keycloak 26.0.8 on Eclipse Temurin Java 21 (bundled) | 8180 |
| Web application | the self-contained Next.js server (`NEXT_OUTPUT=standalone`) on Node.js 22 (bundled) | 3101 |
| Dashboard and PDF reports | Shiny on the R installed on the computer, with pandoc and TinyTeX (bundled) | 3939 |
| Import service | `r/import/service.R` on the same R | 3840 |

Everything is installed in `%LOCALAPPDATA%\TransfuseR` (`app`, `tools`, `data`). `windows/TransfuseR.ps1` (Windows
PowerShell 5.1) does the setup, start, stop and status; the `.cmd` files next to it are what a person double-clicks.

## Build a package

```
scripts/package-windows.sh --fetch <downloads folder>                 # once: the Windows builds of the bundled programs
scripts/windows-data.sh <data.tfr> <passphrase file>                  # the data, from this server's live data
scripts/package-windows.sh <downloads folder> <data.tfr> <output folder>
```

`windows-data.sh` reads the live database once and works on throwaway copies: it removes every demo row and the dashboard
tokens, removes the DEMO sign-in users and the saved sign-in sessions, points the web client of the sign-in service at
`http://127.0.0.1:3101`, and sets a new password for the sign-in admin console. Real users keep their passwords. The result
is one file encrypted with the passphrase (PBKDF2-HMAC-SHA256, 600,000 rounds; AES-256-CBC; HMAC-SHA256 checked before
anything is decrypted). Keep the passphrase apart from the package.

## Set up on the Windows computer

Unzip the package, run `Setup TransfuseR.cmd`, and enter the passphrase. Setup checks Windows, R (4.3 or later), disk
space and ports; unpacks the programs; installs the R packages from CRAN into its own library; creates the database with
passwords of its own (kept encrypted for the Windows user with DPAPI); loads the data; deletes the unencrypted copy; makes
the shortcuts; and starts TransfuseR. Running setup again from a newer package updates the programs and keeps the data
(`-ReplaceData` loads a new data file and keeps the old database folder aside).

## Security notes

- The package holds real data when it is made from a live server. Keep the computer's disk encrypted (BitLocker) and
  follow the organization's rules for patient data on a laptop.
- No port is reachable from the network. The import service still checks its shared secret and the person's access.
- The sign-in service runs in its development mode (`start-dev`) over plain HTTP on 127.0.0.1; it is not meant to be
  reached from anywhere else.

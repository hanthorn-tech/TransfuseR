TransfuseR for Windows (stand-alone)
====================================

ALPHA: EARLY PUBLIC PREVIEW. This package holds fictional demonstration data only (records marked DEMO).
Do not enter real patient information. It has not had an independent security review or clinical validation.

TransfuseR runs entirely on this computer, for your Windows user: no Docker, no server, and no administrator rights.
Everything it starts listens on 127.0.0.1 only, so nothing is reachable from the network.

What you need
-------------
- 64-bit Windows 10 or 11, about 4 GB of free disk space, 8 GB of memory.
- R 4.3 or later (from https://cran.r-project.org). RStudio is not needed, but does no harm.
- An internet connection the FIRST time you run setup: it installs about 16 R packages from CRAN
  (cloud.r-project.org) into TransfuseR's own folder. After that TransfuseR works offline.
- The passphrase of the data file: TransfuseR-Demo-Alpha-2026 (demonstration data only).

This package holds fictional demonstration data in data\transfuser-data.tfr (encrypted). It contains no real patients.

Set up
------
1. Unzip the whole package (right-click, Extract All). Do not run it from inside the zip.
2. Double-click "Setup TransfuseR.cmd". If Windows asks whether to run it, choose Run / More info > Run anyway.
3. Setup checks the computer, installs into %LOCALAPPDATA%\TransfuseR, installs the R packages, and asks for the
   passphrase of the data file. It then creates the database, loads your data, and starts TransfuseR.
   The first start of the sign-in service takes a minute or two.
4. Your browser opens http://127.0.0.1:3101. Sign in with a demonstration account:
   demo-admin (or demo-all-read, demo-ems-read, demo-hosp-read). The password for every demo account is:
   Demo-4499b995-1!

Every day
---------
- Start: the "TransfuseR" shortcut on the desktop (or Start menu > TransfuseR).
- Stop: Start menu > TransfuseR > Stop TransfuseR. Shutting the computer down also stops it; your data is kept.
- Status: Start menu > TransfuseR > TransfuseR status.
- Logs: %LOCALAPPDATA%\TransfuseR\data\logs

What is in it
-------------
- PostgreSQL 16 (the database), port 5433
- Keycloak 26 on Eclipse Temurin Java 21 (sign-in), port 8180
- The TransfuseR web application on Node.js 22, port 3101
- The dashboard and the PDF reports on your R (with pandoc and TinyTeX), port 3939
- The import service on your R, port 3840

Your data and the database passwords stay in %LOCALAPPDATA%\TransfuseR\data. The database passwords and the sign-in
secrets are made on this computer at setup and kept encrypted for your Windows user (Windows DPAPI). The unencrypted copy
of the data file exists only while setup loads it, and is then deleted.

Remove it
---------
Stop TransfuseR, delete the folder %LOCALAPPDATA%\TransfuseR (this deletes the data), and delete the shortcuts (desktop,
and Start menu > TransfuseR).

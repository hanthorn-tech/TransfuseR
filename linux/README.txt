TransfuseR for Linux desktop (stand-alone)
==========================================

ALPHA: EARLY PUBLIC PREVIEW. This package holds fictional demonstration data only (records marked DEMO).
Do not enter real patient information. It has not had an independent security review or clinical validation.

TransfuseR runs entirely on this computer, for your user account: no Docker, no server, and no administrator rights.
Everything it starts listens on 127.0.0.1 only, so nothing is reachable from the network.

What you need
-------------
- 64-bit (x86-64) Linux desktop with glibc 2.35 or later (Ubuntu 22.04 or 24.04, Pop!_OS, Linux Mint 21 or later, or similar),
  about 4 GB of free disk space and 8 GB of memory.
- R 4.3 or later (from your distribution or https://cran.r-project.org).
- The commands openssl, curl, unzip, python3 and sha256sum (on Ubuntu and Pop!_OS: sudo apt install openssl curl unzip python3).
- An internet connection the FIRST time you run setup: it installs about 16 R packages from CRAN (cloud.r-project.org)
  into TransfuseR's own folder. After that TransfuseR works offline.
- The passphrase of the data file.

Set up
------
1. Extract the package (tar -xzf TransfuseR-Linux-....tar.gz). Do not run it from inside another archive.
2. In the package folder, run:

       ./transfuser.sh setup

   Setup checks the computer, installs into ~/.local/share/TransfuseR, installs the R packages, asks for the passphrase
   of the data file, creates the database, loads the data and starts TransfuseR. The first start of the sign-in service
   takes a minute or two. It then opens http://127.0.0.1:3101 in your browser.

   Demonstration data passphrase: TransfuseR-Demo-Alpha-2026

3. Sign in with a demonstration account: demo-admin (or demo-all-read, demo-ems-read, demo-hosp-read).
   The password for every demonstration account is:

       {{DEMO_PASSWORD}}

Every day
---------
- Start:  ~/.local/share/TransfuseR/transfuser.sh start      (or the TransfuseR entry in your application menu)
- Stop:   ~/.local/share/TransfuseR/transfuser.sh stop
- Status: ~/.local/share/TransfuseR/transfuser.sh status
- Logs:   ~/.local/share/TransfuseR/data/logs

What is in it
-------------
- PostgreSQL 16.15 (the database), port 5433
- Keycloak 26 on Eclipse Temurin Java 21 (sign-in), port 8180
- The TransfuseR web application on Node.js 22, port 3101
- The dashboard and the PDF reports on your R (with pandoc and TinyTeX), port 3939
- The import service on your R, port 3840

To use other ports, set TFR_PORT_DB, TFR_PORT_SIGNIN, TFR_PORT_WEB, TFR_PORT_DASH or TFR_PORT_IMPORT before setup or start.

Your data and the database passwords stay in ~/.local/share/TransfuseR/data. The database passwords and sign-in secrets are
made on this computer at setup and kept in data/settings.env, readable only by your user (permissions 600). Unlike the
Windows edition, they are not encrypted with a key tied to your login, so keep this computer's disk encrypted and locked.

Remove it
---------
Run ~/.local/share/TransfuseR/transfuser.sh stop, then delete the folder ~/.local/share/TransfuseR (this deletes the data)
and the TransfuseR entries in your application menu and on your desktop.

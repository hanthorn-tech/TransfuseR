# TransfuseR with Docker

TransfuseR runs in Docker on Windows (with WSL 2), macOS (Apple silicon) and Linux. This is the preferred way to run it.

> **ALPHA.** Evaluation with demonstration data only. Do not enter real patient information. Read `SECURITY.md` first.

## What you need
- **Windows 10 or 11:** install WSL 2 and Docker Desktop (with the WSL 2 backend), then open an Ubuntu terminal and work from the
  Linux file system (for example `~/transfuser`), not from `/mnt/c`, which is much slower for the database.
- **macOS:** Docker Desktop for Apple silicon (or OrbStack or Colima).
- **Linux:** Docker Engine with the Compose plugin.
- A terminal with `bash` and `curl`.

## Start it
In the folder where you unzipped this package:

```
./transfuser demo        # start TransfuseR with fictional demo data, and print the addresses and a login for every role
./transfuser up          # start it without demo data, with a first administrator "admin"
```

The first start downloads the images, so it takes a few minutes. The program picks ports that are free on your computer
(it prefers 3100 for the web application and 3939 for the dashboard, and takes the next free ones if something else uses them),
and prints the address to open.

The `admin` account's temporary password is printed once. You choose a new one at the first sign-in.

## Everyday use
```
./transfuser status          # addresses and running services
./transfuser down            # stop (the data is kept)
./transfuser update          # download newer images and restart
./transfuser admin-password  # a new temporary password for "admin"
./transfuser demo-clean      # remove the demo data
./transfuser logs            # follow the logs
```

Everything TransfuseR stores lives in Docker volumes. `.env` holds the passwords of this installation: keep it private and keep a copy.
To sign in through your own OIDC provider (for example Microsoft Entra ID) instead of local accounts, see `.env.example`.

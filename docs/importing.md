# Importing data

TransfuseR can load the EMS agency and hospital lists of a state and the PCRs of an export from another EMS record
system. The importers are plain R (`r/import/`), run from the command line, and need no network and no AI:

```
scripts/import.sh lists <agencies.csv> <facilities.csv> --user <username> [--state GA]
scripts/import.sh eso   <folder of CSV files>           --user <username>
```

```
scripts/import.sh movement <log.csv> --agency <state agency ID> --prefix <cooler prefix> [--supplier <name>] --user <username> [--state GA]
```

Add `--dry-run` to any of them first: it does everything, reports what it would do, and changes nothing. `--user` is the
person who is importing; they must be a real (not demo) user and are recorded as the author. An Admin sees the latest
imports and their results under **Admin, Codes outside the lists**.

## State lists

The state agency list (Unique State ID, Number, Name) and the state facility list (the NEMSIS state data set files).
Every agency is loaded. Only facilities of type **Hospital** and **Freestanding Emergency Department** are loaded (the places a patient is taken to), with their state location code, address,
phone and designations. A facility the list gives no state (for example "Other Hospital Alabama") takes the state from
its name. Time zones are set from the state, and from the position for a state with two zones (Tennessee, Florida);
an Admin can change one. Running it again updates names and addresses and never makes a second copy.

## Export files

One folder with these files (a file that is not there is skipped):

| File | Holds |
| --- | --- |
| `response.csv` | agency, record ID (eRecord.01), incident and response numbers, times, dispatch, disposition. A column named `eDisposition.02` (state location code) or `eDisposition.01` (name) gives the destination. |
| `patient.csv` | scene, age, sex, gender, race, weight, mechanism of injury |
| `patient_impression.csv`, `patient_history.csv`, `patient_medication.csv`, `patient_allergies.csv` | impressions, medical history, current medications, allergies |
| `vitals.csv`, `treatment.csv`, `medications.csv`, `airway.csv`, `arrest.csv` | one row per vital set, procedure, medication or blood unit, airway, arrest |

The files may use placeholder column names (`response_03`, `treatment_05`): `r/import/eso_columns.csv` gives each its
NEMSIS element, and `r/import/eso_targets.csv` says which TransfuseR column each element fills. Edit those two files to
follow a change in the export; no program code has to change. Blood unit details (unit number, donor ABO and Rh, stop
time, supplier FIN) are read from the custom elements `eMedications.905` to `eMedications.909` when the export has them.

## What the importer does

- **Cleans.** Blanks, the thousands separators spreadsheets put in codes (`2,516,009`), `.0` on whole numbers, several
  date formats, and the rows a join repeats (a patient file with one row for every vital sign, for example) are reduced
  to one item each. Where one item still has two different values the first is kept and the count is reported. Values
  that may repeat in NEMSIS (complications, race, history codes, CPR types) are kept as sets.
- **Agency.** An agency is found by its state and state ID. A PCR can carry the other state when a unit gave mutual aid across a
  state line; the agency is then the only one with that state ID, and the PCR is listed in the report.
- **Places.** The scene city and county come as codes (a USGS place code, a Census county code) and are kept as they are; the reports
  show their names (`r/data/places.csv`, `r/data/counties.csv`, rebuilt with `scripts/build-places.sh` for more states).
- **Times.** A file carries no time zone. Times are read as local time in the time zone of the record's agency, then
  stored as instants, so an agency in another state is read in its own zone.
- **Record ID.** The record ID of the source (eRecord.01) is kept as the PCR number, and the system that issued it is
  recorded. ESO issues a long hexadecimal value. A PCR entered by hand without a number gets a short one made from the
  response number (or the incident number), numbered for each patient of the unit.
- **Blood.** A medication whose code is a blood product (SNOMED CT list of the NASEMSO guidance) becomes a blood unit; the
  transfusion procedure rule is checked for every PCR.
- **Anticoagulant and antiplatelet use** is worked out from current medications when the export does not say
  (`r/import/anticoagulants.csv`; have a clinician review the list): *yes* if a listed drug is present, *no* if other
  drugs are listed, unknown if none were recorded.
- **Codes that are not in a list are kept.** A code TransfuseR does not list joins its list as *not in the list* (inactive,
  so it is not offered to crews). It is shown that way, counted as **Other (not in the list)** in the dashboard and
  reports, and can be trended by code. An Admin can name it and put it on the list under **Admin, Codes outside the
  lists**; every record that used it is then counted on its own.
- **Before the program started.** A PCR dated before the agency's PHBT start date (set on the agency page) is left out and counted in the report: a transfer between hospitals before the program began has nothing to report.
- **Never overwrites.** A PCR that is already there (same agency, same PCR number) keeps what it has: only empty fields
  are filled, and vitals, medications, blood units and the rest are added only to a table that has none for that PCR yet, so a
  correction made in TransfuseR is never undone or doubled by importing again. To correct a PCR that was imported, change it in
  TransfuseR. Importing the same files again
  changes nothing, and a later export that adds the destination fills it in.
- **One PCR at a time.** Each PCR is saved on its own; one that cannot be saved (for example, no time at all) is reported
  and the others go ahead.

## Monthly reports from a blood movement log

A blood movement log (the incident report log of units received into, returned from and given from coolers) can build
the monthly program reports. Only rows whose cooler starts with `--prefix` count, so one log can serve several
coolers. For each month in the log, in the agency's time zone:

- **Received** is the number of "Receive" events, and **returned** the "Return to Blood Bank" events.
- **On hand at the start of the month** is the units received before the month and not yet returned or given.
- **Units given** are not entered: TransfuseR counts them from the PCRs. The report lists every month where the
  log and the PCRs disagree, so a PCR or a log entry that is missing can be found.
- **Expired and wasted** are not in a log and stay empty. The units received but never returned or given are listed.
- With `--supplier <name>` every row is for that blood supplier (it must already be listed and approved), and rows made earlier
  without a supplier take it.
- Reports are made as drafts. A report or a figure that is already there is never overwritten, so the same log (or a
  longer one later) can be imported again.

## Demo and real data

Records made by a demo account are demo records. A demo account sees only demo records, and no other account ever sees
them (the database enforces this, not only the screens). A real account that imports data makes real records.

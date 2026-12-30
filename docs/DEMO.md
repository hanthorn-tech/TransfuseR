# The demo data

`make demo` loads a **statewide Georgia demo set** (`db/demo/demo_data_statewide.sql`): 100% fictional agencies, hospitals, blood suppliers,
people and incidents, for **1 October 2024 to 31 October 2026**. Every record is flagged `is_demo` and named DEMO. The ZIP codes and town names are
real Georgia places (the scene map needs real ZIP codes); everything placed there is made up. `DEMO_SET=henry make demo` loads the small
Henry County set of the first release instead (`db/demo/demo_data_henry.sql`). Running the loader again replaces the demo data; it is the same
data each time.

| What | Amount |
|---|---|
| EMS agencies | 14 (12 ground, 2 air medical; 13 with a blood program; programs start between mid-2024 and January 2026) |
| Hospitals | 14: Level 1 trauma centers in Atlanta, Augusta and Savannah, a pediatric trauma center, Level 2 and 3 centers, a community hospital |
| Blood suppliers | 8 (6 community blood centers, 2 hospital blood banks) and one pending supplier request |
| Patients given blood | about 1,880, with about 3,580 units: whole blood (LTOWB), packed red cells, liquid and dried plasma |
| Hospital follow-ups | about 1,630, with labs, procedures, outcomes at 6 h to 30 days and transfusion reactions |
| Linked PCRs | about 135 patients seen by more than one unit: first responders, flights, supervisor units |
| Program forms | 286 monthly reports with blood inventory by product and supplier (one count disagrees on purpose, Alpha, October 2026, a draft), annual statistics for 2025 |
| Scene locations | 158 ZIP codes in 89 Georgia counties |

The story in the data: programs ramp up as they launch, volume grows, summer and evenings are busiest, and the time from scene arrival to first
blood falls from about 18 minutes (late 2024) to about 10 (2026). Calls start 2024-10-01 and the last is 2026-10-31; every unit time of every
response is inside the period (hospital outcome dates, such as discharge, can fall after it).

## Where to show each report

Sign in as **demo-admin** (or **demo-all-read**) to see the whole state. **demo-ems-read** sees only Alpha; **demo-hosp-read** only the Xray hospital.

| Report | How |
|---|---|
| Dashboard: timelines, products, WBEU, co-therapies, acuity, cohorts, vital signs, demographics, injury profile, scene map, registry, outcomes, program measures | Reports page, open the dashboard |
| SEMSTAR core and expanded metrics (PDF) | the "Download core & expanded metrics (PDF)" buttons of the dashboard |
| Stakeholder report, **EMS agency** | Stakeholder Reports: audience EMS agency, for example Delta Metro EMS (the largest) or Alpha |
| Stakeholder report, **hospital** | audience Hospital, for example Zulu Trauma Center |
| Stakeholder report, **blood supplier** | audience Blood supplier, for example DEMO Regional Blood Center |
| Stakeholder report, **state** | audience State, GA (compares the agencies) |
| Stakeholder report, **all agencies** | audience All agencies |
| Monthly, quarterly, annual, any run of months | the period: month (July 2026 is a peak), quarter (Q3 2026), year (2025 is the only complete year; 2024 starts in October and 2026 ends in October) |
| Short report and full report (with the dashboard charts) | the chart sections on the same screen; export either as PDF |
| Program forms | Monthly report and Annual statistics pages of an agency |

## A public demo without a password

Set `DEMO_NO_PASSWORD=1` in `.env` and run `make demo`. The sign-in page then shows a list of user types in place of the username and
password.

- The list holds every demo account with one role, and never the Admin. **Sign in with a password** still opens the usual form.
- Every sign-out of a demo account puts the demo data back as it was loaded, for everyone. Other visitors stay signed in, but what they
  entered is erased too. Closing the browser without signing out resets nothing.
- Only demo accounts and demo records are touched. Leave the setting empty on an installation that holds real records.
- `make test-open-demo` checks it, and resets the demo data.

## Notes

- File upload (Import PCRs) is turned off for every demo account.

- The demo accounts share one password, `DEMO_PASSWORD` in `.env`, except the demo administrator, who has `DEMO_ADMIN_PASSWORD`. Give out only
  the shared one. `make demo-admin-password` applies and shows the administrator's; `./scripts/demo-admin-password.sh reset` makes a new one.
  An account added in the demo starts with the shared password, so do not give one the Admin role. The demo has no password tools: the user portal shows no temporary-password, require-change or password-rule controls and refuses those calls for demo accounts, a user added in the demo gets the shared password. The sign-in form has no "Forgot password?" link.

- The sign-in page and the home screen of every demo account carry a proof-of-concept notice: all data is fictional, nothing is real. The web pages show it while the database holds demo accounts (`transfuser.demo_loaded()`).

- Do not run `make test-ui` against the demo you are about to show: it adds users, an EMS response and a link. Run `make demo` again afterwards.
- The statewide set needs about 30 seconds to load.

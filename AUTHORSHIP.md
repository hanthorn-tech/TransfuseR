# Authorship, AI use and technologies

## Author

**Gregory Hanthorn, Jr., B.S., NRP, CCP-C, FP-C, TP-C**

## Credit: the SEMSTAR project

TransfuseR measures prehospital blood programs with the metrics of the SEMSTAR project. The SEMSTAR framework, its
core and expanded metrics and its outcome definitions are the work of the SEMSTAR project authors:

Matthew J Levy, Holly O'Byrne, Kaytlin Hack, Amanda Staudt, Remle Crowe, Eric A Bank, Joshua B Brown, Timothy Brown,
Armand Cayer, David Edwards, Gabriel H Gan, Eric Garfinkel, Craig Goolsby, Frances Guyette, Ryan B Fransman,
John B Holcomb, Dionne Huggins, Donald H Jenkins, Michelle Kobayashi, N Clay Mann, Asa M Margolis, Kevin Nicholes,
Shaun Patterson, Art Samaras, Randall Schaefer, Philip Spinella, David Vitberg, Christopher M Wend, Kelsey Wilhelm,
Christopher Winckler, Tung-Lin Jesse Yuan and Jon Krohmer.

> Levy MJ, O'Byrne H, Hack K, et al. Establishing the Standardized EMS Metrics for Survival in Transfusion and Advanced
> Resuscitation: the SEMSTAR project. *Trauma Surg Acute Care Open* 2026;11:e002217. doi:10.1136/tsaco-2025-002217

The author of TransfuseR designed and directed the software that records and reports those metrics, and validated
the mapping of each metric to its NEMSIS, NTDS and ITDX data elements.

## Ethical AI use statement

TransfuseR is the original work of the author. The concept, the requirements and the design are the author's own.

**What the author did.** The author conceived the project and directed every part of it:

- defined the purpose and scope: recording and benchmarking prehospital blood transfusion programs;
- chose the standards the system is built on (SEMSTAR, NEMSIS, NTDS, ITDX and the NASEMSO blood product guidance) and
  validated the mapping of every SEMSTAR core and expanded metric to its data elements;
- designed the first data structure and built the first dashboard, which the dashboard in this repository follows;
- specified the roles and permissions, the handling of patient identifiers, the linking of patient care reports
  across agencies, the program forms, the supplier directory and the reports;
- reviewed each build, found what was wrong or missing, and directed the corrections. `docs/BUILDS.md` records what
  changed in each build as a result.

**What AI did.** AI coding assistants wrote the source code, the tests and the technical documentation from the
author's instructions. The models used were Anthropic's Claude Fable 5.2, Claude Haiku 5.5, Claude Sonnet 5.5 and
Claude Opus 5.5, working through Claude Code. The AI was a tool for implementation. It did not originate the
concept or the design, and it was not left to build without direction: the work proceeded build by build, each one
reviewed and redirected by the author. Commits made with AI assistance name the model in a `Co-Authored-By` line.

**Review and responsibility.** The author reviews the final work product for accuracy and is responsible for it.

**Data.** This repository contains no patient data. All demonstration and test data are synthetic and are marked
`DUMMY`.

## Technologies

| Part | Technology | Version | License |
|---|---|---|---|
| Web application | Next.js | 15.5 | MIT |
| | React, React DOM | 19.3 | MIT |
| | NextAuth.js (OIDC sign-in) | 4.24 | ISC |
| | node-postgres (`pg`) | 8.23 | MIT |
| | jose (token verification) | 6.2 | MIT |
| | TypeScript | 5.9 | Apache-2.0 |
| | Antonio typeface (display font) | 1.0 | SIL Open Font License 1.1 |
| | Node.js (runtime, container image `node:22`) | 22 | MIT |
| Database | PostgreSQL (container image `postgres:16-alpine`) | 16 | PostgreSQL License |
| Sign-in (development) | Keycloak | 26.0 | Apache-2.0 |
| Analysis and reports | R | 4.4 | GPL-2 or GPL-3 |
| | Shiny | 1.10 | GPL-3 |
| | bslib | 0.9 | MIT |
| | plotly (R package; plotly.js) | 4.10 | MIT |
| | DT (DataTables) | 0.33 | GPL-3 |
| | ggplot2 | 3.5 | MIT |
| | R Markdown | 2.29 | GPL-3 |
| | knitr | 1.49 | GPL |
| | DBI | 1.2 | LGPL 2.1 or later |
| | RPostgres | 1.4 | MIT |
| | testthat (tests) | 3.2 | MIT |
| | Rocker `shiny-verse` container image | 4.4.2 | GPL-2 or later |
| | TinyTeX (TeX Live 2026), for the PDF reports | 2026 | GPL-2 (TinyTeX); TeX Live components under their own free software licenses |
| Tooling | Docker Engine and Docker Compose | | Apache-2.0 |
| | Playwright (browser tests) | 1.65 | Apache-2.0 |

Versions are those in use at the build named in `VERSION`.

## Standards and source material

- **SEMSTAR:** Levy MJ, O'Byrne H, Hack K, et al. *Trauma Surg Acute Care Open* 2026;11:e002217.
  doi:10.1136/tsaco-2025-002217. The core and expanded metrics and the outcome definitions. See the credit above.
- **NEMSIS** version 3.5.1: data dictionary, XSD schema files and defined lists. The EMS data elements and code lists.
- **NASEMSO** Blood Product Administration Documentation: Best Practice Guidance, version 2. Blood product codes and
  documentation rules.
- **NTDS** 2027 Admissions Data Dictionary and **ITDX** 2026 Data Dictionary. Hospital follow-up elements.
- **US Census Bureau** 2024 Gazetteer, ZIP Code Tabulation Areas. ZIP code centroids for the heat map.
- **OpenStreetMap.** Map tiles shown behind the heat map.
- **ISBT 128** (ICCBBA) facility identification numbers and the **FDA** blood establishment registration. How blood
  suppliers are identified in the supplier directory.
- **ANSI state codes** (INCITS 38). State values, as used by NEMSIS.

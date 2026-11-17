# Authorship, acknowledgments, AI use, and technologies

## Project author

**Gregory Hanthorn, Jr., B.S., NRP, CCP-C, FP-C, TP-C**

TransfuseR is an independently conceived, human-directed software project for documenting, analyzing, and benchmarking prehospital blood transfusion programs. Gregory Hanthorn, Jr. is responsible for the project's research, original concept, clinical and functional requirements, workflow design, and approval of design and development decisions. AI coding tools are used to translate those decisions into working software.

## Acknowledgment: the SEMSTAR project

TransfuseR implements the standardized measures established by the **Standardized EMS Metrics for Survival in Transfusion and Advanced Resuscitation (SEMSTAR)** project. The SEMSTAR framework, its core and expanded metrics, and its outcome definitions are the work of the SEMSTAR investigators:

Matthew J Levy, Holly O'Byrne, Kaytlin Hack, Amanda Staudt, Remle Crowe, Eric A Bank, Joshua B Brown, Timothy Brown,
Armand Cayer, David Edwards, Gabriel H Gan, Eric Garfinkel, Craig Goolsby, Frances Guyette, Ryan B Fransman,
John B Holcomb, Dionne Huggins, Donald H Jenkins, Michelle Kobayashi, N Clay Mann, Asa M Margolis, Kevin Nicholes,
Shaun Patterson, Art Samaras, Randall Schaefer, Philip Spinella, David Vitberg, Christopher M Wend, Kelsey Wilhelm,
Christopher Winckler, Tung-Lin Jesse Yuan and Jon Krohmer.

> Levy MJ, O'Byrne H, Hack K, et al. Establishing the Standardized EMS Metrics for Survival in Transfusion and Advanced
> Resuscitation: the SEMSTAR project. *Trauma Surg Acute Care Open* 2026;11:e002217. doi:10.1136/tsaco-2025-002217

SEMSTAR supplies the clinical measurement framework; TransfuseR is a separate software implementation for collecting, interpreting, and reporting those measures. The TransfuseR author selected the applicable standards and reviewed and validated the mapping of SEMSTAR core and expanded metrics to NEMSIS, NTDS, and ITDX data elements. TransfuseR does not claim authorship of the SEMSTAR metrics or definitions. Reference to SEMSTAR does not imply endorsement of TransfuseR by the SEMSTAR investigators.

## Authorship and ethical AI use

### Human research, conception, and direction

The project's research, purpose, requirements, and workflow design are the author's work. The author makes and approves the substantive clinical, operational, and product decisions; Claude provides the coding and technical implementation under that direction.

The author's contributions include:

- **Research and clinical foundation:** Researched the relevant clinical literature, standards, and documentation requirements; selected SEMSTAR, NEMSIS, NTDS, ITDX, and NASEMSO guidance; and reviewed and validated the data-element mappings used by the application.
- **Project concept and scope:** Defined the intended users, purpose, and capabilities of a system for documenting and benchmarking prehospital blood transfusion programs.
- **Workflow and user-experience design:** Defined how users interact with the system, how information moves between workflows, and how clinical and program data are collected, linked, analyzed, and reported.
- **Initial design work:** Designed the first data structure and built the initial dashboard on which the repository's dashboard is based.
- **Functional and operational requirements:** Specified roles and permissions, patient identifier handling, cross-agency patient care report linkage, program forms, supplier-directory functions, reporting requirements, and other system behaviors.
- **Decision-making and approval:** Reviewed proposed approaches and successive builds, identified omissions or errors, required changes, and approved the direction of development and resulting features.

The development history in `docs/BUILDS.md` documents changes made during successive builds.

### AI-assisted coding and implementation

**Claude performs the software coding and implementation.** AI coding assistants, operating through **Claude Code**, generate and revise application source code, tests, and technical documentation in response to the author's instructions, specifications, feedback, and approvals.

The models identified in the project's development record are Anthropic's Claude Fable 5.2, Claude Haiku 5.5, Claude Sonnet 5.5, and Claude Opus 5.5.

This is a directed, iterative development process rather than an autonomous AI-created project. Claude may propose technical approaches and implement solutions, but the author establishes the requirements, evaluates the proposals against the project's clinical and operational goals, and makes or approves the decisions that determine the software's behavior. The author does not claim to have personally written AI-generated source code.

Commits made with AI assistance identify the assisting model using a `Co-Authored-By` trailer where recorded in the repository history.

### Review, accountability, and data

The author is responsible for the project's requirements, final design decisions, and review of the delivered work. AI assistance does not replace the need for software testing, security review, clinical validation, or appropriate assessment before use with real patient information or in operational environments.

**This repository contains no real patient data.** All demonstration and test data are synthetic and marked `DEMO`.

## License

TransfuseR is released under the MIT License (`LICENSE`). Notices that third-party components ask for are in `THIRD-PARTY-NOTICES.md`.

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
| Windows edition (bundled) | PostgreSQL Windows binaries (EnterpriseDB) | 16.16 | PostgreSQL License |
| | Keycloak | 26.0.8 | Apache-2.0 |
| | Eclipse Temurin JRE (Java for Keycloak) | 21.0.13 | GPL-2.0 with Classpath Exception |
| | Node.js for Windows | 22.23 | MIT |
| | pandoc | 3.14 | GPL-2 or later |
| | TinyTeX for Windows | 2026.11 | GPL-2 (TinyTeX); TeX Live components under their own free software licenses |
| | R packages installed from CRAN at setup: shiny, bslib, ggplot2, plotly, DT, DBI, RPostgres, jsonlite, openssl, httpuv, htmltools, knitr, rmarkdown, png, curl, tinytex | current CRAN | as listed by each package |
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
- **OpenStreetMap.** Map tiles shown behind the heat map and in the PDF reports. Map data (c) OpenStreetMap contributors (ODbL).
- **USGS GNIS** place names and the **US Census Bureau** county list. Scene city and county codes shown as names (public domain).
- **ISBT 128** (ICCBBA) facility identification numbers and the **FDA** blood establishment registration. How blood
  suppliers are identified in the supplier directory.
- **ANSI state codes** (INCITS 38). State values, as used by NEMSIS.

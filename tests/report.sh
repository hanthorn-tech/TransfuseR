#!/usr/bin/env bash
# Render the SEMSTAR core and expanded metrics report (PDF) for several demo users and check what each one gets,
# then the stakeholder reports. The text checks read the PDFs with pdftotext (poppler).
# Needs the stack running with the demo data loaded.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}
sql() { $DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$1"; }
mkdir -p reports/out
fail=0
check() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; fail=1; fi; }

render() { # username -> reports/out/<username>.pdf
  local token="test$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  sql "insert into transfuser.report_token (token, user_id, expires_at) select '$token', id, now() + interval '10 minutes' from transfuser.app_user where username = '$1'" >/dev/null
  $DOCKER compose exec -T shiny Rscript /srv/transfuser/reports/render.R "$token" "/tmp/$1.pdf" >/dev/null
  $DOCKER compose exec -T shiny cat "/tmp/$1.pdf" > "reports/out/$1.pdf"
  sql "delete from transfuser.report_token where token = '$token'" >/dev/null
}
command -v pdftotext >/dev/null || { echo "pdftotext (poppler-utils) is needed to read the PDF reports"; exit 1; }
text() { pdftotext -layout "reports/out/$1.pdf" - 2>/dev/null | tr -s ' \n' ' '; }
count() { text "$1" | grep -o "$2" | head -1 | grep -o '[0-9]\+' | head -1; }

total=$(sql "select count(distinct case_id) from transfuser.ems_response where is_demo")
alpha=$(sql "select count(distinct r.case_id) from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'DEMO-001'")
linked=$(sql "select count(*) from (select case_id from transfuser.ems_response where is_demo group by 1 having count(*) > 1) x")
xray=$(sql "select count(*) from transfuser.hospital_encounter e join transfuser.facility f on f.id = e.facility_id where f.name like 'DEMO Xray%'")

render demo-admin
check "Admin report renders with the core metrics" "text demo-admin | grep -q 'Patients transfused before hospital arrival'"
check "Admin report counts linked PCRs as one patient: $total patients" "[ \"\$(count demo-admin 'records the named user can see: [0-9]* patients')\" = \"$total\" ]"
check "Admin report shows the $linked patients with linked PCRs" "text demo-admin | grep -q -E 'Patients with linked PCRs from more than one (unit )?$linked of [0-9]+ .* Linked PCRs count as one patient'"
check "The metrics report is a PDF, with its charts" "[ \"\$(head -c 5 reports/out/demo-admin.pdf)\" = '%PDF-' ] && [ \$(pdfinfo reports/out/demo-admin.pdf | awk '/^Pages:/ {print \$2}') -ge 6 ]"
check "The metrics report holds the core and the expanded metrics" "text demo-admin | grep -q 'Core metrics' && text demo-admin | grep -q 'Expanded metrics' && text demo-admin | grep -q 'Blood given by intraosseous route'"
check "Admin report has no identifiers" "! text demo-admin | grep -q -E 'DEMO-(PCR|INC|MRN|CSN|RSP)'"

render demo-ems-read
check "EMS Read Only (Alpha) report covers only Alpha's $alpha patients" "[ \"\$(count demo-ems-read 'records the named user can see: [0-9]* patients')\" = \"$alpha\" ]"
check "EMS Read Only report has no hospital follow-up" "text demo-ems-read | grep -q 'and 0 hospital follow-up records'"

render demo-hosp-read
check "Hospital Read Only (Xray) report has no EMS patients" "[ \"\$(count demo-hosp-read 'records the named user can see: [0-9]* patients')\" = \"0\" ]"
check "Hospital Read Only report covers Xray's $xray follow-ups" "text demo-hosp-read | grep -q 'and $xray hospital follow-up records'"

# Stakeholder reports: one for each audience, for a month, a quarter and a year. The PDF is the export; the same
# R Markdown file also gives the report shown on screen in the dashboard (HTML).
stakeholder() { # username audience scope period year n [pdf|html] [short|full] -> reports/out/<audience>-<period>[-full].<pdf|html>
  local ext=${7:-pdf} kind=${8:-short} name="$2-$4"
  [ "$kind" = full ] && name="$name-full"
  local token="test$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  # a refused request must leave no file: clear the last run's output first, or the check would read a stale report
  $DOCKER compose exec -T shiny rm -f "/tmp/$name.$ext"; rm -f "reports/out/$name.$ext"
  sql "insert into transfuser.report_token (token, user_id, expires_at) select '$token', id, now() + interval '10 minutes' from transfuser.app_user where username = '$1'" >/dev/null
  $DOCKER compose exec -T shiny Rscript /srv/transfuser/reports/render.R "$token" "/tmp/$name.$ext" "$2" "$3" "$4" "$5" "${6:-}" "$kind" >/dev/null 2>&1 || true
  $DOCKER compose exec -T shiny cat "/tmp/$name.$ext" > "reports/out/$name.$ext" 2>/dev/null || true
  sql "delete from transfuser.report_token where token = '$token'" >/dev/null
}
is_pdf() { [ "$(head -c 5 "reports/out/$1.pdf" 2>/dev/null)" = "%PDF-" ]; }
# Text checks need pdftotext (poppler). Without it, only the file type is checked.
pdf_has() { if command -v pdftotext >/dev/null; then [ -n "$(pdftotext -layout "reports/out/$1.pdf" - 2>/dev/null | grep -m1 -- "$2" || true)" ]; else is_pdf "$1"; fi; }
year=$(date +%Y); last=$((year - 1))
stakeholder demo-admin agency "DEMO Alpha County EMS" year "$year"
check "Agency annual report is a PDF" "is_pdf agency-year"
check "Agency report names the agency, the period and its inventory" "pdf_has agency-year 'Annual report: DEMO Alpha County EMS' && pdf_has agency-year 'Blood inventory' && pdf_has agency-year 'Whole blood'"
check "Agency report has no identifiers" "! pdf_has agency-year 'DEMO-PCR' && ! pdf_has agency-year 'DEMO-MRN'"
check "Inventory shows what was on hand at the start, not at the end" "pdf_has agency-year 'On hand at start' && ! pdf_has agency-year 'On hand at end'"
stakeholder demo-admin agency "DEMO Alpha County EMS" year "$year" "" html
screen() { sed -e 's/<[^>]*>/ /g' reports/out/agency-year.html | tr -s ' \n' ' '; }
check "The same report renders for the screen (HTML)" "screen | grep -q 'Annual report: DEMO Alpha County EMS' && screen | grep -q 'Blood inventory' && screen | grep -q 'On hand at start'"
check "The on-screen report has its charts in the page and no LaTeX" "[ \$(grep -c 'data:image/png' reports/out/agency-year.html) -ge 2 ] && ! grep -q -E 'normalsize|footnotesize|begin\{' reports/out/agency-year.html"
check "The on-screen report has no identifiers" "! grep -q -E 'DEMO-(PCR|INC|MRN|RSP)' reports/out/agency-year.html"
# The full report: the short report plus every chart of the dashboard.
pages() { if command -v pdfinfo >/dev/null; then pdfinfo "reports/out/$1.pdf" 2>/dev/null | awk '/^Pages:/ {print $2}'; else echo 0; fi; }
check "The short report says it is the short report and has no dashboard chart sections" "pdf_has agency-year 'Short report' && ! pdf_has agency-year 'Clinical and shock analysis'"
stakeholder demo-admin agency "DEMO Alpha County EMS" year "$year" "" pdf full
check "The full report is a PDF" "is_pdf agency-year-full"
check "The full report has the chart sections of the dashboard" "pdf_has agency-year-full 'Executive summary charts' && pdf_has agency-year-full 'Clinical and shock analysis' && pdf_has agency-year-full 'Demographics and injury profile' && pdf_has agency-year-full 'Scene locations' && pdf_has agency-year-full 'Hospital outcome charts'"
check "The full report names its charts" "pdf_has agency-year-full 'Transfusion timelines' && pdf_has agency-year-full 'Heart rate vs. systolic blood pressure' && pdf_has agency-year-full 'Primary clinical impression' && pdf_has agency-year-full 'Scene locations by ZIP code'"
check "The full report is longer than the short report and still has no identifiers" "{ ! command -v pdfinfo >/dev/null || [ \"\$(pages agency-year-full)\" -gt \"\$(pages agency-year)\" ]; } && ! pdf_has agency-year-full 'DEMO-PCR' && ! pdf_has agency-year-full 'DEMO-MRN'"
stakeholder demo-admin agency "DEMO Alpha County EMS" year "$year" "" html full
check "The full report renders for the screen with its charts in the page" "[ \$(grep -c 'data:image/png' reports/out/agency-year-full.html) -ge 20 ]"
stakeholder demo-admin agency "DEMO Alpha County EMS" custom "$year-03" "$year-10"
check "A report can cover any run of months (March to October)" "pdf_has agency-custom 'Report for the period: DEMO Alpha County EMS' && pdf_has agency-custom 'March to October $year'"
check "The program measures are in the agency report" "pdf_has agency-year 'Program measures' && pdf_has agency-year 'Blood stewardship' && pdf_has agency-year 'Per 911 call' && pdf_has agency-year 'Per contact'"
stakeholder demo-admin agency "DEMO Alpha County EMS" year "$year" "" pdf full
check "The full report has the Shock Index acuity chart and the map credit" "pdf_has agency-year-full 'Patient acuity (Shock Index)' && pdf_has agency-year-full 'OpenStreetMap'"
stakeholder demo-admin system all quarter "$year" 3
check "System quarterly report compares the agencies" "pdf_has system-quarter 'Quarterly report: All agencies' && pdf_has system-quarter 'Units per 1,000 transports'"
stakeholder demo-admin supplier "DEMO Regional Blood Center" month "$last" 6
check "Supplier monthly report shows what was received, returned, expired and wasted" "pdf_has supplier-month 'Monthly report: DEMO Regional Blood Center' && pdf_has supplier-month 'By agency supplied'"
stakeholder demo-admin hospital "DEMO Xray Regional Medical Center" year "$year"
check "Hospital annual report shows outcomes" "pdf_has hospital-year 'Hospital outcomes' && pdf_has hospital-year 'Alive at'"
stakeholder demo-admin state GA year "$year"
check "State report covers the agencies of the state" "pdf_has state-year 'Annual report: State of GA'"
stakeholder demo-ems-read agency "DEMO Bravo Fire Rescue" year "$year"
check "A user cannot report on an agency outside their grants" "! is_pdf agency-year || ! pdf_has agency-year 'DEMO Bravo Fire Rescue'"
stakeholder demo-hosp-read hospital "DEMO Xray Regional Medical Center" year "$year"
check "Hospital Read Only gets the hospital report" "pdf_has hospital-year 'Annual report: DEMO Xray Regional Medical Center'"
check "No report shows AM or PM times" "! pdf_has agency-year ' [AP]M ' && ! pdf_has hospital-year ' [AP]M '"

bad=$($DOCKER compose exec -T shiny Rscript /srv/transfuser/reports/render.R not-a-token /tmp/x.html 2>&1 || true)
check "An invalid token gives no report" "echo \"\$bad\" | grep -q 'not valid'"
echo "reports are in reports/out/"
exit $fail

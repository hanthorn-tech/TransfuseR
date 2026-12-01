#!/usr/bin/env bash
# Acceptance test of the importers on made-up files (tests/import-fixtures.mjs). Everything is imported as demo data
# and removed afterwards, so it can run next to real data. Needs the stack up:  make up && tests/import.sh
set -uo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
DOCKER=${DOCKER:-docker}; export DOCKER
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL  $1: expected '$3', got '$2'"; fi; }
sql() { $DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "$1"; }
json() { python3 -c "import sys,json; t=sys.stdin.read(); j,_=json.JSONDecoder().raw_decode(t[t.index('{\n'):]); print(eval(sys.argv[1], {'j': j}))" "$1"; }
# Only the made-up codes of the fixtures are removed: real codes in the same lists may be in use.
cleanup() { sql "delete from transfuser.agency where is_demo and state_agency_id like 'T-%'; delete from transfuser.facility where is_demo and name like 'Test %' or name = 'Other Hospital Alabama' and is_demo; delete from transfuser.choice_option where category in ('unlisted', 'added') and code in ('99999999', 'X98.1', 'X98.2', 'X98.3', 'X99.1', 'X99.2')" >/dev/null; sql "delete from transfuser.data_import where is_demo" >/dev/null; }
cleanup
node tests/import-fixtures.mjs "$tmp" >/dev/null

echo "state lists"
out=$(scripts/import.sh lists "$tmp/agencies.csv" "$tmp/facilities.csv" --demo --dry-run 2>&1)
check "dry run adds 2 agencies in its report" "$(echo "$out" | json "j['agencies_added']")" 2
check "dry run changes nothing" "$(sql "select count(*) from transfuser.agency where state_agency_id like 'T-%'")" 0
out=$(scripts/import.sh lists "$tmp/agencies.csv" "$tmp/facilities.csv" --demo 2>&1)
check "agencies added" "$(echo "$out" | json "j['agencies_added']")" 2
check "hospitals and free-standing EDs are added, a nursing home is not (4 of 5 rows)" "$(echo "$out" | json "j['facilities_added']")" 4
check "the hospital without a state takes it from its name" "$(sql "select state from transfuser.facility where name = 'Other Hospital Alabama' and is_demo")" 01
check "a hospital west of the line is on Central time" "$(sql "select time_zone from transfuser.facility where name = 'Test Mercy Hospital'")" 1027007
check "a free-standing emergency department is typed as one" "$(sql "select facility_type from transfuser.facility where name = 'Test Freestanding ED'")" 1701021
check "designations are matched to the NEMSIS list" "$(sql "select array_length(designations, 1) from transfuser.facility where name = 'Test General Hospital'")" 2
out=$(scripts/import.sh lists "$tmp/agencies.csv" "$tmp/facilities.csv" --demo 2>&1)
check "a second run adds nothing" "$(echo "$out" | json "j['agencies_added'] + j['facilities_added']")" 0
check "and makes no second copy" "$(sql "select count(*) from transfuser.facility where is_demo and name like 'Test %'")" 3

echo "ESO export"
out=$(scripts/import.sh eso "$tmp/eso" --demo --dry-run 2>&1)
check "dry run reports 3 added" "$(echo "$out" | json "j['records']['added']")" 3
check "dry run changes nothing" "$(sql "select count(*) from transfuser_phi.response_identifier i join transfuser.ems_response r on r.id = i.response_id where i.pcr_number like 'aaaaaaaa%'")" 0
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "3 PCRs added, none failed" "$(echo "$out" | json "(j['records']['added'], j['records']['failed'])")" "(3, 0)"
check "the join's repeated patient rows become one record each" "$(echo "$out" | json "j['items_after_cleaning']['patient']")" 3
check "the ESO record ID is kept as the PCR number" "$(sql "select count(*) from transfuser_phi.response_identifier where pcr_number = 'aaaaaaaa11111111aaaaaaaa11111111' and pcr_number_source = 'ESO' and incident_number = '24-T1' and response_number = 'T-RESP-1'")" 1
check "unit notified in Eastern standard time becomes UTC (19:11 in February)" "$(sql "select to_char(unit_notified_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'aaaaaaaa%'")" "2024-02-03 00:11"
check "summer time is respected (22:49 in June)" "$(sql "select to_char(unit_notified_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'bbbbbbbb%'")" "2026-06-05 02:49"
check "thousands separators are removed from codes" "$(sql "select dispatch_reason from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'aaaaaaaa%'")" 2301063
check "destination is found by the state location code" "$(sql "select f.name from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id join transfuser.facility f on f.id = r.destination_facility_id where i.pcr_number like 'aaaaaaaa%'")" "Test General Hospital"
check "a destination that is not on the list is reported, not guessed" "$(echo "$out" | json "j['destinations_not_matched']")" 1
check "units: 1 whole blood (complications merged) + 1 packed red cells" "$(sql "select count(*) from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001'")" 2
check "the merged unit keeps both complications" "$(sql "select array_length(t.complication, 1) from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001' and t.product_code = '33389009'")" 2
check "saline is a medication, not a blood product" "$(sql "select count(*) from transfuser.medication_administered where medication_code = '9863' and is_demo")" 1
check "a code on no list is kept" "$(sql "select count(*) from transfuser.medication_administered where medication_code = '99999999' and is_demo")" 1
check "and is added to the list as not in the list" "$(sql "select category || ':' || active from transfuser.choice_option where set_code = 'list.Medication' and code = '99999999'")" "unlisted:false"
check "an unlisted code is kept off the pick list but shown as chosen" "$(sql "select label from transfuser.choice_option where set_code = 'list.Medication' and code = '99999999'")" "Code 99999999 (not in the list)"
check "repeated vitals are one row (3 distinct)" "$(sql "select count(*) from transfuser.vital_sign v join transfuser.ems_response r on r.id = v.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001'")" 3
check "a diastolic of P (palpated) is not a number" "$(sql "select count(*) from transfuser.vital_sign where is_demo and sbp = 90 and dbp is null")" 1
check "airway is kept" "$(sql "select count(*) from transfuser.airway_management where is_demo")" 1
check "airway time is read" "$(sql "select to_char(confirmed_at at time zone 'UTC', 'HH24:MI') from transfuser.airway_management where is_demo")" "03:20"
check "arrest rows merge, multi values kept" "$(sql "select array_length(cpr_type, 1) from transfuser.cardiac_arrest where is_demo and cpr_type is not null")" 2
check "the NASEMSO procedure is kept" "$(sql "select count(*) from transfuser.procedure_performed p join transfuser.ems_response r on r.id = p.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001' and p.procedure_code = '116859006'")" 2
check "medical history keeps both codes, outside the list too" "$(sql "select array_length(medical_history, 1) from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'aaaaaaaa%'")" 2
check "anticoagulant use is worked out from current medications" "$(sql "select anticoagulant_use || ',' || coalesce(antiplatelet_use, '-') from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'aaaaaaaa%'")" "yes,no"
check "no anticoagulant when other drugs only" "$(sql "select anticoagulant_use from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'bbbbbbbb%'")" no
check "unknown when no medications were recorded" "$(sql "select coalesce(anticoagulant_use, 'unknown') from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'cccccccc%'")" unknown
check "the import is logged for an Admin" "$(sql "select count(*) from transfuser.data_import where is_demo and source_system = 'ESO'")" 1

echo "importing the same files again"
before=$(sql "select (select count(*) from transfuser.ems_response where is_demo) || ',' || (select count(*) from transfuser.vital_sign where is_demo) || ',' || (select count(*) from transfuser.transfusion where is_demo) || ',' || (select count(*) from transfuser.medication_administered where is_demo) || ',' || (select count(*) from transfuser.procedure_performed where is_demo)")
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "nothing is added or changed" "$(echo "$out" | json "(j['records']['added'], j['records']['existing'], j['records']['changed'], j['records']['unchanged'])")" "(0, 3, 0, 3)"
check "and no child row either" "$(echo "$out" | json "sum(j['child_rows_added'].values())")" 0
check "counts are the same" "$(sql "select (select count(*) from transfuser.ems_response where is_demo) || ',' || (select count(*) from transfuser.vital_sign where is_demo) || ',' || (select count(*) from transfuser.transfusion where is_demo) || ',' || (select count(*) from transfuser.medication_administered where is_demo) || ',' || (select count(*) from transfuser.procedure_performed where is_demo)")" "$before"
# A unit that differs from the export is matched to its row (unit number, else start time) and takes the export's values: it is
# corrected, never added a second time. The change is listed with the old and the new value.
sql "update transfuser.transfusion t set product_code = '116861002' from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id where t.response_id = r.id and a.state_agency_id = 'T-001' and t.product_code = '33389009'" >/dev/null
out=$(scripts/import.sh eso "$tmp/eso" --demo --dry-run 2>&1)
check "a dry run lists the value it would change, old and new" "$(echo "$out" | json "[(c['table'], c['field'], c['old'], c['new']) for c in j['changes']]")" "[('transfusion', 'product_code', '116861002', '33389009')]"
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "a unit that differs is corrected, not added again" "$(sql "select count(*) || ':' || count(*) filter (where t.product_code = '33389009') from transfuser.transfusion t join transfuser.ems_response r on r.id = t.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001'")" "2:1"
check "the PCR is counted as changed" "$(echo "$out" | json "(j['records']['changed'], j['values_changed'])")" "(1, 1)"
# PCRs before the agency's PHBT start date are left out of an import.
sql "update transfuser.agency set phbt_start_date = '2026-03-01' where state_agency_id = 'T-001'" >/dev/null
sql "delete from transfuser.ems_response r using transfuser.agency a where a.id = r.agency_id and a.state_agency_id = 'T-001' and r.unit_notified_at < '2025-01-01'" >/dev/null
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "a PCR from before the program start is left out, and counted" "$(echo "$out" | json "(j['left_out_before_the_program_start'], j['records']['added'], j['records']['failed'])")" "(1, 0, 0)"
check "and is not in the data" "$(sql "select count(*) from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id where i.pcr_number like 'aaaaaaaa%'")" 0
sql "update transfuser.agency set phbt_start_date = null where state_agency_id = 'T-001'" >/dev/null
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "without a start date it is imported again" "$(echo "$out" | json "j['records']['added']")" 1
# A later export brings a destination that was empty, and a corrected one: both are taken.
sed -i 's/NOT-A-HOSPITAL/TESTH0002/; s/"TESTH0001"/"TESTH0002"/' "$tmp/eso/response.csv"
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
dest() { sql "select coalesce(f.name, 'none') from transfuser.ems_response r join transfuser_phi.response_identifier i on i.response_id = r.id left join transfuser.facility f on f.id = r.destination_facility_id where i.pcr_number like '$1%'"; }
check "a destination that was empty is filled by a later export" "$(dest bbbbbbbb)" "Test Mercy Hospital"
check "a destination that changed in the export replaces the stored one" "$(dest aaaaaaaa)" "Test Mercy Hospital"
# An empty value in the export never erases a stored one.
python3 - "$tmp/eso/response.csv" <<'PY'
import csv, sys
p = sys.argv[1]; rows = list(csv.reader(open(p, encoding='utf-8-sig')))
col = [i for i, h in enumerate(rows[0]) if any(r[i] == 'TESTH0002' for r in rows[1:])]
for r in rows[1:]:
    for i in col: r[i] = ''
csv.writer(open(p, 'w', encoding='utf-8', newline='')).writerows(rows)
PY
out=$(scripts/import.sh eso "$tmp/eso" --demo 2>&1)
check "an empty value in the export never erases a stored one" "$(dest aaaaaaaa):$(echo "$out" | json "j['records']['changed']")" "Test Mercy Hospital:0"

echo "the import service"
svc() { curl -s -o "$tmp/svc.out" -w '%{http_code}' -H "x-import-token: ${3:-$IMPORT_TOKEN}" -H 'content-type: application/json' --data-binary @"$2" "http://127.0.0.1:${IMPORT_PORT:-3840}$1"; }
body() { python3 -c 'import json,sys
a=sys.argv[2:]; d={"user": a[0], "source": "Test ePCR", "files": {}}
for x in a[1:]:
    k, v = x.split("=", 1)
    if k == "upload_id": d["upload_id"] = v
    elif k == "column_map": d["column_map"] = open(v, encoding="utf-8-sig").read()
    else: d["files"][k] = open(v, encoding="utf-8-sig").read()
json.dump(d, open(sys.argv[1], "w"))' "$tmp/body.json" "$@"; }
out() { python3 -m json.tool "$tmp/svc.out" 2>/dev/null || cat "$tmp/svc.out"; }
mkdir -p "$tmp/svc"; cp "$tmp/eso/response.csv" "$tmp/eso/vitals.csv" "$tmp/svc/"
python3 - "$tmp/svc/vitals.csv" <<'PY'
import csv, sys
p = sys.argv[1]; rows = list(csv.reader(open(p, encoding='utf-8-sig'))); h = rows[0]
for r in rows[1:]:
    if r[h.index('eVitals.01')] == '02/02/2024 19:45:00': r[h.index('eVitals.06')] = '88'
csv.writer(open(p, 'w', encoding='utf-8', newline='')).writerows(rows)
PY
body demo-admin response="$tmp/svc/response.csv" vitals="$tmp/svc/vitals.csv"
check "without the shared secret the service answers nothing" "$(svc /check "$tmp/body.json" not-the-token)" 401
body demo-ems-read response="$tmp/svc/response.csv" vitals="$tmp/svc/vitals.csv"
check "Read Only cannot import" "$(svc /check "$tmp/body.json")" 403
body demo-admin vitals="$tmp/svc/vitals.csv"
check "response.csv is needed" "$(svc /check "$tmp/body.json"):$(out | json "'response.csv is needed' in j['error']")" "400:True"
body demo-admin response="$tmp/svc/response.csv" vitals="$tmp/svc/vitals.csv"
check "response.csv and only the files wanted: checked" "$(svc /check "$tmp/body.json")" 200
up=$(out | json "j['upload_id']")
check "the check lists the corrected vital, old and new" "$(out | json "[(c['table'], c['field'], c['old'], c['new']) for c in j['preview']['changes']]")" "[('vital_sign', 'sbp', '90', '88')]"
check "the check writes nothing" "$(sql "select count(*) from transfuser.vital_sign v join transfuser.ems_response r on r.id = v.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001' and v.sbp = 88")" 0
check "the files wait in a private folder" "$($DOCKER compose exec -T importer sh -c "test -d /var/lib/transfuser/uploads/$up && stat -c %a /var/lib/transfuser/uploads/$up")" 700
body demo-all-entry upload_id="$up"
check "only the person who checked the files can import them" "$(svc /run "$tmp/body.json")" 403
body demo-admin upload_id="$up"
check "the import runs" "$(svc /run "$tmp/body.json"):$(out | json "(j['records']['changed'], j['values_changed'], j['records']['added'])")" "200:(1, 1, 0)"
check "the vital is corrected" "$(sql "select count(*) from transfuser.vital_sign v join transfuser.ems_response r on r.id = v.response_id join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001' and v.sbp = 88")" 1
check "the uploaded files are deleted after the import" "$($DOCKER compose exec -T importer sh -c "test -e /var/lib/transfuser/uploads/$up && echo there || echo gone")" gone
check "the import is logged with the files' checksums" "$(sql "select count(*) from transfuser.data_import where is_demo and source_system = 'Test ePCR' and summary -> 'files' ? 'vitals'")" 1
body demo-admin response="$tmp/svc/response.csv" vitals="$tmp/svc/vitals.csv"
check "the same files cannot be imported twice" "$(svc /check "$tmp/body.json"):$(out | json "'already imported' in j['error']")" "409:True"
body demo-ems-entry response="$tmp/eso/response.csv"
check "Data Entry imports only the agencies it enters data for" "$(svc /check "$tmp/body.json"):$(out | json "(j['preview']['left_out_not_your_agency'], j['preview']['records']['added'])")" "200:(3, 0)"
up=$(out | json "j['upload_id']")
body demo-ems-entry upload_id="$up"
check "a checked upload can be cancelled, and its files are deleted" "$(svc /cancel "$tmp/body.json"):$($DOCKER compose exec -T importer sh -c "test -e /var/lib/transfuser/uploads/$up && echo there || echo gone")" "200:gone"

echo "blood movement log"
out=$(scripts/import.sh movement "$tmp/movement.csv" --agency T-001 --prefix BLD --demo 2>&1)
check "only the cooler prefix counts: 2 months of reports" "$(echo "$out" | json "j['reports_made']")" 2
check "units are counted by the month they happened in the agency's time zone (a late evening of the 2nd)" "$(sql "select m.report_month || ':' || i.units_on_hand || ':' || i.units_received || ':' || coalesce(i.units_returned, 0) from transfuser.agency_monthly_report m join transfuser.agency_monthly_inventory i on i.monthly_id = m.id join transfuser.agency a on a.id = m.agency_id where a.state_agency_id = 'T-001' and m.report_month = 3")" "3:2:0:1"
check "the first month receives both units" "$(sql "select i.units_received from transfuser.agency_monthly_report m join transfuser.agency_monthly_inventory i on i.monthly_id = m.id join transfuser.agency a on a.id = m.agency_id where a.state_agency_id = 'T-001' and m.report_month = 2")" 2
check "reports are drafts" "$(sql "select string_agg(distinct m.status, ',') from transfuser.agency_monthly_report m join transfuser.agency a on a.id = m.agency_id where a.state_agency_id = 'T-001'")" draft
check "the log and the PCRs are compared" "$(echo "$out" | json "len(j['months_where_the_log_and_the_pcrs_differ'])")" 1
out=$(scripts/import.sh movement "$tmp/movement.csv" --agency T-001 --prefix BLD --demo 2>&1)
check "running it again makes no second report" "$(echo "$out" | json "(j['reports_made'], j['reports_already_there'])")" "(0, 2)"

echo "service area figures"
T1="(select id from transfuser.agency where state_agency_id = 'T-001')"
area() { sql "select coalesce(jsonb_pretty(transfuser.latest_service_area($T1, $1, $2)), 'none')"; }
sql "update transfuser.agency_monthly_report m set service_area_size = 120.5, service_area_population = 45000 where m.agency_id = $T1 and m.report_month = 2" >/dev/null
check "a draft is never the source of service area figures" "$(sql "select coalesce(transfuser.monthly_carry_over($T1, 2026, 4) -> 'service_area' ->> 'population', 'none') || ':' || coalesce((select m.service_area_size::text from transfuser.agency_monthly_report m where m.agency_id = $T1 and m.report_month = 3), 'empty')")" "none:empty"
sql "update transfuser.agency_monthly_report m set status = 'submitted' where m.agency_id = $T1 and m.report_month = 2" >/dev/null
check "once submitted, a later draft takes its service area figures" "$(sql "select m.service_area_size || ':' || m.service_area_population from transfuser.agency_monthly_report m where m.agency_id = $T1 and m.report_month = 3")" "120.5:45000"
sql "update transfuser.agency_monthly_report m set service_area_size = 130 where m.agency_id = $T1 and m.report_month = 2" >/dev/null
check "figures a later report already has are not overwritten" "$(sql "select m.service_area_size from transfuser.agency_monthly_report m where m.agency_id = $T1 and m.report_month = 3")" "120.5"
check "the carry-over offers the most recent submitted report" "$(sql "select (transfuser.monthly_carry_over($T1, 2026, 4) -> 'service_area' ->> 'population') || ':' || (transfuser.monthly_carry_over($T1, 2026, 4) -> 'service_area' ->> 'kind')")" "45000:monthly"
sql "insert into transfuser.agency_annual_statistic (agency_id, stat_year, status, service_area_size, service_area_population, is_demo) values ($T1, 2025, 'submitted', 99, 40000, true)" >/dev/null
check "an older annual report does not win over a newer monthly one" "$(area 2026 4 | json "(j['kind'], j['population'])")" "('monthly', 45000)"
check "a month before every submitted monthly report takes the annual one" "$(area 2026 1 | json "(j['kind'], j['year'], j['population'])")" "('annual', 2025, 40000)"
check "a new annual form takes the most recent submitted month of its year" "$(area 2026 null | json "(j['kind'], j['month'])")" "('monthly', 2)"
sql "insert into transfuser.agency_annual_statistic (agency_id, stat_year, status, service_area_size, service_area_population, is_demo) values ($T1, 2026, 'submitted', 140, 50000, true)" >/dev/null
check "an annual form never takes its own figures" "$(area 2026 null | json "(j['kind'], j['month'])")" "('monthly', 2)"
check "a later month takes the newer annual report" "$(area 2027 1 | json "(j['kind'], j['year'], j['population'])")" "('annual', 2026, 50000)"
sql "insert into transfuser.agency_monthly_report (agency_id, report_year, report_month, status, service_area_size, service_area_population, is_demo) values ($T1, 2026, 12, 'submitted', 141, 51000, true)" >/dev/null
check "a December monthly and the annual report of the same year: the annual one is used" "$(area 2027 1 | json "(j['kind'], j['population'])")" "('annual', 50000)"
check "a draft annual report is never the source" "$(sql "update transfuser.agency_annual_statistic set status = 'draft' where agency_id = $T1 and stat_year = 2026" >/dev/null; area 2027 1 | json "(j['kind'], j['month'])")" "('monthly', 12)"

echo "an export with its own headers"
out=$(scripts/import.sh pcr "$tmp/other" --demo --source "Vendor X" 2>&1)
check "a column_map.csv names the element of each header" "$(echo "$out" | json "(j['records']['added'], j['records']['failed'])")" "(1, 0)"
check "the source of the PCR number is the name given" "$(sql "select i.pcr_number_source || ':' || i.incident_number from transfuser_phi.response_identifier i where i.pcr_number = 'VENDORX-0001'")" "Vendor X:INC-77"
check "the mapped columns are read (a heart rate, a pressure, in the agency's time zone)" "$(sql "select v.heart_rate || ':' || v.sbp || ':' || to_char(v.taken_at at time zone 'UTC', 'HH24:MI') from transfuser.vital_sign v join transfuser_phi.response_identifier i on i.response_id = v.response_id where i.pcr_number = 'VENDORX-0001'")" "118:86:13:40"
check "and the import is logged under that name" "$(sql "select count(*) from transfuser.data_import where is_demo and source_system = 'Vendor X'")" 1

echo "demo and real data stay apart"
real=$(sql "select id from transfuser.app_user where not is_demo and exists (select 1 from transfuser.user_grant g where g.user_id = app_user.id and g.role = 'admin') order by created_at limit 1")
as_user() { $DOCKER compose exec -T db psql -At -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "set role transfuser_app; select set_config('app.user_id', '$1', false); $2" | grep -v -e '^SET$' -e '^INSERT' | tail -1; }
demo=$(sql "select id from transfuser.app_user where username = 'demo-admin'")
check "a real Admin sees no imported demo PCR" "$(as_user "$real" "select count(*) from transfuser.ems_response where is_demo")" 0
check "a real Admin does not see the demo agencies" "$(as_user "$real" "select count(*) from transfuser.agency where state_agency_id like 'T-%'")" 0
check "a demo Admin sees them" "$(as_user "$demo" "select count(*) from transfuser.ems_response r join transfuser.agency a on a.id = r.agency_id where a.state_agency_id = 'T-001'")" 4
check "a demo Admin cannot read PCR numbers of other agencies" "$(as_user "$demo" "select count(*) from transfuser_phi.get_response_identifiers(array(select id from transfuser.ems_response where is_demo and agency_id in (select id from transfuser.agency where state_agency_id = 'T-001')))")" 4
check "a demo account's new record is demo, whatever the form sends" "$(as_user "$demo" "insert into transfuser.agency (state, state_agency_id, name, time_zone, is_demo) values ('13', 'T-999', 'Test Made By Demo', '1027005', false) returning is_demo")" t
check "an Admin names a code outside the list and puts it on the list" "$(as_user "$demo" "select transfuser.set_unlisted_code('list.Medication', '99999999', 'Test drug', true)" >/dev/null; sql "select label || ':' || category || ':' || active from transfuser.choice_option where set_code = 'list.Medication' and code = '99999999'")" "Test drug:added:true"
check "a code that is on the list can no longer be renamed this way" "$(as_user "$demo" "select transfuser.set_unlisted_code('list.Medication', '6960', 'x', true)" 2>&1 | grep -c 'not waiting')" 1
# One statement, so the failed delete takes the made-up user with it.
check "a real user who has signed in is never removed" "$(sql "insert into transfuser.app_user (username, oidc_subject) values ('t-signed-in', 'test-subject'); delete from transfuser.app_user where username = 't-signed-in'" 2>&1 | grep -c 'never removed')" 1
sql "delete from transfuser.agency where state_agency_id = 'T-999'" >/dev/null
cleanup
echo "importers: $pass passed, $fail failed"
[ "$fail" = 0 ]

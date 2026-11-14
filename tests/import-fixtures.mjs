#!/usr/bin/env node
// Writes made-up files in the layout of an ESO export and of a state data set, for tests/import.sh.
// Everything here is invented: no real agency, hospital, patient or number is represented.
import fs from 'node:fs';
import path from 'node:path';

const out = process.argv[2];
fs.mkdirSync(path.join(out, 'eso'), { recursive: true });
const q = v => `"${String(v ?? '').replace(/"/g, '""')}"`;
const csv = (file, header, rows) => fs.writeFileSync(path.join(out, file), '﻿' + [header, ...rows].map(r => r.map(q).join(',')).join('\r\n') + '\r\n');

// State lists (one fake agency pair, a hospital with a state, one without, a nursing home that must be ignored)
csv('agencies.csv', ['Unique State ID', 'Number', 'Name', ''], [['T-001', 'T-001', 'Test Ambulance Alpha', ''], ['T-002', 'T-002', 'Test Ambulance Beta', '']]);
const fh = ['Type', 'Name', 'Location Code', 'Hospital Designations', 'NPIs', 'Rm, Suite, or Apt', 'Street Address', 'Street Address 2', 'City', 'State', 'ZIP Code', 'County', 'Country', 'GPS', 'USNG', 'Phones', ''];
const fac = (type, name, code, desig, city, state, gps) => [type, name, code, desig, '', '', '1 Test Road', '', city, state, '30000', '', 'US', gps, '', '555-0100 (Work)', ''];
csv('facilities.csv', fh, [
  fac('Hospital', 'Test General Hospital', 'TESTH0001', 'Trauma Center Level 2\nPediatric Center', 'Testville', 'GA', '33.1,-84.2'),
  fac('Hospital', 'Test Mercy Hospital', 'TESTH0002', '', 'Sampleton', 'AL', '33.2,-86.8'),
  fac('Hospital', 'Other Hospital Alabama', 'TESTH0003', '', '', '', ''),
  fac('Freestanding Emergency Department', 'Test Freestanding ED', 'TESTE0001', '', 'Testville', 'GA', '33.1,-84.25'),
  fac('Nursing Home', 'Test Nursing Home', 'TESTN0001', '', 'Testville', 'GA', '33.1,-84.3'),
]);

// An export: three PCRs. The files use the placeholder names ESO uses, thousands separators in codes, four date formats,
// and a patient file that repeats every row (a join). eRecord.01 is a 32-character hexadecimal value.
const R = ['aaaaaaaa11111111aaaaaaaa11111111', 'bbbbbbbb22222222bbbbbbbb22222222', 'cccccccc33333333cccccccc33333333'];
const resp = ['dAgency.01', 'dAgency.02', 'dAgency.04', 'response_03', 'response_04', 'response_05', 'response_06', 'response_07', 'response_08', 'response_10', 'response_11', 'response_12',
  ...Array.from({ length: 17 }, (_, i) => `response_${13 + i}`), 'response_30', 'response_31', 'response_32', 'response_33', 'response_34', 'eDisposition.02'];
const times = (d, base) => [`${d} ${base}`, `${d} ${base}`, `${d} ${base}`, '', `${d} ${base}`, `${d} ${base}`, `${d} ${base}`, '', `${d} ${base}`, '', `${d} ${base}`, '', `${d} ${base}`, '', '', '', ''];
const row = (rec, n, d, base, dest) => ['T-001', 'T-001', '13', rec, `24-T${n}`, `T-RESP-${n}`, '2,205,001', '2,207,015', `71${n}`, '2,301,063', '2,302,001', '', ...times(d, base),
  '4,227,001', '4,228,001', '4,229,005', '4,230,003', '4,232,005', dest];
csv('eso/response.csv', resp, [
  row(R[0], 1, '02/02/2024', '19:11:59', 'TESTH0001'),   // February: Eastern standard time, 19:11 local is 00:11 UTC the next day
  row(R[1], 2, '2026-06-04', '22:49:42.0', 'NOT-A-HOSPITAL'),   // another date format, summer time; a destination that is not on the list
  row(R[2], 3, '6/1/2026', '08:30:00', ''),
]);
const pat = ['eRecord.01', 'eTimes.07', 'eScene.09', 'eScene.17', 'eScene.18', 'eScene.19', 'eScene.21', 'eScene.22', 'eInjury.02', 'ePatient.15', 'ePatient.16', 'ePatient.25', 'ePatient.13', 'ePatient.14', 'eExam.01'];
csv('eso/patient.csv', pat, R.flatMap((r, i) => [1, 2, 3].map(() => [r, '6/1/26', 'Y92.4', '332301', '13', '31217', '13021', 'US', '2,902,007', `${50 + i}`, '2,516,009', '9,919,003', '9,906,003', '2,514,005', '85'])));
csv('eso/patient_impression.csv', ['eRecord.01', 'eSituation.11', 'eSituation.12'], [[R[0], 'X98.1', ''], [R[1], 'X98.2', 'X98.3'], [R[2], '', '']]);
csv('eso/patient_history.csv', ['eRecord.01', 'patient_history_02'], [[R[0], 'X99.1'], [R[0], 'X99.2'], [R[1], '']]);
csv('eso/patient_medication.csv', ['eRecord.01', 'patient_medication_02'], [[R[0], '11289'], [R[0], '4603'], [R[1], '4603'], [R[2], '']]);
csv('eso/patient_allergies.csv', ['eRecord.01', 'patient_allergies_02'], [[R[0], '7052'], [R[1], '']]);
const vit = ['eRecord.01', 'eVitals.01', 'eVitals.02', 'eVitals.03', 'eVitals.04', 'eVitals.06', 'eVitals.07', 'eVitals.08', 'eVitals.10', 'eVitals.11', 'eVitals.12', 'eVitals.14', 'eVitals.16', 'eVitals.26'];
const v = (r, t, sbp, dbp) => [r, t, '9,923,001', '9,901,033', '3,304,003', sbp, dbp, '3308005', '80', '3,311,005', '99', '20', '23', '3,326,001'];
csv('eso/vitals.csv', vit, [v(R[0], '02/02/2024 19:30:00', '100', '60'), v(R[0], '02/02/2024 19:30:00', '100', '60'), v(R[0], '02/02/2024 19:45:00', '90', 'P'), v(R[1], '06/04/2026 23:00:00', '120', '80')]);
const med = ['eRecord.01', 'eMedications.01', 'eMedications.02', 'eMedications.03', 'eMedications.04', 'eMedications.05', 'eMedications.06', 'eMedications.07', 'eMedications.08', 'eMedications.10', 'eMedications.13'];
const m = (r, t, code, dose, comp) => [r, t, '9,923,003', code, '9,927,023', dose, '3,706,025', '9,916,003', comp, '9,905,007', ''];
csv('eso/medications.csv', med, [
  m(R[0], '02/02/2024 19:40:00', '33389009', '500', '3,708,031'),                        // whole blood: a transfusion
  m(R[0], '02/02/2024 19:40:00', '33389009', '500', '3,708,033'),                        // the same unit again with a second complication (a join repeats it)
  m(R[0], '02/02/2024 19:20:00', '9863', '10', '3,708,023'),                             // saline: a medication
  m(R[1], '06/04/2026 23:10:00', '99999999', '1', ''),                                   // a code that is on no list
  m(R[1], '06/04/2026 23:12:00', '71493000', '300', ''),                                 // packed red cells: another transfusion
]);
const tr = ['eRecord.01', 'treatment_03', 'treatment_04', 'treatment_05', 'treatment_06', 'treatment_07', 'treatment_08', 'treatment_09', 'treatment_10', 'treatment_11', 'treatment_12', 'treatment_13', 'treatment_14'];
const t = (r, time, code) => [r, time, '9,923,001', code, '', '1', '9,923,003', '', '9,916,001', '9,905,007', '', '', ''];
csv('eso/treatment.csv', tr, [t(R[0], '02/02/2024 19:40:00', '116,859,006'), t(R[0], '02/02/2024 19:10:00', '392,230,005'), t(R[1], '06/04/2026 23:12:00', '116,859,006'), t(R[2], '', '386,053,000')]);   // a procedure with no time
csv('eso/airway.csv', ['eRecord.01', 'eAirway.01', 'eAirway.02', 'eAirway.03', 'eAirway.04', 'eAirway.05', 'eAirway.06', 'eAirway.08', 'eAirway.09', 'eAirway.10', 'eAirway.11'],
  [[R[1], '4,001,005', '2026-06-04 23:20:00.0', '4,003,013', '4,004,001', '23', '4,006,005', '', '', '', ''], [R[1], '4,001,005', '2026-06-04 23:20:00.0', '4,003,013', '4,004,001', '23', '4,006,005', '', '', '', '']]);
csv('eso/arrest.csv', ['eRecord.01', 'eArrest.01', 'eArrest.02', 'eArrest.03', 'eArrest.04', 'eArrest.07', 'eArrest.09', 'eArrest.11', 'eArrest.12', 'eArrest.17', 'eArrest.18'],
  [[R[0], '3,001,001', '', '', '', '', '', '', '', '', ''], [R[1], '3,001,005', '3,002,015', '3,003,003', '3,004,005', '3,007,003', '3,009,001', '3,011,005', '3,012,001', '9,901,005', '3,018,005'], [R[1], '3,001,005', '3,002,015', '3,003,003', '3,004,005', '3,007,003', '3,009,025', '3,011,005', '3,012,001', '9,901,005', '3,018,005']]);
// A blood movement log: a title, then the table. Two units in an AHN cooler, one returned and one given; one unit in another cooler.
const mv = (d, t, c, e, to, from) => [d, t, c, 'W0000 26 000000 00', 'E0033V00', '1/1/2027', 'Test Person', e, to, from];
fs.writeFileSync(path.join(out, 'movement.csv'), '\ufeffBlood Incident Reports\r\n\r\nIncident Report Log for Units of Blood\r\n\r\n' + [
  ['Description', 'Reported On', 'Control Number', 'DIN #', 'Product Code', 'Expiration Date', 'Performed By', 'Event Description', 'To Cooler', 'From Cooler'],
  mv('O Pos Whole Blood 500 mL (O+)', '2/20/2026 9:00 AM', 'T-1', 'Blood Control Numbers - Receive', 'AHN1', ''),
  mv('O Pos Whole Blood 500 mL (O+)', '2/20/2026 9:00 AM', 'T-2', 'Blood Control Numbers - Receive', 'AHN1', ''),
  mv('O Pos Whole Blood 500 mL (O+)', '3/2/2026 10:00 PM', 'T-1', 'Cooler - Return to Blood Bank', '', 'AHN1'),
  mv('O Pos Whole Blood 500 mL (O+)', '3/3/2026 1:00 AM', 'T-2', 'Cooler - Administer', '', 'AHN1'),
  mv('Liquid Plasma 250 mL (A)', '3/3/2026 1:00 AM', 'T-9', 'Blood Control Numbers - Receive', 'AHF1', ''),
].map(r => r.map(q).join(',')).join('\r\n') + '\r\n');

// An export from another ePCR: its own headers and a column_map.csv that names the NEMSIS element of each (docs/import-formats.md).
fs.mkdirSync(path.join(out, 'other'), { recursive: true });
csv('other/response.csv', ['Agency', 'AgencyState', 'ChartID', 'IncidentNo', 'RunNo', 'Notified', 'Enroute'], [['T-001', '13', 'VENDORX-0001', 'INC-77', 'RUN-77', '2026-07-04 09:15:00', '2026-07-04 09:18:00']]);
csv('other/vitals.csv', ['ChartID', 'When', 'Pulse', 'SystolicBP'], [['VENDORX-0001', '2026-07-04 09:40:00', '118', '86']]);
csv('other/column_map.csv', ['file', 'column', 'element'], [
  ['response', 'Agency', 'dAgency.01'], ['response', 'AgencyState', 'dAgency.04'], ['response', 'ChartID', 'eRecord.01'], ['response', 'IncidentNo', 'eResponse.03'],
  ['response', 'RunNo', 'eResponse.04'], ['response', 'Notified', 'eTimes.03'], ['response', 'Enroute', 'eTimes.05'],
  ['vitals.csv', 'ChartID', 'eRecord.01'], ['vitals', 'When', 'eVitals.01'], ['vitals', 'Pulse', 'eVitals.10'], ['vitals', 'SystolicBP', 'eVitals.06']]);
console.log('fixtures in', out);

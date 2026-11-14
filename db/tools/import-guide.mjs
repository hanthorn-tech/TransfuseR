// The import guide: the 11 standard CSV files a PCR import reads, with every column, its NEMSIS element, the TransfuseR field it fills
// and how to write the value. Generated from r/import/eso_targets.csv and the model, so it cannot drift from the importer.
// Writes web/src/generated/import-guide.json (the Admin Import page and the template downloads) and docs/import-formats.md.

const FILES = [
  { file: 'response', kinds: ['response'], title: 'EMS response', one: 'one row per PCR (one unit, one patient)',
    purpose: 'The agency, the record ID, the incident and response numbers, every time of the call, dispatch, disposition and the destination. This file decides which PCRs are imported: the other files only add to PCRs listed here.',
    identity: ['dAgency.01', 'dAgency.04', 'eRecord.01', 'eResponse.03', 'eResponse.04', 'eDisposition.02', 'eDisposition.01'] },
  { file: 'patient', kinds: ['patient'], title: 'Patient and scene', one: 'one row per PCR (repeated rows are fine)', purpose: 'Age, sex, race, weight, the scene (ZIP, county, state, city) and the mechanism of injury.' },
  { file: 'patient_impression', kinds: ['impression'], title: 'Provider impressions', one: 'one row per PCR', purpose: 'The primary and secondary impression (ICD-10 codes).' },
  { file: 'patient_history', kinds: ['conditions'], title: 'Medical history', one: 'one row for each condition', purpose: 'The patient\'s medical and surgical history (ICD-10 codes).' },
  { file: 'patient_medication', kinds: ['current_medications'], title: 'Current medications', one: 'one row for each medication', purpose: 'The medications the patient takes now (RxNorm codes). Anticoagulant and antiplatelet use is worked out from them when it is not given.' },
  { file: 'patient_allergies', kinds: ['allergies'], title: 'Medication allergies', one: 'one row for each allergy', purpose: 'Medication allergies (RxNorm codes).' },
  { file: 'vitals', kinds: ['vitals'], title: 'Vital signs', one: 'one row for each set of vital signs', purpose: 'Each set with its time: blood pressure, heart rate, oxygen saturation, respiratory rate, end-tidal CO2, Glasgow Coma Score and the rest.' },
  { file: 'medications', kinds: ['medications'], title: 'Medications and blood products', one: 'one row for each medication or blood product unit given',
    purpose: 'Everything given by medication route. A row whose code (eMedications.03) is a blood product (SNOMED CT: whole blood 33389009, red cells 71493000, plasma 116861002, platelets 180208003, cryoprecipitate 116795008) becomes a blood unit; every other row is a medication. The unit number, donor type and Rh, stop time and supplier FIN are the Georgia custom elements eMedications.905 to .909.' },
  { file: 'treatment', kinds: ['treatment'], title: 'Procedures', one: 'one row for each procedure', purpose: 'Procedures with their time and result (SNOMED CT codes). The procedure "Transfusion of blood product" (116859006) must go with at least one blood unit in medications.csv, and a blood unit with that procedure.' },
  { file: 'airway', kinds: ['airway'], title: 'Airway management', one: 'one row for each airway placement', purpose: 'Invasive airway indications, device, confirmation and complications.' },
  { file: 'arrest', kinds: ['arrest'], title: 'Cardiac arrest', one: 'one row per PCR', purpose: 'Cardiac arrest and its details. Give "No" (3001001) in eArrest.01 when there was none, or leave the file without that PCR.' },
];
const REQUIRED = {
  response: ['eRecord.01', 'dAgency.01', 'dAgency.04', 'eTimes.03'], vitals: ['eRecord.01', 'eVitals.01'], medications: ['eRecord.01', 'eMedications.01', 'eMedications.03'],
  treatment: ['eRecord.01', 'eProcedures.03'], arrest: ['eRecord.01', 'eArrest.01'],
};
const EXTRA_NAMES = {
  'dAgency.01': 'EMS Agency Unique State ID', 'dAgency.04': 'EMS Agency State (ANSI state code, e.g. 13)', 'eRecord.01': 'Patient Care Report Number (the record ID)',
  'eResponse.03': 'Incident Number', 'eResponse.04': 'EMS Response Number', 'eDisposition.01': 'Destination/Transferred To, Name', 'eDisposition.02': 'Destination/Transferred To, Code',
  'eMedications.905': 'Blood Product Unit Number (DIN)', 'eMedications.906': 'Blood Donor Type (ABO)', 'eMedications.907': 'Blood Donor Rh Factor',
  'eMedications.908': 'Date/Time Medication Stopped', 'eMedications.909': 'Blood Facility ID Number (FIN)',
};
const STORED_IDENTITY = {
  'dAgency.01': 'the agency (matched by its state ID)', 'dAgency.04': 'the agency (matched by its state)', 'eRecord.01': 'PCR number (PHI)', 'eResponse.03': 'incident number (PHI)',
  'eResponse.04': 'response number (PHI)', 'eDisposition.02': 'destination hospital (matched by its state location code)', 'eDisposition.01': 'destination hospital (matched by its name, when there is no code)',
};
const NOTES = {
  'eRecord.01': 'The same value in every file: it is what ties the rows of the 11 files to one PCR. Keep the source system\'s own number. It must be unique within the agency.',
  'dAgency.01': 'The agency\'s state ID as in your state\'s agency list (load the list first: see Admin, Import).',
  'dAgency.04': 'ANSI state code of the agency: 13 Georgia, 01 Alabama. When the PCR was mutual aid across a state line, the other state here is fine.',
  'eTimes.03': 'Required by the database. When it is blank, the dispatch time (eTimes.02), else the 911 call time (eTimes.01), else the en route time (eTimes.05) stands in, and the PCR is listed in the report.',
  'eDisposition.02': 'Optional. The state location code of the destination hospital (for example HOSPA0185). An export can add it later: importing again fills it in.',
  'eDisposition.01': 'Optional. Used only when there is no code, and only when it matches a hospital name exactly.',
  'eMedications.906': 'ESO\'s coded values 37906001/3/5/7 mean A/B/AB/O.', 'eMedications.907': '37907001 = negative, 37907003 = positive.',
  'eMedications.909': 'Five characters. When a listed supplier has this FIN, the unit is linked to it.', 'eVitals.07': 'A diastolic of P (palpated) is left empty.',
};
const SAMPLE = { 'eRecord.01': 'PCR-0001', 'dAgency.01': '011-03', 'dAgency.04': '13', 'eResponse.03': 'INC-1001', 'eResponse.04': 'RUN-1001', 'eDisposition.02': 'HOSPA0185', 'eDisposition.01': 'Example Hospital',
  'eMedications.905': 'W000000000000', 'eMedications.906': '37906007', 'eMedications.907': '37907003', 'eMedications.909': 'W0000', 'eMedications.03': '33389009', 'eProcedures.03': '116859006',
  'eScene.17': '332301', 'eScene.21': '13021', 'eScene.19': '31201', 'eScene.18': '13' };

export function buildImportGuide({ readCsv, write, choices }) {
  const targets = readCsv('r/import/eso_targets.csv');
  const names = Object.fromEntries(readCsv('model/nemsis_elements.csv').map(e => [e.element, e.name]));
  const model = JSON.parse(JSON.stringify({}));   // placeholder to keep the shape obvious
  void model;
  const firstCode = set => (choices.filter(c => c.set_code === set && c.active !== '0' && c.active !== 0).sort((a, b) => Number(a.sort_order) - Number(b.sort_order))[0] || {}).code;
  const typeOf = { text: 'text', int: 'whole number', number: 'number', time: 'date and time', code: 'code', codes: 'code (may repeat)', abo: 'code', rh: 'code', fin: 'text' };
  const exampleOf = (el, type, set) => SAMPLE[el] ?? (type === 'time' ? '2026-03-09 14:05:00' : type === 'int' ? '1' : type === 'number' ? '1' : (type === 'code' || type === 'codes') ? (firstCode(set) ?? '') : 'text');
  const files = FILES.map(f => {
    const byElement = new Map();
    const add = (element, entry) => { if (!byElement.has(element)) byElement.set(element, { element, stored: [], ...entry }); return byElement.get(element); };
    for (const el of f.identity ?? ['eRecord.01']) add(el, { name: EXTRA_NAMES[el], type: el === 'eRecord.01' || /^(dAgency|eResponse|eDisposition)/.test(el) ? 'text' : 'text', set: '', stored: [STORED_IDENTITY[el] ?? ''] });
    for (const t of targets.filter(x => f.kinds.includes(x.kind))) {
      const e = add(t.element, { name: names[t.element] ?? EXTRA_NAMES[t.element] ?? t.element, type: t.type, set: t.set });
      e.stored.push(`${t.table}.${t.column}`);
    }
    const columns = [...byElement.values()].map(e => ({
      element: e.element, name: e.name, stored: [...new Set(e.stored.filter(Boolean))].join(', '), type: typeOf[e.type] ?? e.type, list: e.set || '',
      required: (REQUIRED[f.file] ?? ['eRecord.01']).includes(e.element), example: exampleOf(e.element, e.type, e.set), notes: NOTES[e.element] ?? '' }));
    return { file: f.file, title: f.title, one: f.one, purpose: f.purpose, columns };
  });
  const formats = {
    times: ['03/09/2026 14:05:00', '03/09/2026 14:05', '2026-03-09 14:05:00 (a trailing .0 is fine)', '2026-03-09T14:05:00', '3/9/2026 2:05 PM', '03/09/26 14:05'],
    timeNote: 'Times are local time. They are read in the time zone of the record\'s agency (set on the agency\'s page), so an agency in another state is read in its own zone. A value that ends in Z or an offset (+00:00) is read as written.',
    codeNote: 'Codes are the NEMSIS code values (for example 9923001) or, for the lists that use them, ICD-10 (history, impressions, incident location), RxNorm (medications) and SNOMED CT (procedures, blood products). Thousands separators that a spreadsheet adds (2,516,009) and a trailing .0 are removed. A code that is not in our lists is kept: it joins the list as "not in the list", is counted as Other in the reports, and an Admin can name it later (Admin, Codes outside the lists).',
    repeatNote: 'A value that may repeat (race, complications, CPR types, history, medications, allergies) goes on several rows with the same eRecord.01, or the rows of a join may repeat: repeated rows are collapsed, and a column that holds two different values for one item keeps the first and is counted in the report.',
    emptyNote: 'Leave a cell empty when there is no value. NA, NULL and N/A are read as empty.' };
  write('web/src/generated/import-guide.json', JSON.stringify({ files, formats }, null, 1) + '\n');

  let md = '# Import file formats\n\nGenerated by `db/tools/import-guide.mjs`. Do not edit by hand. The same guide is in the web application under Admin, Import.\n\n' +
    'A PCR import reads up to **11 CSV files** from one folder. Any ePCR software that can export these tables can be imported: name the columns by the NEMSIS element IDs ' +
    'below, or give a `column_map.csv` (see "Mapping your own headers").\n\n' +
    '```\nscripts/import.sh pcr <folder> --user <username> --source "Name of your ePCR" [--dry-run]\n```\n\n' +
    '## Rules for every file\n\n- The first row holds the column headers. UTF-8, comma separated, text in double quotes when it holds a comma. A byte order mark is fine.\n' +
    `- **${formats.timeNote}**\n- Date and time formats read: ${formats.times.map(t => '`' + t + '`').join(', ')}.\n- ${formats.codeNote}\n- ${formats.repeatNote}\n- ${formats.emptyNote}\n` +
    '- Only `response.csv` is needed to import PCRs; every other file is optional and adds to the PCRs of `response.csv`. A file that is not there is skipped.\n' +
    '- Importing the same files again changes nothing, and a PCR that is already there is never overwritten (see `docs/importing.md`).\n\n' +
    '## Mapping your own headers\n\nIf your ePCR names its columns differently, put a `column_map.csv` in the same folder with three columns: `file` (the file name without .csv), `column` (your header) and `element` (the NEMSIS element ID below). Columns you do not map and that are not element IDs are ignored and listed in the import report. Example:\n\n' +
    '```\nfile,column,element\nresponse,ChartID,eRecord.01\nresponse,Notified,eTimes.03\nvitals,ChartID,eRecord.01\nvitals,Pulse,eVitals.10\n```\n\n';
  for (const f of files) {
    md += `## ${f.file}.csv: ${f.title}\n\n${f.purpose} Rows: ${f.one}.\n\n| Column (element) | Name | Required | Type | List | Stored in | Example | Notes |\n|---|---|---|---|---|---|---|---|\n` +
      f.columns.map(c => `| \`${c.element}\` | ${c.name} | ${c.required ? 'yes' : ''} | ${c.type} | ${c.list ? '`' + c.list + '`' : ''} | ${c.stored} | ${c.example ? '`' + c.example + '`' : ''} | ${c.notes} |`).join('\n') + '\n\n';
  }
  write('docs/import-formats.md', md);
  console.log(`import guide: ${files.length} files, ${files.reduce((n, f) => n + f.columns.length, 0)} columns`);
  return { files, formats };
}

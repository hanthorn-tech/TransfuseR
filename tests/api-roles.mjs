#!/usr/bin/env node
// Acceptance test for roles, scopes and identifiers. Needs the stack running with the dummy data loaded:
//   make demo && node tests/api-roles.mjs
// Every user signs in at the OIDC provider and calls the API with their own token.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const env = Object.fromEntries(fs.readFileSync(path.join(root, '.env'), 'utf8').split('\n')
  .filter(l => l && !l.startsWith('#') && l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
const WEB = `http://${env.PUBLIC_HOST}:${env.WEB_PORT}`;
const ISSUER = env.OIDC_ISSUER || `http://${env.PUBLIC_HOST}:${env.KEYCLOAK_PORT}/realms/transfuser`;

let passed = 0, failed = 0;
const check = (name, ok, detail = '') => { if (ok) passed++; else { failed++; console.log(`FAIL  ${name} ${detail}`); } };

const tokens = {};
async function token(user) {
  if (tokens[user]) return tokens[user];
  const res = await fetch(`${ISSUER}/protocol/openid-connect/token`, { method: 'POST', body: new URLSearchParams({
    grant_type: 'password', client_id: env.OIDC_CLIENT_ID, client_secret: env.OIDC_CLIENT_SECRET, username: user, password: env.DUMMY_PASSWORD, scope: 'openid' }) });
  const data = await res.json();
  if (!data.access_token) throw new Error(`cannot sign in ${user}: ${JSON.stringify(data)}`);
  return (tokens[user] = data.access_token);
}
async function call(user, method, url, body) {
  const headers = { 'content-type': 'application/json' };
  if (user) headers.authorization = `Bearer ${await token(user)}`;
  const res = await fetch(WEB + url, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text();
  let json = null; try { json = JSON.parse(text); } catch { /* not json */ }
  return { status: res.status, json, text };
}
const get = (u, url) => call(u, 'GET', url);

// user -> [roles], EMS scope, hospital scope, PHI on EMS, PHI on hospital. 'A' = DUMMY Alpha, 'B' = Bravo, 'X' = Xray, 'Y' = Yankee.
const USERS = {
  'dummy-admin':          { roles: ['admin'], ems: 'all', hosp: 'all', emsPhi: 'all', hospPhi: 'all', write: true },
  'dummy-all-entry':      { roles: ['all_data_entry'], ems: 'all', hosp: 'all', emsPhi: 'all', hospPhi: 'all', write: true },
  'dummy-all-ems-entry':  { roles: ['all_ems_data_entry'], ems: 'all', hosp: [], emsPhi: 'all', hospPhi: [], write: true },
  'dummy-all-hosp-entry': { roles: ['all_hospital_data_entry'], ems: [], hosp: 'all', emsPhi: [], hospPhi: 'all' },
  'dummy-all-read':       { roles: ['all_read_only'], ems: 'all', hosp: 'all', emsPhi: [], hospPhi: [], readOnly: true },
  'dummy-all-ems-read':   { roles: ['all_ems_read_only'], ems: 'all', hosp: [], emsPhi: [], hospPhi: [], readOnly: true },
  'dummy-all-hosp-read':  { roles: ['all_hospital_read_only'], ems: [], hosp: 'all', emsPhi: [], hospPhi: [], readOnly: true },
  'dummy-ems-entry':      { roles: ['ems_data_entry'], ems: ['A'], hosp: [], emsPhi: ['A'], hospPhi: [] },
  'dummy-hosp-entry':     { roles: ['hospital_data_entry'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: ['X'] },
  'dummy-ems-read':       { roles: ['ems_read_only'], ems: ['A'], hosp: [], emsPhi: [], hospPhi: [], readOnly: true },
  'dummy-hosp-read':      { roles: ['hospital_read_only'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: [], readOnly: true },
  'dummy-agency-admin':   { roles: ['agency_admin'], ems: ['A'], hosp: [], emsPhi: ['A'], hospPhi: [] },
  'dummy-hosp-admin':     { roles: ['hospital_admin'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: ['X'] },
  'dummy-mixed':          { roles: ['ems_read_only', 'ems_data_entry', 'hospital_data_entry', 'hospital_read_only'], ems: ['A', 'B'], hosp: ['X', 'Y'], emsPhi: ['B'], hospPhi: ['X'] },
  'dummy-nogrant':        { roles: [], ems: [], hosp: [], emsPhi: [], hospPhi: [] },
};

const admin = 'dummy-admin';
const agencies = (await get(admin, '/api/agencies')).json;
const facilities = (await get(admin, '/api/facilities')).json;
const ID = {
  A: agencies.find(a => a.name.includes('Alpha')).id, B: agencies.find(a => a.name.includes('Bravo')).id,
  X: facilities.find(f => f.name.includes('Xray')).id, Y: facilities.find(f => f.name.includes('Yankee')).id,
};
const allResponses = (await get(admin, '/api/responses')).json;
const allFollowups = (await get(admin, '/api/followups')).json;
const inScope = (scope, id) => scope === 'all' || scope.some(k => ID[k] === id);
// An EMS response is visible through its own agency, or through a linked PCR of the same patient.
const visibleResponse = (scope, r) => inScope(scope, r.agency_id) || allResponses.some(x => x.case_id === r.case_id && inScope(scope, x.agency_id));
const patients = new Set(allResponses.map(r => r.case_id)).size;
console.log(`dummy data: ${allResponses.length} PCRs for ${patients} patients, ${allFollowups.length} follow-ups`);
check('the dummy data has linked PCRs', patients < allResponses.length);
check('dummy data is loaded', allResponses.length > 0 && allFollowups.length > 0);

// 1. No token, no access.
check('no token -> 401', (await get(null, '/api/responses')).status === 401);

// 2. Every role: sign-in, grants, the records each grant gives, and identifiers.
for (const [user, expect] of Object.entries(USERS)) {
  const me = await get(user, '/api/me');
  check(`${user}: signs in`, me.status === 200);
  check(`${user}: holds ${expect.roles.join('+') || 'no grants'}`, JSON.stringify(me.json.grants.map(g => g.role).sort()) === JSON.stringify([...expect.roles].sort()));

  const responses = await get(user, '/api/responses');
  const wantR = allResponses.filter(r => visibleResponse(expect.ems, r));
  check(`${user}: sees exactly the EMS responses of its grants and their linked PCRs (${wantR.length})`,
    responses.status === 200 && responses.json.length === wantR.length && responses.json.every(r => visibleResponse(expect.ems, r)), `got ${responses.json?.length}`);
  check(`${user}: EMS identifiers only where a Data Entry or Admin grant covers the record`,
    responses.json.every(r => (r.pcr_number !== null) === inScope(expect.emsPhi, r.agency_id)));
  if (!expect.emsPhi.length) check(`${user}: no EMS identifier anywhere in the response list`, !responses.text.includes('DUMMY-PCR') && !responses.text.includes('DUMMY-INC'));

  const followups = await get(user, '/api/followups');
  const wantF = allFollowups.filter(f => inScope(expect.hosp, f.facility_id));
  check(`${user}: sees exactly the follow-ups of its grants (${wantF.length})`,
    followups.status === 200 && followups.json.length === wantF.length && followups.json.every(f => inScope(expect.hosp, f.facility_id)), `got ${followups.json?.length}`);
  check(`${user}: MRN only where a Data Entry or Admin grant covers the record`,
    followups.json.every(f => (f.mrn !== null) === inScope(expect.hospPhi, f.facility_id)));
  if (!expect.hospPhi.length) check(`${user}: no MRN anywhere in the follow-up list`, !followups.text.includes('DUMMY-MRN'));

  // Single records: a visible record opens; identifiers follow the same rule; an invisible record is 404.
  const visible = wantR.find(r => inScope(expect.ems, r.agency_id)), hidden = allResponses.find(r => !visibleResponse(expect.ems, r));
  const linkedOnly = wantR.find(r => !inScope(expect.ems, r.agency_id));
  if (visible) {
    const one = await get(user, `/api/responses/${visible.id}`);
    check(`${user}: opens a response in scope`, one.status === 200);
    check(`${user}: response identifiers ${inScope(expect.emsPhi, visible.agency_id) ? 'shown' : 'absent'}`,
      (one.json.identifiers !== null) === inScope(expect.emsPhi, visible.agency_id) && (inScope(expect.emsPhi, visible.agency_id) || !one.text.includes('DUMMY-PCR')));
  }
  if (linkedOnly) {
    const one = await get(user, `/api/responses/${linkedOnly.id}`);
    check(`${user}: opens another agency's linked PCR read-only, without identifiers`, one.status === 200 && one.json.canWrite === false && one.json.identifiers === null && !/DUMMY-(PCR|INC)/.test(one.text));
    check(`${user}: cannot edit another agency's linked PCR`, [403, 404].includes((await call(user, 'PUT', `/api/responses/${linkedOnly.id}`, { agency_id: linkedOnly.agency_id, unit_notified_at: linkedOnly.unit_notified_at })).status));
  }
  if (hidden) check(`${user}: cannot open a response out of scope`, (await get(user, `/api/responses/${hidden.id}`)).status === 404);
  const visibleF = wantF[0], hiddenF = allFollowups.find(f => !inScope(expect.hosp, f.facility_id));
  if (visibleF) {
    const one = await get(user, `/api/followups/${visibleF.id}`);
    check(`${user}: follow-up identifiers ${inScope(expect.hospPhi, visibleF.facility_id) ? 'shown' : 'absent'}`,
      one.status === 200 && (one.json.identifiers !== null) === inScope(expect.hospPhi, visibleF.facility_id) && (inScope(expect.hospPhi, visibleF.facility_id) || !one.text.includes('DUMMY-')));
  }
  if (hiddenF) check(`${user}: cannot open a follow-up out of scope`, (await get(user, `/api/followups/${hiddenF.id}`)).status === 404);

  // Read Only (and no-grant) accounts cannot write anything.
  if (expect.readOnly || !expect.roles.length) {
    const r = await call(user, 'POST', '/api/responses', { agency_id: ID.A, unit_notified_at: new Date().toISOString() });
    check(`${user}: cannot create an EMS response`, r.status === 403);
    if (visible) {
      check(`${user}: cannot edit an EMS response`, (await call(user, 'PUT', `/api/responses/${visible.id}`, { agency_id: visible.agency_id, unit_notified_at: visible.unit_notified_at })).status === 403);
      check(`${user}: cannot delete an EMS response`, (await call(user, 'DELETE', `/api/responses/${visible.id}`)).status === 403);
    }
    if (visibleF) check(`${user}: cannot delete a follow-up`, (await call(user, 'DELETE', `/api/followups/${visibleF.id}`)).status === 403);
    check(`${user}: cannot create a program form`, (await call(user, 'POST', '/api/program/annual', { agency_id: ID.A, stat_year: 2031 })).status === 403);
  }
  if (user !== admin) {
    check(`${user}: cannot open the admin user list`, (await get(user, '/api/admin/users')).status === 403);
    check(`${user}: cannot add an agency`, (await call(user, 'POST', '/api/agencies', { state: 'GA', state_agency_id: 'DUMMY-T', name: 'DUMMY nope' })).status === 403);
    check(`${user}: cannot add a hospital`, (await call(user, 'POST', '/api/facilities', { state: 'GA', name: 'DUMMY nope' })).status === 403);
  }
  const report = await call(user, 'POST', '/api/report-token');
  check(`${user}: dashboard link ${expect.roles.length ? 'issued' : 'refused'}`, expect.roles.length ? report.status === 200 && report.json.url.includes('token=') : report.status === 403);
}

// 3. Data Entry: create, edit and delete inside its scope; nothing outside it. NASEMSO rule.
const now = new Date().toISOString();
const tx = { started_at: now, product_code: '33389009', volume: 500 };
const entry = 'dummy-ems-entry';
const base = { agency_id: ID.A, unit_notified_at: now, identifiers: { pcr_number: 'DUMMY-PCR-TEST', incident_number: 'DUMMY-INC-TEST' } };
check('NASEMSO rule: blood product without the transfusion procedure is refused',
  (await call(entry, 'POST', '/api/responses', { ...base, transfusions: [tx, tx] })).status === 400);
check('NASEMSO rule: transfusion procedure without a blood product is refused',
  (await call(entry, 'POST', '/api/responses', { ...base, procedures: [{ procedure_code: '116859006' }] })).status === 400);
const created = await call(entry, 'POST', '/api/responses', { ...base, destination_facility_id: ID.X, incident_city: 'Rome', incident_zip: '30161', transfusions: [tx, { ...tx, product_code: '71493000' }], procedures: [{ procedure_code: '116859006', performed_at: now }] });
check('EMS Data Entry: creates a response with two transfusions in its agency', created.status === 200, created.text);
const rid = created.json?.id;
const loaded = await get(entry, `/api/responses/${rid}`);
check('two transfusions are two rows, with the transfusion procedure', loaded.json?.doc.transfusions.length === 2 && loaded.json.doc.procedures.some(p => p.procedure_code === '116859006'));
check('EMS Data Entry: sees the identifiers it entered', loaded.json?.identifiers?.pcr_number === 'DUMMY-PCR-TEST');
check('a record made under a dummy agency is dummy', loaded.json?.doc.is_dummy === true);
check('EMS Data Entry: edits its response', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'edited', identifiers: loaded.json.identifiers })).status === 200);
check('a bad code is refused', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, sex: 'not-a-code' })).status === 400);
check('the incident state must be an ANSI state code', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, incident_state: 'GA' })).status === 400);
check('EMS Data Entry: cannot create in another agency', (await call(entry, 'POST', '/api/responses', { ...base, agency_id: ID.B })).status === 403);
const bravo = allResponses.find(r => r.agency_id === ID.B && !allResponses.some(x => x.case_id === r.case_id && x.agency_id === ID.A));
check('EMS Data Entry: cannot edit a response of another agency', [403, 404].includes((await call(entry, 'PUT', `/api/responses/${bravo.id}`, { agency_id: ID.B, unit_notified_at: now })).status));
check('EMS Data Entry: cannot move a response to another agency', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, agency_id: ID.B })).status === 403);
check('identifiers are the PCR, incident and response numbers only', JSON.stringify(Object.keys(loaded.json?.identifiers ?? {}).sort()) === JSON.stringify(['incident_number', 'pcr_number', 'response_number']));
check('scene city and ZIP code are not identifiers: Read Only sees them', await (async () => {
  const r = await get('dummy-ems-read', `/api/responses/${rid}`); return r.json?.doc.incident_zip === '30161' && r.json.doc.incident_city === 'Rome'; })());
check('EMS Read Only in the same agency sees the new response without identifiers', await (async () => {
  const r = await get('dummy-ems-read', `/api/responses/${rid}`); return r.status === 200 && r.json.identifiers === null && !r.text.includes('DUMMY-PCR-TEST'); })());
check('mixed grants: read only in Alpha, so no edit there', (await call('dummy-mixed', 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'x' })).status === 403);
const mixedNew = await call('dummy-mixed', 'POST', '/api/responses', { agency_id: ID.B, unit_notified_at: now });
check('mixed grants: data entry in Bravo, so create there', mixedNew.status === 200);
check('mixed grants: delete in Bravo', (await call('dummy-mixed', 'DELETE', `/api/responses/${mixedNew.json?.id}`)).status === 200);

// 3b. Linking PCRs across agencies. Alpha transports (master record); Bravo's first-response unit gave more blood.
const other = await call('dummy-mixed', 'POST', '/api/responses', { agency_id: ID.B, unit_notified_at: now, transport_disposition: '4230005',
  identifiers: { pcr_number: 'DUMMY-PCR-TEST-B', incident_number: 'DUMMY-INC-TEST-B' },
  transfusions: [tx], procedures: [{ procedure_code: '116859006', performed_at: now }] });
check('a second agency enters its own PCR for the same patient', other.status === 200, other.text);
const oid = other.json?.id;
await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'edited', transport_disposition: '4230001', identifiers: loaded.json.identifiers });
check('before linking, Alpha cannot open Bravo\'s PCR', (await get(entry, `/api/responses/${oid}`)).status === 404);
const candidates = await get(entry, `/api/responses/${rid}/links`);
check('the linking menu offers PCRs of other agencies near the same time', candidates.status === 200 && candidates.json.some(c => c.response_id === oid));
check('candidates carry no identifiers', !/DUMMY-(PCR|INC)/.test(candidates.text));
const byNumber = await get(entry, `/api/responses/${rid}/links?number=DUMMY-PCR-TEST-B`);
check('a PCR can be found by its exact PCR number', byNumber.status === 200 && byNumber.json.length === 1 && byNumber.json[0].response_id === oid);
check('Read Only cannot use the linking menu', (await get('dummy-ems-read', `/api/responses/${rid}/links`)).status === 403);
check('Read Only cannot link', (await call('dummy-ems-read', 'POST', `/api/responses/${rid}/links`, { other_id: oid })).status === 403);
check('Hospital Data Entry cannot link', [403, 404].includes((await call('dummy-hosp-entry', 'POST', `/api/responses/${rid}/links`, { other_id: oid })).status));
check('a dummy PCR cannot be linked to nothing', (await call(entry, 'POST', `/api/responses/${rid}/links`, {})).status === 400);
const linked = await call(entry, 'POST', `/api/responses/${rid}/links`, { other_id: oid });
check('EMS Data Entry links its PCR to the other agency\'s PCR', linked.status === 200, linked.text);
const mine = await get(entry, `/api/responses/${rid}`);
check('the patient now has two PCRs, and the transporting unit\'s PCR is the master record',
  mine.json.patient.pcrs.length === 2 && mine.json.patient.pcrs.find(p => p.is_master)?.id === rid);
const theirs = await get(entry, `/api/responses/${oid}`);
check('after linking, Alpha reads Bravo\'s PCR without identifiers and cannot edit it',
  theirs.status === 200 && theirs.json.canWrite === false && theirs.json.identifiers === null && !theirs.text.includes('DUMMY-PCR-TEST-B'));
check('Alpha cannot edit Bravo\'s linked PCR', [403, 404].includes((await call(entry, 'PUT', `/api/responses/${oid}`, { ...theirs.json.doc, notes: 'x' })).status));
check('Alpha Read Only also sees the linked PCR', (await get('dummy-ems-read', `/api/responses/${oid}`)).status === 200);
check('Bravo sees Alpha\'s PCR the same way', await (async () => { const r = await get('dummy-mixed', `/api/responses/${rid}`); return r.status === 200 && r.json.patient.pcrs.length === 2; })());
check('either agency can choose the master record', (await call('dummy-mixed', 'POST', `/api/responses/${oid}/master`)).status === 200
  && (await get(entry, `/api/responses/${rid}`)).json.patient.pcrs.find(p => p.is_master)?.id === oid);
await call(entry, 'POST', `/api/responses/${rid}/master`);
check('Read Only cannot change the master record', (await call('dummy-ems-read', 'POST', `/api/responses/${oid}/master`)).status === 403);
check('unlinking gives the PCR its own patient again', (await call(entry, 'DELETE', `/api/responses/${oid}/links`)).status === 200
  && (await get(entry, `/api/responses/${oid}`)).status === 404 && (await get(entry, `/api/responses/${rid}`)).json.patient.pcrs.length === 1);
check('a PCR that is not linked cannot be unlinked', (await call(entry, 'DELETE', `/api/responses/${rid}/links`)).status === 400);
check('the PCRs are linked again for the follow-up checks', (await call('dummy-mixed', 'POST', `/api/responses/${oid}/links`, { other_id: rid })).status === 200);

// 4. Hospital follow-up: linked by PCR number and incident number, limited to the user's hospital.
const hosp = 'dummy-hosp-entry';
const link = { facility_id: ID.X, pcr_number: 'DUMMY-PCR-TEST', incident_number: 'DUMMY-INC-TEST' };
const found = await call(hosp, 'POST', '/api/followups/lookup', link);
check('Hospital Data Entry: finds the patient by PCR and incident number', found.status === 200 && found.json.found === true && found.json.summary?.transfusion_count === 3 && found.json.summary?.pcr_count === 2);
check('the patient is also found by the other agency\'s PCR number', (await call(hosp, 'POST', '/api/followups/lookup', { facility_id: ID.X, pcr_number: 'DUMMY-PCR-TEST-B', incident_number: 'DUMMY-INC-TEST-B' })).json?.case_id === found.json.case_id);
check('wrong incident number finds nothing', (await call(hosp, 'POST', '/api/followups/lookup', { ...link, incident_number: 'nope' })).json?.found === false);
check('Hospital Data Entry: cannot search for another hospital', (await call(hosp, 'POST', '/api/followups/lookup', { ...link, facility_id: ID.Y })).status === 403);
check('EMS Data Entry: cannot search for follow-up', (await call(entry, 'POST', '/api/followups/lookup', link)).status === 403);
const fu = await call(hosp, 'POST', '/api/followups', { facility_id: ID.X, identifiers: { pcr_number: 'DUMMY-PCR-TEST', incident_number: 'DUMMY-INC-TEST', mrn: 'DUMMY-MRN-TEST' },
  ed_arrival_at: now, ed_disposition: '8', alive_at_arrival: 'yes', labs: [{ lab_type: 'hemoglobin', value: 9.1, units: 'g/dL' }], reactions: [{ reaction_type: 'allergic' }] });
check('Hospital Data Entry: creates the follow-up', fu.status === 200, fu.text);
const fuLoaded = await get(hosp, `/api/followups/${fu.json?.id}`);
check('follow-up holds the MRN, the lab and the reaction', fuLoaded.json?.identifiers?.mrn === 'DUMMY-MRN-TEST' && fuLoaded.json.doc.labs.length === 1 && fuLoaded.json.doc.reactions.length === 1);
check('the follow-up covers both PCRs and shows the master record\'s PCR number', fuLoaded.json?.pcrs.length === 2 && fuLoaded.json.identifiers.pcr_number === 'DUMMY-PCR-TEST' && fuLoaded.json.summary.pcr_count === 2);
check('a second follow-up for the same patient is refused', (await call(hosp, 'POST', '/api/followups', { facility_id: ID.X, identifiers: link })).status === 409);
check('Hospital Read Only sees the follow-up without the MRN', await (async () => {
  const r = await get('dummy-hosp-read', `/api/followups/${fu.json?.id}`); return r.status === 200 && r.json.identifiers === null && !r.text.includes('DUMMY-MRN-TEST'); })());
check('Hospital Data Entry: cannot open the EMS response itself', (await get(hosp, `/api/responses/${rid}`)).status === 404);
check('EMS Data Entry: cannot open the hospital follow-up', (await get(entry, `/api/followups/${fu.json?.id}`)).status === 404);
check('Hospital Data Entry: edits the follow-up', (await call(hosp, 'PUT', `/api/followups/${fu.json?.id}`, { ...fuLoaded.json.doc, alive_30d: 'yes', identifiers: { mrn: 'DUMMY-MRN-TEST2' } })).status === 200);
check('Hospital Data Entry: deletes the follow-up', (await call(hosp, 'DELETE', `/api/followups/${fu.json?.id}`)).status === 200);

// 5. Agency Admin and Hospital Admin: edit their own record's information, not its identity, and nothing else.
const aa = 'dummy-agency-admin';
const alpha = (await get(aa, `/api/agencies/${ID.A}`)).json.doc;
check('Agency Admin: edits its agency information', (await call(aa, 'PUT', `/api/agencies/${ID.A}`, { ...alpha, phone: '000-000-0000', state: '01', state_agency_id: 'CHANGED', active: false })).status === 200);
const alphaAfter = (await get(admin, `/api/agencies/${ID.A}`)).json.doc;
check('Agency Admin: cannot change the state, state ID or active flag', alphaAfter.phone === '000-000-0000' && alphaAfter.state === '13' && alphaAfter.state_agency_id === 'DUMMY-001' && alphaAfter.active === true);
check('Agency Admin: cannot edit another agency', (await call(aa, 'PUT', `/api/agencies/${ID.B}`, { ...alpha })).status === 403);
check('EMS Data Entry: cannot edit agency information', (await call(entry, 'PUT', `/api/agencies/${ID.A}`, { ...alpha })).status === 403);
const ha = 'dummy-hosp-admin';
const xray = (await get(ha, `/api/facilities/${ID.X}`)).json.doc;
check('Hospital Admin: edits its hospital information', (await call(ha, 'PUT', `/api/facilities/${ID.X}`, { ...xray, phone: '000-000-0001', state: '01', location_codes: [] })).status === 200);
const xrayAfter = (await get(admin, `/api/facilities/${ID.X}`)).json.doc;
check('Hospital Admin: cannot change the state or the location codes', xrayAfter.phone === '000-000-0001' && xrayAfter.state === '13' && xrayAfter.location_codes.length === 2);
check('Hospital Admin: cannot edit another hospital', (await call(ha, 'PUT', `/api/facilities/${ID.Y}`, { ...xray })).status === 403);

// 6. Admin menu: agencies, hospitals and grants.
const newAgency = await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DUMMY-TEST', name: 'DUMMY Test Agency', time_zone: '1027005', is_phbt_program: true, active: true });
check('an agency needs a time zone', (await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DUMMY-TZ', name: 'DUMMY No Zone' })).status === 400);
check('a state must be an ANSI state code from the list', (await call(admin, 'POST', '/api/agencies', { state: 'GA', state_agency_id: 'DUMMY-ST', name: 'DUMMY Bad State', time_zone: '1027005' })).status === 400);
check('Admin: adds an agency', newAgency.status === 200, newAgency.text);
check('Admin: a second agency with the same state and state ID is refused', (await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DUMMY-TEST', name: 'DUMMY Twin', time_zone: '1027005' })).status === 409);
check('Admin: deactivates the agency', (await call(admin, 'PUT', `/api/agencies/${newAgency.json?.id}`, { state: '13', state_agency_id: 'DUMMY-TEST', name: 'DUMMY Test Agency', time_zone: '1027005', active: false })).status === 200);
check('Admin: removes the agency', (await call(admin, 'DELETE', `/api/agencies/${newAgency.json?.id}`)).status === 200);
check('Admin: an agency with records cannot be removed, only deactivated', (await call(admin, 'DELETE', `/api/agencies/${ID.A}`)).status === 409);
const newHospital = await call(admin, 'POST', '/api/facilities', { state: '13', name: 'DUMMY Test Hospital', time_zone: '1027005', active: true, location_codes: [{ state: '13', code: 'DUMMY-T01' }] });
check('Admin: adds a hospital with a location code', newHospital.status === 200, newHospital.text);
check('Admin: removes the hospital', (await call(admin, 'DELETE', `/api/facilities/${newHospital.json?.id}`)).status === 200);
const users = (await get(admin, '/api/admin/users')).json;
const nobody = users.find(u => u.username === 'dummy-nogrant');
const grant = await call(admin, 'POST', '/api/admin/grants', { user_id: nobody.id, role: 'ems_read_only', agency_id: ID.B });
check('Admin: gives a grant', grant.status === 200, grant.text);
const current = (await get(admin, '/api/responses')).json;   // includes the PCRs made by this test
const bravoNow = current.filter(r => r.agency_id === ID.B || current.some(x => x.case_id === r.case_id && x.agency_id === ID.B)).length;
check('the new grant takes effect at once', (await get('dummy-nogrant', '/api/responses')).json.length === bravoNow);
check('Admin: a scoped role without a scope is refused', (await call(admin, 'POST', '/api/admin/grants', { user_id: nobody.id, role: 'hospital_read_only' })).status === 400);
check('Admin: removes the grant', (await call(admin, 'DELETE', `/api/admin/grants/${grant.json?.id}`)).status === 200);
check('the removed grant stops working at once', (await get('dummy-nogrant', '/api/responses')).json.length === 0);
const ownAdmin = users.find(u => u.username === admin).grants.find(g => g.role === 'admin');
check('Admin: cannot remove their own Admin grant', (await call(admin, 'DELETE', `/api/admin/grants/${ownAdmin.id}`)).status === 400);

// 7. Program forms: draft, submit, and logged edits after submission.
const annual = await call(entry, 'POST', '/api/program/annual', { agency_id: ID.A, stat_year: 2031, transport_volume: 100 });
check('EMS Data Entry: saves an annual form as draft', annual.status === 200, annual.text);
const aid = annual.json?.id;
check('annual form is a draft', (await get(entry, `/api/program/annual/${aid}`)).json?.doc.status === 'draft');
check('one annual form per agency per year', (await call(entry, 'POST', '/api/program/annual', { agency_id: ID.A, stat_year: 2031 })).status === 409);
check('EMS Data Entry: submits the annual form', (await call(entry, 'PUT', `/api/program/annual/${aid}`, { agency_id: ID.A, stat_year: 2031, transport_volume: 100, status: 'submitted' })).status === 200);
await call(entry, 'PUT', `/api/program/annual/${aid}`, { agency_id: ID.A, stat_year: 2031, transport_volume: 150, status: 'submitted' });
const annualAfter = (await get(entry, `/api/program/annual/${aid}`)).json;
check('an edit after submission is logged', annualAfter.doc.status === 'submitted' && annualAfter.doc.submitted_at && annualAfter.log.length >= 1);
check('EMS Read Only reads the form', (await get('dummy-ems-read', `/api/program/annual/${aid}`)).status === 200);
check('a hospital user does not see program forms', (await get(hosp, '/api/program/annual')).json.length === 0);
const regional = (await get(admin, '/api/suppliers')).json.find(x => x.name === 'DUMMY Regional Blood Center');
const monthly = await call(entry, 'POST', '/api/program/monthly', { agency_id: ID.A, report_year: 2031, report_month: 1, program_status: 'active', transport_volume: 50,
  inventory: [{ product_category: 'whole_blood', supplier_id: regional.id, units_received: 6, units_on_hand: 4 }, { product_category: 'prbc', units_received: 2 }] });
check('EMS Data Entry: saves a monthly report with inventory rows by product and supplier', monthly.status === 200, monthly.text);
const mrec = (await get(entry, `/api/program/monthly/${monthly.json?.id}`)).json;
check('monthly report holds its inventory rows', mrec?.doc.inventory.length === 2 && mrec.doc.inventory.some(i => i.supplier_id === regional.id));
check('units and patients transfused are counted from the PCRs, not entered', typeof mrec?.calculated?.units_transfused === 'number' && typeof mrec.calculated.patients_transfused === 'number'
  && !('patients_transfused' in mrec.doc) && !('units_transfused' in (mrec.doc.inventory[0] ?? {})));
check('the same product and supplier cannot be listed twice in one month', (await call(entry, 'PUT', `/api/program/monthly/${monthly.json?.id}`, { ...mrec.doc,
  inventory: [{ product_category: 'prbc' }, { product_category: 'prbc' }] })).status === 409);
const lastYear = new Date().getFullYear() - 1;
const calc = (await get(entry, `/api/program-calc?agency_id=${ID.A}&year=${lastYear}`)).json;
check('annual statistics are calculated from twelve submitted monthly reports', calc?.complete === true && calc.months_submitted === 12 && calc.values.transport_volume > 0 && calc.values.service_area_population > 0);
const partial = (await get(entry, `/api/program-calc?agency_id=${ID.A}&year=2031`)).json;
check('the annual calculation waits until all twelve months are submitted', partial?.complete === false && partial.months_submitted === 0);
check('another agency\'s monthly reports cannot be used', (await get(entry, `/api/program-calc?agency_id=${ID.B}&year=${lastYear}`)).status === 403);
check('month 13 is refused', (await call(entry, 'POST', '/api/program/monthly', { agency_id: ID.A, report_year: 2031, report_month: 13 })).status === 400);
// 7b. Blood suppliers: one shared list. An Agency Admin requests, an Admin approves or merges.
const suppliers = (await get(admin, '/api/suppliers')).json;
const pending = suppliers.find(x => x.status === 'requested');
check('the supplier list holds approved suppliers and a request', suppliers.filter(x => x.status === 'approved').length >= 2 && !!pending);
check('an agency sees approved suppliers but not another agency\'s request', await (async () => {
  const r = (await get('dummy-ems-read', '/api/suppliers')).json; return r.length >= 2 && r.every(x => x.status === 'approved'); })());
check('the requesting agency sees its own request', (await get('dummy-mixed', '/api/suppliers')).json.some(x => x.id === pending.id));
check('EMS Data Entry cannot request a supplier', (await call(entry, 'POST', '/api/suppliers', { name: 'DUMMY Nope', supplier_type: 'other', requested_by_agency_id: ID.A })).status === 403);
const request = await call(aa, 'POST', '/api/suppliers', { name: 'DUMMY Requested Blood Bank', supplier_type: 'hospital_blood_bank', status: 'approved', requested_by_agency_id: ID.A, request_note: 'test' });
check('Agency Admin requests a supplier', request.status === 200, request.text);
const requested = (await get(admin, '/api/suppliers')).json.find(x => x.id === request.json?.id);
check('a request is never approved by the requester', requested?.status === 'requested' && requested.requested_by_agency === 'DUMMY Alpha County EMS');
check('Agency Admin cannot approve', (await call(aa, 'POST', `/api/suppliers/${request.json?.id}/approve`)).status === 403);
check('Agency Admin cannot edit a supplier', (await call(aa, 'PUT', `/api/suppliers/${regional.id}`, { name: 'DUMMY Changed', supplier_type: 'other' })).status === 403);
check('Admin approves the request', (await call(admin, 'POST', `/api/suppliers/${request.json?.id}/approve`)).status === 200
  && (await get(entry, '/api/suppliers')).json.find(x => x.id === request.json?.id)?.status === 'approved');
check('a facility number must be five characters', (await call(admin, 'POST', '/api/suppliers', { name: 'DUMMY Bad FIN', supplier_type: 'other', isbt_fin: 'TOO-LONG' })).status === 400);
const fin = await call(admin, 'POST', '/api/suppliers', { name: 'DUMMY FIN Supplier', supplier_type: 'community_blood_center', isbt_fin: 'd9999', fda_fei_number: '0000000099' });
check('Admin adds a supplier with its ISBT 128 facility number', fin.status === 200, fin.text);
const withUnit = await call(entry, 'POST', '/api/responses', { agency_id: ID.A, unit_notified_at: now, transfusions: [{ ...tx, unit_number: 'D999926000001' }], procedures: [{ procedure_code: '116859006' }] });
const unitDoc = (await get(entry, `/api/responses/${withUnit.json?.id}`)).json?.doc;
check('a unit number fills in the supplier from its facility number', unitDoc?.transfusions[0].supplier_id === fin.json?.id);
check('a supplier in use cannot be removed', (await call(admin, 'DELETE', `/api/suppliers/${fin.json?.id}`)).status === 409);
check('Admin merges a duplicate request into the listed supplier', (await call(admin, 'POST', `/api/suppliers/${pending.id}/merge`, { into_id: regional.id })).status === 200
  && !(await get(admin, '/api/suppliers')).json.some(x => x.id === pending.id));
await call(entry, 'DELETE', `/api/responses/${withUnit.json?.id}`);
check('Admin removes unused suppliers', (await call(admin, 'DELETE', `/api/suppliers/${fin.json?.id}`)).status === 200 && (await call(admin, 'DELETE', `/api/suppliers/${request.json?.id}`)).status === 200);

// 7c. Local time: each agency and hospital has its own time zone; a linked PCR is read in the master record's zone.
const refs = (await get(admin, '/api/refs')).json;
check('agencies carry their time zone', refs.agencies.find(a => a.name.includes('Alpha')).zone === 'America/New_York' && refs.agencies.find(a => a.name.includes('Charlie')).zone === 'America/Chicago');
check('states are shown by their postal abbreviation', refs.agencies.find(a => a.name.includes('Charlie')).state === 'AL' && refs.facilities.find(f => f.name.includes('Xray')).state === 'GA');
const flown = allResponses.find(r => r.agency_name.includes('Charlie'));
const flownPcrs = (await get(admin, `/api/responses/${flown.id}`)).json.patient.pcrs;
check('a ground PCR in another time zone is converted to the flight\'s (master) time zone', flownPcrs.length === 2
  && flownPcrs.every(p => p.master_zone === 'America/Chicago') && flownPcrs.some(p => p.zone === 'America/New_York'));

check('EMS Data Entry: deletes its program forms', (await call(entry, 'DELETE', `/api/program/annual/${aid}`)).status === 200 && (await call(entry, 'DELETE', `/api/program/monthly/${monthly.json?.id}`)).status === 200);

// clean up the test response
check('EMS Data Entry: deletes its response', (await call(entry, 'DELETE', `/api/responses/${rid}`)).status === 200);
check('the other agency\'s PCR stays, as a patient of its own', await (async () => { const r = await get('dummy-mixed', `/api/responses/${oid}`); return r.status === 200 && r.json.patient.pcrs.length === 1 && r.json.patient.pcrs[0].is_master; })());
check('the other agency deletes its PCR', (await call('dummy-mixed', 'DELETE', `/api/responses/${oid}`)).status === 200);
check('the deleted response is gone', (await get(admin, `/api/responses/${rid}`)).status === 404);

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);

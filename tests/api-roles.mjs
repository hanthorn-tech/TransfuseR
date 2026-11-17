#!/usr/bin/env node
// Acceptance test for roles, scopes and identifiers. Needs the stack running with the demo data loaded:
//   make demo && node tests/api-roles.mjs
// Every user signs in at the OIDC provider and calls the API with their own token.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const env = Object.fromEntries(fs.readFileSync(path.join(root, '.env'), 'utf8').split('\n')
  .filter(l => l && !l.startsWith('#') && l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));
for (const k of ['PUBLIC_WEB_URL', 'PUBLIC_AUTH_URL', 'OIDC_ISSUER']) if (process.env[k]) env[k] = process.env[k];   // e.g. the LAN addresses when the public ones are limited
const WEB = env.PUBLIC_WEB_URL || `http://${env.PUBLIC_HOST}:${env.WEB_PORT}`;
const ISSUER = env.OIDC_ISSUER || `${env.PUBLIC_AUTH_URL || `http://${env.PUBLIC_HOST}:${env.KEYCLOAK_PORT}`}/realms/transfuser`;

let passed = 0, failed = 0;
const check = (name, ok, detail = '') => { if (ok) passed++; else { failed++; console.log(`FAIL  ${name} ${detail}`); } };

const tokens = {};
async function token(user) {
  if (tokens[user]) return tokens[user];
  const res = await fetch(`${ISSUER}/protocol/openid-connect/token`, { method: 'POST', body: new URLSearchParams({
    grant_type: 'password', client_id: env.OIDC_CLIENT_ID, client_secret: env.OIDC_CLIENT_SECRET, username: user, password: env.DEMO_PASSWORD, scope: 'openid' }) });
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

// user -> [roles], EMS scope, hospital scope, PHI on EMS, PHI on hospital. 'A' = DEMO Alpha, 'B' = Bravo, 'X' = Xray, 'Y' = Yankee.
const USERS = {
  'demo-admin':          { roles: ['admin'], ems: 'all', hosp: 'all', emsPhi: 'all', hospPhi: 'all', write: true },
  'demo-all-entry':      { roles: ['all_data_entry'], ems: 'all', hosp: 'all', emsPhi: 'all', hospPhi: 'all', write: true },
  'demo-all-ems-entry':  { roles: ['all_ems_data_entry'], ems: 'all', hosp: [], emsPhi: 'all', hospPhi: [], write: true },
  'demo-all-hosp-entry': { roles: ['all_hospital_data_entry'], ems: [], hosp: 'all', emsPhi: [], hospPhi: 'all' },
  'demo-all-read':       { roles: ['all_read_only'], ems: 'all', hosp: 'all', emsPhi: [], hospPhi: [], readOnly: true },
  'demo-all-ems-read':   { roles: ['all_ems_read_only'], ems: 'all', hosp: [], emsPhi: [], hospPhi: [], readOnly: true },
  'demo-all-hosp-read':  { roles: ['all_hospital_read_only'], ems: [], hosp: 'all', emsPhi: [], hospPhi: [], readOnly: true },
  'demo-ems-entry':      { roles: ['ems_data_entry'], ems: ['A'], hosp: [], emsPhi: ['A'], hospPhi: [] },
  'demo-hosp-entry':     { roles: ['hospital_data_entry'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: ['X'] },
  'demo-ems-read':       { roles: ['ems_read_only'], ems: ['A'], hosp: [], emsPhi: [], hospPhi: [], readOnly: true },
  'demo-hosp-read':      { roles: ['hospital_read_only'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: [], readOnly: true },
  'demo-agency-admin':   { roles: ['agency_admin'], ems: ['A'], hosp: [], emsPhi: ['A'], hospPhi: [] },
  'demo-hosp-admin':     { roles: ['hospital_admin'], ems: [], hosp: ['X'], emsPhi: [], hospPhi: ['X'] },
  'demo-mixed':          { roles: ['ems_read_only', 'ems_data_entry', 'hospital_data_entry', 'hospital_read_only'], ems: ['A', 'B'], hosp: ['X', 'Y'], emsPhi: ['B'], hospPhi: ['X'] },
  'demo-nogrant':        { roles: [], ems: [], hosp: [], emsPhi: [], hospPhi: [] },
};

const admin = 'demo-admin';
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
console.log(`demo data: ${allResponses.length} PCRs for ${patients} patients, ${allFollowups.length} follow-ups`);
check('the demo data has linked PCRs', patients < allResponses.length);
check('demo data is loaded', allResponses.length > 0 && allFollowups.length > 0);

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
  if (!expect.emsPhi.length) check(`${user}: no EMS identifier anywhere in the response list`, !responses.text.includes('DEMO-PCR') && !responses.text.includes('DEMO-INC'));

  const followups = await get(user, '/api/followups');
  const wantF = allFollowups.filter(f => inScope(expect.hosp, f.facility_id));
  check(`${user}: sees exactly the follow-ups of its grants (${wantF.length})`,
    followups.status === 200 && followups.json.length === wantF.length && followups.json.every(f => inScope(expect.hosp, f.facility_id)), `got ${followups.json?.length}`);
  check(`${user}: MRN only where a Data Entry or Admin grant covers the record`,
    followups.json.every(f => (f.mrn !== null) === inScope(expect.hospPhi, f.facility_id)));
  if (!expect.hospPhi.length) check(`${user}: no MRN anywhere in the follow-up list`, !followups.text.includes('DEMO-MRN'));

  // Single records: a visible record opens; identifiers follow the same rule; an invisible record is 404.
  const visible = wantR.find(r => inScope(expect.ems, r.agency_id)), hidden = allResponses.find(r => !visibleResponse(expect.ems, r));
  const linkedOnly = wantR.find(r => !inScope(expect.ems, r.agency_id));
  if (visible) {
    const one = await get(user, `/api/responses/${visible.id}`);
    check(`${user}: opens a response in scope`, one.status === 200);
    check(`${user}: response identifiers ${inScope(expect.emsPhi, visible.agency_id) ? 'shown' : 'absent'}`,
      (one.json.identifiers !== null) === inScope(expect.emsPhi, visible.agency_id) && (inScope(expect.emsPhi, visible.agency_id) || !one.text.includes('DEMO-PCR')));
  }
  if (linkedOnly) {
    const one = await get(user, `/api/responses/${linkedOnly.id}`);
    check(`${user}: opens another agency's linked PCR read-only, without identifiers`, one.status === 200 && one.json.canWrite === false && one.json.identifiers === null && !/DEMO-(PCR|INC)/.test(one.text));
    check(`${user}: cannot edit another agency's linked PCR`, [403, 404].includes((await call(user, 'PUT', `/api/responses/${linkedOnly.id}`, { agency_id: linkedOnly.agency_id, unit_notified_at: linkedOnly.unit_notified_at })).status));
  }
  if (hidden) check(`${user}: cannot open a response out of scope`, (await get(user, `/api/responses/${hidden.id}`)).status === 404);
  const visibleF = wantF[0], hiddenF = allFollowups.find(f => !inScope(expect.hosp, f.facility_id));
  if (visibleF) {
    const one = await get(user, `/api/followups/${visibleF.id}`);
    check(`${user}: follow-up identifiers ${inScope(expect.hospPhi, visibleF.facility_id) ? 'shown' : 'absent'}`,
      one.status === 200 && (one.json.identifiers !== null) === inScope(expect.hospPhi, visibleF.facility_id) && (inScope(expect.hospPhi, visibleF.facility_id) || !one.text.includes('DEMO-')));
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
    // The user portal: Agency Admins and Hospital Admins see the users of their agency or hospital; nobody else but an Admin.
    const scopedAdmin = expect.roles.some(r => r === 'agency_admin' || r === 'hospital_admin');
    check(`${user}: ${scopedAdmin ? 'opens the user list of its own agency or hospital' : 'cannot open the user list'}`, (await get(user, '/api/admin/users')).status === (scopedAdmin ? 200 : 403));
    check(`${user}: cannot add a user`, (await call(user, 'POST', '/api/admin/users', { username: 'demo-nope', first_name: 'DEMO', last_name: 'Nope', email: 'demo-nope@example.invalid' })).status === 403);
    check(`${user}: cannot add an agency`, (await call(user, 'POST', '/api/agencies', { state: 'GA', state_agency_id: 'DEMO-T', name: 'DEMO nope' })).status === 403);
    check(`${user}: cannot add a hospital`, (await call(user, 'POST', '/api/facilities', { state: 'GA', name: 'DEMO nope' })).status === 403);
  }
  const report = await call(user, 'POST', '/api/report-token');
  check(`${user}: dashboard link ${expect.roles.length ? 'issued' : 'refused'}`, expect.roles.length ? report.status === 200 && report.json.url.includes('token=') : report.status === 403);
}

// 3. Data Entry: create, edit and delete inside its scope; nothing outside it. NASEMSO rule.
const now = new Date().toISOString();
const tx = { started_at: now, product_code: '33389009', volume: 500 };
const entry = 'demo-ems-entry';
const base = { agency_id: ID.A, unit_notified_at: now, identifiers: { pcr_number: 'DEMO-PCR-TEST', incident_number: 'DEMO-INC-TEST' } };
check('NASEMSO rule: blood product without the transfusion procedure is refused',
  (await call(entry, 'POST', '/api/responses', { ...base, transfusions: [tx, tx] })).status === 400);
check('NASEMSO rule: transfusion procedure without a blood product is refused',
  (await call(entry, 'POST', '/api/responses', { ...base, procedures: [{ procedure_code: '116859006' }] })).status === 400);
const created = await call(entry, 'POST', '/api/responses', { ...base, destination_facility_id: ID.X, incident_city: 'McDonough', incident_zip: '30253', transfusions: [tx, { ...tx, product_code: '71493000' }], procedures: [{ procedure_code: '116859006', performed_at: now }] });
check('EMS Data Entry: creates a response with two transfusions in its agency', created.status === 200, created.text);
const rid = created.json?.id;
const loaded = await get(entry, `/api/responses/${rid}`);
check('two transfusions are two rows, with the transfusion procedure', loaded.json?.doc.transfusions.length === 2 && loaded.json.doc.procedures.some(p => p.procedure_code === '116859006'));
check('EMS Data Entry: sees the identifiers it entered', loaded.json?.identifiers?.pcr_number === 'DEMO-PCR-TEST');
// A PCR number (eRecord.01) is always kept: when none is entered, a short one is made from the response number or the incident number.
const noPcr = await call(entry, 'POST', '/api/responses', { ...base, identifiers: { incident_number: 'DEMO-INC-9', response_number: 'DEMO-RESP-9' } });
const noPcr2 = await call(entry, 'POST', '/api/responses', { ...base, identifiers: { incident_number: 'DEMO-INC-9', response_number: 'DEMO-RESP-9' } });
const fromRespNo = [noPcr, noPcr2].map(r => r.json?.id);
const ids = [];
for (const id of fromRespNo) ids.push((await get(entry, `/api/responses/${id}`)).json?.identifiers?.pcr_number);
check('a manual PCR without a number gets one made from the response number, one for each patient of the unit', ids[0] === 'DEMO-RESP-9-1' && ids[1] === 'DEMO-RESP-9-2', JSON.stringify(ids));
const bare = await call(entry, 'POST', '/api/responses', { ...base, identifiers: {} });
check('and with no numbers at all it still gets a short number', /^TF-[0-9A-F]{8}$/.test((await get(entry, `/api/responses/${bare.json?.id}`)).json?.identifiers?.pcr_number ?? ''));
for (const r of [noPcr, noPcr2, bare]) await call(entry, 'DELETE', `/api/responses/${r.json?.id}`);
// Every eTimes element, the Glasgow Coma Score parts, a weight, "No cardiac arrest" and more than one complication on a unit.
const detail = await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, identifiers: loaded.json.identifiers, weight_kg: 81.6,
  dispatch_notified_at: now, dispatch_acknowledged_at: now, arrived_staging_at: now, ems_transfer_of_care_at: now, arrived_landing_area_at: now, unit_canceled_at: now,
  back_at_home_at: now, call_completed_at: now, arrest: { cardiac_arrest: '3001001' },
  vitals: [{ taken_at: now, gcs_eye: 4, gcs_verbal: 5, gcs_motor: 6, gcs_total: 15 }],
  transfusions: loaded.json.doc.transfusions.map((t, i) => (i === 0 ? { ...t, complication: ['3708043', '3708045'] } : t)) });
const detailed = (await get(entry, `/api/responses/${rid}`)).json?.doc;
check('all eTimes values, the weight and the GCS scores are saved', detail.status === 200 && ['dispatch_notified_at', 'dispatch_acknowledged_at', 'arrived_staging_at', 'ems_transfer_of_care_at',
  'arrived_landing_area_at', 'unit_canceled_at', 'back_at_home_at', 'call_completed_at'].every(k => detailed?.[k]) && detailed.weight_kg === 81.6
  && detailed.vitals[0].gcs_eye === 4 && detailed.vitals[0].gcs_verbal === 5 && detailed.vitals[0].gcs_motor === 6, detail.text);
check('a unit can have more than one complication', detailed?.transfusions.some(t => JSON.stringify(t.complication) === JSON.stringify(['3708043', '3708045'])));
check('"No cardiac arrest" is recorded', detailed?.arrest?.cardiac_arrest === '3001001');
check('a GCS score outside its range is refused', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...detailed, identifiers: loaded.json.identifiers,
  vitals: [{ taken_at: now, gcs_eye: 5 }] })).status === 400);
check('a complication that is not in the list is refused', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...detailed, identifiers: loaded.json.identifiers,
  transfusions: detailed.transfusions.map(t => ({ ...t, complication: ['nope'] })) })).status === 400);
check('a record made under a demo agency is demo', loaded.json?.doc.is_demo === true);
check('EMS Data Entry: edits its response', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'edited', identifiers: loaded.json.identifiers })).status === 200);
check('a bad code is refused', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, sex: 'not-a-code' })).status === 400);
check('the incident state must be an ANSI state code', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, incident_state: 'GA' })).status === 400);
// Registry number: TransfuseR's own number for one patient on one incident. PCR numbers are unique within an agency.
const registry = loaded.json?.patient?.registry_number;
check('a new PCR gets a registry number, TFR-<year>-<running number>', /^TFR-\d{4}-\d{6}$/.test(registry ?? ''), registry);
check('the registry number is not an identifier: Read Only sees it', (await get('demo-ems-read', `/api/responses/${rid}`)).json?.patient?.registry_number === registry);
const twin = await call(entry, 'POST', '/api/responses', base);
check('a PCR number can be used once in an agency', twin.status === 409 && /PCR number/.test(twin.json?.error ?? ''), twin.text);
check('the refused PCR was not saved', (await get(entry, '/api/responses')).json.filter(r => r.pcr_number === 'DEMO-PCR-TEST').length === 1);
// Another unit of the same agency on the same incident: the same incident number, its own response number and PCR number.
const second = await call(entry, 'POST', '/api/responses', { agency_id: ID.A, unit_notified_at: now, transport_disposition: '4230005',
  identifiers: { pcr_number: 'DEMO-PCR-TEST-2', incident_number: 'DEMO-INC-TEST', response_number: 'DEMO-RSP-TEST-2' } });
check('a second unit of the agency writes its own PCR on the same incident number', second.status === 200, second.text);
const sameIncident = (await get(entry, `/api/responses/${rid}/links`)).json;
check('the linking menu lists the other unit on the same incident first', sameIncident?.[0]?.response_id === second.json?.id && sameIncident[0].same_incident === true
  && sameIncident.filter(c => c.same_incident).length === 1);
check('EMS Data Entry: deletes the second unit\'s PCR', (await call(entry, 'DELETE', `/api/responses/${second.json?.id}`)).status === 200);
check('EMS Data Entry: cannot create in another agency', (await call(entry, 'POST', '/api/responses', { ...base, agency_id: ID.B })).status === 403);
const bravo = allResponses.find(r => r.agency_id === ID.B && !allResponses.some(x => x.case_id === r.case_id && x.agency_id === ID.A));
check('EMS Data Entry: cannot edit a response of another agency', [403, 404].includes((await call(entry, 'PUT', `/api/responses/${bravo.id}`, { agency_id: ID.B, unit_notified_at: now })).status));
check('EMS Data Entry: cannot move a response to another agency', (await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, agency_id: ID.B })).status === 403);
check('identifiers are the PCR, incident and response numbers only', JSON.stringify(Object.keys(loaded.json?.identifiers ?? {}).sort()) === JSON.stringify(['incident_number', 'pcr_number', 'response_number']));
check('scene city and ZIP code are not identifiers: Read Only sees them', await (async () => {
  const r = await get('demo-ems-read', `/api/responses/${rid}`); return r.json?.doc.incident_zip === '30253' && r.json.doc.incident_city === 'McDonough'; })());
check('EMS Read Only in the same agency sees the new response without identifiers', await (async () => {
  const r = await get('demo-ems-read', `/api/responses/${rid}`); return r.status === 200 && r.json.identifiers === null && !r.text.includes('DEMO-PCR-TEST'); })());
check('mixed grants: read only in Alpha, so no edit there', (await call('demo-mixed', 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'x' })).status === 403);
const mixedNew = await call('demo-mixed', 'POST', '/api/responses', { agency_id: ID.B, unit_notified_at: now });
check('mixed grants: data entry in Bravo, so create there', mixedNew.status === 200);
check('mixed grants: delete in Bravo', (await call('demo-mixed', 'DELETE', `/api/responses/${mixedNew.json?.id}`)).status === 200);

// 3b. Linking PCRs across agencies. Alpha transports (master record); Bravo's first-response unit gave more blood.
const other = await call('demo-mixed', 'POST', '/api/responses', { agency_id: ID.B, unit_notified_at: now, transport_disposition: '4230005',
  identifiers: { pcr_number: 'DEMO-PCR-TEST-B', incident_number: 'DEMO-INC-TEST-B' },
  transfusions: [tx], procedures: [{ procedure_code: '116859006', performed_at: now }] });
check('a second agency enters its own PCR for the same patient', other.status === 200, other.text);
const oid = other.json?.id;
await call(entry, 'PUT', `/api/responses/${rid}`, { ...loaded.json.doc, notes: 'edited', transport_disposition: '4230001', identifiers: loaded.json.identifiers });
check('before linking, Alpha cannot open Bravo\'s PCR', (await get(entry, `/api/responses/${oid}`)).status === 404);
const candidates = await get(entry, `/api/responses/${rid}/links`);
check('the linking menu offers PCRs of other agencies near the same time', candidates.status === 200 && candidates.json.some(c => c.response_id === oid));
check('candidates carry no identifiers', !/DEMO-(PCR|INC)/.test(candidates.text));
const byNumber = await get(entry, `/api/responses/${rid}/links?number=DEMO-PCR-TEST-B`);
check('a PCR can be found by its exact PCR number', byNumber.status === 200 && byNumber.json.length === 1 && byNumber.json[0].response_id === oid);
const otherRegistry = (await get('demo-mixed', `/api/responses/${oid}`)).json?.patient?.registry_number;
const byRegistry = await get(entry, `/api/responses/${rid}/links?number=${otherRegistry}`);
check('a PCR can be found by its registry number', otherRegistry !== registry && byRegistry.status === 200 && byRegistry.json.length === 1 && byRegistry.json[0].response_id === oid
  && byRegistry.json[0].registry_number === otherRegistry);
check('the same PCR number may exist in another agency', await (async () => {
  const r = await call('demo-mixed', 'POST', '/api/responses', { agency_id: ID.B, unit_notified_at: now, identifiers: { pcr_number: 'DEMO-PCR-TEST' } });
  return r.status === 200 && (await call('demo-mixed', 'DELETE', `/api/responses/${r.json.id}`)).status === 200; })());
check('Read Only cannot use the linking menu', (await get('demo-ems-read', `/api/responses/${rid}/links`)).status === 403);
check('Read Only cannot link', (await call('demo-ems-read', 'POST', `/api/responses/${rid}/links`, { other_id: oid })).status === 403);
check('Hospital Data Entry cannot link', [403, 404].includes((await call('demo-hosp-entry', 'POST', `/api/responses/${rid}/links`, { other_id: oid })).status));
check('a demo PCR cannot be linked to nothing', (await call(entry, 'POST', `/api/responses/${rid}/links`, {})).status === 400);
const linked = await call(entry, 'POST', `/api/responses/${rid}/links`, { other_id: oid });
check('EMS Data Entry links its PCR to the other agency\'s PCR', linked.status === 200, linked.text);
const mine = await get(entry, `/api/responses/${rid}`);
check('the patient now has two PCRs, and the transporting unit\'s PCR is the master record',
  mine.json.patient.pcrs.length === 2 && mine.json.patient.pcrs.find(p => p.is_master)?.id === rid);
const theirs = await get(entry, `/api/responses/${oid}`);
check('linked PCRs share one registry number: the master record\'s', mine.json.patient.registry_number === registry && theirs.json?.patient?.registry_number === registry);
check('after linking, Alpha reads Bravo\'s PCR without identifiers and cannot edit it',
  theirs.status === 200 && theirs.json.canWrite === false && theirs.json.identifiers === null && !theirs.text.includes('DEMO-PCR-TEST-B'));
check('Alpha cannot edit Bravo\'s linked PCR', [403, 404].includes((await call(entry, 'PUT', `/api/responses/${oid}`, { ...theirs.json.doc, notes: 'x' })).status));
check('Alpha Read Only also sees the linked PCR', (await get('demo-ems-read', `/api/responses/${oid}`)).status === 200);
check('Bravo sees Alpha\'s PCR the same way', await (async () => { const r = await get('demo-mixed', `/api/responses/${rid}`); return r.status === 200 && r.json.patient.pcrs.length === 2; })());
check('either agency can choose the master record', (await call('demo-mixed', 'POST', `/api/responses/${oid}/master`)).status === 200
  && (await get(entry, `/api/responses/${rid}`)).json.patient.pcrs.find(p => p.is_master)?.id === oid);
await call(entry, 'POST', `/api/responses/${rid}/master`);
check('Read Only cannot change the master record', (await call('demo-ems-read', 'POST', `/api/responses/${oid}/master`)).status === 403);
check('unlinking gives the PCR its own patient again, with a registry number of its own', await (async () => {
  const u = await call(entry, 'DELETE', `/api/responses/${oid}/links`);
  const r = (await get('demo-mixed', `/api/responses/${oid}`)).json?.patient?.registry_number;
  await call('demo-mixed', 'POST', `/api/responses/${oid}/links`, { other_id: rid });
  return u.status === 200 && /^TFR-\d{4}-\d{6}$/.test(r ?? '') && r !== registry; })());
check('unlinking gives the PCR its own patient again', (await call(entry, 'DELETE', `/api/responses/${oid}/links`)).status === 200
  && (await get(entry, `/api/responses/${oid}`)).status === 404 && (await get(entry, `/api/responses/${rid}`)).json.patient.pcrs.length === 1);
check('a PCR that is not linked cannot be unlinked', (await call(entry, 'DELETE', `/api/responses/${rid}/links`)).status === 400);
check('the PCRs are linked again for the follow-up checks', (await call('demo-mixed', 'POST', `/api/responses/${oid}/links`, { other_id: rid })).status === 200);

// 4. Hospital follow-up: the patient is chosen from pick lists (hospital -> incident number -> PCR number of the
//    transporting unit), limited to the user's hospital.
const hosp = 'demo-hosp-entry';
const waiting = await get(hosp, `/api/followups/candidates?facility_id=${ID.X}`);
const pick = waiting.json?.find?.(c => c.response_id === rid);
check('Hospital Data Entry: the pick lists hold the patient, by the transporting unit\'s incident and PCR number',
  waiting.status === 200 && pick?.incident_number === 'DEMO-INC-TEST' && pick.pcr_number === 'DEMO-PCR-TEST' && pick.registry_number === registry);
check('one row for each patient: only the master record is listed', !waiting.json.some(c => c.response_id === oid) && new Set(waiting.json.map(c => c.case_id)).size === waiting.json.length);
check('only patients without a follow-up are listed', waiting.json.length > 1 && waiting.json.every(c => !allFollowups.some(f => f.case_id === c.case_id)));
check('Hospital Data Entry: cannot list the patients of another hospital', (await get(hosp, `/api/followups/candidates?facility_id=${ID.Y}`)).status === 403);
check('EMS Data Entry: cannot list patients for follow-up', (await get(entry, `/api/followups/candidates?facility_id=${ID.X}`)).status === 403);
check('Hospital Read Only: cannot list patients for follow-up', (await get('demo-hosp-read', `/api/followups/candidates?facility_id=${ID.X}`)).status === 403);
const followup = { facility_id: ID.X, identifiers: { mrn: 'DEMO-MRN-TEST' }, ed_arrival_at: now, ed_disposition: '8', alive_at_arrival: 'yes',
  labs: [{ lab_type: 'hemoglobin', value: 9.1, units: 'g/dL' }], reactions: [{ reaction_type: 'allergic' }] };
check('a follow-up needs a patient from the lists', (await call(hosp, 'POST', '/api/followups', followup)).status === 400);
check('a follow-up is opened from the transporting unit\'s PCR, not from another unit\'s', (await call(hosp, 'POST', '/api/followups', { ...followup, response_id: oid })).status === 404);
check('Hospital Data Entry: cannot open a follow-up at another hospital', (await call(hosp, 'POST', '/api/followups', { ...followup, facility_id: ID.Y, response_id: rid })).status === 403);
const fu = await call(hosp, 'POST', '/api/followups', { ...followup, response_id: rid });
check('Hospital Data Entry: creates the follow-up', fu.status === 200, fu.text);
check('the patient leaves the pick lists once the follow-up exists', !(await get(hosp, `/api/followups/candidates?facility_id=${ID.X}`)).json.some(c => c.response_id === rid));
const fuLoaded = await get(hosp, `/api/followups/${fu.json?.id}`);
check('follow-up holds the MRN, the lab and the reaction', fuLoaded.json?.identifiers?.mrn === 'DEMO-MRN-TEST' && fuLoaded.json.doc.labs.length === 1 && fuLoaded.json.doc.reactions.length === 1);
// MRN: this patient, every encounter. CSN (chart number): this patient, this encounter. Both are identifiers.
check('the chart number (CSN) is saved beside the MRN, and a number that is not sent is left as it is', await (async () => {
  const a = await call(hosp, 'PUT', `/api/followups/${fu.json?.id}`, { ...fuLoaded.json.doc, identifiers: { csn: 'DEMO-CSN-TEST' } });
  const r = (await get(hosp, `/api/followups/${fu.json?.id}`)).json?.identifiers;
  return a.status === 200 && r?.csn === 'DEMO-CSN-TEST' && r.mrn === 'DEMO-MRN-TEST'; })());
check('Hospital Read Only sees neither the MRN nor the chart number', await (async () => {
  const r = await get('demo-hosp-read', `/api/followups/${fu.json?.id}`); const l = await get('demo-hosp-read', '/api/followups');
  return r.json.identifiers === null && !r.text.includes('DEMO-CSN-TEST') && !/DEMO-(CSN|MRN)/.test(l.text); })());
check('the follow-up covers both PCRs and shows the master record\'s PCR number and the registry number', fuLoaded.json?.pcrs.length === 2 && fuLoaded.json.identifiers.pcr_number === 'DEMO-PCR-TEST'
  && fuLoaded.json.summary.pcr_count === 2 && fuLoaded.json.summary.transfusion_count === 3 && fuLoaded.json.summary.registry_number === registry);
check('a second follow-up for the same patient is refused', (await call(hosp, 'POST', '/api/followups', { ...followup, response_id: rid })).status === 409);
check('Hospital Read Only sees the follow-up without the MRN', await (async () => {
  const r = await get('demo-hosp-read', `/api/followups/${fu.json?.id}`); return r.status === 200 && r.json.identifiers === null && !r.text.includes('DEMO-MRN-TEST'); })());
check('Hospital Data Entry: cannot open the EMS response itself', (await get(hosp, `/api/responses/${rid}`)).status === 404);
check('EMS Data Entry: cannot open the hospital follow-up', (await get(entry, `/api/followups/${fu.json?.id}`)).status === 404);
check('Hospital Data Entry: edits the follow-up', (await call(hosp, 'PUT', `/api/followups/${fu.json?.id}`, { ...fuLoaded.json.doc, alive_30d: 'yes', identifiers: { mrn: 'DEMO-MRN-TEST2' } })).status === 200);
check('Hospital Data Entry: deletes the follow-up', (await call(hosp, 'DELETE', `/api/followups/${fu.json?.id}`)).status === 200);

// 5. Agency Admin and Hospital Admin: edit their own record's information, not its identity, and nothing else.
const aa = 'demo-agency-admin';
const alpha = (await get(aa, `/api/agencies/${ID.A}`)).json.doc;
check('Agency Admin: edits its agency information', (await call(aa, 'PUT', `/api/agencies/${ID.A}`, { ...alpha, phone: '000-000-0000', state: '12', state_agency_id: 'CHANGED', active: false })).status === 200);
const alphaAfter = (await get(admin, `/api/agencies/${ID.A}`)).json.doc;
check('Agency Admin: cannot change the state, state ID or active flag', alphaAfter.phone === '000-000-0000' && alphaAfter.state === '13' && alphaAfter.state_agency_id === 'DEMO-001' && alphaAfter.active === true);
check('Agency Admin: cannot edit another agency', (await call(aa, 'PUT', `/api/agencies/${ID.B}`, { ...alpha })).status === 403);
check('EMS Data Entry: cannot edit agency information', (await call(entry, 'PUT', `/api/agencies/${ID.A}`, { ...alpha })).status === 403);
const ha = 'demo-hosp-admin';
const xray = (await get(ha, `/api/facilities/${ID.X}`)).json.doc;
check('Hospital Admin: edits its hospital information', (await call(ha, 'PUT', `/api/facilities/${ID.X}`, { ...xray, phone: '000-000-0001', state: '12', location_codes: [] })).status === 200);
const xrayAfter = (await get(admin, `/api/facilities/${ID.X}`)).json.doc;
check('Hospital Admin: cannot change the state or the location codes', xrayAfter.phone === '000-000-0001' && xrayAfter.state === '13' && xrayAfter.location_codes.length === 2);
check('Hospital Admin: cannot edit another hospital', (await call(ha, 'PUT', `/api/facilities/${ID.Y}`, { ...xray })).status === 403);

// 6. Admin menu: agencies, hospitals and grants.
const newAgency = await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DEMO-TEST', name: 'DEMO Test Agency', time_zone: '1027005', is_phbt_program: true, active: true });
check('an agency needs a time zone', (await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DEMO-TZ', name: 'DEMO No Zone' })).status === 400);
check('a state must be an ANSI state code from the list', (await call(admin, 'POST', '/api/agencies', { state: 'GA', state_agency_id: 'DEMO-ST', name: 'DEMO Bad State', time_zone: '1027005' })).status === 400);
check('Admin: adds an agency', newAgency.status === 200, newAgency.text);
check('Admin: a second agency with the same state and state ID is refused', (await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DEMO-TEST', name: 'DEMO Twin', time_zone: '1027005' })).status === 409);
check('Admin: deactivates the agency', (await call(admin, 'PUT', `/api/agencies/${newAgency.json?.id}`, { state: '13', state_agency_id: 'DEMO-TEST', name: 'DEMO Test Agency', time_zone: '1027005', active: false })).status === 200);
check('Admin: removes the agency', (await call(admin, 'DELETE', `/api/agencies/${newAgency.json?.id}`)).status === 200);
check('Admin: an agency with records cannot be removed, only deactivated', (await call(admin, 'DELETE', `/api/agencies/${ID.A}`)).status === 409);
const newHospital = await call(admin, 'POST', '/api/facilities', { state: '13', name: 'DEMO Test Hospital', time_zone: '1027005', active: true, location_codes: [{ state: '13', code: 'DEMO-T01' }] });
check('Admin: adds a hospital with a location code', newHospital.status === 200, newHospital.text);
check('Admin: removes the hospital', (await call(admin, 'DELETE', `/api/facilities/${newHospital.json?.id}`)).status === 200);
const users = (await get(admin, '/api/admin/users')).json.users;
const nobody = users.find(u => u.username === 'demo-nogrant');
const grant = await call(admin, 'POST', '/api/admin/grants', { user_id: nobody.id, role: 'ems_read_only', agency_id: ID.B });
check('Admin: gives a grant', grant.status === 200, grant.text);
const current = (await get(admin, '/api/responses')).json;   // includes the PCRs made by this test
const bravoNow = current.filter(r => r.agency_id === ID.B || current.some(x => x.case_id === r.case_id && x.agency_id === ID.B)).length;
check('the new grant takes effect at once', (await get('demo-nogrant', '/api/responses')).json.length === bravoNow);
check('Admin: a scoped role without a scope is refused', (await call(admin, 'POST', '/api/admin/grants', { user_id: nobody.id, role: 'hospital_read_only' })).status === 400);
check('Admin: removes the grant', (await call(admin, 'DELETE', `/api/admin/grants/${grant.json?.id}`)).status === 200);
check('the removed grant stops working at once', (await get('demo-nogrant', '/api/responses')).json.length === 0);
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
check('EMS Read Only reads the form', (await get('demo-ems-read', `/api/program/annual/${aid}`)).status === 200);
check('a hospital user does not see program forms', (await get(hosp, '/api/program/annual')).json.length === 0);
const regional = (await get(admin, '/api/suppliers')).json.find(x => x.name === 'DEMO Regional Blood Center');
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
  const r = (await get('demo-ems-read', '/api/suppliers')).json; return r.length >= 2 && r.every(x => x.status === 'approved'); })());
check('the requesting agency sees its own request', (await get('demo-mixed', '/api/suppliers')).json.some(x => x.id === pending.id));
check('EMS Data Entry cannot request a supplier', (await call(entry, 'POST', '/api/suppliers', { name: 'DEMO Nope', supplier_type: 'other', requested_by_agency_id: ID.A })).status === 403);
const request = await call(aa, 'POST', '/api/suppliers', { name: 'DEMO Requested Blood Bank', supplier_type: 'hospital_blood_bank', status: 'approved', requested_by_agency_id: ID.A, request_note: 'test' });
check('Agency Admin requests a supplier', request.status === 200, request.text);
const requested = (await get(admin, '/api/suppliers')).json.find(x => x.id === request.json?.id);
check('a request is never approved by the requester', requested?.status === 'requested' && requested.requested_by_agency === 'DEMO Alpha County EMS');
check('Agency Admin cannot approve', (await call(aa, 'POST', `/api/suppliers/${request.json?.id}/approve`)).status === 403);
check('Agency Admin cannot edit a supplier', (await call(aa, 'PUT', `/api/suppliers/${regional.id}`, { name: 'DEMO Changed', supplier_type: 'other' })).status === 403);
check('Admin approves the request', (await call(admin, 'POST', `/api/suppliers/${request.json?.id}/approve`)).status === 200
  && (await get(entry, '/api/suppliers')).json.find(x => x.id === request.json?.id)?.status === 'approved');
check('a facility number must be five characters', (await call(admin, 'POST', '/api/suppliers', { name: 'DEMO Bad FIN', supplier_type: 'other', isbt_fin: 'TOO-LONG' })).status === 400);
const fin = await call(admin, 'POST', '/api/suppliers', { name: 'DEMO FIN Supplier', supplier_type: 'community_blood_center', isbt_fin: 'd9999', fda_fei_number: '0000000099' });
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
const central = await call(admin, 'POST', '/api/agencies', { state: '47', state_agency_id: 'DEMO-CT', name: 'DEMO Test Central Air', time_zone: '1027007', daylight_savings: '9923003', active: true });
check('Admin: adds an agency in another time zone', central.status === 200, central.text);
const refs2 = (await get(admin, '/api/refs')).json;
check('agencies carry their time zone', refs.agencies.find(a => a.name.includes('Alpha')).zone === 'America/New_York' && refs2.agencies.find(a => a.name.includes('Central')).zone === 'America/Chicago');
check('states are shown by their postal abbreviation', refs2.agencies.find(a => a.name.includes('Central')).state === 'TN' && refs.facilities.find(f => f.name.includes('Xray')).state === 'GA');
check('the demo agencies and hospitals are all in Georgia, on Eastern time', refs.agencies.length === 3 && refs.facilities.length === 4
  && refs.agencies.concat(refs.facilities).every(o => o.name.startsWith('DEMO') && o.state === 'GA' && o.zone === 'America/New_York'));
// Two test agencies (each one is a demo agency whatever the form sends: a demo account can only make demo records).
const eastern = await call(admin, 'POST', '/api/agencies', { state: '13', state_agency_id: 'DEMO-ET', name: 'DEMO Test Eastern EMS', time_zone: '1027005', daylight_savings: '9923003', active: true });
const flight = await call(admin, 'POST', '/api/responses', { agency_id: central.json?.id, unit_notified_at: now, transport_disposition: '4230001' });
const ground = await call(admin, 'POST', '/api/responses', { agency_id: eastern.json?.id, unit_notified_at: now, transport_disposition: '4230005' });
const flightLink = await call(admin, 'POST', `/api/responses/${ground.json?.id}/links`, { other_id: flight.json?.id });
check('a flight and a ground PCR are linked', flightLink.status === 200, `${flight.text} ${ground.text} ${flightLink.text}`);
const flownPcrs = (await get(admin, `/api/responses/${ground.json?.id}`)).json.patient.pcrs;
check('a ground PCR in another time zone is converted to the flight\'s (master) time zone', flownPcrs.length === 2
  && flownPcrs.every(p => p.master_zone === 'America/Chicago') && flownPcrs.some(p => p.zone === 'America/New_York') && flownPcrs.find(p => p.is_master)?.id === flight.json?.id);
check('Admin: removes the test PCRs and the agencies', (await call(admin, 'DELETE', `/api/responses/${ground.json?.id}`)).status === 200
  && (await call(admin, 'DELETE', `/api/responses/${flight.json?.id}`)).status === 200 && (await call(admin, 'DELETE', `/api/agencies/${central.json?.id}`)).status === 200
  && (await call(admin, 'DELETE', `/api/agencies/${eastern.json?.id}`)).status === 200);

// 7d. Inventory carry-over: on hand at the start of a month, worked out from the month before.
const carry = (await get(entry, `/api/program-carry?agency_id=${ID.A}&year=2031&month=2`)).json;
const expected = (category, supplier) => carry?.rows?.find(r => r.product_category === category && (r.supplier_id ?? null) === supplier)?.expected;
check('carry-over: on hand at the start + received - transfused - returned - expired - wasted', carry?.previous_report === true
  && expected('whole_blood', regional.id) === 10 && expected('prbc', null) === 2, JSON.stringify(carry));
check('carry-over: nothing to compare when the month before has no report', (await get(entry, `/api/program-carry?agency_id=${ID.A}&year=2031&month=1`)).json?.previous_report === false);
check('carry-over: another agency\'s inventory cannot be read', (await get(entry, `/api/program-carry?agency_id=${ID.A}&year=2031&month=2`)).status === 200
  && (await get(entry, `/api/program-carry?agency_id=${ID.B}&year=2031&month=2`)).status === 403);
const annualArea = await get(entry, `/api/program-carry?agency_id=${ID.A}&year=2031`);
check('an annual form gets service area figures only from a submitted report', annualArea.status === 200 && 'service_area' in (annualArea.json ?? {})
  && (annualArea.json.service_area === null || annualArea.json.service_area.kind === 'monthly' || annualArea.json.service_area.kind === 'annual'), annualArea.text);
check('an annual form cannot read another agency\'s figures', (await get(entry, `/api/program-carry?agency_id=${ID.B}&year=2031`)).status === 403);
check('carry-over: the demo reports follow on from each other', await (async () => {
  const d = new Date(); d.setMonth(d.getMonth() - 1);
  const list = (await get(admin, '/api/program/monthly')).json.filter(m => m.agency_id === ID.B && m.year === d.getFullYear() && m.month === d.getMonth() + 1);
  const rec = (await get(admin, `/api/program/monthly/${list[0]?.id}`)).json;
  const c = (await get(admin, `/api/program-carry?agency_id=${ID.B}&year=${d.getFullYear()}&month=${d.getMonth() + 1}`)).json;
  return rec?.doc.inventory.length === 3 && rec.doc.inventory.every(i => c.rows.find(r => r.product_category === i.product_category && r.supplier_id === i.supplier_id)?.expected === i.units_on_hand); })());

// 7e. Codes outside the lists, and the import log (Admin only).
const codesList = await get(admin, '/api/admin/codes');
check('Admin: reads the codes outside the lists and the import log', codesList.status === 200 && Array.isArray(codesList.json?.codes) && Array.isArray(codesList.json?.imports), codesList.text);
check('Data Entry: cannot read the codes outside the lists', (await get(entry, '/api/admin/codes')).status === 403);
check('Admin: cannot rename a code that is not waiting to be listed', (await call(admin, 'PUT', '/api/admin/codes', { set_code: 'list.Medication', code: '6960', label: 'x', listed: true })).status >= 400);

// 7f. The import guide: a template for each of the 11 files, for Data Entry and Admin.
const tpl = await get(admin, '/api/import/template/vitals');
check('Admin: downloads the vitals import template (element IDs as headers and an example row)', tpl.status === 200 && /^\ufeff?eRecord\.01,eVitals\.01,/.test(tpl.text) && tpl.text.trim().split(/\r?\n/).length === 2, tpl.text);
check('Admin: downloads the column map template', (await get(admin, '/api/import/template/column_map')).text.includes('file,column,element'));
check('Every one of the 11 import files has a template', (await Promise.all(['response', 'patient', 'patient_impression', 'patient_history', 'patient_medication', 'patient_allergies', 'vitals', 'medications', 'treatment', 'airway', 'arrest']
  .map(f => get(admin, `/api/import/template/${f}`)))).every(r => r.status === 200));
check('An unknown import file is not found', (await get(admin, '/api/import/template/nothing')).status === 404);
check('Data Entry downloads the import templates too', (await get(entry, '/api/import/template/response')).status === 200);
check('Read Only cannot download the import templates', (await get('demo-ems-read', '/api/import/template/response')).status === 403);
// 7g. Import PCRs: Data Entry and Admin only; the files go to the import service as a form upload.
check('Read Only cannot import PCRs', (await call('demo-ems-read', 'POST', '/api/import/check', {})).status === 403);
check('Hospital Data Entry cannot import PCRs', (await call('demo-hosp-entry', 'POST', '/api/import/check', {})).status === 403);
check('Data Entry may import: a request without files is refused as such', (await call(entry, 'POST', '/api/import/check', {})).status === 400);
check('Read Only cannot run or cancel an import', (await call('demo-ems-read', 'POST', '/api/import/run', { upload_id: '0'.repeat(32) })).status === 403
  && (await call('demo-ems-read', 'POST', '/api/import/cancel', { upload_id: '0'.repeat(32) })).status === 403);
check('An unknown upload cannot be imported', (await call(admin, 'POST', '/api/import/run', { upload_id: '0'.repeat(32) })).status === 404);

// 8. The user portal and sign-in accounts.
const kcAdmin = await (await fetch(`${ISSUER.replace('/realms/transfuser', '/realms/master')}/protocol/openid-connect/token`, { method: 'POST', body: new URLSearchParams({
  grant_type: 'password', client_id: 'admin-cli', username: env.KEYCLOAK_ADMIN, password: env.KEYCLOAK_ADMIN_PASSWORD }) })).json();
const kc = async (method, url, body) => fetch(`${ISSUER.replace('/realms/', '/admin/realms/')}${url}`, { method,
  headers: { authorization: `Bearer ${kcAdmin.access_token}`, 'content-type': 'application/json' }, body: body ? JSON.stringify(body) : undefined });
const policy = (await (await kc('GET', '')).json()).passwordPolicy ?? '';
check('password rules: 12 characters, upper, lower, number, symbol, last 3 passwords, 360 days',
  ['length(12)', 'upperCase(1)', 'lowerCase(1)', 'digits(1)', 'specialChars(1)', 'passwordHistory(3)', 'forceExpiredPasswordChange(360)'].every(rule => policy.includes(rule)), policy);
const person = { username: 'demo-test-user', first_name: 'DEMO', last_name: 'Test User', email: 'demo-test-user@example.invalid', phone: '000-000-0299' };
check('Admin: a user needs a first name, a last name and an email', (await call(admin, 'POST', '/api/admin/users', { username: 'demo-test-user' })).status === 400);
const added = await call(admin, 'POST', '/api/admin/users', person);
const firstPassword = added.json?.temporary_password ?? '';
check('Admin: adds a user and gets a temporary password that meets the rules', added.status === 200 && firstPassword.length >= 12
  && /[A-Z]/.test(firstPassword) && /[a-z]/.test(firstPassword) && /[0-9]/.test(firstPassword) && /[^A-Za-z0-9]/.test(firstPassword), added.text);
check('Admin: a username can be used once', (await call(admin, 'POST', '/api/admin/users', person)).status === 409);
const signIn = async password => (await fetch(`${ISSUER}/protocol/openid-connect/token`, { method: 'POST', body: new URLSearchParams({
  grant_type: 'password', client_id: env.OIDC_CLIENT_ID, client_secret: env.OIDC_CLIENT_SECRET, username: person.username, password, scope: 'openid' }) })).json();
check('the new user must choose a password before the temporary one works', /not fully set up/i.test((await signIn(firstPassword)).error_description ?? ''));
const portal = async user => (await get(user, '/api/admin/users')).json;
let row = (await portal(admin)).users.find(u => u.username === person.username);
check('the portal shows the name, email, phone and the pending password change', row?.first_name === 'DEMO' && row.last_name === 'Test User' && row.email === person.email
  && row.phone === person.phone && row.account?.exists === true && row.account.passwordChangeRequired === true && row.has_signed_in === false && row.removable === true);
const kcUser = async () => (await (await kc('GET', `/users?exact=true&username=${person.username}`)).json())[0];
const account = await kcUser();
for (const [weak, why] of [['Short1!aB', 'too short'], ['alllowercase123!', 'no upper-case letter'], ['ALLUPPERCASE123!', 'no lower-case letter'], ['NoNumbersHere!!', 'no number'], ['NoSymbolsHere123', 'no symbol']]) {
  check(`password rules: ${why} is refused`, (await kc('PUT', `/users/${account.id}/reset-password`, { type: 'password', value: weak, temporary: false })).status === 400);
}
check('Admin: edits the name and phone; the sign-in account follows', (await call(admin, 'PUT', `/api/admin/users/${row.id}`, { first_name: 'DEMO', last_name: 'Renamed User', phone: '000-000-0298' })).status === 200
  && (await kcUser()).lastName === 'Renamed User' && (await portal(admin)).users.find(u => u.id === row.id)?.name === 'DEMO Renamed User');
check('Admin: a bad email is refused', (await call(admin, 'PUT', `/api/admin/users/${row.id}`, { email: 'not-an-email' })).status === 400);
const scoped = await portal(aa);
check('Agency Admin: sees the users of its agency only', scoped.admin === false && scoped.users.some(u => u.username === 'demo-ems-entry') && scoped.users.some(u => u.username === 'demo-mixed')
  && !scoped.users.some(u => ['demo-hosp-entry', 'demo-admin', person.username].includes(u.username))
  && scoped.users.every(u => u.grants.every(g => g.agency_id === ID.A)));
check('Hospital Admin: sees the users of its hospital only', await (async () => { const p = await portal(ha);
  return p.users.some(u => u.username === 'demo-hosp-read') && !p.users.some(u => u.username === 'demo-ems-entry') && p.users.every(u => u.grants.every(g => g.facility_id === ID.X)); })());
check('Agency Admin: cannot require a password change outside its agency', (await call(aa, 'POST', `/api/admin/users/${row.id}/password`, { action: 'force' })).status === 404);
const scopedGrant = await call(admin, 'POST', '/api/admin/grants', { user_id: row.id, role: 'ems_read_only', agency_id: ID.A });
await kc('PUT', `/users/${account.id}`, { ...(await kcUser()), requiredActions: [] });
check('Agency Admin: requires a password change for a user of its agency', (await call(aa, 'POST', `/api/admin/users/${row.id}/password`, { action: 'force' })).status === 200
  && ((await kcUser()).requiredActions ?? []).includes('UPDATE_PASSWORD') && (await portal(aa)).users.find(u => u.id === row.id)?.account.passwordChangeRequired === true);
check('Hospital Admin: cannot do that for a user of an agency', [403, 404].includes((await call(ha, 'POST', `/api/admin/users/${row.id}/password`, { action: 'force' })).status));
check('Agency Admin: cannot require a password change of an Admin', await (async () => {
  const me = (await portal(admin)).users.find(u => u.username === admin);
  const g = await call(admin, 'POST', '/api/admin/grants', { user_id: me.id, role: 'ems_read_only', agency_id: ID.A });
  const r = await call(aa, 'POST', `/api/admin/users/${me.id}/password`, { action: 'force' });
  await call(admin, 'DELETE', `/api/admin/grants/${g.json.id}`);
  return r.status === 403; })());
check('Agency Admin: cannot set a temporary password, edit, disable or remove a user', (await call(aa, 'POST', `/api/admin/users/${row.id}/password`, { action: 'temporary' })).status === 403
  && (await call(aa, 'PUT', `/api/admin/users/${row.id}`, { active: false })).status === 403 && (await call(aa, 'DELETE', `/api/admin/users/${row.id}`)).status === 403);
const reset = await call(admin, 'POST', `/api/admin/users/${row.id}/password`, { action: 'temporary' });
check('Admin: sets a new temporary password', reset.status === 200 && reset.json.temporary_password.length >= 12 && reset.json.temporary_password !== firstPassword
  && /not fully set up/i.test((await signIn(reset.json.temporary_password)).error_description ?? '') && /invalid/i.test((await signIn(firstPassword)).error_description ?? ''));
check('Admin: disables the user, which also blocks the sign-in account', (await call(admin, 'PUT', `/api/admin/users/${row.id}`, { active: false })).status === 200
  && (await kcUser()).enabled === false && (await portal(admin)).users.find(u => u.id === row.id)?.active === false);
check('Admin: enables the user again', (await call(admin, 'PUT', `/api/admin/users/${row.id}`, { active: true })).status === 200 && (await kcUser()).enabled === true);
check('Admin: cannot disable or remove their own account', await (async () => { const me = (await portal(admin)).users.find(u => u.username === admin);
  return me.removable === false && (await call(admin, 'PUT', `/api/admin/users/${me.id}`, { active: false })).status === 400 && (await call(admin, 'DELETE', `/api/admin/users/${me.id}`)).status === 400; })());
check('Admin: removes the unused account, and its sign-in account goes with it', scopedGrant.status === 200 && (await call(admin, 'DELETE', `/api/admin/users/${row.id}`)).status === 200
  && !(await portal(admin)).users.some(u => u.username === person.username) && (await kcUser()) === undefined);

check('EMS Data Entry: deletes its program forms', (await call(entry, 'DELETE', `/api/program/annual/${aid}`)).status === 200 && (await call(entry, 'DELETE', `/api/program/monthly/${monthly.json?.id}`)).status === 200);

// clean up the test response
check('EMS Data Entry: deletes its response', (await call(entry, 'DELETE', `/api/responses/${rid}`)).status === 200);
check('the other agency\'s PCR stays, as a patient of its own', await (async () => { const r = await get('demo-mixed', `/api/responses/${oid}`); return r.status === 200 && r.json.patient.pcrs.length === 1 && r.json.patient.pcrs[0].is_master; })());
check('the other agency deletes its PCR', (await call('demo-mixed', 'DELETE', `/api/responses/${oid}`)).status === 200);
check('the deleted response is gone', (await get(admin, `/api/responses/${rid}`)).status === 404);

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);

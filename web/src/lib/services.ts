// Business operations. Pages and API routes both call these, so the permission checks live in one place.
// Each operation checks the user's grants first (API layer) and then runs inside withUser(), where the
// database applies row-level security and the PHI functions check and log identifier access again.
import { withUser, type Db } from './db';
import { badRequest, forbidden, notFound, ApiError } from './errors';
import { MODEL } from './model';
import {
  AGENCY_DOC, ANNUAL_DOC, FACILITY_DOC, FOLLOWUP_DOC, MONTHLY_DOC, RESPONSE_DOC, SUPPLIER_DOC, deleteDoc, loadDoc, saveDoc, type DocSpec, type Row,
} from './docs';
import {
  AGENCY_ROLES, FACILITY_ROLES, ROLE_LABELS, canEditAgency, canEditFacility, canReadAgency, canWriteAgency, canWriteFacility,
  canManageUsers, isAdmin, type CurrentUser,
} from './perms';
import {
  PASSWORD_RULES, idpAccounts, idpAdminUrl, idpCreate, idpDelete, idpExists, idpForcePasswordChange, idpManaged, idpTemporaryPassword, idpUpdate,
  type IdpAccount, type Profile,
} from './idp';

export type Option = { code: string; label: string; category: string | null; active: boolean; short?: string | null };
export type Lists = Record<string, Option[]>;
/** An agency, hospital or supplier in a picker. `state` is the postal abbreviation; `zone` is the IANA time zone of an agency or hospital. */
export type Ref = { id: string; name: string; state: string | null; active: boolean; zone?: string; pending?: boolean; phbt?: boolean; waiting?: number };
export type Refs = { agencies: Ref[]; facilities: Ref[]; suppliers?: Ref[] };
const STATE_ABBR = (column: string) => `(select o.source_label from transfuser.choice_option o where o.set_code = 'ansi.state' and o.code = ${column})`;

const str = (v: unknown) => (typeof v === 'string' ? v.trim() : '');
const label = (set: string, column: string) =>
  `(select o.label from transfuser.choice_option o where o.set_code = '${set}' and o.code = ${column})`;

// ------------------------------------------------------------------ lookups
export async function getLists(sets: string[]): Promise<Lists> {
  const out: Lists = Object.fromEntries(sets.map(s => [s, []]));
  if (!sets.length) return out;
  const rows = await withUser(null, db => db.query(
    'select set_code, code, label, source_label, category, active from transfuser.choice_option where set_code = any ($1) order by set_code, sort_order, label', [sets]));
  for (const r of rows.rows) out[r.set_code].push({ code: r.code, label: r.label, category: r.category, active: r.active, short: r.set_code === 'ansi.state' ? r.source_label : null });
  return out;
}

export async function getRefs(user: CurrentUser): Promise<Refs> {
  return withUser(user.id, async db => ({
    agencies: (await db.query(`select a.id, a.name, ${STATE_ABBR('a.state')} as state, a.active, transfuser.zone_name(a.time_zone, a.daylight_savings) as zone, a.is_phbt_program as phbt
                               from transfuser.agency a order by a.name`)).rows,
    facilities: (await db.query(`select f.id, f.name, ${STATE_ABBR('f.state')} as state, f.active, transfuser.zone_name(f.time_zone, f.daylight_savings) as zone
                                 from transfuser.facility f order by f.name`)).rows,
    suppliers: (await db.query(`select s.id, s.name, ${STATE_ABBR('s.state')} as state, s.active, s.status = 'requested' as pending
                                from transfuser.blood_supplier s order by s.name`)).rows,
  }));
}

// ---------------------------------------------------------------- responses
const RESPONSE_PHI = ['pcr_number', 'incident_number', 'response_number'];

async function responseIdentifiers(db: Db, ids: string[]): Promise<Map<string, Row>> {
  if (!ids.length) return new Map();
  const res = await db.query('select * from transfuser_phi.get_response_identifiers($1::uuid[])', [ids]);
  return new Map(res.rows.map(r => [r.response_id as string, r as Row]));
}

/**
 * EMS responses the user can see: those of their agencies, and PCRs of other agencies that are linked to the same
 * patient. Linked PCRs of other agencies are read-only and never carry identifiers.
 */
export async function listResponses(user: CurrentUser) {
  return withUser(user.id, async db => {
    const rows = (await db.query(`
      select r.id, r.case_id, c.registry_number, r.agency_id, r.destination_facility_id, r.unit_notified_at, r.unit_call_sign, r.age, r.is_demo,
             transfuser.agency_name(r.agency_id) as agency_name, f.name as destination_name, transfuser.agency_zone(r.agency_id) as zone,
             ${label('local.bleeding_cause', 'r.bleeding_cause')} as bleeding_cause,
             ${label('list.Impression', 'r.primary_impression')} as primary_impression,
             (select count(*)::int from transfuser.transfusion t where t.response_id = r.id) as units,
             (select count(*)::int from transfuser.ems_response x where x.case_id = r.case_id) as linked_pcrs,
             c.master_response_id = r.id as is_master
      from transfuser.ems_response r
      join transfuser.patient_case c on c.id = r.case_id
      left join transfuser.facility f on f.id = r.destination_facility_id
      order by r.unit_notified_at desc
      limit 500`)).rows;
    // Identifiers only for records where the user is Admin or Data Entry. Each read is logged by the database.
    const phi = await responseIdentifiers(db, rows.filter(r => canWriteAgency(user, r.agency_id)).map(r => r.id));
    return rows.map(r => {
      const id = phi.get(r.id);
      return { ...r, phi: canWriteAgency(user, r.agency_id), own: canReadAgency(user, r.agency_id),
        pcr_number: id?.pcr_number ?? null, incident_number: id?.incident_number ?? null };
    });
  });
}

/** The PCRs that share a patient case, as far as the user can see them. */
async function casePcrs(db: Db, user: CurrentUser, caseId: string) {
  const rows = (await db.query(`
    select r.id, r.agency_id, transfuser.agency_name(r.agency_id) as agency_name, r.unit_call_sign, r.unit_notified_at,
           ${label('eDisposition.30', 'r.transport_disposition')} as transport_disposition,
           (select count(*)::int from transfuser.transfusion t where t.response_id = r.id) as units,
           c.master_response_id = r.id as is_master, c.master_locked, transfuser.agency_zone(r.agency_id) as zone,
           transfuser.agency_zone((select m.agency_id from transfuser.ems_response m where m.id = c.master_response_id)) as master_zone
    from transfuser.ems_response r join transfuser.patient_case c on c.id = r.case_id
    where r.case_id = $1 order by r.unit_notified_at, r.id`, [caseId])).rows;
  return rows.map(r => ({ ...r, canWrite: canWriteAgency(user, r.agency_id) }));
}

export async function getResponse(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, RESPONSE_DOC, id);
    if (!doc) throw notFound();
    const canWrite = canWriteAgency(user, doc.agency_id as string);
    let identifiers: Row | null = null;
    if (canWrite) {
      const found = (await responseIdentifiers(db, [id])).get(id);
      identifiers = Object.fromEntries(RESPONSE_PHI.map(k => [k, found?.[k] ?? null]));
    }
    const pcrs = await casePcrs(db, user, doc.case_id as string);
    const registry = (await db.query('select transfuser.registry_number($1) as n', [doc.case_id])).rows[0].n as string | null;
    return { doc, identifiers, canWrite, own: canReadAgency(user, doc.agency_id as string),
      patient: { case_id: doc.case_id as string, registry_number: registry, pcrs, canManage: pcrs.some(p => p.canWrite) } };
  });
}

export async function saveResponse(user: CurrentUser, id: string | null, input: Row): Promise<string> {
  if (!canWriteAgency(user, str(input.agency_id))) throw forbidden('You cannot enter EMS data for this agency.');
  return withUser(user.id, async db => {
    if (id) {
      const current = await db.query('select agency_id from transfuser.ems_response where id = $1', [id]);
      if (!current.rows.length) throw notFound();
      if (!canWriteAgency(user, current.rows[0].agency_id)) throw forbidden();
    }
    const saved = await saveDoc(db, RESPONSE_DOC, id, input);
    const ident = input.identifiers;
    // A new PCR always gets a PCR number (eRecord.01): one is made when none is entered (see make_pcr_number).
    if ((ident && typeof ident === 'object') || !id) {
      const i = (ident && typeof ident === 'object' ? ident : {}) as Row;
      await db.query('select transfuser_phi.set_response_identifier($1, $2, $3, $4)',
        [saved, str(i.pcr_number), str(i.incident_number), str(i.response_number)]);
    }
    return saved;
  });
}

export async function deleteResponse(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const current = await db.query('select agency_id from transfuser.ems_response where id = $1', [id]);
    if (!current.rows.length) throw notFound();
    if (!canWriteAgency(user, current.rows[0].agency_id)) throw forbidden();
    await deleteDoc(db, RESPONSE_DOC, id);
  });
}

// ------------------------------------------------------------- linking PCRs
// One patient can have PCRs from several agencies. Linking puts them in one patient case; the PCR of the unit
// that transported the patient is the master record. A user links from a PCR they have Data Entry access to.
async function writableResponse(db: Db, user: CurrentUser, id: string) {
  const row = (await db.query('select agency_id, case_id from transfuser.ems_response where id = $1', [id])).rows[0];
  if (!row) throw notFound();
  return row as { agency_id: string; case_id: string };
}

/**
 * PCRs that could be the same patient: within 24 hours of this PCR (other units on the same incident first), or
 * matching a PCR number, an incident number or a registry number exactly.
 */
export async function linkCandidates(user: CurrentUser, id: string, number?: string) {
  return withUser(user.id, async db => {
    const row = await writableResponse(db, user, id);
    if (!canWriteAgency(user, row.agency_id)) throw forbidden('You need Data Entry access to this PCR to link it.');
    let ids: string[] | null = null;
    if (number) ids = (await db.query('select transfuser_phi.find_link_candidates($1, $2) as ids', [id, number])).rows[0].ids;
    return (await db.query('select * from transfuser.link_candidates($1, 24, $2::uuid[])', [id, ids])).rows;
  });
}

export async function linkResponses(user: CurrentUser, id: string, otherId: string) {
  if (!otherId) throw badRequest('Choose the PCR to link.');
  return withUser(user.id, async db => {
    const row = await writableResponse(db, user, id);
    if (!canWriteAgency(user, row.agency_id)) throw forbidden('You need Data Entry access to this PCR to link it.');
    return { case_id: (await db.query('select transfuser.link_responses($1, $2) as id', [id, otherId])).rows[0].id as string };
  });
}

/** Anyone with Data Entry access to one PCR of the patient can unlink a PCR or choose the master record. */
async function manageCase(user: CurrentUser, id: string, sql: string) {
  return withUser(user.id, async db => {
    const row = await writableResponse(db, user, id);
    const pcrs = await casePcrs(db, user, row.case_id);
    if (!pcrs.some(p => p.canWrite)) throw forbidden('You need Data Entry access to one of the linked PCRs.');
    await db.query(sql, [id]);
  });
}
export const unlinkResponse = (user: CurrentUser, id: string) => manageCase(user, id, 'select transfuser.unlink_response($1)');
export const setMasterResponse = (user: CurrentUser, id: string) => manageCase(user, id, 'select transfuser.set_case_master($1)');

/** The linking menu: the user's own PCRs, with how many PCRs each patient has. */
export async function listLinkable(user: CurrentUser) {
  const rows = await listResponses(user);
  return rows.filter(r => r.phi);
}

// ---------------------------------------------------------------- follow-up
async function caseSummary(db: Db, caseId: string): Promise<Row | null> {
  return (await db.query('select * from transfuser.case_summary($1)', [caseId])).rows[0] ?? null;
}

export async function listFollowups(user: CurrentUser) {
  return withUser(user.id, async db => {
    const rows = (await db.query(`
      select e.id, e.case_id, e.facility_id, e.ed_arrival_at, e.is_demo, f.name as facility_name, transfuser.zone_name(f.time_zone, f.daylight_savings) as zone,
             s.unit_notified_at, s.agency_name, s.registry_number,
             s.transfusion_count, s.pcr_count,
             ${label('ntds.ed_discharge_disposition', 'e.ed_disposition')} as ed_disposition,
             ${label('local.yes_no_unknown', 'e.alive_30d')} as alive_30d
      from transfuser.hospital_encounter e
      join transfuser.facility f on f.id = e.facility_id
      left join lateral transfuser.case_summary(e.case_id) s on true
      order by e.ed_arrival_at desc nulls last
      limit 500`)).rows;
    const allowed = rows.filter(r => canWriteFacility(user, r.facility_id)).map(r => r.id);
    const mrn = new Map<string, string | null>(), csn = new Map<string, string | null>();
    if (allowed.length) {
      const res = await db.query('select * from transfuser_phi.get_encounter_identifiers($1::uuid[])', [allowed]);
      for (const r of res.rows) { mrn.set(r.encounter_id, r.mrn); csn.set(r.encounter_id, r.csn); }
    }
    return rows.map(r => ({ ...r, phi: canWriteFacility(user, r.facility_id), mrn: mrn.get(r.id) ?? null, csn: csn.get(r.id) ?? null }));
  });
}

/**
 * The pick lists of the new follow-up form: patients taken to this hospital who have no follow-up yet, each with the
 * incident number and the PCR number of the transporting unit. Reading the list is logged for every record in it.
 */
export async function followupCandidates(user: CurrentUser, facilityId: string) {
  if (!facilityId) throw badRequest('Choose the hospital.');
  if (!canWriteFacility(user, facilityId)) throw forbidden('You cannot enter hospital data for this hospital.');
  return withUser(user.id, async db => (await db.query('select * from transfuser_phi.followup_candidates($1)', [facilityId])).rows as FollowupCandidate[]);
}
export type FollowupCandidate = {
  response_id: string; case_id: string; registry_number: string; agency_name: string; incident_number: string; pcr_number: string;
  unit_call_sign: string | null; unit_notified_at: string; zone: string;
};

export async function getFollowup(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, FOLLOWUP_DOC, id);
    if (!doc) throw notFound();
    const canWrite = canWriteFacility(user, doc.facility_id as string);
    let identifiers: Row | null = null;
    let pcrs: Row[] = [];
    if (canWrite) {
      const enc = (await db.query('select * from transfuser_phi.get_encounter_identifiers($1::uuid[])', [[id]])).rows[0];
      pcrs = (await db.query('select * from transfuser_phi.get_case_identifiers($1)', [doc.case_id])).rows;
      const master = pcrs.find(p => p.is_master) ?? pcrs[0];
      identifiers = { mrn: enc?.mrn ?? null, csn: enc?.csn ?? null, incident_number: master?.incident_number ?? null, pcr_number: master?.pcr_number ?? null };
    }
    return { doc, identifiers, pcrs, canWrite, summary: await caseSummary(db, doc.case_id as string) };
  });
}

export async function saveFollowup(user: CurrentUser, id: string | null, input: Row): Promise<string> {
  return withUser(user.id, async db => {
    let fixed: Row = {};
    if (id) {
      const current = await db.query('select facility_id from transfuser.hospital_encounter where id = $1', [id]);
      if (!current.rows.length) throw notFound();
      if (!canWriteFacility(user, current.rows[0].facility_id)) throw forbidden();
    } else {
      const facility = str(input.facility_id);
      if (!canWriteFacility(user, facility)) throw forbidden('You cannot enter hospital data for this hospital.');
      // The patient is named by the PCR of the transporting unit, chosen from the pick lists.
      const response = str(input.response_id);
      if (!response) throw badRequest('Choose the hospital, the incident number and the PCR number of the patient.');
      const found = (await db.query('select transfuser.followup_case($1, $2) as id', [response, facility])).rows[0].id;
      if (!found) throw new ApiError(404, 'That PCR is not the transporting unit\'s record of a patient taken to this hospital.');
      const existing = await db.query('select id from transfuser.hospital_encounter where case_id = $1', [found]);
      if (existing.rows.length) throw new ApiError(409, 'A follow-up record already exists for this patient.');
      fixed = { case_id: found, facility_id: facility };
    }
    const saved = await saveDoc(db, FOLLOWUP_DOC, id, input, { fixed });
    const ident = input.identifiers;
    // MRN: this patient, every encounter. CSN: this patient, this encounter. A number that is not sent is left as it is.
    if (ident && typeof ident === 'object' && ('mrn' in (ident as Row) || 'csn' in (ident as Row))) {
      const i = ident as Row;
      await db.query('select transfuser_phi.set_encounter_identifier($1, $2, $3)', [saved, 'mrn' in i ? str(i.mrn) : null, 'csn' in i ? str(i.csn) : null]);
    }
    return saved;
  });
}

export async function deleteFollowup(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const current = await db.query('select facility_id from transfuser.hospital_encounter where id = $1', [id]);
    if (!current.rows.length) throw notFound();
    if (!canWriteFacility(user, current.rows[0].facility_id)) throw forbidden();
    await deleteDoc(db, FOLLOWUP_DOC, id);
  });
}

// ------------------------------------------------------------ program forms
type ProgramKind = 'annual' | 'monthly';
const PROGRAM: Record<ProgramKind, { spec: DocSpec; order: string; period: string }> = {
  annual: { spec: ANNUAL_DOC, order: 's.stat_year desc', period: 's.stat_year as year, null::int as month' },
  monthly: { spec: MONTHLY_DOC, order: 's.report_year desc, s.report_month desc', period: 's.report_year as year, s.report_month as month' },
};

export async function listProgram(user: CurrentUser, kind: ProgramKind) {
  const p = PROGRAM[kind];
  return withUser(user.id, async db => (await db.query(`
    select s.id, s.agency_id, a.name as agency_name, ${p.period}, s.status, s.submitted_at, s.is_demo
    from transfuser.${p.spec.root} s join transfuser.agency a on a.id = s.agency_id
    order by ${p.order}, a.name limit 500`)).rows);
}

export async function getProgram(user: CurrentUser, kind: ProgramKind, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, PROGRAM[kind].spec, id);
    if (!doc) throw notFound();
    const log = (await db.query('select * from transfuser.form_edit_log($1)', [id])).rows;
    // Counted from the PCRs, so nobody has to enter them: units and patients transfused in this agency and month.
    const calculated = kind === 'monthly'
      ? (await db.query('select transfuser.monthly_calculated($1, $2, $3) as c', [doc.agency_id, doc.report_year, doc.report_month])).rows[0].c
      : null;
    return { doc, canWrite: canWriteAgency(user, doc.agency_id as string), log, calculated };
  });
}

/** The annual statistics of an agency worked out from its twelve monthly reports. */
export async function annualFromMonthly(user: CurrentUser, agencyId: string, year: number) {
  if (!canReadAgency(user, agencyId)) throw forbidden();
  if (!Number.isInteger(year)) throw badRequest('Enter the year first.');
  return withUser(user.id, async db => (await db.query('select transfuser.annual_from_monthly($1, $2) as c', [agencyId, year])).rows[0].c);
}

/**
 * What should be on hand at the start of a month, worked out from the report of the month before. The monthly form
 * shows it beside the figure entered by hand, which stays the audit point.
 */
export async function carryOver(user: CurrentUser, agencyId: string, year: number, month: number) {
  if (!canReadAgency(user, agencyId)) throw forbidden();
  if (!Number.isInteger(year) || !Number.isInteger(month) || month < 1 || month > 12) throw badRequest('Enter the year and the month first.');
  return withUser(user.id, async db => (await db.query('select transfuser.monthly_carry_over($1, $2, $3) as c', [agencyId, year, month])).rows[0].c);
}

/** For a new annual form: the service area figures of the most recent submitted monthly or annual report up to that year. */
export async function annualCarryOver(user: CurrentUser, agencyId: string, year: number) {
  if (!canReadAgency(user, agencyId)) throw forbidden();
  if (!Number.isInteger(year)) throw badRequest('Enter the year first.');
  return withUser(user.id, async db => ({ previous_report: false, rows: [],
    service_area: (await db.query('select transfuser.latest_service_area($1, $2) as a', [agencyId, year])).rows[0].a }));
}

export async function saveProgram(user: CurrentUser, kind: ProgramKind, id: string | null, input: Row): Promise<string> {
  if (!canWriteAgency(user, str(input.agency_id))) throw forbidden('You cannot enter program data for this agency.');
  const status = input.status === 'submitted' ? 'submitted' : 'draft';
  const spec = PROGRAM[kind].spec;
  return withUser(user.id, async db => {
    if (id) {
      const current = await db.query(`select agency_id from transfuser.${spec.root} where id = $1`, [id]);
      if (!current.rows.length) throw notFound();
      if (!canWriteAgency(user, current.rows[0].agency_id)) throw forbidden();
    }
    return saveDoc(db, spec, id, input, { fixed: { status } });
  });
}

export async function deleteProgram(user: CurrentUser, kind: ProgramKind, id: string) {
  const spec = PROGRAM[kind].spec;
  return withUser(user.id, async db => {
    const current = await db.query(`select agency_id from transfuser.${spec.root} where id = $1`, [id]);
    if (!current.rows.length) throw notFound();
    if (!canWriteAgency(user, current.rows[0].agency_id)) throw forbidden();
    await deleteDoc(db, spec, id);
  });
}

// ----------------------------------------------------- agencies and hospitals
type OrgKind = 'agency' | 'facility';
const ORG: Record<OrgKind, { spec: DocSpec; identity: string[]; canEdit: (u: CurrentUser, id: string) => boolean; uses: string[] }> = {
  agency: { spec: AGENCY_DOC, identity: ['state', 'state_agency_id', 'active'], canEdit: canEditAgency,
    uses: ['ems_response', 'agency_annual_statistic', 'agency_monthly_report'] },
  facility: { spec: FACILITY_DOC, identity: ['state', 'active'], canEdit: canEditFacility, uses: ['hospital_encounter'] },
};

export async function listOrgs(user: CurrentUser, kind: OrgKind) {
  return withUser(user.id, async db => {
    const rows = (await db.query(`select t.*, ${STATE_ABBR('t.state')} as state_abbr from transfuser.${kind} t order by t.name`)).rows;
    if (kind === 'facility') {
      const codes = (await db.query(`select c.facility_id, ${STATE_ABBR('c.state')} as state, c.code from transfuser.facility_location_code c order by 2, 3`)).rows;
      for (const r of rows) r.location_codes = codes.filter(c => c.facility_id === r.id).map(c => `${c.state}: ${c.code}`).join(', ');
    }
    return rows.map(r => ({ ...r, canEdit: ORG[kind].canEdit(user, r.id) }));
  });
}

export async function getOrg(user: CurrentUser, kind: OrgKind, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, ORG[kind].spec, id);
    if (!doc) throw notFound();
    return { doc, canEdit: ORG[kind].canEdit(user, id), admin: isAdmin(user) };
  });
}

/** Only an Admin adds agencies and hospitals or changes their identity. Agency and Hospital Admins edit their own record's information. */
export async function saveOrg(user: CurrentUser, kind: OrgKind, id: string | null, input: Row): Promise<string> {
  const admin = isAdmin(user);
  if (!id && !admin) throw forbidden('Only an Admin can add agencies and hospitals.');
  if (id && !ORG[kind].canEdit(user, id)) throw forbidden();
  return withUser(user.id, db => saveDoc(db, ORG[kind].spec, id, input,
    admin ? {} : { skip: ORG[kind].identity, skipChildren: ['location_codes'] }));
}

export async function deleteOrg(user: CurrentUser, kind: OrgKind, id: string) {
  if (!isAdmin(user)) throw forbidden('Only an Admin can remove agencies and hospitals.');
  return withUser(user.id, async db => {
    for (const t of ORG[kind].uses) {
      const col = t === 'ems_response' || t.startsWith('agency_') ? 'agency_id' : 'facility_id';
      const n = (await db.query(`select count(*)::int as n from transfuser.${t} where ${col} = $1`, [id])).rows[0].n;
      if (n > 0) throw new ApiError(409, 'This record has data linked to it. Deactivate it instead of removing it.');
    }
    await deleteDoc(db, ORG[kind].spec, id);
  });
}

// ---------------------------------------------------------------- suppliers
// A shared directory of blood suppliers, so every agency names a supplier the same way. An Admin adds suppliers.
// An Agency Admin can request one; an Admin then approves it, or merges it into a supplier that is already listed.

export async function listSuppliers(user: CurrentUser) {
  return withUser(user.id, async db => (await db.query(`
    select s.*, ${STATE_ABBR('s.state')} as state_abbr, ${label('local.supplier_type', 's.supplier_type')} as supplier_type_label,
           transfuser.agency_name(s.requested_by_agency_id) as requested_by_agency, f.name as facility_name,
           (select count(*)::int from transfuser.transfusion t where t.supplier_id = s.id) as units_transfused
    from transfuser.blood_supplier s left join transfuser.facility f on f.id = s.facility_id
    order by s.status desc, s.name`)).rows);
}

export async function getSupplier(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, SUPPLIER_DOC, id);
    if (!doc) throw notFound();
    return { doc, admin: isAdmin(user) };
  });
}

export async function saveSupplier(user: CurrentUser, id: string | null, input: Row): Promise<string> {
  const admin = isAdmin(user);
  if (id && !admin) throw forbidden('Only an Admin can change a supplier.');
  let fixed: Row = {};
  if (!id) {
    const agency = str(input.requested_by_agency_id);
    if (!admin && !canEditAgency(user, agency)) throw forbidden('Only an Admin adds suppliers. An Agency Admin can request one for their agency.');
    fixed = admin ? { status: 'approved' } : { status: 'requested', requested_by_agency_id: agency };
  }
  return withUser(user.id, db => saveDoc(db, SUPPLIER_DOC, id, input, { fixed }));
}

export async function approveSupplier(user: CurrentUser, id: string) {
  if (!isAdmin(user)) throw forbidden('Only an Admin can approve a supplier.');
  return withUser(user.id, async db => {
    const res = await db.query("update transfuser.blood_supplier set status = 'approved' where id = $1", [id]);
    if (!res.rowCount) throw notFound();
  });
}

/** The requested supplier is already listed: move everything recorded against the request to the existing supplier. */
export async function mergeSupplier(user: CurrentUser, id: string, intoId: string) {
  if (!isAdmin(user)) throw forbidden('Only an Admin can merge suppliers.');
  if (!intoId) throw badRequest('Choose the existing supplier.');
  return withUser(user.id, async db => { await db.query('select transfuser.merge_supplier($1, $2)', [id, intoId]); });
}

export async function deleteSupplier(user: CurrentUser, id: string) {
  if (!isAdmin(user)) throw forbidden('Only an Admin can remove a supplier.');
  return withUser(user.id, async db => {
    const used = (await db.query(`select (select count(*) from transfuser.transfusion where supplier_id = $1) +
      (select count(*) from transfuser.agency_monthly_inventory where supplier_id = $1) as n`, [id])).rows[0].n;
    if (Number(used) > 0) throw new ApiError(409, 'This supplier is used in records. Deactivate it, or merge it into another supplier.');
    await deleteDoc(db, SUPPLIER_DOC, id);
  });
}

// --------------------------------------------------------- users and grants
// The user portal. An Admin adds, edits, disables and removes users and gives them grants. Agency Admins and
// Hospital Admins see the users who hold a grant for their agency or hospital and can require a password change.
// A person who has signed in is never removed, only disabled; demo accounts and accounts never used can be removed.
// Sign-in accounts live at the OIDC provider: see lib/idp.ts for when the portal manages them too.
const adminOnly = (user: CurrentUser) => { if (!isAdmin(user)) throw forbidden('Only an Admin can do that.'); };
const text = (v: unknown) => str(v) || null;
const fullName = (first: string | null, last: string | null) => [first, last].filter(Boolean).join(' ') || null;

type UserRecord = {
  id: string; username: string; first_name: string | null; last_name: string | null; display_name: string | null; email: string | null;
  phone: string | null; active: boolean; last_login_at: string | null; is_demo: boolean; has_signed_in: boolean; can_act: boolean;
};
type GrantRecord = { id: string; user_id: string; role: string; agency_id: string | null; facility_id: string | null; agency_name: string | null; facility_name: string | null };

export async function listUsers(user: CurrentUser) {
  const admin = isAdmin(user);
  if (!canManageUsers(user)) throw forbidden('Only an Admin, an Agency Admin or a Hospital Admin can see users.');
  const managed = idpManaged();
  let accounts: Map<string, IdpAccount> | null = null;
  let warning: string | null = null;
  if (managed) {
    try { accounts = await idpAccounts(); } catch (err) { warning = err instanceof ApiError ? err.message : 'The sign-in service cannot be reached.'; }
  }
  return withUser(user.id, async db => {
    // Row-level security returns every user to an Admin, and to an Agency or Hospital Admin the users (and grants) in their scope.
    const users = (await db.query(`
      select id, username, first_name, last_name, display_name, email, phone, active, last_login_at, is_demo,
             oidc_subject is not null as has_signed_in, transfuser.can_act_on_user(id) as can_act
      from transfuser.app_user order by is_demo, lower(coalesce(last_name, display_name, username)), username`)).rows as UserRecord[];
    const grants = (await db.query(`
      select g.id, g.user_id, g.role, g.agency_id, g.facility_id, a.name as agency_name, f.name as facility_name
      from transfuser.user_grant g left join transfuser.agency a on a.id = g.agency_id left join transfuser.facility f on f.id = g.facility_id
      order by g.role, a.name, f.name`)).rows as GrantRecord[];
    return {
      admin, managed, demo: user.isDemo === true, adminUrl: idpAdminUrl(), warning, passwordRules: managed && !user.isDemo ? PASSWORD_RULES : null,
      users: users.map(u => {
        const account = accounts?.get(u.username.toLowerCase()) ?? null;
        return {
          ...u,
          name: fullName(u.first_name, u.last_name) ?? u.display_name ?? u.username,
          removable: admin && u.id !== user.id && (u.is_demo || !u.has_signed_in),
          account: accounts ? { exists: !!account, enabled: account?.enabled ?? false, passwordChangeRequired: account?.passwordChangeRequired ?? false } : null,
          grants: grants.filter(g => g.user_id === u.id).map(g => ({ ...g, role_label: ROLE_LABELS[g.role] ?? g.role })),
        };
      }),
    };
  });
}
export type UserList = Awaited<ReturnType<typeof listUsers>>;

function userFields(input: Row) {
  const email = text(input.email)?.toLowerCase() ?? null;
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) throw badRequest('The email address does not look right.');
  return { first_name: text(input.first_name), last_name: text(input.last_name), email, phone: text(input.phone) };
}

/**
 * Add a user. With the bundled sign-in service the sign-in account is created too, with a temporary password that
 * is returned once and stored nowhere. With another provider the username must match the one at that provider.
 */
export async function createUser(user: CurrentUser, input: Row) {
  adminOnly(user);
  const username = str(input.username).toLowerCase();
  if (!/^[a-z0-9][a-z0-9._@-]{1,63}$/.test(username)) throw badRequest('Enter a username: 2 to 64 letters, numbers, dots, dashes or underscores.');
  const f = userFields(input);
  const managed = idpManaged();
  if (managed && (!f.first_name || !f.last_name || !f.email)) throw badRequest('Enter the first name, the last name and the email.');
  return withUser(user.id, async db => {
    if ((await db.query('select 1 from transfuser.app_user where lower(username) = $1', [username])).rows.length) {
      throw new ApiError(409, 'A user with this username already exists.');
    }
    const id = (await db.query(
      'insert into transfuser.app_user (username, first_name, last_name, display_name, email, phone) values ($1, $2, $3, $4, $5, $6) returning id',
      [username, f.first_name, f.last_name, fullName(f.first_name, f.last_name) ?? text(input.display_name), f.email, f.phone])).rows[0].id as string;
    let temporaryPassword: string | null = null;
    // A sign-in account that already exists (made at the provider) is left as it is.
    if (managed && !(await idpExists(username))) {
      // A demo account has no password tools: a user added there signs in with the shared demo password (DEMO_PASSWORD).
      if (user.isDemo && !process.env.DEMO_PASSWORD) throw badRequest('The demo password is not set.');
      temporaryPassword = await idpCreate(username, { firstName: f.first_name, lastName: f.last_name, email: f.email }, user.isDemo ? process.env.DEMO_PASSWORD : undefined);
      await db.query('select transfuser.log_user_action($1, $2)', [id, 'sign_in_account_created']);
    }
    return { id, temporary_password: temporaryPassword };
  });
}

/** Edit the name, email and phone, or disable and enable the account. Disabling also blocks the sign-in account. */
export async function updateUser(user: CurrentUser, id: string, input: Row) {
  adminOnly(user);
  if (id === user.id && input.active === false) throw badRequest('You cannot disable your own account.');
  return withUser(user.id, async db => {
    const cur = (await db.query('select username, first_name, last_name, display_name, email, phone, active from transfuser.app_user where id = $1', [id])).rows[0];
    if (!cur) throw notFound();
    const f = userFields({ first_name: cur.first_name, last_name: cur.last_name, email: cur.email, phone: cur.phone,
      ...Object.fromEntries(['first_name', 'last_name', 'email', 'phone'].filter(k => k in input).map(k => [k, input[k]])) });
    const active = typeof input.active === 'boolean' ? input.active : cur.active as boolean;
    await db.query('update transfuser.app_user set first_name = $2, last_name = $3, email = $4, phone = $5, active = $6, display_name = $7 where id = $1',
      [id, f.first_name, f.last_name, f.email, f.phone, active, fullName(f.first_name, f.last_name) ?? cur.display_name]);
    if (idpManaged()) {
      const change: Profile = {};
      if (f.first_name !== cur.first_name) change.firstName = f.first_name;
      if (f.last_name !== cur.last_name) change.lastName = f.last_name;
      if (f.email !== cur.email) change.email = f.email;
      if (active !== cur.active) change.enabled = active;
      if (Object.keys(change).length) await idpUpdate(cur.username, change);
    }
  });
}

/**
 * 'force': the person must choose a new password at their next sign-in (Admin, or the Agency or Hospital Admin of the user).
 * 'temporary': a new temporary password for a forgotten one (Admin only), returned once.
 */
export async function userPassword(user: CurrentUser, id: string, action: string) {
  if (user.isDemo) throw forbidden('The demo has no password tools: every demo account uses the shared demo password.');
  if (action !== 'force' && action !== 'temporary') throw badRequest('Unknown action.');
  if (action === 'temporary') adminOnly(user);
  if (!canManageUsers(user)) throw forbidden();
  if (!idpManaged()) throw badRequest('Passwords are managed by your organization\'s sign-in provider, not in TransfuseR.');
  return withUser(user.id, async db => {
    const row = (await db.query('select username, transfuser.can_act_on_user(id) as ok from transfuser.app_user where id = $1', [id])).rows[0];
    if (!row) throw notFound();
    if (!row.ok) throw forbidden('You can only do this for users of your own agency or hospital.');
    if (action === 'force') {
      await idpForcePasswordChange(row.username);
      await db.query('select transfuser.log_user_action($1, $2)', [id, 'force_password_change']);
      return { ok: true, temporary_password: null as string | null };
    }
    const password = await idpTemporaryPassword(row.username);
    await db.query('select transfuser.log_user_action($1, $2)', [id, 'temporary_password']);
    return { ok: true, temporary_password: password as string | null };
  });
}

/** Remove a demo account or an account that was never used. Anyone who has signed in is disabled instead. */
export async function deleteUser(user: CurrentUser, id: string) {
  adminOnly(user);
  if (id === user.id) throw badRequest('You cannot remove your own account.');
  return withUser(user.id, async db => {
    const row = (await db.query('select username, is_demo, oidc_subject is not null as has_signed_in from transfuser.app_user where id = $1', [id])).rows[0];
    if (!row) throw notFound();
    if (!row.is_demo && row.has_signed_in) throw new ApiError(409, 'A user who has signed in is never removed. Disable the account instead.');
    await db.query('delete from transfuser.app_user where id = $1', [id]);
    if (idpManaged()) await idpDelete(row.username);
  });
}

export async function addGrant(user: CurrentUser, input: Row) {
  adminOnly(user);
  const role = str(input.role);
  if (!ROLE_LABELS[role]) throw badRequest('Choose a role.');
  const agency = AGENCY_ROLES.includes(role) ? str(input.agency_id) : '';
  const facility = FACILITY_ROLES.includes(role) ? str(input.facility_id) : '';
  if (AGENCY_ROLES.includes(role) && !agency) throw badRequest(`${ROLE_LABELS[role]} needs an EMS agency.`);
  if (FACILITY_ROLES.includes(role) && !facility) throw badRequest(`${ROLE_LABELS[role]} needs a hospital.`);
  return withUser(user.id, async db => (await db.query(
    'insert into transfuser.user_grant (user_id, role, agency_id, facility_id) values ($1, $2, $3, $4) returning id',
    [str(input.user_id), role, agency || null, facility || null])).rows[0].id as string);
}

export async function removeGrant(user: CurrentUser, id: string) {
  adminOnly(user);
  return withUser(user.id, async db => {
    const g = (await db.query('select user_id, role from transfuser.user_grant where id = $1', [id])).rows[0];
    if (!g) throw notFound();
    if (g.user_id === user.id && g.role === 'admin') throw badRequest('You cannot remove your own Admin grant.');
    await db.query('delete from transfuser.user_grant where id = $1', [id]);
  });
}

// ------------------------------------------------------------------ reports
/** A link that opens the dashboard as this user. The dashboard then shows only the records the user can see. */
export async function createReportUrl(user: CurrentUser): Promise<string> {
  if (!user.grants.length) throw forbidden('You have no grants yet.');
  const token = await withUser(user.id, async db => (await db.query('select transfuser.create_report_token() as token')).rows[0].token as string);
  return `${(process.env.DASHBOARD_URL ?? '').replace(/\/$/, '')}/?token=${token}`;
}

export { canReadAgency };


// ------------------------------------------------------- codes outside the lists, and imports
/** Codes an import found that are not in their list, with how many records use each, and the latest imports. Admin only. */
export async function listUnlisted(user: CurrentUser) {
  adminOnly(user);
  return withUser(user.id, async db => {
    const codes = (await db.query(`select set_code, code, label from transfuser.choice_option where category = 'unlisted' order by set_code, code`)).rows as
      { set_code: string; code: string; label: string }[];
    const columns = Object.entries(MODEL.tables).flatMap(([t, def]) => def.columns.filter(c => c.choiceSet).map(c => ({ table: `${def.schema}.${t}`, column: c.name, set: c.choiceSet!, many: c.type === 'choices' })));
    const out = [];
    for (const c of codes) {
      let uses = 0;
      for (const col of columns.filter(x => x.set === c.set_code)) {
        const where = col.many ? `$1 = any (${col.column})` : `${col.column} = $1`;
        uses += Number((await db.query(`select count(*) n from ${col.table} where ${where}`, [c.code])).rows[0].n);
      }
      out.push({ set: c.set_code, code: c.code, label: c.label, uses });
    }
    const imports = (await db.query(`select id, created_at, source_system, directory, summary, is_demo, (select coalesce(display_name, username) from transfuser.app_user u where u.id = d.created_by) as by
                                     from transfuser.data_import d order by created_at desc limit 10`)).rows;
    // Only codes used by records this Admin can see: a demo Admin never learns what the real data holds, nor the other way round.
    return { codes: out.filter(c => c.uses > 0).sort((a, b) => b.uses - a.uses || a.set.localeCompare(b.set)), imports };
  });
}

export async function setUnlistedCode(user: CurrentUser, input: Row) {
  adminOnly(user);
  const set = str(input.set_code), code = str(input.code);
  if (!set || !code) throw badRequest('Choose a code.');
  await withUser(user.id, db => db.query('select transfuser.set_unlisted_code($1, $2, $3, $4)', [set, code, str(input.label), input.listed === true]));
}


/** The hospitals the user can enter follow-ups for that have a patient waiting, with how many are waiting. */
export async function followupHospitals(user: CurrentUser): Promise<{ id: string; waiting: number }[]> {
  return withUser(user.id, async db => (await db.query('select facility_id as id, waiting from transfuser_phi.followup_hospitals()')).rows as { id: string; waiting: number }[]);
}

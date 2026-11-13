// Business operations. Pages and API routes both call these, so the permission checks live in one place.
// Each operation checks the user's grants first (API layer) and then runs inside withUser(), where the
// database applies row-level security and the PHI functions check and log identifier access again.
import { withUser, type Db } from './db';
import { badRequest, forbidden, notFound, ApiError } from './errors';
import {
  AGENCY_DOC, ANNUAL_DOC, FACILITY_DOC, FOLLOWUP_DOC, MONTHLY_DOC, RESPONSE_DOC, deleteDoc, loadDoc, saveDoc, type DocSpec, type Row,
} from './docs';
import {
  AGENCY_ROLES, FACILITY_ROLES, ROLE_LABELS, canEditAgency, canEditFacility, canReadAgency, canWriteAgency, canWriteFacility,
  isAdmin, type CurrentUser,
} from './perms';

export type Option = { code: string; label: string; category: string | null; active: boolean };
export type Lists = Record<string, Option[]>;
export type Ref = { id: string; name: string; state: string; active: boolean };
export type Refs = { agencies: Ref[]; facilities: Ref[] };

const str = (v: unknown) => (typeof v === 'string' ? v.trim() : '');
const label = (set: string, column: string) =>
  `(select o.label from transfuser.choice_option o where o.set_code = '${set}' and o.code = ${column})`;

// ------------------------------------------------------------------ lookups
export async function getLists(sets: string[]): Promise<Lists> {
  const out: Lists = Object.fromEntries(sets.map(s => [s, []]));
  if (!sets.length) return out;
  const rows = await withUser(null, db => db.query(
    'select set_code, code, label, category, active from transfuser.choice_option where set_code = any ($1) order by set_code, sort_order, label', [sets]));
  for (const r of rows.rows) out[r.set_code].push({ code: r.code, label: r.label, category: r.category, active: r.active });
  return out;
}

export async function getRefs(user: CurrentUser): Promise<Refs> {
  return withUser(user.id, async db => ({
    agencies: (await db.query('select id, name, state, active from transfuser.agency order by name')).rows,
    facilities: (await db.query('select id, name, state, active from transfuser.facility order by name')).rows,
  }));
}

// ---------------------------------------------------------------- responses
const RESPONSE_PHI = ['pcr_number', 'incident_number', 'response_number', 'incident_city', 'incident_zip'];

async function responseIdentifiers(db: Db, ids: string[]): Promise<Map<string, Row>> {
  if (!ids.length) return new Map();
  const res = await db.query('select * from transfuser_phi.get_response_identifiers($1::uuid[])', [ids]);
  return new Map(res.rows.map(r => [r.response_id as string, r as Row]));
}

export async function listResponses(user: CurrentUser) {
  return withUser(user.id, async db => {
    const rows = (await db.query(`
      select r.id, r.agency_id, r.destination_facility_id, r.unit_notified_at, r.age, r.is_dummy, a.name as agency_name, f.name as destination_name,
             ${label('local.bleeding_cause', 'r.bleeding_cause')} as bleeding_cause,
             ${label('list.Impression', 'r.primary_impression')} as primary_impression,
             (select count(*)::int from transfuser.transfusion t where t.response_id = r.id) as units
      from transfuser.ems_response r
      join transfuser.agency a on a.id = r.agency_id
      left join transfuser.facility f on f.id = r.destination_facility_id
      order by r.unit_notified_at desc
      limit 500`)).rows;
    // Identifiers only for records where the user is Admin or Data Entry. Each read is logged by the database.
    const phi = await responseIdentifiers(db, rows.filter(r => canWriteAgency(user, r.agency_id)).map(r => r.id));
    return rows.map(r => {
      const id = phi.get(r.id);
      return { ...r, phi: canWriteAgency(user, r.agency_id), pcr_number: id?.pcr_number ?? null, incident_number: id?.incident_number ?? null };
    });
  });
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
    return { doc, identifiers, canWrite };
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
    if (ident && typeof ident === 'object') {
      const i = ident as Row;
      await db.query('select transfuser_phi.set_response_identifier($1, $2, $3, $4, $5, $6)',
        [saved, str(i.pcr_number), str(i.incident_number), str(i.response_number), str(i.incident_city), str(i.incident_zip)]);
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

// ---------------------------------------------------------------- follow-up
async function responseSummary(db: Db, responseId: string): Promise<Row | null> {
  return (await db.query('select * from transfuser.response_summary($1)', [responseId])).rows[0] ?? null;
}

export async function listFollowups(user: CurrentUser) {
  return withUser(user.id, async db => {
    const rows = (await db.query(`
      select e.id, e.response_id, e.facility_id, e.ed_arrival_at, e.is_dummy, f.name as facility_name, s.unit_notified_at, s.agency_name, s.transfusion_count,
             ${label('ntds.ed_discharge_disposition', 'e.ed_disposition')} as ed_disposition,
             ${label('local.yes_no_unknown', 'e.alive_30d')} as alive_30d
      from transfuser.hospital_encounter e
      join transfuser.facility f on f.id = e.facility_id
      left join lateral transfuser.response_summary(e.response_id) s on true
      order by e.ed_arrival_at desc nulls last
      limit 500`)).rows;
    const allowed = rows.filter(r => canWriteFacility(user, r.facility_id)).map(r => r.id);
    const mrn = new Map<string, string | null>();
    if (allowed.length) {
      const res = await db.query('select * from transfuser_phi.get_encounter_identifiers($1::uuid[])', [allowed]);
      for (const r of res.rows) mrn.set(r.encounter_id, r.mrn);
    }
    return rows.map(r => ({ ...r, phi: canWriteFacility(user, r.facility_id), mrn: mrn.get(r.id) ?? null }));
  });
}

/** Find the EMS response for a follow-up by PCR number and incident number. The search is logged. */
export async function lookupResponse(user: CurrentUser, input: Row) {
  const facility = str(input.facility_id), pcr = str(input.pcr_number), incident = str(input.incident_number);
  if (!facility || !pcr || !incident) throw badRequest('Choose the hospital and enter the PCR number and the incident number.');
  if (!canWriteFacility(user, facility)) throw forbidden('You cannot enter hospital data for this hospital.');
  return withUser(user.id, async db => {
    const found = (await db.query('select transfuser_phi.find_response_for_followup($1, $2, $3) as id', [pcr, incident, facility])).rows[0].id as string | null;
    if (!found) return { found: false as const };
    const existing = (await db.query('select id from transfuser.hospital_encounter where response_id = $1', [found])).rows[0]?.id ?? null;
    return { found: true as const, response_id: found, existing_followup_id: existing, summary: await responseSummary(db, found) };
  });
}

export async function getFollowup(user: CurrentUser, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, FOLLOWUP_DOC, id);
    if (!doc) throw notFound();
    const canWrite = canWriteFacility(user, doc.facility_id as string);
    let identifiers: Row | null = null;
    if (canWrite) {
      const enc = (await db.query('select * from transfuser_phi.get_encounter_identifiers($1::uuid[])', [[id]])).rows[0];
      const resp = (await responseIdentifiers(db, [doc.response_id as string])).get(doc.response_id as string);
      identifiers = { mrn: enc?.mrn ?? null, pcr_number: resp?.pcr_number ?? null, incident_number: resp?.incident_number ?? null };
    }
    return { doc, identifiers, canWrite, summary: await responseSummary(db, doc.response_id as string) };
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
      const ident = (input.identifiers ?? {}) as Row;
      const pcr = str(ident.pcr_number), incident = str(ident.incident_number);
      if (!pcr || !incident) throw badRequest('Enter the PCR number and the incident number to link the EMS response.');
      const found = (await db.query('select transfuser_phi.find_response_for_followup($1, $2, $3) as id', [pcr, incident, facility])).rows[0].id;
      if (!found) throw new ApiError(404, 'No EMS response with that PCR number and incident number was taken to this hospital.');
      const existing = await db.query('select id from transfuser.hospital_encounter where response_id = $1', [found]);
      if (existing.rows.length) throw new ApiError(409, 'A follow-up record already exists for this EMS response.');
      fixed = { response_id: found, facility_id: facility };
    }
    const saved = await saveDoc(db, FOLLOWUP_DOC, id, input, { fixed });
    const ident = input.identifiers;
    if (ident && typeof ident === 'object' && 'mrn' in (ident as Row)) {
      await db.query('select transfuser_phi.set_encounter_identifier($1, $2)', [saved, str((ident as Row).mrn)]);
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
    select s.id, s.agency_id, a.name as agency_name, ${p.period}, s.status, s.submitted_at, s.is_dummy
    from transfuser.${p.spec.root} s join transfuser.agency a on a.id = s.agency_id
    order by ${p.order}, a.name limit 500`)).rows);
}

export async function getProgram(user: CurrentUser, kind: ProgramKind, id: string) {
  return withUser(user.id, async db => {
    const doc = await loadDoc(db, PROGRAM[kind].spec, id);
    if (!doc) throw notFound();
    const log = (await db.query('select * from transfuser.form_edit_log($1)', [id])).rows;
    return { doc, canWrite: canWriteAgency(user, doc.agency_id as string), log };
  });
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
    const rows = (await db.query(`select * from transfuser.${kind} order by name`)).rows;
    if (kind === 'facility') {
      const codes = (await db.query('select facility_id, state, code from transfuser.facility_location_code order by state, code')).rows;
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
  for (const k of ['state']) if (typeof input[k] === 'string') input[k] = (input[k] as string).toUpperCase();
  if (Array.isArray(input.location_codes)) for (const c of input.location_codes as Row[]) if (typeof c.state === 'string') c.state = c.state.toUpperCase();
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

// --------------------------------------------------------- users and grants
const adminOnly = (user: CurrentUser) => { if (!isAdmin(user)) throw forbidden('Only an Admin can manage users and grants.'); };

export async function listUsers(user: CurrentUser) {
  adminOnly(user);
  return withUser(user.id, async db => {
    const users = (await db.query('select id, username, display_name, email, active, last_login_at, is_dummy, oidc_subject is not null as has_signed_in from transfuser.app_user order by username')).rows;
    const grants = (await db.query(`
      select g.id, g.user_id, g.role, g.agency_id, g.facility_id, a.name as agency_name, f.name as facility_name
      from transfuser.user_grant g left join transfuser.agency a on a.id = g.agency_id left join transfuser.facility f on f.id = g.facility_id
      order by g.role, a.name, f.name`)).rows;
    return users.map(u => ({ ...u, grants: grants.filter(g => g.user_id === u.id).map(g => ({ ...g, role_label: ROLE_LABELS[g.role] ?? g.role })) }));
  });
}

export async function createUser(user: CurrentUser, input: Row) {
  adminOnly(user);
  const username = str(input.username).toLowerCase();
  if (!username) throw badRequest('Enter a username. It must match the username at the sign-in provider.');
  return withUser(user.id, async db => (await db.query(
    'insert into transfuser.app_user (username, display_name, email) values ($1, $2, $3) returning id',
    [username, str(input.display_name) || null, str(input.email) || null])).rows[0].id as string);
}

export async function updateUser(user: CurrentUser, id: string, input: Row) {
  adminOnly(user);
  if (id === user.id && input.active === false) throw badRequest('You cannot deactivate your own account.');
  return withUser(user.id, async db => {
    const res = await db.query('update transfuser.app_user set active = coalesce($2, active), display_name = coalesce($3, display_name) where id = $1',
      [id, typeof input.active === 'boolean' ? input.active : null, str(input.display_name) || null]);
    if (!res.rowCount) throw notFound();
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

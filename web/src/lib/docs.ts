// A "document" is one root row plus its child rows, saved together in one transaction.
// The model (model/*.csv) decides which columns exist and which a form may write.
import type { Db } from './db';
import { badRequest, notFound } from './errors';
import { coerce, formColumns, qualified, table } from './model';

export type ChildSpec = { key: string; table: string; fk: string; single?: boolean };
export type DocSpec = { root: string; children: ChildSpec[] };
export type Row = Record<string, unknown>;

export const RESPONSE_DOC: DocSpec = {
  root: 'ems_response',
  children: [
    { key: 'vitals', table: 'vital_sign', fk: 'response_id' },
    { key: 'procedures', table: 'procedure_performed', fk: 'response_id' },
    { key: 'medications', table: 'medication_administered', fk: 'response_id' },
    { key: 'transfusions', table: 'transfusion', fk: 'response_id' },
    { key: 'airway', table: 'airway_management', fk: 'response_id' },
    { key: 'arrest', table: 'cardiac_arrest', fk: 'response_id', single: true },
  ],
};
export const FOLLOWUP_DOC: DocSpec = {
  root: 'hospital_encounter',
  children: [
    { key: 'labs', table: 'hospital_lab', fk: 'encounter_id' },
    { key: 'procedures', table: 'hospital_procedure', fk: 'encounter_id' },
    { key: 'reactions', table: 'transfusion_reaction', fk: 'encounter_id' },
  ],
};
export const ANNUAL_DOC: DocSpec = { root: 'agency_annual_statistic', children: [] };
export const MONTHLY_DOC: DocSpec = {
  root: 'agency_monthly_report',
  children: [{ key: 'inventory', table: 'agency_monthly_inventory', fk: 'monthly_id' }],
};
export const SUPPLIER_DOC: DocSpec = { root: 'blood_supplier', children: [] };
export const AGENCY_DOC: DocSpec = { root: 'agency', children: [] };
export const FACILITY_DOC: DocSpec = {
  root: 'facility',
  children: [{ key: 'location_codes', table: 'facility_location_code', fk: 'facility_id' }],
};

const orderBy = (name: string) => {
  const time = table(name).columns.find(c => c.type === 'timestamptz' && c.ui);
  return (time ? `${time.name} nulls last, ` : '') + 'created_at, id';
};

/** Values for the form columns of a table, taken from input and checked. `fixed` values are set by the server. */
function values(name: string, input: Row, fixed: Row, skip: string[] = []): Row {
  const out: Row = {};
  const missing: string[] = [];
  for (const col of formColumns(name)) {
    if (col.name in fixed || skip.includes(col.name)) continue;
    // A yes/no value that was not sent keeps its stored value, or the column's default on a new record.
    if (col.type === 'bool' && input[col.name] === undefined) continue;
    const v = coerce(col, input[col.name]);
    if (col.required && (v === null || v === '')) missing.push(col.label);
    out[col.name] = v;
  }
  if (missing.length) throw badRequest(`${table(name).label}: fill in ${missing.join(', ')}.`, { missing });
  return { ...out, ...fixed };
}

async function insert(db: Db, name: string, row: Row): Promise<string> {
  const cols = Object.keys(row);
  const res = await db.query(
    `insert into ${qualified(name)} (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')}) returning id`,
    cols.map(c => row[c]));
  return res.rows[0].id;
}
async function update(db: Db, name: string, id: string, row: Row): Promise<boolean> {
  const cols = Object.keys(row);
  if (!cols.length) return true;
  const res = await db.query(
    `update ${qualified(name)} set ${cols.map((c, i) => `${c} = $${i + 2}`).join(', ')} where id = $1`,
    [id, ...cols.map(c => row[c])]);
  return (res.rowCount ?? 0) > 0;
}

export async function loadDoc(db: Db, spec: DocSpec, id: string): Promise<Row | null> {
  const root = await db.query(`select * from ${qualified(spec.root)} where id = $1`, [id]);
  if (!root.rows.length) return null;
  const doc: Row = root.rows[0];
  for (const child of spec.children) {
    const rows = (await db.query(`select * from ${qualified(child.table)} where ${child.fk} = $1 order by ${orderBy(child.table)}`, [id])).rows;
    doc[child.key] = child.single ? rows[0] ?? null : rows;
  }
  return doc;
}

/**
 * Create (id = null) or update a document. Child rows are matched by id: rows without an id are added,
 * rows missing from the input are deleted. Row-level security in the database has the final say:
 * an update that touches no row means the user may not write it.
 */
export async function saveDoc(db: Db, spec: DocSpec, id: string | null, input: Row,
  opts: { fixed?: Row; skip?: string[]; skipChildren?: string[] } = {}): Promise<string> {
  const row = values(spec.root, input, opts.fixed ?? {}, opts.skip);
  if (id === null) id = await insert(db, spec.root, row);
  else if (!(await update(db, spec.root, id, row))) throw notFound();

  for (const child of spec.children) {
    if (opts.skipChildren?.includes(child.key)) continue;
    const given = input[child.key];
    const rows: Row[] = child.single ? (given && typeof given === 'object' ? [given as Row] : []) : Array.isArray(given) ? (given as Row[]) : [];
    const existing = (await db.query(`select id from ${qualified(child.table)} where ${child.fk} = $1`, [id])).rows.map(r => r.id as string);
    const kept = new Set<string>();
    for (const r of rows) {
      const data = values(child.table, r, { [child.fk]: id });
      const rid = typeof r.id === 'string' && existing.includes(r.id) ? r.id : child.single ? existing[0] : undefined;
      if (rid) { kept.add(rid); await update(db, child.table, rid, data); }
      else await insert(db, child.table, data);
    }
    const gone = existing.filter(e => !kept.has(e));
    if (gone.length) await db.query(`delete from ${qualified(child.table)} where id = any ($1::uuid[])`, [gone]);
  }
  return id;
}

export async function deleteDoc(db: Db, spec: DocSpec, id: string): Promise<void> {
  const res = await db.query(`delete from ${qualified(spec.root)} where id = $1`, [id]);
  if (!res.rowCount) throw notFound();
}

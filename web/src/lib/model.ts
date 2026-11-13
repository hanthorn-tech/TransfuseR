import raw from '@/generated/model.json';
import { badRequest } from './errors';

export type ColumnType = 'text' | 'int' | 'numeric' | 'bool' | 'date' | 'timestamptz' | 'uuid' | 'choice' | 'choices' | 'ynu' | 'jsonb';
export type Column = {
  name: string; type: ColumnType; required: boolean; ref: string | null; choiceSet: string | null; element: string | null;
  source: string | null; section: string | null; label: string; ui: boolean; temp: boolean; notes: string | null;
};
export type Table = { schema: string; label: string; group: string; scope: string; parent: string | null; columns: Column[] };

export const MODEL = raw as unknown as { tables: Record<string, Table> };
export const table = (name: string): Table => {
  const t = MODEL.tables[name];
  if (!t) throw new Error(`unknown table ${name}`);
  return t;
};
export const qualified = (name: string) => `${table(name).schema}.${name}`;
/** Columns a user can fill in on a form. */
export const formColumns = (name: string) => table(name).columns.filter(c => c.ui);
/** Choice sets used by the form columns of the given tables. */
export const choiceSetsOf = (...names: string[]) =>
  [...new Set(names.flatMap(n => formColumns(n).map(c => c.choiceSet).filter((s): s is string => !!s)))];

const empty = (v: unknown) => v === undefined || v === null || v === '';

/** Convert a value from a form into the value stored in the database. Throws a 400 on a bad value. */
export function coerce(col: Column, value: unknown): unknown {
  if (col.type === 'bool') return value === true || value === 'true';
  if (col.type === 'choices') {
    const list = Array.isArray(value) ? value.filter(v => !empty(v)).map(String) : [];
    return list.length ? list : null;
  }
  if (empty(value)) return null;
  switch (col.type) {
    case 'int': {
      const n = Number(value);
      if (!Number.isInteger(n)) throw badRequest(`${col.label} must be a whole number.`);
      return n;
    }
    case 'numeric': {
      const n = Number(value);
      if (!Number.isFinite(n)) throw badRequest(`${col.label} must be a number.`);
      return n;
    }
    case 'timestamptz': {
      const d = new Date(String(value));
      if (Number.isNaN(d.getTime())) throw badRequest(`${col.label} is not a valid date and time.`);
      return d.toISOString();
    }
    case 'date':
      if (!/^\d{4}-\d{2}-\d{2}$/.test(String(value))) throw badRequest(`${col.label} is not a valid date.`);
      return String(value);
    case 'uuid':
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(value))) throw badRequest(`${col.label} is not valid.`);
      return String(value);
    default:
      return String(value).trim();
  }
}

'use client';
// One form for every "document" (a root record plus its child rows). The fields, labels, NEMSIS element
// numbers and choice lists all come from the generated model, so the form follows model/*.csv.
import { useEffect, useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { formColumns, table, type Column } from '@/lib/model';
import type { Lists, Refs } from '@/lib/services';

type Row = Record<string, unknown>;
export type ChildDef = { key: string; table: string; title: string; single?: boolean; help?: string };
export type IdentifierField = { name: string; label: string; element?: string; readOnly?: boolean };
type Props = {
  rootTable: string;
  childTables?: ChildDef[];
  initial: Row;
  lists: Lists;
  refs: Refs;
  readOnly: boolean;
  saveUrl: string;
  method: 'POST' | 'PUT';
  /** After saving, go to `${listPath}/${id}`; after deleting, go to listPath. */
  listPath: string;
  deleteUrl?: string;
  identifiers?: { title: string; fields: IdentifierField[]; values: Row } | null;
  locked?: string[];
  hidden?: string[];
  /** Program forms: Save draft and Submit buttons. */
  statusButtons?: boolean;
  /** EMS response: keep the NASEMSO procedure and blood product rule. */
  transfusionRule?: boolean;
};

const TRANSFUSION_PROCEDURE = '116859006';
const pad = (n: number) => String(n).padStart(2, '0');
const toLocal = (iso: unknown) => {
  if (!iso) return '';
  const d = new Date(String(iso));
  return Number.isNaN(d.getTime()) ? '' : `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
};
const fromLocal = (v: string) => (v ? new Date(v).toISOString() : null);

function FieldLabel({ col }: { col: Column }) {
  return (
    <span className="field-label" title={col.notes ?? undefined}>
      {col.label}{col.required && <span className="req"> *</span>}
      {col.element && <span className="el">{col.element}</span>}
      {col.temp && <span className="el temp">temporary</span>}
    </span>
  );
}

function Field({ col, value, onChange, lists, refs, disabled }: {
  col: Column; value: unknown; onChange: (v: unknown) => void; lists: Lists; refs: Refs; disabled: boolean;
}) {
  const common = { disabled, 'aria-label': col.label };
  let input;
  if (col.ref === 'agency' || col.ref === 'facility') {
    const options = (col.ref === 'agency' ? refs.agencies : refs.facilities).filter(o => o.active || o.id === value);
    input = (
      <select {...common} value={String(value ?? '')} onChange={e => onChange(e.target.value || null)}>
        <option value="">Select…</option>
        {options.map(o => <option key={o.id} value={o.id}>{o.name} ({o.state})</option>)}
      </select>
    );
  } else if (col.type === 'choice' || col.type === 'ynu') {
    const options = (lists[col.choiceSet ?? ''] ?? []).filter(o => o.active || o.code === value);
    const groups = [...new Set(options.map(o => o.category).filter(Boolean))] as string[];
    input = (
      <select {...common} value={String(value ?? '')} onChange={e => onChange(e.target.value || null)}>
        <option value="">Select…</option>
        {groups.length > 1
          ? groups.map(g => <optgroup key={g} label={g}>{options.filter(o => o.category === g).map(o => <option key={o.code} value={o.code}>{o.label}</option>)}</optgroup>)
          : options.map(o => <option key={o.code} value={o.code}>{o.label}</option>)}
      </select>
    );
  } else if (col.type === 'choices') {
    const selected = Array.isArray(value) ? (value as string[]) : [];
    const options = (lists[col.choiceSet ?? ''] ?? []).filter(o => o.active || selected.includes(o.code));
    input = options.length <= 14 ? (
      <span className="checks">
        {options.map(o => (
          <label key={o.code}>
            <input type="checkbox" disabled={disabled} checked={selected.includes(o.code)}
              onChange={e => onChange(e.target.checked ? [...selected, o.code] : selected.filter(c => c !== o.code))} /> {o.label}
          </label>
        ))}
      </span>
    ) : (
      <select {...common} multiple size={6} value={selected}
        onChange={e => onChange([...e.target.selectedOptions].map(o => o.value))}>
        {options.map(o => <option key={o.code} value={o.code}>{o.label}</option>)}
      </select>
    );
  } else if (col.type === 'bool') {
    return (
      <label className="field check">
        <input type="checkbox" disabled={disabled} checked={value === true} onChange={e => onChange(e.target.checked)} />
        <FieldLabel col={col} />
      </label>
    );
  } else if (col.type === 'timestamptz') {
    input = <input {...common} type="datetime-local" value={toLocal(value)} onChange={e => onChange(fromLocal(e.target.value))} />;
  } else if (col.type === 'date') {
    input = <input {...common} type="date" value={String(value ?? '')} onChange={e => onChange(e.target.value || null)} />;
  } else if (col.type === 'int' || col.type === 'numeric') {
    input = <input {...common} type="number" step={col.type === 'int' ? 1 : 'any'} value={value === null || value === undefined ? '' : String(value)}
      onChange={e => onChange(e.target.value === '' ? null : e.target.value)} />;
  } else if (/notes$/.test(col.name)) {
    input = <textarea {...common} rows={3} value={String(value ?? '')} onChange={e => onChange(e.target.value)} />;
  } else {
    input = <input {...common} type="text" value={String(value ?? '')} onChange={e => onChange(e.target.value)} />;
  }
  return <label className={'field' + (col.type === 'choices' || /notes$/.test(col.name) ? ' wide' : '')}><FieldLabel col={col} />{input}</label>;
}

export default function DocForm(props: Props) {
  const router = useRouter();
  const { rootTable, childTables = [], lists, refs, readOnly } = props;
  const [doc, setDoc] = useState<Row>(props.initial);
  const [ident, setIdent] = useState<Row>(props.identifiers?.values ?? {});
  const [message, setMessage] = useState<{ kind: 'error' | 'ok' | 'info'; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [mounted, setMounted] = useState(false);
  useEffect(() => setMounted(true), []);

  const rootCols = useMemo(() => formColumns(rootTable).filter(c => !props.hidden?.includes(c.name)), [rootTable, props.hidden]);
  const sections = useMemo(() => [...new Set(rootCols.map(c => c.section ?? ''))], [rootCols]);
  if (!mounted) return <p className="muted">Loading form…</p>;

  const rowsOf = (def: ChildDef): Row[] => def.single ? (doc[def.key] ? [doc[def.key] as Row] : []) : ((doc[def.key] as Row[]) ?? []);
  const setRows = (def: ChildDef, rows: Row[]) => setDoc(d => ({ ...d, [def.key]: def.single ? rows[0] ?? null : rows }));

  async function save(status?: 'draft' | 'submitted') {
    setBusy(true); setMessage(null);
    const payload: Row = { ...doc };
    if (status) payload.status = status;
    if (props.identifiers) payload.identifiers = ident;
    if (props.transfusionRule) {
      const transfusions = (payload.transfusions as Row[]) ?? [];
      const procedures = (payload.procedures as Row[]) ?? [];
      if (transfusions.length && !procedures.some(p => p.procedure_code === TRANSFUSION_PROCEDURE)) {
        const first = transfusions.map(t => t.started_at).filter(Boolean).sort()[0] ?? null;
        payload.procedures = [...procedures, { procedure_code: TRANSFUSION_PROCEDURE, performed_at: first }];
      }
    }
    try {
      const res = await fetch(props.saveUrl, { method: props.method, headers: { 'content-type': 'application/json' }, body: JSON.stringify(payload) });
      const data = await res.json();
      if (!res.ok) { setMessage({ kind: 'error', text: data.error ?? 'Could not save.' }); return; }
      if (props.method === 'POST') { router.push(`${props.listPath}/${data.id}?saved=1`); router.refresh(); }
      else { setMessage({ kind: 'ok', text: status === 'submitted' ? 'Submitted.' : 'Saved.' }); router.refresh(); window.location.reload(); }
    } catch {
      setMessage({ kind: 'error', text: 'Could not reach the server.' });
    } finally {
      setBusy(false);
    }
  }

  async function remove() {
    if (!props.deleteUrl || !window.confirm('Delete this record and everything entered under it? This cannot be undone.')) return;
    setBusy(true);
    const res = await fetch(props.deleteUrl, { method: 'DELETE' });
    if (res.ok) { router.push(props.listPath); router.refresh(); }
    else { setMessage({ kind: 'error', text: (await res.json()).error ?? 'Could not delete.' }); setBusy(false); }
  }

  return (
    <form className="doc" onSubmit={e => { e.preventDefault(); if (!readOnly) save(props.statusButtons ? 'draft' : undefined); }}>
      {props.identifiers && (
        <fieldset className="phi">
          <legend>{props.identifiers.title} <span className="tag phi-tag">Identifiers (PHI)</span></legend>
          <div className="grid">
            {props.identifiers.fields.map(f => (
              <label className="field" key={f.name}>
                <span className="field-label">{f.label}{f.element && <span className="el">{f.element}</span>}</span>
                <input type="text" disabled={readOnly || f.readOnly} value={String(ident[f.name] ?? '')}
                  onChange={e => setIdent(i => ({ ...i, [f.name]: e.target.value }))} />
              </label>
            ))}
          </div>
        </fieldset>
      )}

      {sections.map(section => (
        <fieldset key={section}>
          {section && <legend>{section}</legend>}
          <div className="grid">
            {rootCols.filter(c => (c.section ?? '') === section).map(col => (
              <Field key={col.name} col={col} value={doc[col.name]} lists={lists} refs={refs}
                disabled={readOnly || !!props.locked?.includes(col.name)} onChange={v => setDoc(d => ({ ...d, [col.name]: v }))} />
            ))}
          </div>
        </fieldset>
      ))}

      {childTables.map(def => {
        const cols = formColumns(def.table);
        const rows = rowsOf(def);
        return (
          <fieldset key={def.key}>
            <legend>{def.title}{!def.single && <span className="count">{rows.length}</span>}</legend>
            {def.help && <p className="muted">{def.help}</p>}
            {rows.map((row, i) => (
              <div className="child" key={(row.id as string) ?? `new-${i}`}>
                <div className="grid">
                  {cols.map(col => (
                    <Field key={col.name} col={col} value={row[col.name]} lists={lists} refs={refs} disabled={readOnly}
                      onChange={v => setRows(def, rows.map((r, j) => (j === i ? { ...r, [col.name]: v } : r)))} />
                  ))}
                </div>
                {!readOnly && <button type="button" className="link danger" onClick={() => setRows(def, rows.filter((_, j) => j !== i))}>Remove</button>}
              </div>
            ))}
            {!readOnly && (!def.single || rows.length === 0) && (
              <button type="button" className="secondary" onClick={() => setRows(def, [...rows, {}])}>
                Add {table(def.table).label.toLowerCase().replace(/ \(.*\)/, '')}
              </button>
            )}
            {rows.length === 0 && readOnly && <p className="muted">None recorded.</p>}
          </fieldset>
        );
      })}

      {message && <p className={`message ${message.kind}`} role="status">{message.text}</p>}
      {!readOnly && (
        <div className="actions">
          {props.statusButtons ? (
            <>
              <button type="submit" disabled={busy}>Save draft</button>
              <button type="button" disabled={busy} onClick={() => save('submitted')}>Submit</button>
            </>
          ) : <button type="submit" disabled={busy}>Save</button>}
          {props.deleteUrl && <button type="button" className="danger" disabled={busy} onClick={remove}>Delete</button>}
        </div>
      )}
      <p className="muted small">Fields marked * are required. The grey code beside a label is its source element.</p>
    </form>
  );
}

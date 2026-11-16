'use client';
// One form for every "document" (a root record plus its child rows). The fields, labels, NEMSIS element
// numbers and choice lists all come from the generated model, so the form follows model/*.csv.
import { useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { formColumns, table, type Column } from '@/lib/model';
import { browserZone, fromZoned, tidyTime, toZoned, zoneAbbreviation } from '@/lib/time';
import type { Lists, Refs } from '@/lib/services';

type Row = Record<string, unknown>;
export type ChildDef = { key: string; table: string; title: string; single?: boolean; help?: string };
export type IdentifierField = { name: string; label: string; element?: string; readOnly?: boolean; help?: string };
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
  /** The time zone of the record, when it does not follow the selected agency or hospital. */
  zone?: string;
  /** Annual statistics: offer to fill the form from the twelve monthly reports. */
  annualCalc?: boolean;
  /** Program forms. Both start with the service area figures of the agency's most recent submitted report; a monthly
   *  report also shows the inventory carried over from the month before beside the figure entered by hand. */
  carryOver?: 'monthly' | 'annual';
};
type ServiceArea = { size: number | null; population: number | null; kind: 'monthly' | 'annual'; year: number; month: number | null };
const MONTH_NAMES = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
/** "the March 2026 monthly report" or "the 2025 annual report". */
const reportName = (a: ServiceArea) => (a.kind === 'annual' || !a.month ? `the ${a.year} annual report` : `the ${MONTH_NAMES[a.month - 1]} ${a.year} monthly report`);
type Carry = { previous_report: boolean; service_area?: ServiceArea | null; rows: { product_category: string; supplier_id: string | null; expected: number }[] };

const TRANSFUSION_PROCEDURE = '116859006';
const NO_CARDIAC_ARREST = '3001001';                       // eArrest.01 "No"
const LB_PER_KG = 2.20462;
/** Whole-number ranges of the Glasgow Coma Score: eye, verbal, motor and the total. */
const RANGES: Record<string, [number, number]> = { gcs_eye: [1, 4], gcs_verbal: [1, 5], gcs_motor: [1, 6], gcs_total: [3, 15] };
const GCS_PARTS = ['gcs_eye', 'gcs_verbal', 'gcs_motor'];

/** A weight stored in kilograms, entered in kilograms or in pounds: typing one works out the other. */
function WeightInput({ value, disabled, label, onChange }: { value: unknown; disabled: boolean; label: string; onChange: (v: string | null) => void }) {
  const kg = value === null || value === undefined || value === '' ? '' : String(value);
  const pounds = (k: string) => (k === '' || Number.isNaN(Number(k)) ? '' : String(Math.round(Number(k) * LB_PER_KG * 10) / 10));
  const [lb, setLb] = useState(() => pounds(kg));
  const typedPounds = useRef(false);
  useEffect(() => { if (typedPounds.current) { typedPounds.current = false; return; } setLb(pounds(kg)); }, [kg]);
  return (
    <span className="weight">
      <span className="unit"><input type="number" step="any" min="0" aria-label={label} disabled={disabled} value={kg}
        onChange={e => onChange(e.target.value === '' ? null : e.target.value)} /> kg</span>
      <span className="unit"><input type="number" step="any" min="0" aria-label={`${label} (pounds)`} disabled={disabled} value={lb}
        onChange={e => { typedPounds.current = true; setLb(e.target.value);
          onChange(e.target.value === '' ? null : String(Math.round(Number(e.target.value) / LB_PER_KG * 10) / 10)); }} /> lb</span>
    </span>
  );
}
/** Date and 24-hour time in the record's time zone. The value is an instant (ISO text) once both parts are valid. */
function DateTimeInput({ value, zone, disabled, label, onChange }: { value: unknown; zone: string; disabled: boolean; label: string; onChange: (v: string | null) => void }) {
  const [local, setLocal] = useState(() => toZoned(value, zone));
  const [bad, setBad] = useState(false);
  useEffect(() => { setLocal(toZoned(value, zone)); setBad(false); }, [value, zone]);
  function commit(date: string, time: string) {
    const tidy = tidyTime(time);
    setLocal({ date, time: tidy });
    if (!date && !tidy) { setBad(false); if (value) onChange(null); return; }
    const iso = fromZoned(date, tidy, zone);
    setBad(!iso);
    if (iso && iso !== value) onChange(iso);
  }
  return (
    <span className={'datetime' + (bad ? ' bad' : '')}>
      <input type="date" aria-label={`${label} date`} disabled={disabled} value={local.date} onChange={e => commit(e.target.value, local.time)} />
      <input type="text" inputMode="numeric" className="time24" placeholder="HH:MM" maxLength={5} aria-label={label} title="24-hour clock, for example 14:30"
        disabled={disabled} value={local.time} onChange={e => setLocal({ ...local, time: e.target.value })} onBlur={e => commit(local.date, e.target.value)} />
    </span>
  );
}

function FieldLabel({ col }: { col: Column }) {
  return (
    <span className="field-label" title={col.notes ?? undefined}>
      {col.label}{col.required && <span className="req"> *</span>}
      {col.element && <span className="el">{col.element}</span>}
      {col.temp && <span className="el temp">temporary</span>}
    </span>
  );
}

function Field({ col, value, onChange, lists, refs, disabled, zone }: {
  col: Column; value: unknown; onChange: (v: unknown) => void; lists: Lists; refs: Refs; disabled: boolean; zone: string;
}) {
  const common = { disabled, 'aria-label': col.label };
  let input;
  if (col.ref === 'agency' || col.ref === 'facility' || col.ref === 'blood_supplier') {
    const all = col.ref === 'agency' ? refs.agencies : col.ref === 'facility' ? refs.facilities : refs.suppliers ?? [];
    const options = all.filter(o => o.active || o.id === value);
    input = (
      <select {...common} value={String(value ?? '')} onChange={e => onChange(e.target.value || null)}>
        <option value="">Select…</option>
        {options.map(o => <option key={o.id} value={o.id}>{o.name}{o.state ? ` (${o.state})` : ''}{o.pending ? ' · waiting for approval' : ''}</option>)}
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
          : options.map(o => <option key={o.code} value={o.code}>{o.label}{col.choiceSet === 'ansi.state' && o.short ? ` (${o.short})` : ''}</option>)}
      </select>
    );
  } else if (col.type === 'choices') {
    const selected = Array.isArray(value) ? (value as string[]) : [];
    const options = (lists[col.choiceSet ?? ''] ?? []).filter(o => o.active || selected.includes(o.code));
    input = options.length <= 24 ? (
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
    input = <DateTimeInput value={value} zone={zone} disabled={disabled} label={col.label} onChange={onChange} />;
  } else if (col.type === 'date') {
    input = <input {...common} type="date" value={String(value ?? '')} onChange={e => onChange(e.target.value || null)} />;
  } else if (/weight_kg$/.test(col.name)) {
    input = <WeightInput value={value} disabled={disabled} label={col.label} onChange={onChange} />;
  } else if (col.type === 'int' || col.type === 'numeric') {
    input = <input {...common} type="number" step={col.type === 'int' ? 1 : 'any'} min={RANGES[col.name]?.[0]} max={RANGES[col.name]?.[1]} value={value === null || value === undefined ? '' : String(value)}
      onChange={e => onChange(e.target.value === '' ? null : e.target.value)} />;
  } else if (/notes$/.test(col.name)) {
    input = <textarea {...common} rows={3} value={String(value ?? '')} onChange={e => onChange(e.target.value)} />;
  } else {
    input = <input {...common} type="text" value={String(value ?? '')} onChange={e => onChange(e.target.value)} />;
  }
  // A group of tick boxes is not one control, so it is a group with a caption, not a label around all of them.
  if (col.type === 'choices') return <div className="field wide" role="group" aria-label={col.label}><FieldLabel col={col} />{input}</div>;
  return <label className={'field' + (/notes$/.test(col.name) ? ' wide' : '')}><FieldLabel col={col} />{input}</label>;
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
  const [carry, setCarry] = useState<Carry | null>(null);
  const carryKey = props.carryOver === 'monthly' && doc.agency_id && doc.report_year && doc.report_month ? `agency_id=${doc.agency_id}&year=${doc.report_year}&month=${doc.report_month}`
    : props.carryOver === 'annual' && doc.agency_id && doc.stat_year ? `agency_id=${doc.agency_id}&year=${doc.stat_year}` : '';
  useEffect(() => {
    setCarry(null);
    if (!carryKey) return;
    let current = true;
    fetch(`/api/program-carry?${carryKey}`).then(r => (r.ok ? r.json() : null)).then(d => { if (current) setCarry(d); }).catch(() => undefined);
    return () => { current = false; };
  }, [carryKey]);
  // A new program form starts with the service area figures of the most recent submitted report; they rarely change.
  const [areaFrom, setAreaFrom] = useState<ServiceArea | null>(null);
  const isNewDoc = !props.initial.id;
  useEffect(() => {
    const a = carry?.service_area;
    if (!a || !isNewDoc || areaFrom) return;
    setDoc(d => (d.service_area_size || d.service_area_population ? d : { ...d, service_area_size: a.size, service_area_population: a.population }));
    setAreaFrom(a);
  }, [carry, isNewDoc, areaFrom]);
  const areaEmpty = !doc.service_area_size && !doc.service_area_population;
  /** The carry-over note under one inventory row: the figure worked out from last month, and whether the entry agrees. */
  function carryNote(row: Row) {
    if (!carry?.previous_report || !row.product_category) return null;
    const match = carry.rows.find(r => r.product_category === row.product_category && (r.supplier_id ?? null) === ((row.supplier_id as string) || null));
    if (!match) return <p className="carry muted small">Last month&apos;s report has no row for this product{row.supplier_id ? ' and supplier' : ''}, so there is no carry-over to compare.</p>;
    const entered = row.units_on_hand === null || row.units_on_hand === undefined || row.units_on_hand === '' ? null : Number(row.units_on_hand);
    const diff = entered === null ? 0 : entered - match.expected;
    return (
      <p className="carry small">Carried over from last month: <strong>{match.expected}</strong>
        {entered === null ? <span className="muted"> · enter the count on hand at the start of the month</span>
          : diff === 0 ? <span className="tag status-submitted">Matches</span>
          : <span className="tag differs" title="On hand at the start of last month + received − transfused (from the PCRs) − returned − expired − wasted">Differs by {diff > 0 ? '+' : ''}{diff}</span>}
      </p>
    );
  }

  // Times belong to the agency or hospital of the record and are entered in its local time.
  const zoneOf = (d: Row) => props.zone ?? refs.agencies.find(a => a.id === d.agency_id)?.zone ?? refs.facilities.find(f => f.id === d.facility_id)?.zone ?? null;
  const zone = zoneOf(doc) ?? (mounted ? browserZone() : 'UTC');
  const hasTimes = useMemo(() => [rootTable, ...childTables.map(c => c.table)].some(t => formColumns(t).some(c => c.type === 'timestamptz')), [rootTable, childTables]);
  /** Set a root value. When the agency changes to one in another time zone, the times keep their wall-clock reading. */
  function setRoot(name: string, v: unknown) {
    setDoc(d => {
      const next: Row = { ...d, [name]: v };
      const from = zoneOf(d), to = zoneOf(next);
      if (!from || !to || from === to) return next;
      const move = (table: string, row: Row): Row => {
        const out: Row = { ...row };
        for (const c of formColumns(table)) if (c.type === 'timestamptz' && out[c.name]) { const p = toZoned(out[c.name], from); out[c.name] = fromZoned(p.date, p.time, to); }
        return out;
      };
      const moved = move(rootTable, next);
      for (const def of childTables) {
        const rows = moved[def.key];
        if (Array.isArray(rows)) moved[def.key] = (rows as Row[]).map(r => move(def.table, r));
        else if (rows && typeof rows === 'object') moved[def.key] = move(def.table, rows as Row);
      }
      return moved;
    });
  }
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
      {hasTimes && <p className="muted small">Times are local time on a 24-hour clock{zoneOf(doc) ? <> in <strong>{zoneAbbreviation(zone)}</strong> ({zone.replace(/_/g, ' ')}), the time zone of this record&apos;s {props.zone || !doc.agency_id ? 'hospital' : 'agency'}</> : ''}.</p>}
      {props.identifiers && (
        <fieldset className="phi">
          <legend>{props.identifiers.title} <span className="tag phi-tag">Identifiers (PHI)</span></legend>
          <div className="grid">
            {props.identifiers.fields.map(f => (
              <label className="field" key={f.name}>
                <span className="field-label">{f.label}{f.element && <span className="el">{f.element}</span>}</span>
                <input type="text" disabled={readOnly || f.readOnly} value={String(ident[f.name] ?? '')}
                  onChange={e => setIdent(i => ({ ...i, [f.name]: e.target.value }))} />
                {f.help && <span className="muted small">{f.help}</span>}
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
                zone={zone} disabled={readOnly || !!props.locked?.includes(col.name)} onChange={v => setRoot(col.name, v)} />
            ))}
          </div>
          {props.carryOver && section === 'Service area' && carry?.service_area && (
            <p className="small muted" data-testid="service-area-source">
              {areaFrom && !areaEmpty ? <>Filled in from {reportName(carry.service_area)} (submitted). Change it if it is different now.</>
                : <>The most recent submitted report, {reportName(carry.service_area)}, has {carry.service_area.size ?? '—'} square miles and a population of {carry.service_area.population ?? '—'}.</>}
              {!readOnly && (areaEmpty || (doc.service_area_size !== carry.service_area.size || doc.service_area_population !== carry.service_area.population)) && (
                <> <button type="button" className="link" onClick={() => { const a = carry.service_area!; setDoc(d => ({ ...d, service_area_size: a.size, service_area_population: a.population })); setAreaFrom(a); }}>Copy from last report</button></>
              )}
            </p>
          )}
        </fieldset>
      ))}

      {childTables.map(def => {
        const allCols = formColumns(def.table);
        const rows = rowsOf(def);
        const arrest = def.table === 'cardiac_arrest';
        /** Change one value of a child row. The three parts of the Glasgow Coma Score add up to the total. */
        const change = (row: Row, name: string, v: unknown): Row => {
          const next: Row = { ...row, [name]: v };
          if (def.table === 'vital_sign' && GCS_PARTS.includes(name)) {
            const parts = GCS_PARTS.map(k => (next[k] === null || next[k] === undefined || next[k] === '' ? NaN : Number(next[k])));
            if (parts.every(n => Number.isFinite(n))) next.gcs_total = String(parts.reduce((a, b) => a + b, 0));
          }
          return next;
        };
        return (
          <fieldset key={def.key}>
            <legend>{def.title}{!def.single && <span className="count">{rows.length}</span>}</legend>
            {def.help && <p className="muted">{def.help}</p>}
            {props.carryOver && def.table === 'agency_monthly_inventory' && carry && (
              <p className="muted small">{carry.previous_report
                ? 'On hand at the start of the month is entered by hand as an audit point. Under each row is the figure carried over from last month\'s report: on hand at its start + received − transfused (counted from the PCRs) − returned − expired − wasted.'
                : 'There is no report for the month before, so there is no carry-over to compare with the count on hand at the start of the month.'}</p>
            )}
            {rows.map((row, i) => {
              // "No cardiac arrest" needs nothing more than the answer itself.
              const cols = arrest && row.cardiac_arrest === NO_CARDIAC_ARREST ? allCols.filter(c => c.name === 'cardiac_arrest') : allCols;
              return (
              <div className="child" key={(row.id as string) ?? `new-${i}`}>
                <div className="grid">
                  {cols.map(col => (
                    <Field key={col.name} col={col} value={row[col.name]} lists={lists} refs={refs} disabled={readOnly} zone={zone}
                      onChange={v => setRows(def, rows.map((r, j) => (j === i ? change(r, col.name, v) : r)))} />
                  ))}
                </div>
                {props.carryOver && def.table === 'agency_monthly_inventory' && carryNote(row)}
                {!readOnly && <button type="button" className="link danger" onClick={() => setRows(def, rows.filter((_, j) => j !== i))}>Remove</button>}
              </div>
              );
            })}
            {!readOnly && arrest && rows.length === 0 && (
              <div className="actions" style={{ margin: 0 }}>
                <button type="button" className="secondary" onClick={() => setRows(def, [{ cardiac_arrest: NO_CARDIAC_ARREST }])}>No cardiac arrest</button>
                <button type="button" className="secondary" onClick={() => setRows(def, [{}])}>Cardiac arrest: add details</button>
              </div>
            )}
            {!readOnly && !arrest && (!def.single || rows.length === 0) && (
              <button type="button" className="secondary" onClick={() => setRows(def, [...rows, {}])}>
                Add {table(def.table).label.toLowerCase().replace(/ \(.*\)/, '')}
              </button>
            )}
            {rows.length === 0 && readOnly && <p className="muted">None recorded.</p>}
          </fieldset>
        );
      })}

      {props.annualCalc && !readOnly && (
        <div className="card">
          <button type="button" className="secondary" disabled={busy || !doc.agency_id || !doc.stat_year} onClick={async () => {
            setMessage(null);
            const res = await fetch(`/api/program-calc?agency_id=${doc.agency_id}&year=${doc.stat_year}`);
            const data = await res.json();
            if (!res.ok) return setMessage({ kind: 'error', text: data.error ?? 'Could not calculate.' });
            if (!data.complete) return setMessage({ kind: 'info', text: `${data.months_submitted} of 12 monthly reports are submitted for ${doc.stat_year}. The annual statistics can be calculated when all twelve are in.` });
            setDoc(d => ({ ...d, ...data.values }));
            setMessage({ kind: 'ok', text: 'Filled in from the twelve monthly reports. Check the values, then save.' });
          }}>Calculate from the monthly reports</button>
          <span className="muted small" style={{ marginLeft: 10 }}>Counts are added up; service area size and population come from the latest month. Needs all twelve monthly reports submitted.</span>
        </div>
      )}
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

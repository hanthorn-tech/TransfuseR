'use client';
// Import PCRs: choose the CSV files, say which standard file each one is, check them (nothing is written: the import is
// tried and undone), read what would be added and changed, then import. The files are deleted after the import.
import { useState } from 'react';

const FILES = ['response', 'patient', 'patient_impression', 'patient_history', 'patient_medication', 'patient_allergies',
  'vitals', 'medications', 'treatment', 'airway', 'arrest'];
const TABLES: Record<string, string> = {
  ems_response: 'PCR', response_identifier: 'Identifier', vital_sign: 'Vitals', transfusion: 'Blood unit', medication_administered: 'Medication',
  procedure_performed: 'Procedure', airway_management: 'Airway', cardiac_arrest: 'Cardiac arrest',
};
type Picked = { file: File; as: string };
type Change = { pcr: string; table: string; field: string; old: string | null; new: string | null };
type Summary = {
  records: { records: number; added: number; existing: number; changed: number; unchanged: number; failed: number };
  child_rows_added: Record<string, number>; changes: Change[]; values_changed: number; changes_listed: number;
  left_out_before_the_program_start: number; left_out_not_your_agency: number; agencies_not_found: string[];
  destinations_not_matched: number; codes_not_in_list: Record<string, Record<string, number>>; problems: string[];
  unit_notified_taken_from_another_time: string[]; dry_run: boolean; seconds: number;
};
type Checked = { upload_id: string; files: { name: string; rows: number }[]; preview: Summary };

/** Which standard file a file probably is, from its name ("Vitals export.csv" is vitals). */
function guess(name: string, taken: string[]) {
  const n = name.toLowerCase().replace(/\.csv$/, '').replace(/[^a-z]+/g, '_');
  if (n === 'column_map' || n.includes('column_map')) return 'column_map';
  const exact = FILES.find(f => f === n);
  if (exact) return exact;
  const long = [...FILES].sort((a, b) => b.length - a.length).find(f => n.includes(f) && !taken.includes(f));
  return long ?? '';
}

export default function PcrImport() {
  const [picked, setPicked] = useState<Picked[]>([]);
  const [source, setSource] = useState('');
  const [busy, setBusy] = useState<'' | 'check' | 'run'>('');
  const [error, setError] = useState('');
  const [checked, setChecked] = useState<Checked | null>(null);
  const [done, setDone] = useState<Summary | null>(null);

  const targets = picked.map(p => p.as);
  const dup = targets.find((t, i) => t && targets.indexOf(t) !== i);
  const ready = picked.length > 0 && targets.includes('response') && targets.every(Boolean) && !dup;

  function add(list: FileList | null) {
    if (!list) return;
    setChecked(null); setDone(null); setError('');
    setPicked(cur => {
      const next = [...cur];
      for (const file of Array.from(list)) {
        if (!/\.csv$/i.test(file.name)) { setError(`${file.name}: only .csv files can be imported.`); continue; }
        next.push({ file, as: guess(file.name, next.map(p => p.as)) });
      }
      return next;
    });
  }
  function reset() { setPicked([]); setChecked(null); setDone(null); setError(''); }

  async function post(url: string, init: RequestInit) {
    const res = await fetch(url, { method: 'POST', ...init });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error ?? 'That did not work.');
    return data;
  }
  async function check() {
    setError(''); setChecked(null); setDone(null); setBusy('check');
    try {
      const form = new FormData();
      for (const p of picked) form.append(p.as, p.file, p.file.name);
      form.append('source', source);
      setChecked(await post('/api/import/check', { body: form }));
    } catch (e) { setError((e as Error).message); } finally { setBusy(''); }
  }
  async function run() {
    if (!checked) return;
    const r = checked.preview.records;
    if (!window.confirm(`Import now? ${r.added} new PCR${r.added === 1 ? '' : 's'} will be added and ${r.changed} changed.`)) return;
    setError(''); setBusy('run');
    try { setDone(await post('/api/import/run', { headers: { 'content-type': 'application/json' }, body: JSON.stringify({ upload_id: checked.upload_id }) })); setChecked(null); setPicked([]); }
    catch (e) { setError((e as Error).message); } finally { setBusy(''); }
  }
  async function cancel() {
    if (checked) await post('/api/import/cancel', { headers: { 'content-type': 'application/json' }, body: JSON.stringify({ upload_id: checked.upload_id }) }).catch(() => undefined);
    reset();
  }

  return (
    <>
      {error && <p className="message error" role="alert">{error}</p>}
      {done && (
        <div className="message ok" role="status" data-testid="import-done">
          <strong>Imported.</strong> The uploaded files have been deleted. <SummaryView s={done} />
        </div>
      )}

      {!checked && (
        <div className="card">
          <h2 style={{ marginTop: 0 }}>1. Choose the files</h2>
          <p className="small muted">CSV files only, up to 25 MB each. <strong>response.csv is needed in every import</strong>; add only the other files you have.
            Give each file the standard name it is, below. A <code>column_map.csv</code> maps your own column names.</p>
          <input type="file" multiple accept=".csv,text/csv" aria-label="CSV files" onChange={e => { add(e.target.files); e.target.value = ''; }} />
          {picked.length > 0 && (
            <table className="list" style={{ marginTop: 12 }}>
              <thead><tr><th>File</th><th>Size</th><th>Import it as</th><th></th></tr></thead>
              <tbody>
                {picked.map((p, i) => (
                  <tr key={i} data-file={p.file.name}>
                    <td>{p.file.name}</td>
                    <td className="small">{(p.file.size / 1024).toFixed(p.file.size < 10240 ? 1 : 0)} KB</td>
                    <td>
                      <select aria-label={`Import ${p.file.name} as`} value={p.as} onChange={e => setPicked(cur => cur.map((x, j) => (j === i ? { ...x, as: e.target.value } : x)))}>
                        <option value="">Choose…</option>
                        {FILES.map(f => <option key={f} value={f}>{f}.csv</option>)}
                        <option value="column_map">column_map.csv</option>
                      </select>
                      {dup && p.as === dup && <span className="tag differs">twice</span>}
                    </td>
                    <td><button className="link danger" onClick={() => setPicked(cur => cur.filter((_, j) => j !== i))}>remove</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          <h2>2. Name the ePCR software</h2>
          <label className="field"><span className="field-label">ePCR software (recorded with the PCR numbers)</span>
            <input type="text" value={source} maxLength={80} placeholder="for example ESO" onChange={e => setSource(e.target.value)} /></label>
          <div className="actions">
            <button disabled={!ready || !!busy} onClick={check}>{busy === 'check' ? 'Checking…' : '3. Check the files'}</button>
            {picked.length > 0 && <button className="secondary" disabled={!!busy} onClick={reset}>Start again</button>}
          </div>
          {!targets.includes('response') && picked.length > 0 && <p className="small muted">Set one file as response.csv.</p>}
          <p className="small muted">Checking writes nothing: the import is tried and undone, and you see what it would do.</p>
        </div>
      )}

      {checked && (
        <div className="card" data-testid="import-preview">
          <h2 style={{ marginTop: 0 }}>4. What the import will do</h2>
          <p className="small muted">{checked.files.map(f => `${f.name} (${f.rows} row${f.rows === 1 ? '' : 's'})`).join(' · ')}</p>
          <SummaryView s={checked.preview} />
          <div className="actions">
            <button disabled={!!busy || checked.preview.records.added + checked.preview.records.changed === 0} onClick={run}>{busy === 'run' ? 'Importing…' : 'Import'}</button>
            <button className="secondary" disabled={!!busy} onClick={cancel}>Cancel and delete the files</button>
          </div>
          {checked.preview.records.added + checked.preview.records.changed === 0 && <p className="small muted">There is nothing new in these files.</p>}
        </div>
      )}
    </>
  );
}

function SummaryView({ s }: { s: Summary }) {
  const r = s.records;
  const verb = s.dry_run ? 'would be' : 'were';
  const be = (n: number) => (s.dry_run ? 'would be' : n === 1 ? 'was' : 'were');
  const added = Object.entries(s.child_rows_added ?? {}).filter(([, n]) => n > 0);
  const codes = Object.entries(s.codes_not_in_list ?? {}).reduce((n, [, c]) => n + Object.keys(c).length, 0);
  return (
    <div className="import-summary">
      <ul>
        <li><strong>{r.records}</strong> PCR{r.records === 1 ? '' : 's'} in response.csv.</li>
        <li><strong>{r.added}</strong> new PCR{r.added === 1 ? '' : 's'} {be(r.added)} added.</li>
        <li><strong>{r.changed}</strong> PCR{r.changed === 1 ? '' : 's'} already in TransfuseR {be(r.changed)} corrected ({s.values_changed} value{s.values_changed === 1 ? '' : 's'}); <strong>{r.unchanged}</strong> {s.dry_run ? 'have' : 'had'} nothing new.</li>
        {added.length > 0 && <li>Rows {verb} added: {added.map(([t, n]) => `${n} ${TABLES[t] ?? t}`).join(', ')}.</li>}
        {s.left_out_before_the_program_start > 0 && <li>{s.left_out_before_the_program_start} left out: from before the agency&apos;s PHBT start date.</li>}
        {s.left_out_not_your_agency > 0 && <li>{s.left_out_not_your_agency} left out: PCRs of agencies you do not enter data for.</li>}
        {s.agencies_not_found?.length > 0 && <li className="danger">Agencies not in TransfuseR: {s.agencies_not_found.join(', ')}.</li>}
        {s.destinations_not_matched > 0 && <li>{s.destinations_not_matched} destination{s.destinations_not_matched === 1 ? '' : 's'} not matched to a hospital (left empty).</li>}
        {s.unit_notified_taken_from_another_time?.length > 0 && <li>{s.unit_notified_taken_from_another_time.length} without a unit notified time: the nearest earlier time stands in.</li>}
        {codes > 0 && <li>{codes} code{codes === 1 ? '' : 's'} not in TransfuseR&apos;s lists {s.dry_run ? 'will be' : 'were'} kept as &quot;not in the list&quot; (Admin, Codes outside the lists).</li>}
        {r.failed > 0 && <li className="danger"><strong>{r.failed}</strong> could not be imported:<ul>{s.problems.map((p, i) => <li key={i}>{p}</li>)}</ul></li>}
      </ul>
      {s.changes?.length > 0 && (
        <details open={s.dry_run && s.changes.length <= 40}>
          <summary>Values {verb} changed ({s.values_changed}{s.changes_listed < s.values_changed ? `, the first ${s.changes_listed} listed` : ''})</summary>
          <div style={{ overflowX: 'auto' }}>
            <table className="list">
              <thead><tr><th>PCR</th><th>Part</th><th>Field</th><th>Now</th><th>From the file</th></tr></thead>
              <tbody>
                {s.changes.map((c, i) => (
                  <tr key={i}><td><code>{c.pcr}…</code></td><td>{TABLES[c.table] ?? c.table}</td><td>{c.field.replace(/_/g, ' ')}</td>
                    <td className="small">{c.old ?? '—'}</td><td className="small">{c.new ?? '—'}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
        </details>
      )}
    </div>
  );
}

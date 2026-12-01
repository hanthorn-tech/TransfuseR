'use client';
// Codes an import kept that are not in their list, and the latest imports. An Admin names a code and puts it on the list.
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { LocalTime } from '@/components/bits';
import type { listUnlisted } from '@/lib/services';

type Data = Awaited<ReturnType<typeof listUnlisted>>;
type Counts = { records?: { added?: number; existing?: number; failed?: number } };

export default function UnlistedCodes({ data }: { data: Data }) {
  const router = useRouter();
  const [names, setNames] = useState<Record<string, string>>({});
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const key = (c: { set: string; code: string }) => `${c.set}|${c.code}`;

  async function save(c: Data['codes'][number], listed: boolean) {
    setError(''); setBusy(true);
    try {
      const res = await fetch('/api/admin/codes', { method: 'PUT', headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ set_code: c.set, code: c.code, label: names[key(c)] ?? c.label, listed }) });
      const body = await res.json().catch(() => ({}));
      if (!res.ok) setError(body.error ?? 'That did not work.'); else router.refresh();
    } finally { setBusy(false); }
  }

  return (
    <>
      {error && <p className="message error" role="alert">{error}</p>}
      <table className="list">
        <thead><tr><th>List</th><th>Code</th><th>Name</th><th>Records</th><th>Actions</th></tr></thead>
        <tbody>
          {data.codes.map(c => (
            <tr key={key(c)} data-code={c.code}>
              <td>{c.set}</td><td>{c.code}</td>
              <td><input type="text" aria-label={`Name of code ${c.code}`} value={names[key(c)] ?? c.label} onChange={e => setNames({ ...names, [key(c)]: e.target.value })} /></td>
              <td>{c.uses}</td>
              <td className="stack">
                <button className="link" disabled={busy} onClick={() => save(c, false)}>Save name</button>
                <button className="small" disabled={busy} onClick={() => save(c, true)}>Put on the list</button>
              </td>
            </tr>
          ))}
          {data.codes.length === 0 && <tr><td colSpan={5} className="muted">Every code that has been imported is on its list.</td></tr>}
        </tbody>
      </table>
      <h2>Latest imports</h2>
      <table className="list">
        <thead><tr><th>When</th><th>Source</th><th>Folder</th><th>Result</th></tr></thead>
        <tbody>
          {data.imports.map(i => {
            const r = ((i.summary as Counts)?.records ?? {});
            return <tr key={i.id}><td><LocalTime iso={i.created_at} /></td><td>{i.source_system}{i.is_demo && <span className="tag demo">DEMO</span>}</td><td>{i.directory}</td>
              <td>{r.added ?? 0} added, {r.existing ?? 0} already there, {r.failed ?? 0} not imported{i.by ? ` · ${i.by}` : ''}</td></tr>;
          })}
          {data.imports.length === 0 && <tr><td colSpan={4} className="muted">No import has been run yet.</td></tr>}
        </tbody>
      </table>
    </>
  );
}

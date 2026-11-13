'use client';
// Admin actions on a requested supplier: approve it, or merge it into a supplier that is already listed.
import { useState } from 'react';
import { useRouter } from 'next/navigation';

export default function SupplierActions({ id, approved }: { id: string; approved: { id: string; name: string }[] }) {
  const router = useRouter();
  const [into, setInto] = useState('');
  const [error, setError] = useState('');
  async function call(url: string, payload?: unknown) {
    setError('');
    const res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body: payload ? JSON.stringify(payload) : undefined });
    if (!res.ok) return setError((await res.json()).error ?? 'That did not work.');
    router.refresh();
  }
  return (
    <span className="inline-form">
      <button className="small" onClick={() => call(`/api/suppliers/${id}/approve`)}>Approve</button>
      <select aria-label="Existing supplier" value={into} onChange={e => setInto(e.target.value)}>
        <option value="">Already listed as…</option>
        {approved.map(s => <option key={s.id} value={s.id}>{s.name}</option>)}
      </select>
      <button className="small secondary" disabled={!into} onClick={() => call(`/api/suppliers/${id}/merge`, { into_id: into })}>Merge</button>
      {error && <span className="message error">{error}</span>}
    </span>
  );
}

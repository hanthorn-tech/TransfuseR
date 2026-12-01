'use client';
// The linking menu for one PCR: the PCRs already linked to this patient, and PCRs that could be the same patient.
import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { LocalTime } from './bits';

export type CasePcr = {
  id: string; agency_name: string; unit_call_sign: string | null; unit_notified_at: string; transport_disposition: string | null;
  units: number; is_master: boolean; master_locked: boolean; canWrite: boolean; zone: string; master_zone: string | null;
};
type Candidate = {
  response_id: string; agency_name: string; unit_call_sign: string | null; unit_notified_at: string; age: number | null; sex: string | null;
  destination_name: string | null; transport_disposition: string | null; units: number; linked_pcrs: number;
  registry_number: string | null; same_incident: boolean;
};

export function LinkedPcrs({ responseId, pcrs, canManage, onChanged }: { responseId: string; pcrs: CasePcr[]; canManage: boolean; onChanged?: () => void }) {
  const router = useRouter();
  const [error, setError] = useState('');
  async function act(url: string, method: string, confirmText?: string) {
    if (confirmText && !window.confirm(confirmText)) return;
    setError('');
    const res = await fetch(url, { method });
    if (!res.ok) return setError((await res.json()).error ?? 'That did not work.');
    onChanged?.();
    router.refresh();
  }
  return (
    <>
      {error && <p className="message error" role="alert">{error}</p>}
      <table className="list">
        <thead><tr><th>Agency</th><th>Unit</th><th>Unit notified</th><th>Transport</th><th>Units given</th><th></th></tr></thead>
        <tbody>
          {pcrs.map(p => (
            <tr key={p.id}>
              <td>{p.id === responseId ? <strong>{p.agency_name}</strong> : <Link href={`/responses/${p.id}`}>{p.agency_name}</Link>}
                {p.is_master && <span className="tag master" title="The transporting unit's PCR is the master record for this patient">Master record</span>}
                {p.id === responseId && <span className="tag">This PCR</span>}</td>
              <td>{p.unit_call_sign ?? '—'}</td>
              <td><LocalTime iso={p.unit_notified_at} zone={p.master_zone ?? p.zone} showZone />
                {p.master_zone && p.master_zone !== p.zone && <span className="tag" title="This PCR was written in another time zone. It is shown here in the master record's local time.">converted</span>}</td>
              <td>{p.transport_disposition ?? '—'}</td>
              <td>{p.units}</td>
              <td>
                {canManage && pcrs.length > 1 && !p.is_master &&
                  <button className="link" onClick={() => act(`/api/responses/${p.id}/master`, 'POST')}>Make master</button>}{' '}
                {canManage && pcrs.length > 1 &&
                  <button className="link danger" onClick={() => act(`/api/responses/${p.id}/links`, 'DELETE', 'Unlink this PCR from the patient? It becomes a patient of its own.')}>Unlink</button>}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </>
  );
}

export default function LinkPanel({ responseId, pcrs, canManage, canLink }: { responseId: string; pcrs: CasePcr[]; canManage: boolean; canLink: boolean }) {
  const router = useRouter();
  const [candidates, setCandidates] = useState<Candidate[] | null>(null);
  const [number, setNumber] = useState('');
  const [searched, setSearched] = useState('');
  const [error, setError] = useState('');

  const load = useCallback(async (search: string) => {
    setError('');
    const res = await fetch(`/api/responses/${responseId}/links${search ? `?number=${encodeURIComponent(search)}` : ''}`);
    const data = await res.json();
    if (!res.ok) { setError(data.error ?? 'Could not search.'); setCandidates([]); return; }
    setCandidates(data); setSearched(search);
  }, [responseId]);
  useEffect(() => { if (canLink) load(''); }, [canLink, load]);

  async function link(otherId: string) {
    setError('');
    const res = await fetch(`/api/responses/${responseId}/links`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ other_id: otherId }) });
    if (!res.ok) return setError((await res.json()).error ?? 'Could not link.');
    await load('');
    setNumber('');
    router.refresh();
  }

  return (
    <>
      <h2>PCRs linked to this patient</h2>
      <LinkedPcrs responseId={responseId} pcrs={pcrs} canManage={canManage} onChanged={() => load('')} />
      <p className="muted small">Times of every linked PCR are shown in the local time of the master record, so the patient has one timeline even when
        the agencies are in different time zones. The PCR of the unit that transported the patient is the master record. It is chosen from the transport disposition
        (eDisposition.30); use “Make master” to choose another. Hospital follow-up and the reports count linked PCRs as one patient.</p>

      {canLink && (
        <>
          <h2>Find PCRs to link</h2>
          <form className="inline-form card" onSubmit={e => { e.preventDefault(); load(number.trim()); }}>
            <label>PCR number, incident number or registry number (exact)
              <input type="text" value={number} onChange={e => setNumber(e.target.value)} /></label>
            <button className="secondary">Search</button>
            {searched && <button type="button" className="link" onClick={() => { setNumber(''); load(''); }}>Show PCRs near this time instead</button>}
          </form>
          {error && <p className="message error" role="alert">{error}</p>}
          <table className="list">
            <thead><tr><th>Unit notified</th><th>Registry #</th><th>Agency</th><th>Unit</th><th>Age</th><th>Sex</th><th>Destination</th><th>Transport</th><th>Units given</th><th></th></tr></thead>
            <tbody>
              {(candidates ?? []).map(c => (
                <tr key={c.response_id}>
                  <td><LocalTime iso={c.unit_notified_at} zone={pcrs.find(p => p.id === responseId)?.zone} showZone /></td><td>{c.registry_number ?? '—'}</td>
                  <td>{c.agency_name}{c.same_incident && <span className="tag master" title="Another unit of your agency on the same incident number">Same incident</span>}</td><td>{c.unit_call_sign ?? '—'}</td>
                  <td>{c.age ?? '—'}</td><td>{c.sex ?? '—'}</td><td>{c.destination_name ?? '—'}</td><td>{c.transport_disposition ?? '—'}</td>
                  <td>{c.units}{c.linked_pcrs > 1 && <span className="tag">{c.linked_pcrs} PCRs</span>}</td>
                  <td><button className="small secondary" onClick={() => link(c.response_id)}>Link</button></td>
                </tr>
              ))}
              {candidates === null && <tr><td colSpan={10} className="muted">Searching…</td></tr>}
              {candidates?.length === 0 && <tr><td colSpan={10} className="muted">
                {searched ? 'No PCR has that PCR number, incident number or registry number.' : 'No other PCR was notified within 24 hours of this one.'}</td></tr>}
            </tbody>
          </table>
          <p className="muted small">{searched ? 'Search by number is logged.' : 'Showing PCRs from any agency notified within 24 hours of this PCR. Other units of your agency on the same incident number come first.'} No identifiers of other agencies are shown.</p>
        </>
      )}
    </>
  );
}

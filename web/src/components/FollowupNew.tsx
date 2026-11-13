'use client';
// A hospital follow-up starts by finding the EMS response with its PCR number and incident number.
import { useState } from 'react';
import DocForm, { type ChildDef, type IdentifierField } from './DocForm';
import { LocalTime } from './bits';
import type { Lists, Refs } from '@/lib/services';

type Summary = { unit_notified_at: string; agency_name: string | null; destination_name: string | null; transfusion_count: number; pcr_count: number; agencies: string } | null;

export default function FollowupNew({ lists, refs, childTables, identifierFields }: {
  lists: Lists; refs: Refs; childTables: ChildDef[]; identifierFields: IdentifierField[];
}) {
  const [facility, setFacility] = useState(refs.facilities.length === 1 ? refs.facilities[0].id : '');
  const [pcr, setPcr] = useState('');
  const [incident, setIncident] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [found, setFound] = useState<{ summary: Summary } | null>(null);

  async function lookup(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true); setError('');
    const res = await fetch('/api/followups/lookup', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ facility_id: facility, pcr_number: pcr, incident_number: incident }) });
    const data = await res.json();
    setBusy(false);
    if (!res.ok) return setError(data.error ?? 'Could not search.');
    if (!data.found) return setError('No patient with that PCR number and incident number was taken to this hospital.');
    if (data.existing_followup_id) { window.location.href = `/followups/${data.existing_followup_id}`; return; }
    setFound({ summary: data.summary });
  }

  if (!found) {
    return (
      <form className="card" onSubmit={lookup}>
        <h2 style={{ marginTop: 0 }}>Find the patient</h2>
        <div className="grid">
          <label className="field"><span className="field-label">Hospital <span className="req">*</span></span>
            <select value={facility} onChange={e => setFacility(e.target.value)} required>
              <option value="">Select…</option>
              {refs.facilities.filter(f => f.active).map(f => <option key={f.id} value={f.id}>{f.name} ({f.state})</option>)}
            </select></label>
          <label className="field"><span className="field-label">PCR number <span className="req">*</span><span className="el">eRecord.01</span></span>
            <input type="text" value={pcr} onChange={e => setPcr(e.target.value)} required /></label>
          <label className="field"><span className="field-label">Incident number <span className="req">*</span><span className="el">eResponse.03</span></span>
            <input type="text" value={incident} onChange={e => setIncident(e.target.value)} required /></label>
        </div>
        {error && <p className="message error">{error}</p>}
        <div className="actions"><button disabled={busy}>Find</button></div>
        <p className="muted small">Both numbers must match the EMS record. Each search is logged.</p>
      </form>
    );
  }
  return (
    <>
      <div className="card">
        <strong>Patient found.</strong>{' '}
        {found.summary
          ? <>First unit notified <LocalTime iso={found.summary.unit_notified_at} zone={refs.facilities.find(f => f.id === facility)?.zone} showZone /> · {found.summary.agencies} · {found.summary.transfusion_count} unit(s) given before arrival
            {found.summary.pcr_count > 1 ? ` · ${found.summary.pcr_count} linked PCRs` : ''}.</>
          : 'Found.'}
      </div>
      <DocForm rootTable="hospital_encounter" childTables={childTables} initial={{ facility_id: facility }} lists={lists} refs={refs}
        readOnly={false} saveUrl="/api/followups" method="POST" listPath="/followups"
        identifiers={{ title: 'Record identifiers', fields: identifierFields, values: { pcr_number: pcr, incident_number: incident, mrn: '' } }} />
    </>
  );
}

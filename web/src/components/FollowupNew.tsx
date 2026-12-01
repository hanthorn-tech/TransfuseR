'use client';
// A hospital follow-up starts with three pick lists, each narrowing the next: the hospital, the incident number,
// then the PCR number. The PCR is always the transporting unit's, which is the master record of the patient.
import { useEffect, useMemo, useState } from 'react';
import DocForm, { type ChildDef, type IdentifierField } from './DocForm';
import { LocalTime } from './bits';
import { formatZoned } from '@/lib/time';
import type { FollowupCandidate, Lists, Refs } from '@/lib/services';

export default function FollowupNew({ lists, refs, childTables, identifierFields }: {
  lists: Lists; refs: Refs; childTables: ChildDef[]; identifierFields: IdentifierField[];
}) {
  const hospitals = refs.facilities.filter(f => f.active);
  const [facility, setFacility] = useState(hospitals.length === 1 ? hospitals[0].id : '');
  const [waiting, setWaiting] = useState<FollowupCandidate[] | null>(null);
  const [incident, setIncident] = useState('');
  const [responseId, setResponseId] = useState('');
  const [error, setError] = useState('');

  useEffect(() => {
    setWaiting(null); setIncident(''); setResponseId(''); setError('');
    if (!facility) return;
    let current = true;
    fetch(`/api/followups/candidates?facility_id=${facility}`).then(async res => {
      const data = await res.json();
      if (!current) return;
      if (!res.ok) { setError(data.error ?? 'Could not load the patients of this hospital.'); setWaiting([]); return; }
      setWaiting(data);
    }).catch(() => { if (current) { setError('Could not reach the server.'); setWaiting([]); } });
    return () => { current = false; };
  }, [facility]);

  // An incident number belongs to one agency, so two agencies may use the same number: the agency is part of the choice.
  const incidentKey = (c: FollowupCandidate) => `${c.agency_name}\u001f${c.incident_number}`;
  const incidents = useMemo(() => {
    const seen = new Map<string, FollowupCandidate>();
    for (const c of waiting ?? []) if (!seen.has(incidentKey(c))) seen.set(incidentKey(c), c);
    return [...seen.entries()].map(([key, c]) => ({ key, label: `${c.incident_number} · ${formatZoned(c.unit_notified_at, c.zone, true)} · ${c.agency_name}` }));
  }, [waiting]);
  const pcrs = useMemo(() => (waiting ?? []).filter(c => incidentKey(c) === incident), [waiting, incident]);
  useEffect(() => { setResponseId(pcrs.length === 1 ? pcrs[0].response_id : ''); }, [pcrs]);
  const chosen = pcrs.find(c => c.response_id === responseId) ?? null;

  if (!hospitals.length) return <p className="message info">No hospital has a patient waiting for a follow-up. A patient appears here when the transporting unit's PCR names the hospital as the destination and has its incident and PCR numbers.</p>;
  return (
    <>
      <div className="card">
        <h2 style={{ marginTop: 0 }}>Choose the patient</h2>
        <div className="grid">
          <label className="field"><span className="field-label">Hospital <span className="req">*</span></span>
            <select aria-label="Hospital" value={facility} onChange={e => setFacility(e.target.value)}>
              <option value="">Select…</option>
              {hospitals.map(f => <option key={f.id} value={f.id}>{f.name} ({f.state}){f.waiting ? ` · ${f.waiting} waiting` : ''}</option>)}
            </select></label>
          <label className="field"><span className="field-label">Incident number <span className="req">*</span><span className="el">eResponse.03</span></span>
            <select aria-label="Incident number" value={incident} disabled={!facility || !incidents.length} onChange={e => setIncident(e.target.value)}>
              <option value="">{!facility ? 'Choose the hospital first' : waiting === null ? 'Loading…' : incidents.length ? 'Select…' : 'No patients waiting'}</option>
              {incidents.map(i => <option key={i.key} value={i.key}>{i.label}</option>)}
            </select></label>
          <label className="field"><span className="field-label">PCR number <span className="req">*</span><span className="el">eRecord.01</span></span>
            <select aria-label="PCR number" value={responseId} disabled={!incident} onChange={e => setResponseId(e.target.value)}>
              <option value="">{incident ? 'Select…' : 'Choose the incident number first'}</option>
              {pcrs.map(c => <option key={c.response_id} value={c.response_id}>{c.pcr_number}{c.unit_call_sign ? ` · ${c.unit_call_sign}` : ''}</option>)}
            </select></label>
        </div>
        {error && <p className="message error" role="alert">{error}</p>}
        {facility && waiting?.length === 0 && !error && (
          <p className="message info">No patient is waiting for a follow-up at this hospital. A patient appears here when the EMS record of the transporting
            unit names this hospital as the destination and holds its PCR number and incident number.</p>
        )}
        {chosen
          ? <p style={{ marginBottom: 0 }}><strong>Registry # {chosen.registry_number}</strong> · {chosen.agency_name}{chosen.unit_call_sign ? ` · ${chosen.unit_call_sign}` : ''} · unit
              notified <LocalTime iso={chosen.unit_notified_at} zone={refs.facilities.find(f => f.id === facility)?.zone} showZone /></p>
          : <p className="muted small" style={{ marginBottom: 0 }}>The lists hold the patients brought to the hospital who have no follow-up yet, by the PCR of the unit
              that transported them. Opening the lists is logged.</p>}
      </div>
      {chosen && (
        <DocForm key={chosen.response_id} rootTable="hospital_encounter" childTables={childTables} initial={{ facility_id: facility, response_id: chosen.response_id }}
          lists={lists} refs={refs} readOnly={false} saveUrl="/api/followups" method="POST" listPath="/followups" locked={['facility_id']}
          identifiers={{ title: 'Record identifiers', fields: identifierFields, values: { incident_number: chosen.incident_number, pcr_number: chosen.pcr_number, mrn: '', csn: '' } }} />
      )}
    </>
  );
}

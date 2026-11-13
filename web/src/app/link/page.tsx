import Link from 'next/link';
import { LocalTime } from '@/components/bits';
import { Dummy, NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { listLinkable } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function LinkMenuPage() {
  const user = await requireUser();
  if (!capabilities(user).emsWrite) return <NoAccess what="EMS data entry, which is needed to link PCRs" />;
  const rows = await listLinkable(user);
  return (
    <>
      <h1>Link PCRs</h1>
      <p className="muted">One patient can have a PCR from each unit that cared for them: a first-response unit and the ambulance, ground EMS and a
        helicopter, or a fire department that carries the blood and the agency that transports. Choose one of your PCRs to link it to the
        other PCRs of the same patient. The transporting unit&apos;s PCR becomes the master record, and the linked PCRs share one registry number.</p>
      <table className="list">
        <thead><tr><th>Unit notified</th><th>Registry #</th><th>Agency</th><th>Unit</th><th className="phi">PCR number</th><th>Units given</th><th>Patient&apos;s PCRs</th><th></th></tr></thead>
        <tbody>
          {rows.map(r => (
            <tr key={r.id}>
              <td><Link href={`/responses/${r.id}`}><LocalTime iso={r.unit_notified_at} zone={r.zone} /></Link><Dummy on={r.is_dummy} /></td>
              <td>{r.registry_number ?? '—'}</td><td>{r.agency_name}</td><td>{r.unit_call_sign ?? '—'}</td><td className="phi">{r.pcr_number ?? '—'}</td><td>{r.units}</td>
              <td>{r.linked_pcrs > 1 ? <>{r.linked_pcrs} linked{r.is_master && <span className="tag master">Master record</span>}</> : <span className="muted">Not linked</span>}</td>
              <td><Link className="button small secondary" href={`/responses/${r.id}/links`}>{r.linked_pcrs > 1 ? 'Manage links' : 'Link…'}</Link></td>
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={8} className="muted">You have no PCRs to link yet.</td></tr>}
        </tbody>
      </table>
    </>
  );
}

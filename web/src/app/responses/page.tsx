import Link from 'next/link';
import { LocalTime } from '@/components/bits';
import { Demo, NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { listResponseAgencies, listResponses } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function ResponsesPage({ searchParams }: { searchParams: Promise<{ agency?: string | string[] }> }) {
  const user = await requireUser();
  const can = capabilities(user);
  if (!can.emsRead) return <NoAccess what="EMS records" />;
  const agencies = await listResponseAgencies(user);
  const wanted = (await searchParams).agency;
  const agency = typeof wanted === 'string' ? agencies.find(a => a.id === wanted) ?? null : null;
  const rows = await listResponses(user, { agencyId: agency?.id });
  const showPhi = rows.some(r => r.phi);
  return (
    <>
      <div className="toolbar">
        <h1>EMS responses</h1>
        {can.emsWrite && <Link className="button" href="/responses/new">New EMS response</Link>}
      </div>
      {agencies.length > 1 && (
        <form className="inline-form list-filter" method="get">
          <label>Agency
            <select name="agency" defaultValue={agency?.id ?? ''}>
              <option value="">All agencies</option>
              {agencies.map(a => <option key={a.id} value={a.id}>{a.name} ({a.responses})</option>)}
            </select>
          </label>
          <button type="submit">Show</button>
          {agency && <Link className="button secondary" href="/responses">Show all</Link>}
        </form>
      )}
      <table className="list">
        <thead>
          <tr>
            <th>Unit notified</th><th>Registry #</th><th>Agency</th><th>Unit</th><th>Destination</th><th>Cause of bleeding</th><th>Units</th><th>Patient&apos;s PCRs</th>
            {showPhi && <><th className="phi">PCR number</th><th className="phi">Incident number</th></>}
          </tr>
        </thead>
        <tbody>
          {rows.map(r => (
            <tr key={r.id}>
              <td><Link href={`/responses/${r.id}`}><LocalTime iso={r.unit_notified_at} zone={r.zone} /></Link><Demo on={r.is_demo} /></td>
              <td>{r.registry_number ?? '—'}</td>
              <td>{r.agency_name}{!r.own && <span className="tag" title="A PCR of another agency, linked to one of your patients. Read only.">Linked</span>}</td>
              <td>{r.unit_call_sign ?? '—'}</td><td>{r.destination_name ?? '—'}</td><td>{r.bleeding_cause ?? '—'}</td><td>{r.units}</td>
              <td>{r.linked_pcrs > 1 ? <>{r.linked_pcrs} linked{r.is_master && <span className="tag master">Master record</span>}</> : <span className="muted">1</span>}</td>
              {showPhi && <><td className="phi">{r.phi ? r.pcr_number ?? '—' : 'hidden'}</td><td className="phi">{r.phi ? r.incident_number ?? '—' : 'hidden'}</td></>}
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={10} className="muted">{agency ? `No EMS responses for ${agency.name}.` : 'No EMS responses yet.'}</td></tr>}
        </tbody>
      </table>
      <p className="muted small">Times are each agency's local time, 24-hour clock. {agency && <>Showing {agency.name} only. </>}The registry number is TransfuseR's number for one patient: linked PCRs and the hospital follow-up share it. {rows.length} PCR{rows.length === 1 ? '' : 's'} for {new Set(rows.map(r => r.case_id)).size} patient{rows.length === 1 ? '' : 's'}. {showPhi ? 'Identifier columns are shown because you hold a Data Entry or Admin grant; each view is logged.' : 'Identifiers are not shown to Read Only accounts.'}</p>
    </>
  );
}

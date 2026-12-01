import Link from 'next/link';
import { LocalTime } from '@/components/bits';
import { Demo, NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { listFollowups } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function FollowupsPage() {
  const user = await requireUser();
  const can = capabilities(user);
  if (!can.hospitalRead) return <NoAccess what="hospital records" />;
  const rows = await listFollowups(user);
  const showPhi = rows.some(r => r.phi);
  return (
    <>
      <div className="toolbar">
        <h1>Hospital follow-up</h1>
        {can.hospitalWrite && <Link className="button" href="/followups/new">New follow-up</Link>}
      </div>
      <table className="list">
        <thead>
          <tr><th>ED arrival</th><th>Registry #</th><th>Hospital</th><th>EMS agency</th><th>EMS units given</th><th>ED disposition</th><th>Alive at 30 days</th>{showPhi && <><th className="phi">MRN</th><th className="phi">Chart number (CSN)</th></>}</tr>
        </thead>
        <tbody>
          {rows.map(r => (
            <tr key={r.id}>
              <td><Link href={`/followups/${r.id}`}>{r.ed_arrival_at ? <LocalTime iso={r.ed_arrival_at} zone={r.zone} /> : 'Open'}</Link><Demo on={r.is_demo} /></td>
              <td>{r.registry_number ?? '—'}</td><td>{r.facility_name}</td><td>{r.agency_name ?? '—'}{r.pcr_count > 1 && <span className="tag">{r.pcr_count} PCRs</span>}</td><td>{r.transfusion_count ?? '—'}</td><td>{r.ed_disposition ?? '—'}</td><td>{r.alive_30d ?? '—'}</td>
              {showPhi && <><td className="phi">{r.phi ? r.mrn ?? '—' : 'hidden'}</td><td className="phi">{r.phi ? r.csn ?? '—' : 'hidden'}</td></>}
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={9} className="muted">No follow-up records yet.</td></tr>}
        </tbody>
      </table>
      <p className="muted small">{rows.length} record{rows.length === 1 ? '' : 's'}.</p>
    </>
  );
}

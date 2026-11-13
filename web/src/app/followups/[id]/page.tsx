import Link from 'next/link';
import DocForm from '@/components/DocForm';
import { LocalTime } from '@/components/bits';
import { NoAccess } from '@/components/tags';
import { FOLLOWUP_CHILDREN, FOLLOWUP_IDENTIFIERS, setsFor } from '@/lib/forms';
import { capabilities } from '@/lib/perms';
import { getFollowup, getLists, getRefs } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function FollowupPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  if (!capabilities(user).hospitalRead) return <NoAccess what="hospital records" />;
  const [lists, refs, record] = await Promise.all([getLists(setsFor('hospital_encounter', FOLLOWUP_CHILDREN)), getRefs(user), getFollowup(user, id)]);
  const s = record.summary as { unit_notified_at: string; agency_name: string; transfusion_count: number; pcr_count: number; agencies: string; registry_number: string | null } | null;
  const hospital = refs.facilities.find(f => f.id === record.doc.facility_id);
  return (
    <>
      <p><Link href="/followups">← Hospital follow-up</Link></p>
      <h1>Hospital follow-up{record.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      <div className="card">
        {s?.registry_number && <><strong>Registry # {s.registry_number}</strong> · </>}<strong>{hospital?.name ?? 'Hospital'}.</strong>{' '}
        {s ? <>Patient brought by {s.agency_name ?? 'EMS'}: first unit notified <LocalTime iso={s.unit_notified_at} zone={hospital?.zone} showZone /> · {s.transfusion_count} unit(s) given before arrival
          {s.pcr_count > 1 ? <> · {s.pcr_count} linked PCRs ({s.agencies})</> : null}.</> : 'Linked EMS patient.'}
        {record.pcrs.length > 0 && (
          <div className="small" style={{ marginTop: 6 }}>
            {record.pcrs.map(p => (
              <span key={String(p.response_id)} style={{ marginRight: 14 }}>{String(p.agency_name)}: PCR <span className="tag phi-tag">{String(p.pcr_number ?? '—')}</span>
                {p.is_master ? <span className="tag master">Master record</span> : null}</span>
            ))}
          </div>
        )}
      </div>
      {!record.canWrite && <p className="message info">Read only. Identifiers are not shown.</p>}
      <DocForm rootTable="hospital_encounter" childTables={FOLLOWUP_CHILDREN} initial={record.doc} lists={lists} refs={refs}
        readOnly={!record.canWrite} saveUrl={`/api/followups/${id}`} method="PUT" listPath="/followups"
        deleteUrl={record.canWrite ? `/api/followups/${id}` : undefined}
        identifiers={record.canWrite ? { title: 'Record identifiers', fields: FOLLOWUP_IDENTIFIERS, values: record.identifiers ?? {} } : null} />
    </>
  );
}

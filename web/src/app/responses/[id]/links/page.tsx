import Link from 'next/link';
import LinkPanel from '@/components/LinkPanel';
import { LocalTime } from '@/components/bits';
import { getResponse } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function ResponseLinksPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  const record = await getResponse(user, id);
  const me = record.patient.pcrs.find(p => p.id === id);
  return (
    <>
      <p><Link href="/link">← Link PCRs</Link> · <Link href={`/responses/${id}`}>Open this PCR</Link></p>
      <h1>Link PCRs</h1>
      <div className="card">
        {record.patient.registry_number && <>Registry # <strong>{record.patient.registry_number}</strong> · </>}<strong>{me?.agency_name}</strong>{me?.unit_call_sign ? ` · ${me.unit_call_sign}` : ''} · unit notified <LocalTime iso={record.doc.unit_notified_at as string} zone={me?.zone} showZone />
        {record.identifiers?.pcr_number ? <> · PCR <span className="tag phi-tag">{String(record.identifiers.pcr_number)}</span></> : null}
      </div>
      <LinkPanel responseId={id} pcrs={record.patient.pcrs} canManage={record.patient.canManage} canLink={record.canWrite} />
    </>
  );
}

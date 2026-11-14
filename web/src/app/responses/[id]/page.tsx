import Link from 'next/link';
import DocForm from '@/components/DocForm';
import { LinkedPcrs } from '@/components/LinkPanel';
import { NoAccess } from '@/components/tags';
import { RESPONSE_CHILDREN, RESPONSE_IDENTIFIERS, setsFor, writableRefs } from '@/lib/forms';
import { capabilities } from '@/lib/perms';
import { getLists, getRefs, getResponse } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function ResponsePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  const can = capabilities(user);
  const isNew = id === 'new';
  if (isNew ? !can.emsWrite : !can.emsRead) return <NoAccess what={isNew ? 'EMS data entry' : 'EMS records'} />;
  const [lists, refs] = await Promise.all([getLists(setsFor('ems_response', RESPONSE_CHILDREN)), getRefs(user)]);
  const record = isNew ? null : await getResponse(user, id);
  const canWrite = isNew || record!.canWrite;
  return (
    <>
      <p><Link href="/responses">← EMS responses</Link></p>
      <h1>{isNew ? 'New EMS response' : 'EMS response'}{record?.doc.is_demo ? <span className="tag demo">DEMO</span> : null}</h1>
      {record?.patient.registry_number && <p className="registry">Registry # <strong>{record.patient.registry_number}</strong>
        <span className="muted small"> · TransfuseR&apos;s number for this patient. Every linked PCR and the hospital follow-up share it.</span></p>}
      {!canWrite && <p className="message info">{record && !record.own
        ? 'This PCR belongs to another agency and is linked to one of your patients. Read only. Identifiers are not shown.'
        : 'Read only. Identifiers are not shown.'}</p>}
      {record && (record.patient.pcrs.length > 1 || canWrite) && (
        <div className="card">
          <div className="toolbar">
            <h2>{record.patient.pcrs.length > 1 ? `This patient has ${record.patient.pcrs.length} linked PCRs` : 'This patient has no other linked PCR'}</h2>
            {canWrite && <Link className="button small secondary" href={`/responses/${id}/links`}>Link PCRs</Link>}
          </div>
          {record.patient.pcrs.length > 1 && <LinkedPcrs responseId={id} pcrs={record.patient.pcrs} canManage={record.patient.canManage} />}
        </div>
      )}
      <DocForm rootTable="ems_response" childTables={RESPONSE_CHILDREN} initial={record?.doc ?? {}} lists={lists}
        refs={canWrite ? { ...refs, agencies: writableRefs(user, refs).agencies.filter(a => a.phbt || a.id === record?.doc.agency_id) } : refs}
        readOnly={!canWrite} saveUrl={isNew ? '/api/responses' : `/api/responses/${id}`} method={isNew ? 'POST' : 'PUT'}
        listPath="/responses" deleteUrl={!isNew && canWrite ? `/api/responses/${id}` : undefined} transfusionRule
        identifiers={canWrite ? { title: 'Record identifiers', fields: RESPONSE_IDENTIFIERS, values: record?.identifiers ?? {} } : null} />
    </>
  );
}

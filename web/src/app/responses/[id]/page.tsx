import Link from 'next/link';
import DocForm from '@/components/DocForm';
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
      <h1>{isNew ? 'New EMS response' : 'EMS response'}{record?.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      {!canWrite && <p className="message info">Read only. Identifiers are not shown.</p>}
      <DocForm rootTable="ems_response" childTables={RESPONSE_CHILDREN} initial={record?.doc ?? {}} lists={lists}
        refs={canWrite ? { agencies: writableRefs(user, refs).agencies, facilities: refs.facilities } : refs}
        readOnly={!canWrite} saveUrl={isNew ? '/api/responses' : `/api/responses/${id}`} method={isNew ? 'POST' : 'PUT'}
        listPath="/responses" deleteUrl={!isNew && canWrite ? `/api/responses/${id}` : undefined} transfusionRule
        identifiers={canWrite ? { title: 'Record identifiers', fields: RESPONSE_IDENTIFIERS, values: record?.identifiers ?? {} } : null} />
    </>
  );
}

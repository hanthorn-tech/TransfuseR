import Link from 'next/link';
import DocForm from '@/components/DocForm';
import { NoAccess } from '@/components/tags';
import { setsFor } from '@/lib/forms';
import { isAdmin } from '@/lib/perms';
import { getLists, getOrg } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function AgencyPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  const admin = isAdmin(user);
  const isNew = id === 'new';
  if (isNew && !admin) return <NoAccess what="adding agencies" />;
  const lists = await getLists(setsFor('agency'));
  const record = isNew ? null : await getOrg(user, 'agency', id);
  const canEdit = isNew || record!.canEdit;
  return (
    <>
      <p><Link href="/agencies">← Agencies</Link></p>
      <h1>{isNew ? 'Add EMS agency' : String(record!.doc.name)}{record?.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      {canEdit && !admin && <p className="message info">You can edit this agency's information. Only an Admin can change the state, the state ID or the active flag.</p>}
      <DocForm rootTable="agency" initial={record?.doc ?? { active: true, is_phbt_program: false }} lists={lists} refs={{ agencies: [], facilities: [] }}
        readOnly={!canEdit} locked={admin ? [] : ['state', 'state_agency_id', 'active']}
        saveUrl={isNew ? '/api/agencies' : `/api/agencies/${id}`} method={isNew ? 'POST' : 'PUT'} listPath="/agencies"
        deleteUrl={!isNew && admin ? `/api/agencies/${id}` : undefined} />
    </>
  );
}

import Link from 'next/link';
import DocForm from '@/components/DocForm';
import { NoAccess } from '@/components/tags';
import { FACILITY_CHILDREN, setsFor } from '@/lib/forms';
import { isAdmin } from '@/lib/perms';
import { getLists, getOrg } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function FacilityPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  const admin = isAdmin(user);
  const isNew = id === 'new';
  if (isNew && !admin) return <NoAccess what="adding hospitals" />;
  const lists = await getLists(setsFor('facility', FACILITY_CHILDREN));
  const record = isNew ? null : await getOrg(user, 'facility', id);
  const canEdit = isNew || record!.canEdit;
  const codes = ((record?.doc.location_codes as { state: string; code: string }[]) ?? []).map(c => `${c.state}: ${c.code}`).join(', ');
  return (
    <>
      <p><Link href="/facilities">← Hospitals</Link></p>
      <h1>{isNew ? 'Add hospital' : String(record!.doc.name)}{record?.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      {canEdit && !admin && <p className="message info">You can edit this hospital's information. Only an Admin can change the state, the active flag or the state location codes{codes ? ` (${codes})` : ''}.</p>}
      <DocForm rootTable="facility" childTables={admin || !canEdit ? FACILITY_CHILDREN : []} initial={record?.doc ?? { active: true }} lists={lists}
        refs={{ agencies: [], facilities: [] }} readOnly={!canEdit} locked={admin ? [] : ['state', 'active']}
        saveUrl={isNew ? '/api/facilities' : `/api/facilities/${id}`} method={isNew ? 'POST' : 'PUT'} listPath="/facilities"
        deleteUrl={!isNew && admin ? `/api/facilities/${id}` : undefined} />
    </>
  );
}

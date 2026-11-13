import Link from 'next/link';
import DocForm from '@/components/DocForm';
import { NoAccess } from '@/components/tags';
import { setsFor } from '@/lib/forms';
import { agencyScope, isAdmin } from '@/lib/perms';
import { getLists, getRefs, getSupplier } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function SupplierPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const user = await requireUser();
  const admin = isAdmin(user);
  const isNew = id === 'new';
  const mine = agencyScope(user, 'edit');
  if (isNew && !admin && mine !== 'all' && mine.length === 0) return <NoAccess what="adding or requesting suppliers" />;
  const [lists, refs] = await Promise.all([getLists(setsFor('blood_supplier')), getRefs(user)]);
  const record = isNew ? null : await getSupplier(user, id);
  // An Agency Admin's request is made for one of their agencies.
  const requestFor = !admin && mine !== 'all' ? mine[0] : null;
  const agency = refs.agencies.find(a => a.id === requestFor);
  return (
    <>
      <p><Link href="/suppliers">← Blood suppliers</Link></p>
      <h1>{isNew ? (admin ? 'Add blood supplier' : 'Request a blood supplier') : String(record!.doc.name)}{record?.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      {isNew && !admin && <p className="message info">Check the supplier list first. Your request for {agency?.name ?? 'your agency'} goes to an Admin, who approves it or
        links it to a supplier that is already listed. You can use it on your forms while it waits.</p>}
      {record?.doc.status === 'requested' && <p className="message info">This supplier is a request and is waiting for an Admin.</p>}
      <DocForm rootTable="blood_supplier" initial={record?.doc ?? { active: true, requested_by_agency_id: requestFor }} lists={lists} refs={refs}
        readOnly={!isNew && !admin} hidden={admin ? ['request_note'] : ['active']} saveUrl={isNew ? '/api/suppliers' : `/api/suppliers/${id}`} method={isNew ? 'POST' : 'PUT'}
        listPath="/suppliers" deleteUrl={!isNew && admin ? `/api/suppliers/${id}` : undefined} />
    </>
  );
}

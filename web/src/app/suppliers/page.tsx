import Link from 'next/link';
import SupplierActions from '@/components/SupplierActions';
import { Dummy, NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { listSuppliers } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function SuppliersPage() {
  const user = await requireUser();
  const can = capabilities(user);
  if (!can.emsRead && !can.admin) return <NoAccess what="the blood supplier list" />;
  const rows = await listSuppliers(user);
  const approved = rows.filter(r => r.status === 'approved').map(r => ({ id: r.id as string, name: r.name as string }));
  const requested = rows.filter(r => r.status === 'requested');
  return (
    <>
      <div className="toolbar">
        <h1>Blood suppliers</h1>
        {can.admin ? <Link className="button" href="/suppliers/new">Add supplier</Link>
          : can.agencyEdit ? <Link className="button" href="/suppliers/new">Request a supplier</Link> : null}
      </div>
      <p className="muted">One shared list, so every agency names a supplier the same way. A supplier is identified by its ISBT 128 facility
        identification number (the first five characters of a unit number) and its FDA establishment identifier.
        {can.admin ? ' You add suppliers, and approve or merge requests from Agency Admins.' : ' An Admin adds suppliers. An Agency Admin can request one.'}</p>

      {requested.length > 0 && (
        <>
          <h2>Requests waiting for an Admin</h2>
          <table className="list">
            <thead><tr><th>Requested name</th><th>Type</th><th>Requested by</th><th>Note</th>{can.admin && <th>Decision</th>}</tr></thead>
            <tbody>{requested.map(r => (
              <tr key={r.id}>
                <td>{can.admin ? <Link href={`/suppliers/${r.id}`}>{r.name}</Link> : r.name}<Dummy on={r.is_dummy} /></td>
                <td>{r.supplier_type_label}</td><td>{r.requested_by_agency ?? '—'}</td><td>{r.request_note ?? '—'}</td>
                {can.admin && <td><SupplierActions id={r.id} approved={approved} /></td>}
              </tr>
            ))}</tbody>
          </table>
        </>
      )}

      <h2>Suppliers</h2>
      <table className="list">
        <thead><tr><th>Name</th><th>Type</th><th>ISBT 128 FIN</th><th>FDA FEI</th><th>AABB</th><th>City, state</th><th>Units transfused</th><th>Status</th></tr></thead>
        <tbody>
          {rows.filter(r => r.status === 'approved').map(r => (
            <tr key={r.id}>
              <td><Link href={`/suppliers/${r.id}`}>{r.name}</Link><Dummy on={r.is_dummy} />{r.facility_name && <div className="muted small">{r.facility_name}</div>}</td>
              <td>{r.supplier_type_label}</td><td>{r.isbt_fin ?? '—'}</td><td>{r.fda_fei_number ?? '—'}</td>
              <td>{r.aabb_accredited === 'yes' ? 'Yes' : r.aabb_accredited === 'no' ? 'No' : '—'}</td>
              <td>{[r.address_city, r.state_abbr].filter(Boolean).join(', ') || '—'}</td><td>{r.units_transfused}</td>
              <td>{r.active ? 'Active' : <span className="tag off">Inactive</span>}</td>
            </tr>
          ))}
          {approved.length === 0 && <tr><td colSpan={8} className="muted">No suppliers yet.</td></tr>}
        </tbody>
      </table>
    </>
  );
}

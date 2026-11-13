import Link from 'next/link';
import { Dummy } from '@/components/tags';
import { isAdmin } from '@/lib/perms';
import { listOrgs } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function OrgListPage() {
  const user = await requireUser();
  const rows = await listOrgs(user, 'agency');
  const admin = isAdmin(user);
  return (
    <>
      <div className="toolbar">
        <h1>Agencies</h1>
        {admin && <Link className="button" href="/agencies/new">Add EMS agency</Link>}
      </div>
      <table className="list">
        <thead><tr><th>Name</th><th>State</th><th>State ID</th><th>PHBT program</th><th>Status</th><th></th></tr></thead>
        <tbody>
          {rows.map(r => (
            <tr key={r.id}>
              <td><Link href={`/agencies/${r.id}`}>{r.name}</Link><Dummy on={r.is_dummy} /></td>
              <td>{r.state_abbr}</td>
              <td>{r.state_agency_id}</td><td>{r.is_phbt_program ? "Yes" : "No"}</td>
              <td>{r.active ? 'Active' : <span className="tag off">Inactive</span>}</td>
              <td>{r.canEdit ? <Link href={`/agencies/${r.id}`}>Edit</Link> : <Link href={`/agencies/${r.id}`}>View</Link>}</td>
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={6} className="muted">None that you can see.</td></tr>}
        </tbody>
      </table>
    </>
  );
}

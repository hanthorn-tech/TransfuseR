import Link from 'next/link';
import { Demo, NoAccess } from '@/components/tags';
import { isAdmin } from '@/lib/perms';
import { listOrgs, listSuppliers, listUsers } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function AdminPage() {
  const user = await requireUser();
  if (!isAdmin(user)) return <NoAccess what="the admin menu" />;
  const [agencies, facilities, users, suppliers] = await Promise.all([listOrgs(user, 'agency'), listOrgs(user, 'facility'), listUsers(user), listSuppliers(user)]);
  const pending = suppliers.filter(s => s.status === 'requested').length;
  return (
    <>
      <h1>Admin</h1>
      <div className="cols">
        <div>
          <div className="toolbar"><h2>EMS agencies</h2><Link className="button secondary" href="/agencies/new">Add EMS agency</Link></div>
          <table className="list">
            <thead><tr><th>Name</th><th>State · ID</th><th>PHBT</th><th>Status</th></tr></thead>
            <tbody>{agencies.map(a => (
              <tr key={a.id}><td><Link href={`/agencies/${a.id}`}>{a.name}</Link><Demo on={a.is_demo} /></td><td>{a.state_abbr} · {a.state_agency_id}</td>
                <td>{a.is_phbt_program ? 'Yes' : 'No'}</td><td>{a.active ? 'Active' : <span className="tag off">Inactive</span>}</td></tr>
            ))}{agencies.length === 0 && <tr><td colSpan={4} className="muted">No agencies yet.</td></tr>}</tbody>
          </table>
        </div>
        <div>
          <div className="toolbar"><h2>Hospitals</h2><Link className="button secondary" href="/facilities/new">Add hospital</Link></div>
          <table className="list">
            <thead><tr><th>Name</th><th>State</th><th>Location codes</th><th>Status</th></tr></thead>
            <tbody>{facilities.map(f => (
              <tr key={f.id}><td><Link href={`/facilities/${f.id}`}>{f.name}</Link><Demo on={f.is_demo} /></td><td>{f.state_abbr}</td>
                <td>{f.location_codes || '—'}</td><td>{f.active ? 'Active' : <span className="tag off">Inactive</span>}</td></tr>
            ))}{facilities.length === 0 && <tr><td colSpan={4} className="muted">No hospitals yet.</td></tr>}</tbody>
          </table>
        </div>
      </div>
      <div className="toolbar"><h2>Blood suppliers</h2><Link className="button secondary" href="/suppliers">Manage suppliers{pending > 0 ? ` (${pending} waiting)` : ''}</Link></div>
      <p className="muted small">{suppliers.length} supplier{suppliers.length === 1 ? '' : 's'} listed. Agency Admins can request a supplier; you approve it or merge it into one that is already listed.</p>
      <div className="toolbar"><h2>Importing PCRs</h2><Link className="button secondary" href="/admin/import">The 11 import files and how to map them</Link></div>
      <p className="muted small">What each CSV file holds and how to map the columns of any ePCR software to it, with a template for each file.</p>
      <div className="toolbar"><h2>Codes outside the lists</h2><Link className="button secondary" href="/admin/codes">Review codes and imports</Link></div>
      <p className="muted small">Codes an import found that are not in the NEMSIS lists, and the latest imports. Name a code and put it on the list when it should be offered to the crews.</p>
      <div className="toolbar"><h2>Users</h2><Link className="button secondary" href="/users">Manage users</Link></div>
      <p className="muted small">{users.users.length} user{users.users.length === 1 ? '' : 's'}, {users.users.filter(u => !u.active).length} disabled.
        Add, edit and disable users, give them roles, and require a password change.</p>
    </>
  );
}

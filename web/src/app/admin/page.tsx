import Link from 'next/link';
import AdminUsers from '@/components/AdminUsers';
import { Dummy, NoAccess } from '@/components/tags';
import { isAdmin } from '@/lib/perms';
import { getRefs, listOrgs, listUsers } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function AdminPage() {
  const user = await requireUser();
  if (!isAdmin(user)) return <NoAccess what="the admin menu" />;
  const [agencies, facilities, users, refs] = await Promise.all([listOrgs(user, 'agency'), listOrgs(user, 'facility'), listUsers(user), getRefs(user)]);
  return (
    <>
      <h1>Admin</h1>
      <div className="cols">
        <div>
          <div className="toolbar"><h2>EMS agencies</h2><Link className="button secondary" href="/agencies/new">Add EMS agency</Link></div>
          <table className="list">
            <thead><tr><th>Name</th><th>State · ID</th><th>PHBT</th><th>Status</th></tr></thead>
            <tbody>{agencies.map(a => (
              <tr key={a.id}><td><Link href={`/agencies/${a.id}`}>{a.name}</Link><Dummy on={a.is_dummy} /></td><td>{a.state} · {a.state_agency_id}</td>
                <td>{a.is_phbt_program ? 'Yes' : 'No'}</td><td>{a.active ? 'Active' : <span className="tag off">Inactive</span>}</td></tr>
            ))}{agencies.length === 0 && <tr><td colSpan={4} className="muted">No agencies yet.</td></tr>}</tbody>
          </table>
        </div>
        <div>
          <div className="toolbar"><h2>Hospitals</h2><Link className="button secondary" href="/facilities/new">Add hospital</Link></div>
          <table className="list">
            <thead><tr><th>Name</th><th>State</th><th>Location codes</th><th>Status</th></tr></thead>
            <tbody>{facilities.map(f => (
              <tr key={f.id}><td><Link href={`/facilities/${f.id}`}>{f.name}</Link><Dummy on={f.is_dummy} /></td><td>{f.state}</td>
                <td>{f.location_codes || '—'}</td><td>{f.active ? 'Active' : <span className="tag off">Inactive</span>}</td></tr>
            ))}{facilities.length === 0 && <tr><td colSpan={4} className="muted">No hospitals yet.</td></tr>}</tbody>
          </table>
        </div>
      </div>
      <h2>Users and grants</h2>
      <AdminUsers users={users} refs={refs} me={user.id} />
    </>
  );
}

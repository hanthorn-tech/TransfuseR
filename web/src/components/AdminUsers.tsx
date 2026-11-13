'use client';
// Admin: users and their grants. A grant is one role plus one scope (an agency, a hospital, or all records).
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { AGENCY_ROLES, FACILITY_ROLES, ROLE_LABELS } from '@/lib/perms';
import type { Refs } from '@/lib/services';

type GrantRow = { id: string; role: string; role_label: string; agency_name: string | null; facility_name: string | null };
type UserRow = { id: string; username: string; display_name: string | null; active: boolean; is_dummy: boolean; has_signed_in: boolean; grants: GrantRow[] };

export default function AdminUsers({ users, refs, me }: { users: UserRow[]; refs: Refs; me: string }) {
  const router = useRouter();
  const [error, setError] = useState('');
  const [draft, setDraft] = useState<Record<string, { role: string; agency_id: string; facility_id: string }>>({});
  const [newUser, setNewUser] = useState({ username: '', display_name: '' });

  async function call(url: string, method: string, payload?: unknown) {
    setError('');
    const res = await fetch(url, { method, headers: { 'content-type': 'application/json' }, body: payload ? JSON.stringify(payload) : undefined });
    if (!res.ok) { setError((await res.json()).error ?? 'That did not work.'); return false; }
    router.refresh();
    return true;
  }
  const d = (id: string) => draft[id] ?? { role: '', agency_id: '', facility_id: '' };
  const setD = (id: string, patch: Partial<{ role: string; agency_id: string; facility_id: string }>) => setDraft(x => ({ ...x, [id]: { ...d(id), ...patch } }));

  return (
    <>
      {error && <p className="message error" role="alert">{error}</p>}
      <table className="list">
        <thead><tr><th>User</th><th>Grants</th><th>Add a grant</th><th>Account</th></tr></thead>
        <tbody>
          {users.map(u => (
            <tr key={u.id}>
              <td><strong>{u.display_name ?? u.username}</strong>{u.is_dummy && <span className="tag dummy">DUMMY</span>}<br />
                <span className="muted small">{u.username}{u.has_signed_in ? '' : ' · has not signed in yet'}</span></td>
              <td>
                <ul className="plain">
                  {u.grants.map(g => (
                    <li key={g.id}>{g.role_label}{g.agency_name && <> · {g.agency_name}</>}{g.facility_name && <> · {g.facility_name}</>}{' '}
                      <button className="link danger" onClick={() => call(`/api/admin/grants/${g.id}`, 'DELETE')}>remove</button></li>
                  ))}
                  {u.grants.length === 0 && <li className="muted">No grants</li>}
                </ul>
              </td>
              <td>
                <div className="inline-form">
                  <select aria-label="Role" value={d(u.id).role} onChange={e => setD(u.id, { role: e.target.value })}>
                    <option value="">Role…</option>
                    {Object.entries(ROLE_LABELS).map(([code, text]) => <option key={code} value={code}>{text}</option>)}
                  </select>
                  {AGENCY_ROLES.includes(d(u.id).role) && (
                    <select aria-label="EMS agency" value={d(u.id).agency_id} onChange={e => setD(u.id, { agency_id: e.target.value })}>
                      <option value="">Agency…</option>
                      {refs.agencies.map(a => <option key={a.id} value={a.id}>{a.name}</option>)}
                    </select>
                  )}
                  {FACILITY_ROLES.includes(d(u.id).role) && (
                    <select aria-label="Hospital" value={d(u.id).facility_id} onChange={e => setD(u.id, { facility_id: e.target.value })}>
                      <option value="">Hospital…</option>
                      {refs.facilities.map(f => <option key={f.id} value={f.id}>{f.name}</option>)}
                    </select>
                  )}
                  <button className="secondary" disabled={!d(u.id).role}
                    onClick={async () => { if (await call('/api/admin/grants', 'POST', { user_id: u.id, ...d(u.id) })) setD(u.id, { role: '', agency_id: '', facility_id: '' }); }}>Add</button>
                </div>
              </td>
              <td>{u.active ? 'Active' : <span className="tag off">Inactive</span>}{' '}
                {u.id !== me && <button className="link" onClick={() => call(`/api/admin/users/${u.id}`, 'PUT', { active: !u.active })}>{u.active ? 'deactivate' : 'activate'}</button>}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <h2>Add a user before their first sign-in</h2>
      <form className="inline-form card" onSubmit={async e => { e.preventDefault(); if (await call('/api/admin/users', 'POST', newUser)) setNewUser({ username: '', display_name: '' }); }}>
        <label>Username at the sign-in provider<input type="text" required value={newUser.username} onChange={e => setNewUser({ ...newUser, username: e.target.value })} /></label>
        <label>Name<input type="text" value={newUser.display_name} onChange={e => setNewUser({ ...newUser, display_name: e.target.value })} /></label>
        <button>Add user</button>
      </form>
      <p className="muted small">People who sign in without being added appear here with no grants. Grant changes are logged.</p>
    </>
  );
}

'use client';
// The user portal. An Admin adds, edits, disables and removes users and gives them roles. A role is given for one
// agency, one hospital, or all records. Agency Admins and Hospital Admins see their own users and can require a
// password change. A person who has signed in is never removed, only disabled.
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { LocalTime } from '@/components/bits';
import { AGENCY_ROLES, FACILITY_ROLES, ROLE_LABELS } from '@/lib/perms';
import type { Refs, UserList } from '@/lib/services';

type User = UserList['users'][number];
type Contact = { first_name: string; last_name: string; email: string; phone: string };
type GrantDraft = { role: string; agency_id: string; facility_id: string };
const NO_GRANT: GrantDraft = { role: '', agency_id: '', facility_id: '' };
const NEW_USER = { username: '', first_name: '', last_name: '', email: '', phone: '' };

export default function UserPortal({ data, refs, me }: { data: UserList; refs: Refs; me: string }) {
  const router = useRouter();
  const { admin, managed, demo } = data;
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [secret, setSecret] = useState<{ username: string; password: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<{ id: string } & Contact | null>(null);
  const [draft, setDraft] = useState<Record<string, GrantDraft>>({});
  const [newUser, setNewUser] = useState(NEW_USER);
  const [filter, setFilter] = useState('');

  async function call(url: string, method: string, payload?: unknown): Promise<Record<string, unknown> | null> {
    setError(''); setNotice(''); setBusy(true);
    try {
      const res = await fetch(url, { method, headers: { 'content-type': 'application/json' }, body: payload ? JSON.stringify(payload) : undefined });
      const body = await res.json().catch(() => ({}));
      if (!res.ok) { setError(body.error ?? 'That did not work.'); return null; }
      router.refresh();
      return body;
    } finally { setBusy(false); }
  }
  const d = (id: string) => draft[id] ?? NO_GRANT;
  const setD = (id: string, patch: Partial<GrantDraft>) => setDraft(x => ({ ...x, [id]: { ...d(id), ...patch } }));

  async function addUser(e: React.FormEvent) {
    e.preventDefault();
    const res = await call('/api/admin/users', 'POST', newUser);
    if (!res) return;
    if (res.temporary_password) setSecret({ username: newUser.username.toLowerCase(), password: String(res.temporary_password) });
    else setNotice(`${newUser.username} was added. Give them the roles they need below.`);
    setNewUser(NEW_USER);
  }
  async function saveEdit() {
    if (!editing) return;
    const { id, ...fields } = editing;
    if (await call(`/api/admin/users/${id}`, 'PUT', fields)) setEditing(null);
  }
  async function forceChange(u: User) {
    if (await call(`/api/admin/users/${u.id}/password`, 'POST', { action: 'force' })) setNotice(`${u.name} must choose a new password at the next sign-in.`);
  }
  async function temporary(u: User) {
    if (!window.confirm(`Give ${u.name} a new temporary password? Their current password stops working.`)) return;
    const res = await call(`/api/admin/users/${u.id}/password`, 'POST', { action: 'temporary' });
    if (res?.temporary_password) setSecret({ username: u.username, password: String(res.temporary_password) });
  }
  async function remove(u: User) {
    if (!window.confirm(`Remove ${u.name} (${u.username})? This cannot be undone.`)) return;
    if (await call(`/api/admin/users/${u.id}`, 'DELETE')) setNotice(`${u.username} was removed.`);
  }

  const q = filter.trim().toLowerCase();
  const users = data.users.filter(u => !q || [u.name, u.username, u.email, u.phone, ...u.grants.map(g => `${g.role_label} ${g.agency_name ?? ''} ${g.facility_name ?? ''}`)]
    .some(v => (v ?? '').toLowerCase().includes(q)));

  return (
    <>
      {error && <p className="message error" role="alert">{error}</p>}
      {notice && <p className="message ok" role="status">{notice}</p>}
      {data.warning && <p className="message error">{data.warning} Password actions are not available until it can be reached.</p>}
      {secret && (
        <div className="message info" role="status" data-testid="temporary-password">
          <strong>Temporary password for {secret.username}:</strong>{' '}
          <code className="secret">{secret.password}</code>{' '}
          <button className="link" onClick={() => navigator.clipboard?.writeText(secret.password)}>copy</button>
          <br /><span className="small">Shown once and stored nowhere. Give it to the person: they are asked to choose their own password at the first sign-in.</span>{' '}
          <button className="link" onClick={() => setSecret(null)}>hide</button>
        </div>
      )}
      {demo
        ? <p className="message info">Demo accounts all use the shared demo password. There are no password tools in the demo: passwords cannot be changed, reset or required to change.</p>
        : managed
        ? <p className="muted small"><strong>Password rules:</strong> {data.passwordRules}</p>
        : <p className="message info">Sign-in accounts and passwords belong to your organization&apos;s sign-in provider. TransfuseR keeps the contact details and the roles.
            {data.adminUrl && <> <a href={data.adminUrl} target="_blank" rel="noreferrer">Open the provider&apos;s user administration</a>.</>}</p>}

      <div className="toolbar">
        <input type="text" aria-label="Find a user" placeholder="Find by name, username, email, role, agency or hospital" value={filter}
          onChange={e => setFilter(e.target.value)} style={{ maxWidth: 440 }} />
        <span className="muted small">{users.length} of {data.users.length} user{data.users.length === 1 ? '' : 's'}</span>
      </div>
      <table className="list users">
        <thead><tr><th>User</th><th>Contact</th><th>Roles</th><th>Account</th><th>Actions</th></tr></thead>
        <tbody>
          {users.map(u => {
            const edit = editing?.id === u.id ? editing : null;
            const set = (patch: Partial<Contact>) => setEditing(x => (x ? { ...x, ...patch } : x));
            return (
              <tr key={u.id} data-username={u.username}>
                <td>
                  {edit ? (
                    <div className="stack">
                      <input type="text" aria-label="First name" placeholder="First name" value={edit.first_name} onChange={e => set({ first_name: e.target.value })} />
                      <input type="text" aria-label="Last name" placeholder="Last name" value={edit.last_name} onChange={e => set({ last_name: e.target.value })} />
                    </div>
                  ) : <strong>{u.name}</strong>}
                  {u.is_demo && <span className="tag demo">DEMO</span>}{u.id === me && <span className="tag master">You</span>}
                  <br /><span className="muted small">{u.username}</span>
                </td>
                <td>
                  {edit ? (
                    <div className="stack">
                      <input type="text" inputMode="email" aria-label="Email" placeholder="Email" value={edit.email} onChange={e => set({ email: e.target.value })} />
                      <input type="text" inputMode="tel" aria-label="Phone" placeholder="Phone" value={edit.phone} onChange={e => set({ phone: e.target.value })} />
                    </div>
                  ) : <>{u.email ?? <span className="muted">No email</span>}<br /><span className="small">{u.phone ?? <span className="muted">No phone</span>}</span></>}
                </td>
                <td>
                  <ul className="plain">
                    {u.grants.map(g => (
                      <li key={g.id}>{g.role_label}{g.agency_name && <> · {g.agency_name}</>}{g.facility_name && <> · {g.facility_name}</>}{' '}
                        {admin && <button className="link danger" disabled={busy} onClick={() => call(`/api/admin/grants/${g.id}`, 'DELETE')}>remove</button>}</li>
                    ))}
                    {u.grants.length === 0 && <li className="muted">No roles yet</li>}
                  </ul>
                  {admin && (
                    <div className="inline-form">
                      <select aria-label={`Role for ${u.username}`} value={d(u.id).role} onChange={e => setD(u.id, { role: e.target.value })}>
                        <option value="">Add a role…</option>
                        {Object.entries(ROLE_LABELS).map(([code, label]) => <option key={code} value={code}>{label}</option>)}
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
                      {d(u.id).role && <button className="secondary small" disabled={busy}
                        onClick={async () => { if (await call('/api/admin/grants', 'POST', { user_id: u.id, ...d(u.id) })) setD(u.id, NO_GRANT); }}>Add</button>}
                    </div>
                  )}
                </td>
                <td>
                  {u.active ? 'Active' : <span className="tag off">Disabled</span>}
                  {!demo && u.account?.passwordChangeRequired && <span className="tag status-draft">Password change required</span>}
                  {u.account && !u.account.exists && <span className="tag off">No sign-in account</span>}
                  <br /><span className="muted small">{u.last_login_at ? <>Last sign-in <LocalTime iso={u.last_login_at} /></> : 'Has not signed in yet'}</span>
                </td>
                <td>
                  {edit ? (
                    <div className="stack">
                      <button className="small" disabled={busy} onClick={saveEdit}>Save</button>
                      <button className="link" onClick={() => setEditing(null)}>cancel</button>
                    </div>
                  ) : (
                    <div className="stack">
                      {admin && <button className="link" onClick={() => setEditing({ id: u.id, first_name: u.first_name ?? '', last_name: u.last_name ?? '', email: u.email ?? '', phone: u.phone ?? '' })}>Edit</button>}
                      {managed && !demo && u.can_act && u.account?.exists && <button className="link" disabled={busy} onClick={() => forceChange(u)}>Require password change</button>}
                      {managed && !demo && admin && u.account?.exists && <button className="link" disabled={busy} onClick={() => temporary(u)}>New temporary password</button>}
                      {admin && u.id !== me && <button className="link" disabled={busy} onClick={() => call(`/api/admin/users/${u.id}`, 'PUT', { active: !u.active })}>{u.active ? 'Disable' : 'Enable'}</button>}
                      {u.removable && <button className="link danger" disabled={busy} onClick={() => remove(u)}>Remove</button>}
                    </div>
                  )}
                </td>
              </tr>
            );
          })}
          {users.length === 0 && <tr><td colSpan={5} className="muted">No users match.</td></tr>}
        </tbody>
      </table>

      {admin && (
        <>
          <h2>Add a user</h2>
          <form className="card" onSubmit={addUser}>
            <div className="grid">
              <label className="field"><span className="field-label">Username <span className="req">*</span></span>
                <input type="text" required autoComplete="off" value={newUser.username} onChange={e => setNewUser({ ...newUser, username: e.target.value })} /></label>
              <label className="field"><span className="field-label">First name {managed && <span className="req">*</span>}</span>
                <input type="text" required={managed} value={newUser.first_name} onChange={e => setNewUser({ ...newUser, first_name: e.target.value })} /></label>
              <label className="field"><span className="field-label">Last name {managed && <span className="req">*</span>}</span>
                <input type="text" required={managed} value={newUser.last_name} onChange={e => setNewUser({ ...newUser, last_name: e.target.value })} /></label>
              <label className="field"><span className="field-label">Email {managed && <span className="req">*</span>}</span>
                <input type="text" inputMode="email" required={managed} value={newUser.email} onChange={e => setNewUser({ ...newUser, email: e.target.value })} /></label>
              <label className="field"><span className="field-label">Phone</span>
                <input type="text" inputMode="tel" value={newUser.phone} onChange={e => setNewUser({ ...newUser, phone: e.target.value })} /></label>
            </div>
            <div className="actions"><button disabled={busy}>Add user</button></div>
            <p className="muted small">
              {demo
                ? 'The sign-in account is created with the shared demo password.'
                : managed
                ? 'The sign-in account is created with a temporary password, shown once. The person chooses their own password at the first sign-in.'
                : 'The username must match the person\'s username at your sign-in provider. People who sign in without being added appear here with no roles.'}
              {' '}A new user can see nothing until you give them a role. Changes to users and roles are logged.
            </p>
          </form>
        </>
      )}
    </>
  );
}

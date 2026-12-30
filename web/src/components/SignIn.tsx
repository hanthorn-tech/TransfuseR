'use client';
import { useState } from 'react';
import { signIn } from 'next-auth/react';

const RULES = 'At least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol. Not one of your last 3 passwords.';

/** Change a password by giving the current one. Used when a change is required at sign-in, and from the Change password page. */
export function PasswordForm({ username: initialUsername = '', onDone, fixedUsername = false, intro }: {
  username?: string; onDone: (username: string, password: string) => void; fixedUsername?: boolean; intro?: string;
}) {
  const [username, setUsername] = useState(initialUsername);
  const [current, setCurrent] = useState('');
  const [next, setNext] = useState('');
  const [again, setAgain] = useState('');
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setMessage(null);
    if (next !== again) { setMessage('The two new passwords are not the same.'); return; }
    setBusy(true);
    try {
      const res = await fetch('/api/account/password', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username, current, next }) });
      const data = await res.json().catch(() => ({})) as { error?: string };
      if (!res.ok) { setMessage(data.error ?? 'The password was not changed.'); return; }
      onDone(username, next);
    } finally { setBusy(false); }
  }

  return (
    <form onSubmit={submit} className="stack">
      {intro && <p>{intro}</p>}
      <label>Username<input value={username} onChange={e => setUsername(e.target.value)} autoComplete="username" readOnly={fixedUsername} required /></label>
      <label>Current password<input type="password" value={current} onChange={e => setCurrent(e.target.value)} autoComplete="current-password" required /></label>
      <label>New password<input type="password" value={next} onChange={e => setNext(e.target.value)} autoComplete="new-password" required /></label>
      <label>New password again<input type="password" value={again} onChange={e => setAgain(e.target.value)} autoComplete="new-password" required /></label>
      <p className="muted small">{RULES}</p>
      {message && <p className="message error">{message}</p>}
      <button type="submit" disabled={busy}>Change password</button>
    </form>
  );
}

/** The demo without a password: pick a user type and look around. */
function DemoSignIn({ accounts, onPassword }: { accounts: { username: string; label: string }[]; onPassword: () => void }) {
  const [username, setUsername] = useState(accounts[0].username);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setMessage(null);
    setBusy(true);
    try {
      const res = await signIn('demo', { redirect: false, username });
      if (res?.ok && !res.error) { window.location.href = '/'; return; }
      setMessage('The demo could not be opened. Reload the page and try again.');
    } finally { setBusy(false); }
  }

  return (
    <form onSubmit={submit} className="stack">
      <label>View the demo as<select id="demo-user" value={username} onChange={e => setUsername(e.target.value)}>
        {accounts.map(a => <option key={a.username} value={a.username}>{a.label}</option>)}
      </select></label>
      {message && <p className="message error">{message}</p>}
      <button type="submit" disabled={busy} style={{ marginTop: 8 }}>Open the demo</button>
      <button type="button" className="link small" onClick={onPassword}>Sign in with a password</button>
    </form>
  );
}

export default function SignIn({ local, demoAccounts = [] }: { local: boolean; demoAccounts?: { username: string; label: string }[] }) {
  const [withPassword, setWithPassword] = useState(demoAccounts.length === 0);
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [message, setMessage] = useState<string | null>(null);
  const [change, setChange] = useState(false);
  const [busy, setBusy] = useState(false);

  if (!local) return <button onClick={() => signIn('oidc', { callbackUrl: '/' })}>Sign in</button>;

  if (!withPassword) return <DemoSignIn accounts={demoAccounts} onPassword={() => setWithPassword(true)} />;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setMessage(null);
    setBusy(true);
    try {
      const res = await signIn('local', { redirect: false, username, password });
      if (res?.ok && !res.error) { window.location.href = '/'; return; }
      if (res?.error === 'change_required') { setChange(true); return; }
      if (res?.error === 'locked') { setMessage('Too many wrong passwords. Try again in 15 minutes.'); return; }
      setMessage('The username or the password is wrong.');
    } finally { setBusy(false); }
  }

  if (change) {
    return <PasswordForm username={username} intro="You need to choose a new password before you sign in."
      onDone={async (u, p) => { const res = await signIn('local', { redirect: false, username: u, password: p }); if (res?.ok && !res.error) window.location.href = '/'; else { setChange(false); setPassword(''); setMessage('Your password was changed. Sign in with the new password.'); } }} />;
  }
  return (
    <form onSubmit={submit} className="stack">
      <label>Username<input id="username" value={username} onChange={e => setUsername(e.target.value)} autoComplete="username" autoFocus required /></label>
      <label>Password<input id="password" type="password" value={password} onChange={e => setPassword(e.target.value)} autoComplete="current-password" required /></label>
      {message && <p className="message error">{message}</p>}
      <button type="submit" disabled={busy}>Sign in</button>
    </form>
  );
}

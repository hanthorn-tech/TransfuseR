import { NextResponse } from 'next/server';
import { pool } from '@/lib/db';
import { localSignIn } from '@/lib/auth';

// Choose a new password by giving the current one. Used by the sign-in form when a password change is required and by
// the "Change password" page. The database counts wrong current passwords like wrong sign-ins and locks the account.
export async function POST(request: Request) {
  if (!localSignIn()) return NextResponse.json({ error: 'Passwords are managed by your organization\'s sign-in provider, not in TransfuseR.' }, { status: 400 });
  let body: { username?: unknown; current?: unknown; next?: unknown };
  try { body = await request.json(); } catch { return NextResponse.json({ error: 'Send the username, the current password and the new password.' }, { status: 400 }); }
  const username = String(body.username ?? '').trim();
  const current = String(body.current ?? '');
  const next = String(body.next ?? '');
  if (!username || !current || !next) return NextResponse.json({ error: 'Enter the username, the current password and the new password.' }, { status: 400 });
  try {
    const status = (await pool.query('select transfuser.local_change_password($1, $2, $3) as status', [username, current, next])).rows[0]?.status as string;
    if (status === 'ok') return NextResponse.json({ ok: true });
    if (status === 'locked') return NextResponse.json({ error: 'Too many wrong passwords. Try again in 15 minutes.' }, { status: 429 });
    return NextResponse.json({ error: 'The username or the current password is wrong.' }, { status: 401 });
  } catch (err) {
    const pg = err as { code?: string; message?: string };
    if (pg.code === '22023' || pg.code === '42501') return NextResponse.json({ error: pg.message ?? 'The password was not accepted.' }, { status: pg.code === '42501' ? 403 : 400 });
    console.error(err);
    return NextResponse.json({ error: 'Something went wrong on the server.' }, { status: 500 });
  }
}

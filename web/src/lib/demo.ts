// The demo without a password: DEMO_NO_PASSWORD=1. Visitors pick a user type at sign-in, and every log out of a demo account puts the
// demo data back (db/migrations/080_open_demo.sql). Off by default. It opens demo accounts only, never a real one or a demo Admin.
import { localSignIn } from './auth';
import { pool, withUser } from './db';
import { ROLE_LABELS } from './perms';

export const openDemo = () => process.env.DEMO_NO_PASSWORD === '1' && localSignIn();

export type DemoAccount = { username: string; label: string };
const ORDER = Object.keys(ROLE_LABELS);
// A role for all records says which records those are.
const EVERY: Record<string, string> = {
  all_data_entry: 'Data Entry · all records', all_read_only: 'Read Only · all records',
  all_ems_data_entry: 'EMS Data Entry · every agency', all_ems_read_only: 'EMS Read Only · every agency',
  all_hospital_data_entry: 'Hospital Data Entry · every hospital', all_hospital_read_only: 'Hospital Read Only · every hospital',
};

/** The accounts of the sign-in list, the statewide read-only view first. Empty when the demo needs a password. */
export async function demoAccounts(): Promise<DemoAccount[]> {
  if (!openDemo()) return [];
  const rows = (await pool.query('select username, role, places from transfuser.demo_accounts()')).rows as { username: string; role: string; places: string | null }[];
  const rank = (role: string) => (role === 'all_read_only' ? -1 : ORDER.indexOf(role));
  return rows.sort((a, b) => rank(a.role) - rank(b.role) || a.username.localeCompare(b.username))
    .map(r => ({ username: r.username, label: EVERY[r.role] ?? `${ROLE_LABELS[r.role] ?? r.role} · ${(r.places ?? '').replace(/^DEMO /, '')}` }));
}

/** Put the demo data back, at the log out of a demo account. A failure is logged and never stops the log out. */
export async function resetDemo(userId: string): Promise<void> {
  if (!openDemo()) return;
  for (let attempt = 1; ; attempt++) {
    try {
      await withUser(userId, async db => {
        const demo = (await db.query('select transfuser.is_demo_user() as demo')).rows[0].demo;
        if (!demo) return;
        await db.query("set local lock_timeout = '10s'");
        if (!(await db.query('select transfuser.demo_reset() as done')).rows[0].done) console.error('The demo was not reset: load it again with "make demo".');
      }, true);
      return;
    } catch (err) {
      // Someone saving at the same moment can be in the way (a deadlock or a lock timeout): try once more.
      if (attempt === 1 && ['40P01', '55P03'].includes((err as { code?: string }).code ?? '')) continue;
      console.error('The demo was not reset:', err);
      return;
    }
  }
}

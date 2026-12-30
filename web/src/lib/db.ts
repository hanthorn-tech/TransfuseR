import { Pool, type PoolClient, types } from 'pg';

// numeric as number, date as plain YYYY-MM-DD text, timestamptz as ISO text
types.setTypeParser(1700, v => (v === null ? null : Number(v)));
types.setTypeParser(1082, v => v);
types.setTypeParser(1184, v => (v === null ? null : new Date(v).toISOString()));

const globalForPool = globalThis as unknown as { transfuserPool?: Pool };
export const pool = (globalForPool.transfuserPool ??= new Pool({ connectionString: process.env.DATABASE_URL, max: 10 }));

export type Db = PoolClient;

/**
 * Run fn in one transaction as the given user. The database reads app.user_id for row-level security,
 * for the PHI functions and for audit stamps, so every query the application makes goes through here.
 */
export async function withUser<T>(userId: string | null, fn: (db: Db) => Promise<T>, resetting = false): Promise<T> {
  const db = await pool.connect();
  try {
    await db.query('begin');
    // A demo without a password is reset at every log out (lib/demo.ts): requests share this lock and the reset takes it alone, so a
    // save and a reset wait for each other instead of colliding.
    if (process.env.DEMO_NO_PASSWORD === '1' && !resetting) await db.query("select pg_advisory_xact_lock_shared(hashtext('transfuser.demo_reset'))");
    await db.query("select set_config('app.user_id', $1, true)", [userId ?? '']);
    const result = await fn(db);
    await db.query('commit');
    return result;
  } catch (err) {
    await db.query('rollback').catch(() => undefined);
    throw err;
  } finally {
    db.release();
  }
}

import { redirect } from 'next/navigation';
import DemoNotice from '@/components/DemoNotice';
import SignIn from '@/components/SignIn';
import { localSignIn } from '@/lib/auth';
import { pool } from '@/lib/db';
import { demoAccounts } from '@/lib/demo';
import { getCurrentUser } from '@/lib/session';

/** Does this database hold demo accounts? Then the sign-in page says that it is a proof-of-concept demo with no real data. */
async function demoLoaded(): Promise<boolean> {
  try {
    return (await pool.query('select transfuser.demo_loaded() as demo')).rows[0]?.demo === true;
  } catch {
    return false;
  }
}

export default async function LoginPage() {
  if (await getCurrentUser()) redirect('/');
  const demo = await demoLoaded();
  const accounts = await demoAccounts();
  return (
    <div className="card login">
      <h1>TransfuseR</h1>
      <p className="muted">Prehospital blood transfusion program records and metrics.</p>
      {demo && <DemoNotice />}
      <SignIn local={localSignIn()} demoAccounts={accounts} />
    </div>
  );
}

import { redirect } from 'next/navigation';
import SignIn from '@/components/SignIn';
import { getCurrentUser } from '@/lib/session';

export default async function LoginPage() {
  if (await getCurrentUser()) redirect('/');
  return (
    <div className="card login">
      <h1>TransfuseR</h1>
      <p className="muted">Prehospital blood transfusion program records and metrics.</p>
      <SignIn />
    </div>
  );
}

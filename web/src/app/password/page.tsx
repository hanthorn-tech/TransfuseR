import { redirect } from 'next/navigation';
import PasswordChange from '@/components/PasswordChange';
import { localSignIn } from '@/lib/auth';
import { requireUser } from '@/lib/session';

export default async function PasswordPage() {
  const user = await requireUser();
  if (!localSignIn() || user.isDemo) redirect('/');
  return (
    <div className="card login">
      <h1>Change password</h1>
      <PasswordChange username={user.username} />
    </div>
  );
}

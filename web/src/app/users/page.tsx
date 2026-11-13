import UserPortal from '@/components/UserPortal';
import { NoAccess } from '@/components/tags';
import { canManageUsers } from '@/lib/perms';
import { getRefs, listUsers } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function UsersPage() {
  const user = await requireUser();
  if (!canManageUsers(user)) return <NoAccess what="the user portal" />;
  const [data, refs] = await Promise.all([listUsers(user), getRefs(user)]);
  return (
    <>
      <h1>Users</h1>
      <p className="muted">
        {data.admin
          ? 'Add people, keep their contact details, and give each one the roles they need. A person who has signed in is never removed: disable the account instead.'
          : 'The people who hold a role for your agency or hospital. An Admin adds users and changes their roles.'}
      </p>
      <UserPortal data={data} refs={refs} me={user.id} />
    </>
  );
}

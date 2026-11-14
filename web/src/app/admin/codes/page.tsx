import UnlistedCodes from '@/components/UnlistedCodes';
import { NoAccess } from '@/components/tags';
import { isAdmin } from '@/lib/perms';
import { listUnlisted } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function CodesPage() {
  const user = await requireUser();
  if (!isAdmin(user)) return <NoAccess what="the lists" />;
  const data = await listUnlisted(user);
  return (
    <>
      <h1>Codes outside the lists</h1>
      <p className="muted">An import keeps every code it finds. A code that is not in its list is shown as &quot;not in the list&quot; and counted under Other in the reports.
        Give it a name, and put it on the list when it should be offered to the crews and counted on its own.</p>
      <UnlistedCodes data={data} />
    </>
  );
}

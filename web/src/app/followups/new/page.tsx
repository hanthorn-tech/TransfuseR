import Link from 'next/link';
import FollowupNew from '@/components/FollowupNew';
import { NoAccess } from '@/components/tags';
import { FOLLOWUP_CHILDREN, FOLLOWUP_IDENTIFIERS, setsFor, writableRefs } from '@/lib/forms';
import { capabilities } from '@/lib/perms';
import { getLists, getRefs } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function NewFollowupPage() {
  const user = await requireUser();
  if (!capabilities(user).hospitalWrite) return <NoAccess what="hospital data entry" />;
  const [lists, refs] = await Promise.all([getLists(setsFor('hospital_encounter', FOLLOWUP_CHILDREN)), getRefs(user)]);
  return (
    <>
      <p><Link href="/followups">← Hospital follow-up</Link></p>
      <h1>New hospital follow-up</h1>
      <FollowupNew lists={lists} refs={writableRefs(user, refs)} childTables={FOLLOWUP_CHILDREN} identifierFields={FOLLOWUP_IDENTIFIERS} />
    </>
  );
}

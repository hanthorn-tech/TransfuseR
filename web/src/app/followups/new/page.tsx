import Link from 'next/link';
import FollowupNew from '@/components/FollowupNew';
import { NoAccess } from '@/components/tags';
import { FOLLOWUP_CHILDREN, FOLLOWUP_IDENTIFIERS, setsFor, writableRefs } from '@/lib/forms';
import { capabilities } from '@/lib/perms';
import { followupHospitals, getLists, getRefs } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function NewFollowupPage() {
  const user = await requireUser();
  if (!capabilities(user).hospitalWrite) return <NoAccess what="hospital data entry" />;
  const [lists, refs, waiting] = await Promise.all([getLists(setsFor('hospital_encounter', FOLLOWUP_CHILDREN)), getRefs(user), followupHospitals(user)]);
  // Only hospitals that have a patient waiting for a follow-up.
  const counts = new Map(waiting.map(w => [w.id, w.waiting]));
  const writable = writableRefs(user, refs);
  const pending = { ...writable, facilities: writable.facilities.filter(f => counts.has(f.id)).map(f => ({ ...f, waiting: counts.get(f.id) })) };
  return (
    <>
      <p><Link href="/followups">← Hospital follow-up</Link></p>
      <h1>New hospital follow-up</h1>
      <FollowupNew lists={lists} refs={pending} childTables={FOLLOWUP_CHILDREN} identifierFields={FOLLOWUP_IDENTIFIERS} />
    </>
  );
}

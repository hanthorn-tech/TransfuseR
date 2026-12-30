import Link from 'next/link';
import PcrImport from '@/components/PcrImport';
import { NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { requireUser } from '@/lib/session';

export default async function ImportPage() {
  const user = await requireUser();
  if (!capabilities(user).emsWrite) return <NoAccess what="importing PCRs" />;
  if (user.isDemo) return <><h1>Import PCRs</h1><p>File upload is turned off in the demo. <Link href="/admin/import">The import guide</Link> shows the files that TransfuseR takes.</p></>;
  return (
    <>
      <h1>Import PCRs</h1>
      <p className="muted">Upload the CSV files exported from your ePCR software. A PCR that is new is added; a PCR that is already in TransfuseR is corrected
        from the files: values that changed (a destination, a time) are replaced, and an empty value never erases one. Nothing is deleted. You can import the
        PCRs of the agencies you enter data for. See <Link href="/admin/import">the import guide</Link> for the 11 standard files and a template of each.</p>
      <PcrImport />
    </>
  );
}

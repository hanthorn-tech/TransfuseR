import { ReportButton } from '@/components/bits';
import { NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { requireUser } from '@/lib/session';

export default async function ReportsPage() {
  const user = await requireUser();
  const can = capabilities(user);
  if (!can.emsRead && !can.hospitalRead) return <NoAccess what="any records to report on" />;
  return (
    <>
      <h1>Reports</h1>
      <div className="card">
        <p>The dashboard shows the SEMSTAR core metrics for the records you can see. It never shows identifiers.</p>
        <ReportButton />
        <p className="muted small">The dashboard opens in a new tab and is tied to your sign-in for 8 hours. Use its “Download report” button for the printable SEMSTAR core metrics report.</p>
      </div>
    </>
  );
}

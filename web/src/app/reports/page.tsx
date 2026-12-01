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
      <div className="cols">
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Dashboard</h2>
          <p>Interactive charts for the records you can see: timelines, products, clinical cohorts, demographics, the heat map, the case registry,
            hospital outcomes, and the SEMSTAR core and expanded metrics.</p>
          <ReportButton />
        </div>
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Stakeholder reports</h2>
          <p>Monthly, quarterly and annual PDF reports for an EMS agency, a hospital, a blood supplier, a state, or all agencies.
            You choose the scope and the period, then download the PDF to send.</p>
          <ReportButton label="Create a stakeholder report" tab="reports" secondary />
        </div>
      </div>
      <p className="muted small">Both open in a new tab and are tied to your sign-in for 8 hours. They never show identifiers. Times are local time on a 24-hour clock.</p>
    </>
  );
}

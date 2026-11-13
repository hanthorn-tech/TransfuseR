import Link from 'next/link';
import { LocalTime } from '@/components/bits';
import { Dummy, NoAccess, Status } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { listProgram } from '@/lib/services';
import { requireUser } from '@/lib/session';

const MONTHS = ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

export default async function ProgramPage() {
  const user = await requireUser();
  const can = capabilities(user);
  if (!can.emsRead) return <NoAccess what="EMS program data" />;
  const [annual, monthly] = await Promise.all([listProgram(user, 'annual'), listProgram(user, 'monthly')]);
  const section = (kind: 'annual' | 'monthly', title: string, rows: typeof annual) => (
    <>
      <div className="toolbar">
        <h2>{title}</h2>
        {can.emsWrite && <Link className="button secondary" href={`/program/${kind}/new`}>New {kind} form</Link>}
      </div>
      <table className="list">
        <thead><tr><th>Period</th><th>Agency</th><th>Status</th><th>Submitted</th></tr></thead>
        <tbody>
          {rows.map(r => (
            <tr key={r.id}>
              <td><Link href={`/program/${kind}/${r.id}`}>{r.month ? `${MONTHS[r.month]} ` : ''}{r.year}</Link><Dummy on={r.is_dummy} /></td>
              <td>{r.agency_name}</td><td><Status value={r.status} /></td><td>{r.submitted_at ? <LocalTime iso={r.submitted_at} /> : '—'}</td>
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={4} className="muted">None yet.</td></tr>}
        </tbody>
      </table>
    </>
  );
  return (
    <>
      <h1>Program data</h1>
      <p className="muted">Program totals for each EMS agency. These forms do not hold patient records.</p>
      {section('annual', 'Annual agency statistics', annual)}
      {section('monthly', 'Monthly PHBT program reports', monthly)}
    </>
  );
}

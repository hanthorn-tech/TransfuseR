import Link from 'next/link';
import DemoNotice from '@/components/DemoNotice';
import { withUser } from '@/lib/db';
import { ROLE_LABELS, capabilities } from '@/lib/perms';
import { requireUser } from '@/lib/session';

export default async function Home() {
  const user = await requireUser();
  const can = capabilities(user);
  const names = await withUser(user.id, async db => ({
    agencies: new Map((await db.query('select id, name from transfuser.agency')).rows.map(r => [r.id, r.name])),
    facilities: new Map((await db.query('select id, name from transfuser.facility')).rows.map(r => [r.id, r.name])),
  }));
  return (
    <>
      {user.isDemo && <DemoNotice />}
      <h1>Welcome, {user.displayName}</h1>
      <div className="cols">
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Your access</h2>
          {user.grants.length === 0 ? (
            <p>You are signed in but have no grants yet. Ask an Admin to give you access.</p>
          ) : (
            <ul className="plain">
              {user.grants.map(g => (
                <li key={g.id}>
                  <strong>{ROLE_LABELS[g.role] ?? g.role}</strong>
                  {g.agency_id && <> · {names.agencies.get(g.agency_id) ?? 'agency'}</>}
                  {g.facility_id && <> · {names.facilities.get(g.facility_id) ?? 'hospital'}</>}
                </li>
              ))}
            </ul>
          )}
          <p className="muted small">Read Only roles never see identifiers (PCR number, incident number, MRN).</p>
        </div>
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Go to</h2>
          <ul className="plain">
            {can.emsRead && <li><Link href="/responses">EMS responses</Link> — the registry of responses where blood was given</li>}
            {can.emsWrite && <li><Link href="/responses/new">New EMS response</Link></li>}
            {can.hospitalRead && <li><Link href="/followups">Hospital follow-up</Link> — outcomes, labs and transfusion reactions</li>}
            {can.emsRead && <li><Link href="/program">Program data</Link> — annual agency statistics and monthly PHBT reports</li>}
            {(can.emsRead || can.hospitalRead) && <li><Link href="/reports">Reports</Link> — SEMSTAR core metrics dashboard and report</li>}
            {can.admin && <li><Link href="/admin">Admin</Link> — agencies, hospitals, users and grants</li>}
          </ul>
        </div>
      </div>
    </>
  );
}

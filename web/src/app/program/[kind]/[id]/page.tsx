import Link from 'next/link';
import { notFound } from 'next/navigation';
import DocForm from '@/components/DocForm';
import { LocalTime } from '@/components/bits';
import { NoAccess, Status } from '@/components/tags';
import { MONTHLY_CHILDREN, MONTHLY_START, setsFor, writableRefs } from '@/lib/forms';
import { capabilities } from '@/lib/perms';
import { getLists, getProgram, getRefs } from '@/lib/services';
import { requireUser } from '@/lib/session';

export default async function ProgramFormPage({ params }: { params: Promise<{ kind: string; id: string }> }) {
  const { kind, id } = await params;
  if (kind !== 'annual' && kind !== 'monthly') notFound();
  const user = await requireUser();
  const can = capabilities(user);
  const isNew = id === 'new';
  if (isNew ? !can.emsWrite : !can.emsRead) return <NoAccess what="EMS program data" />;
  const root = kind === 'annual' ? 'agency_annual_statistic' : 'agency_monthly_report';
  const children = kind === 'monthly' ? MONTHLY_CHILDREN : [];
  const [lists, refs] = await Promise.all([getLists(setsFor(root, children)), getRefs(user)]);
  const record = isNew ? null : await getProgram(user, kind, id);
  const canWrite = isNew || record!.canWrite;
  const status = (record?.doc.status as string) ?? 'draft';
  const calc = record?.calculated as { patients_transfused: number; units_transfused: number; complications_documented: number; pcrs: number; by_product: Record<string, number> } | null | undefined;
  const PRODUCTS: [string, string][] = [['whole_blood', 'whole blood'], ['prbc', 'packed red cells'], ['plasma', 'plasma'], ['dried_plasma', 'freeze-dried plasma'], ['other', 'other products']];
  return (
    <>
      <p><Link href="/program">← Program data</Link></p>
      <h1>{kind === 'annual' ? 'Annual agency statistics' : 'Monthly PHBT program report'} <Status value={status} />
        {record?.doc.is_dummy ? <span className="tag dummy">DUMMY</span> : null}</h1>
      {status === 'submitted' && <p className="message info">This form was submitted{record?.doc.submitted_at ? <> on <LocalTime iso={record.doc.submitted_at as string} /></> : null}. Changes made now are logged.</p>}
      {calc && (
        <div className="card">
          <h2 style={{ marginTop: 0 }}>Counted from the PCRs for this month</h2>
          <div className="calc">
            <div><b>{calc.patients_transfused}</b>patients transfused</div>
            <div><b>{calc.units_transfused}</b>units transfused</div>
            {PRODUCTS.filter(([code]) => calc.by_product[code]).map(([code, name]) => <div key={code}><b>{calc.by_product[code]}</b>{name}</div>)}
            <div><b>{calc.complications_documented}</b>complications documented (eMedications.08)</div>
            <div><b>{calc.pcrs}</b>PCRs entered</div>
          </div>
          <p className="muted small">These figures come from this agency&apos;s PCRs with a unit notified time in the month (agency local time). They are not entered on this form.</p>
        </div>
      )}
      <DocForm rootTable={root} childTables={children} initial={record?.doc ?? (kind === 'monthly' ? MONTHLY_START : {})} lists={lists}
        refs={canWrite ? writableRefs(user, refs) : refs} readOnly={!canWrite} statusButtons annualCalc={kind === 'annual'} carryOver={kind === 'monthly'}
        saveUrl={isNew ? `/api/program/${kind}` : `/api/program/${kind}/${id}`} method={isNew ? 'POST' : 'PUT'}
        listPath={`/program/${kind}`} deleteUrl={!isNew && canWrite ? `/api/program/${kind}/${id}` : undefined} />
      {record && record.log.length > 0 && (
        <>
          <h2>Changes after submission</h2>
          <table className="list">
            <thead><tr><th>When</th><th>Who</th><th>What</th></tr></thead>
            <tbody>{record.log.map((l, i) => (
              <tr key={i}><td><LocalTime iso={l.at} /></td><td>{l.user_name ?? '—'}</td><td>{l.operation} in {String(l.table_name).replace(/_/g, ' ')}</td></tr>
            ))}</tbody>
          </table>
        </>
      )}
    </>
  );
}

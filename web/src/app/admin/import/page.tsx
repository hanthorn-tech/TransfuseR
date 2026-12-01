import Link from 'next/link';
import guide from '@/generated/import-guide.json';
import { NoAccess } from '@/components/tags';
import { capabilities } from '@/lib/perms';
import { requireUser } from '@/lib/session';

export default async function ImportGuidePage() {
  const user = await requireUser();
  if (!capabilities(user).emsWrite) return <NoAccess what="importing" />;
  const { files, formats } = guide;
  return (
    <>
      <p><Link href="/import">← Import PCRs</Link></p>
      <h1>Importing PCRs</h1>
      <p className="muted">TransfuseR reads PCRs from up to <strong>11 CSV files</strong>. Any ePCR software that can export these tables can be imported, not only one product:
        name the columns by the NEMSIS element IDs below, or give a map from your own column names.</p>

      <div className="card">
        <h2 style={{ marginTop: 0 }}>How an import works</h2>
        <ol>
          <li><strong>Load your state&apos;s agency and hospital lists</strong> once, so each PCR finds its agency and destination (<code>scripts/import.sh lists …</code>).</li>
          <li><strong>Export the tables</strong> from your ePCR as CSV, one file per table below. <code>response.csv</code> is the only one needed; the others add to its PCRs.</li>
          <li><strong>Name the columns.</strong> Use the element IDs (for example <code>eVitals.10</code>), or add a <code>column_map.csv</code> that says which of your columns is which element.
            <a href="/api/import/template/column_map"> Download a column map template</a>.</li>
          <li><strong>Upload them</strong> on <Link href="/import">Import PCRs</Link> (Data Entry and Admin). <code>response.csv</code> is needed every time; add only the other files you have, and say which standard file each one is.</li>
          <li><strong>Check them:</strong> the import is tried and undone, and you see what would be added and every value that would change, old and new.</li>
          <li><strong>Import.</strong> New PCRs are added. A PCR already in TransfuseR is corrected from the files: values that changed are replaced, an empty value never erases one, and nothing is deleted. The same files cannot be imported twice. PCRs from before an agency&apos;s PHBT start date, and PCRs of agencies you do not enter data for, are left out. The uploaded files are deleted after the import.</li>
          <li><strong>Check the result</strong> under <Link href="/admin/codes">Codes outside the lists</Link>: the import log, and every code TransfuseR does not list yet.</li>
        </ol>
      </div>

      <div className="card">
        <h2 style={{ marginTop: 0 }}>Rules for every file</h2>
        <ul>
          <li>The first row holds the column headers. UTF-8, comma separated; text that holds a comma is in double quotes.</li>
          <li><strong>Times</strong> are local time, read in the time zone of the record&apos;s agency. Formats read: {formats.times.map((t, i) => <span key={i}><code>{t}</code>{i < formats.times.length - 1 ? ', ' : '.'}</span>)} A value that ends in Z or an offset is read as written.</li>
          <li><strong>Codes.</strong> {formats.codeNote}</li>
          <li><strong>Repeating values.</strong> {formats.repeatNote}</li>
          <li>{formats.emptyNote}</li>
          <li>The same <code>eRecord.01</code> (the PCR&apos;s record ID) in every file ties the rows to one PCR.</li>
        </ul>
      </div>

      <h2>The 11 files</h2>
      <p className="muted small">Each has a template to download: the headers and one example row.</p>
      {files.map(f => (
        <details key={f.file} className="card" data-file={f.file}>
          <summary><strong>{f.file}.csv</strong> · {f.title} <span className="muted small">({f.one})</span></summary>
          <p>{f.purpose}</p>
          <p><a className="button small secondary" href={`/api/import/template/${f.file}`}>Download {f.file}.csv template</a></p>
          <div style={{ overflowX: 'auto' }}>
            <table className="list">
              <thead><tr><th>Column (element)</th><th>Name</th><th>Required</th><th>Type</th><th>List</th><th>Stored in</th><th>Example</th><th>Notes</th></tr></thead>
              <tbody>
                {f.columns.map(c => (
                  <tr key={c.element}>
                    <td><code>{c.element}</code></td><td>{c.name}</td><td>{c.required ? 'yes' : ''}</td><td>{c.type}</td>
                    <td>{c.list ? <code>{c.list}</code> : ''}</td><td className="small">{c.stored}</td><td>{c.example ? <code>{c.example}</code> : ''}</td><td className="small">{c.notes}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </details>
      ))}
    </>
  );
}

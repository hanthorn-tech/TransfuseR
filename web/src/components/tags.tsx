export const Dummy = ({ on }: { on: boolean }) => (on ? <span className="tag dummy">DUMMY</span> : null);
export const Status = ({ value }: { value: string }) => <span className={`tag status-${value}`}>{value === 'submitted' ? 'Submitted' : 'Draft'}</span>;
export const NoAccess = ({ what }: { what: string }) => (
  <div className="card"><h1>No access</h1><p>Your grants do not include {what}. Ask an Admin if you need it.</p></div>
);

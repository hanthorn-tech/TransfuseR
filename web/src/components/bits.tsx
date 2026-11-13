'use client';
import { useEffect, useState } from 'react';

/** A timestamp shown in the browser's time zone. */
export function LocalTime({ iso, dateOnly }: { iso: string | null; dateOnly?: boolean }) {
  const [text, setText] = useState('');
  useEffect(() => {
    if (!iso) return setText('');
    const d = new Date(iso);
    setText(dateOnly ? d.toLocaleDateString() : d.toLocaleString([], { dateStyle: 'short', timeStyle: 'short' }));
  }, [iso, dateOnly]);
  return <span>{iso ? text : '—'}</span>;
}

export function ReportButton() {
  const [error, setError] = useState('');
  async function open() {
    setError('');
    const res = await fetch('/api/report-token', { method: 'POST' });
    const data = await res.json();
    if (res.ok) window.open(`${data.url}&theme=${document.documentElement.dataset.theme === 'light' ? 'light' : 'dark'}`, '_blank', 'noopener');
    else setError(data.error ?? 'Could not open the dashboard.');
  }
  return <><button onClick={open}>Open the dashboard</button>{error && <p className="message error">{error}</p>}</>;
}

'use client';
import { useEffect, useState } from 'react';
import { currentUi } from '@/lib/theme';
import { browserZone, formatZoned, zoneAbbreviation } from '@/lib/time';

/** A timestamp on a 24-hour clock, in the record's time zone (or the browser's when none is given). */
export function LocalTime({ iso, zone, dateOnly, showZone }: { iso: string | null; zone?: string | null; dateOnly?: boolean; showZone?: boolean }) {
  const [text, setText] = useState('');
  useEffect(() => {
    if (!iso) return setText('');
    const z = zone || browserZone();
    setText(formatZoned(iso, z, dateOnly) + (showZone ? ` ${zoneAbbreviation(z, iso)}` : ''));
  }, [iso, zone, dateOnly, showZone]);
  return <span>{iso ? text : '—'}</span>;
}

/** Opens the dashboard as the signed-in user, in the page's colour mode. `tab` opens a named tab. */
export function ReportButton({ label = 'Open the dashboard', tab, secondary }: { label?: string; tab?: string; secondary?: boolean }) {
  const [error, setError] = useState('');
  async function open() {
    setError('');
    const res = await fetch('/api/report-token', { method: 'POST' });
    const data = await res.json();
    if (!res.ok) return setError(data.error ?? 'Could not open the dashboard.');
    const theme = document.documentElement.dataset.theme === 'light' ? 'light' : 'dark';
    const ui = currentUi(document.documentElement);
    window.open(`${data.url}&theme=${theme}${ui ? `&ui=${ui}` : ''}${tab ? `&tab=${tab}` : ''}`, '_blank', 'noopener');
  }
  return <><button className={secondary ? 'secondary' : undefined} onClick={open}>{label}</button>{error && <p className="message error">{error}</p>}</>;
}

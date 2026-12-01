import guide from '@/generated/import-guide.json';
import { getCurrentUser } from '@/lib/session';
import { capabilities } from '@/lib/perms';

type Col = { element: string; example: string };
const q = (v: string) => (/[",\n]/.test(v) ? `"${v.replace(/"/g, '""')}"` : v);

/** A template of one import file: the headers (NEMSIS element IDs) and one example row. `column_map` gives the map for other headers. */
export async function GET(request: Request, ctx: { params: Promise<{ file: string }> }) {
  const user = await getCurrentUser(request);
  if (!user) return new Response('Sign in first.', { status: 401 });
  if (!capabilities(user).emsWrite) return new Response('Importing PCRs needs Data Entry or Admin access.', { status: 403 });
  const name = (await ctx.params).file.replace(/\.csv$/, '');
  let body: string;
  if (name === 'column_map') {
    body = ['file,column,element', 'response,ChartID,eRecord.01', 'response,Notified,eTimes.03', 'vitals,ChartID,eRecord.01', 'vitals,Pulse,eVitals.10'].join('\r\n') + '\r\n';
  } else {
    const file = guide.files.find(f => f.file === name);
    if (!file) return new Response('No such file.', { status: 404 });
    const cols = file.columns as Col[];
    body = `${cols.map(c => q(c.element)).join(',')}\r\n${cols.map(c => q(c.example)).join(',')}\r\n`;
  }
  return new Response('﻿' + body, { headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': `attachment; filename="${name}.csv"` } });
}

// Local time on a 24-hour clock. Times are stored as instants; they are entered and shown in the time zone of the
// agency or hospital they belong to (an IANA zone name such as America/New_York, supplied by the server).

const partsFormat = new Map<string, Intl.DateTimeFormat>();
function parts(zone: string, at: Date) {
  let f = partsFormat.get(zone);
  if (!f) {
    f = new Intl.DateTimeFormat('en-CA', { timeZone: zone, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' });
    partsFormat.set(zone, f);
  }
  const p = Object.fromEntries(f.formatToParts(at).map(x => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, time: `${p.hour === '24' ? '00' : p.hour}:${p.minute}` };
}

export const browserZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;

/** The local date and 24-hour time of an instant in a zone. */
export function toZoned(iso: unknown, zone: string): { date: string; time: string } {
  if (!iso) return { date: '', time: '' };
  const d = new Date(String(iso));
  return Number.isNaN(d.getTime()) ? { date: '', time: '' } : parts(zone, d);
}

/** The instant of a local date (YYYY-MM-DD) and 24-hour time (HH:MM) in a zone, as ISO text. Null when either is missing or invalid. */
export function fromZoned(date: string, time: string, zone: string): string | null {
  const dm = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date), tm = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(time);
  if (!dm || !tm) return null;
  const wall = Date.UTC(+dm[1], +dm[2] - 1, +dm[3], +tm[1], +tm[2]);
  // Find the instant whose local reading in the zone is the wall-clock time. Two passes settle daylight saving changes.
  let guess = wall;
  for (let i = 0; i < 2; i++) {
    const p = parts(zone, new Date(guess));
    const [y, mo, d] = p.date.split('-').map(Number), [h, mi] = p.time.split(':').map(Number);
    guess -= Date.UTC(y, mo - 1, d, h, mi) - wall;
  }
  return new Date(guess).toISOString();
}

/** "2026-11-12 14:30" in the zone. */
export function formatZoned(iso: unknown, zone: string, dateOnly = false): string {
  const p = toZoned(iso, zone);
  return p.date ? (dateOnly ? p.date : `${p.date} ${p.time}`) : '';
}

/** A short name for the zone at an instant, such as EST or CDT. */
export function zoneAbbreviation(zone: string, iso?: unknown): string {
  try {
    const at = iso ? new Date(String(iso)) : new Date();
    return new Intl.DateTimeFormat('en-US', { timeZone: zone, timeZoneName: 'short' }).formatToParts(at).find(p => p.type === 'timeZoneName')?.value ?? zone;
  } catch { return zone; }
}

/** Typing help: "1430" or "930" becomes "14:30" or "09:30". */
export function tidyTime(text: string): string {
  const digits = text.replace(/\D/g, '');
  if (/^\d{1,2}:\d{2}$/.test(text.trim())) return text.trim().padStart(5, '0');
  if (digits.length === 3) return `0${digits[0]}:${digits.slice(1)}`;
  if (digits.length === 4) return `${digits.slice(0, 2)}:${digits.slice(2)}`;
  return text.trim();
}

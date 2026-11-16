import { api } from '@/lib/api';
import { annualCarryOver, carryOver } from '@/lib/services';

// GET /api/program-carry?agency_id=&year=&month=   a monthly form: inventory carried over from the month before, and the
//                                                    service area figures of the most recent submitted report
// GET /api/program-carry?agency_id=&year=          an annual form: the service area figures only
export const GET = api(async (user, request) => {
  const q = new URL(request.url).searchParams;
  const agency = q.get('agency_id') ?? '', year = Number(q.get('year'));
  return q.has('month') ? carryOver(user, agency, year, Number(q.get('month'))) : annualCarryOver(user, agency, year);
});

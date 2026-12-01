import { api } from '@/lib/api';
import { annualFromMonthly } from '@/lib/services';

// GET /api/program-calc?agency_id=&year=   annual statistics worked out from the twelve monthly reports
export const GET = api(async (user, request) => {
  const q = new URL(request.url).searchParams;
  return annualFromMonthly(user, q.get('agency_id') ?? '', Number(q.get('year')));
});

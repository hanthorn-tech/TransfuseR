import { api } from '@/lib/api';
import { carryOver } from '@/lib/services';

// Inventory carried over into a month from the report of the month before.
export const GET = api(async (user, request) => {
  const q = new URL(request.url).searchParams;
  return carryOver(user, q.get('agency_id') ?? '', Number(q.get('year')), Number(q.get('month')));
});

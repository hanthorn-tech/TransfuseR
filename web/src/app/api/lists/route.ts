import { api } from '@/lib/api';
import { getLists } from '@/lib/services';

// GET /api/lists?set=list.Procedure,eArrest.04  ->  codes and labels for each choice set
export const GET = api(async (_user, request) => {
  const sets = (new URL(request.url).searchParams.get('set') ?? '').split(',').map(s => s.trim()).filter(Boolean);
  return getLists(sets);
});

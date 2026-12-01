import { api, body } from '@/lib/api';
import { listFollowups, saveFollowup } from '@/lib/services';

export const GET = api(async user => listFollowups(user));
export const POST = api(async (user, request) => ({ id: await saveFollowup(user, null, await body(request)) }));

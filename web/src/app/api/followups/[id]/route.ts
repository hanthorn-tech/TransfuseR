import { api, body } from '@/lib/api';
import { deleteFollowup, getFollowup, saveFollowup } from '@/lib/services';

export const GET = api(async (user, _request, { id }) => getFollowup(user, id));
export const PUT = api(async (user, request, { id }) => ({ id: await saveFollowup(user, id, await body(request)) }));
export const DELETE = api(async (user, _request, { id }) => deleteFollowup(user, id));

import { api, body } from '@/lib/api';
import { deleteOrg, getOrg, saveOrg } from '@/lib/services';

export const GET = api(async (user, _request, { id }) => getOrg(user, 'facility', id));
export const PUT = api(async (user, request, { id }) => ({ id: await saveOrg(user, 'facility', id, await body(request)) }));
export const DELETE = api(async (user, _request, { id }) => deleteOrg(user, 'facility', id));

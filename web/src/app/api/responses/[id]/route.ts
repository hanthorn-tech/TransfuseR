import { api, body } from '@/lib/api';
import { deleteResponse, getResponse, saveResponse } from '@/lib/services';

export const GET = api(async (user, _request, { id }) => getResponse(user, id));
export const PUT = api(async (user, request, { id }) => ({ id: await saveResponse(user, id, await body(request)) }));
export const DELETE = api(async (user, _request, { id }) => deleteResponse(user, id));

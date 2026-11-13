import { api, body } from '@/lib/api';
import { deleteSupplier, getSupplier, saveSupplier } from '@/lib/services';

export const GET = api(async (user, _request, { id }) => getSupplier(user, id));
export const PUT = api(async (user, request, { id }) => ({ id: await saveSupplier(user, id, await body(request)) }));
export const DELETE = api(async (user, _request, { id }) => deleteSupplier(user, id));

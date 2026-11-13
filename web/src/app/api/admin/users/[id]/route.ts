import { api, body } from '@/lib/api';
import { deleteUser, updateUser } from '@/lib/services';

export const PUT = api(async (user, request, { id }) => updateUser(user, id, await body(request)));
export const DELETE = api(async (user, _request, { id }) => deleteUser(user, id));

import { api, body } from '@/lib/api';
import { updateUser } from '@/lib/services';

export const PUT = api(async (user, request, { id }) => updateUser(user, id, await body(request)));

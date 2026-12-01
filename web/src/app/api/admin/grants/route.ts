import { api, body } from '@/lib/api';
import { addGrant } from '@/lib/services';

export const POST = api(async (user, request) => ({ id: await addGrant(user, await body(request)) }));

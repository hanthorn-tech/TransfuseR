import { api, body } from '@/lib/api';
import { createUser, listUsers } from '@/lib/services';

export const GET = api(async user => listUsers(user));
export const POST = api(async (user, request) => ({ id: await createUser(user, await body(request)) }));

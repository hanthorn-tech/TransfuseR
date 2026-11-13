import { api, body } from '@/lib/api';
import { createUser, listUsers } from '@/lib/services';

export const GET = api(async user => listUsers(user));
// Returns the new user's id and, when the sign-in account was created here, its temporary password (shown once).
export const POST = api(async (user, request) => createUser(user, await body(request)));

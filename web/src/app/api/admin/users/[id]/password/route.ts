import { api, body } from '@/lib/api';
import { userPassword } from '@/lib/services';

// { action: 'force' } requires a new password at the next sign-in; { action: 'temporary' } sets a new temporary password.
export const POST = api(async (user, request, { id }) => userPassword(user, id, String((await body(request)).action ?? '')));

import { api, body } from '@/lib/api';
import { listUnlisted, setUnlistedCode } from '@/lib/services';

export const GET = api(async user => listUnlisted(user));
// Give a code that was not in a list a name, or put it on the list for good.
export const PUT = api(async (user, request) => setUnlistedCode(user, await body(request)));

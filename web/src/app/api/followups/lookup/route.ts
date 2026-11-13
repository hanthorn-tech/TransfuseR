import { api, body } from '@/lib/api';
import { lookupResponse } from '@/lib/services';

export const POST = api(async (user, request) => lookupResponse(user, await body(request)));

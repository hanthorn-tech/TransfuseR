import { api, body } from '@/lib/api';
import { listResponses, saveResponse } from '@/lib/services';

export const GET = api(async user => listResponses(user));
export const POST = api(async (user, request) => ({ id: await saveResponse(user, null, await body(request)) }));

import { api, body } from '@/lib/api';
import { listOrgs, saveOrg } from '@/lib/services';

export const GET = api(async user => listOrgs(user, 'facility'));
export const POST = api(async (user, request) => ({ id: await saveOrg(user, 'facility', null, await body(request)) }));

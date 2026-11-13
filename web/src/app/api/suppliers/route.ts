import { api, body } from '@/lib/api';
import { listSuppliers, saveSupplier } from '@/lib/services';

export const GET = api(async user => listSuppliers(user));
// An Admin adds an approved supplier. An Agency Admin sends { requested_by_agency_id, ... } and it waits for approval.
export const POST = api(async (user, request) => ({ id: await saveSupplier(user, null, await body(request)) }));

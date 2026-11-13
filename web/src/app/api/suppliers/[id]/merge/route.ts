import { api, body } from '@/lib/api';
import { mergeSupplier } from '@/lib/services';

// POST { into_id }  the request is a supplier that is already listed
export const POST = api(async (user, request, { id }) => mergeSupplier(user, id, String((await body(request)).into_id ?? '')));

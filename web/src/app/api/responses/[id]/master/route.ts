import { api } from '@/lib/api';
import { setMasterResponse } from '@/lib/services';

// POST  make this PCR the master record of its patient
export const POST = api(async (user, _request, { id }) => setMasterResponse(user, id));
